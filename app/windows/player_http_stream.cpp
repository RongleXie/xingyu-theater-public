#include "player_http_stream.h"

#include <mfapi.h>
#include <mferror.h>
#include <winhttp.h>
#include <wrl/client.h>
#include <wrl/implements.h>

#include <cstdlib>
#include <cwchar>
#include <memory>
#include <mutex>

#include "player_diagnostics.h"

#pragma comment(lib, "winhttp")
#pragma comment(lib, "mfuuid")
#pragma comment(lib, "mfplat")

namespace {
using Microsoft::WRL::ComPtr;
using Microsoft::WRL::Make;
constexpr QWORD kMaxPosition = static_cast<QWORD>(MAXLONGLONG);
template <typename Interface>
using ComObject = Microsoft::WRL::RuntimeClass<
    Microsoft::WRL::RuntimeClassFlags<Microsoft::WRL::ClassicCom>, Interface>;

// A connection has a single reader. A seek retires it, but only that reader
// can release the last reference while synchronous WinHTTP is using a handle.
struct Connection {
  HINTERNET session = nullptr;
  HINTERNET server = nullptr;
  HINTERNET request = nullptr;
  QWORD length = 0;

  ~Connection() {
    if (request) WinHttpCloseHandle(request);
    if (server) WinHttpCloseHandle(server);
    if (session) WinHttpCloseHandle(session);
  }

  HRESULT Open(const std::wstring& url,
               const std::vector<std::wstring>& headers, QWORD offset) {
    URL_COMPONENTS parts{};
    parts.dwStructSize = sizeof(parts);
    parts.dwHostNameLength = parts.dwUrlPathLength = parts.dwExtraInfoLength =
        static_cast<DWORD>(-1);
    if (!WinHttpCrackUrl(url.c_str(), 0, 0, &parts)) return E_INVALIDARG;
    std::wstring host(parts.lpszHostName, parts.dwHostNameLength);
    std::wstring path(parts.lpszUrlPath, parts.dwUrlPathLength);
    if (parts.dwExtraInfoLength) {
      path.append(parts.lpszExtraInfo, parts.dwExtraInfoLength);
    }
    const bool relay = host == L"127.0.0.1";
    session = WinHttpOpen(L"Xingyu", relay ? WINHTTP_ACCESS_TYPE_NO_PROXY
                                            : WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                          nullptr, nullptr, 0);
    if (!session || !WinHttpSetTimeouts(session, 3000, 3000, 5000, 12000)) {
      return HRESULT_FROM_WIN32(GetLastError());
    }
    server = WinHttpConnect(session, host.c_str(), parts.nPort, 0);
    if (!server) return HRESULT_FROM_WIN32(GetLastError());
    const DWORD flags = parts.nScheme == INTERNET_SCHEME_HTTPS
                            ? WINHTTP_FLAG_SECURE : 0;
    request = WinHttpOpenRequest(server, L"GET", path.c_str(), nullptr,
                                 nullptr, nullptr, flags);
    if (!request) return HRESULT_FROM_WIN32(GetLastError());
    if (relay) {
      // Only Dart may follow redirects using the selected profile's proxy.
      DWORD disable = WINHTTP_DISABLE_REDIRECTS;
      if (!WinHttpSetOption(request, WINHTTP_OPTION_DISABLE_FEATURE,
                            &disable, sizeof(disable))) {
        return HRESULT_FROM_WIN32(GetLastError());
      }
    }
    for (const auto& header : headers) {
      if (!WinHttpAddRequestHeaders(request, header.c_str(),
                                    static_cast<DWORD>(header.size()),
                                    WINHTTP_ADDREQ_FLAG_ADD)) {
        return HRESULT_FROM_WIN32(GetLastError());
      }
    }
    const auto range = L"Range: bytes=" + std::to_wstring(offset) + L"-";
    if (!WinHttpSendRequest(request, offset ? range.c_str() : nullptr,
                            offset ? static_cast<DWORD>(range.size()) : 0,
                            nullptr, 0, 0, 0) ||
        !WinHttpReceiveResponse(request, nullptr)) {
      return HRESULT_FROM_WIN32(GetLastError());
    }
    DWORD status = 0;
    DWORD size = sizeof(status);
    if (!WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_CODE |
                             WINHTTP_QUERY_FLAG_NUMBER, nullptr, &status,
                             &size, nullptr)) return HRESULT_FROM_WIN32(GetLastError());
    wchar_t value[128]{};
    size = sizeof(value);
    if (!WinHttpQueryHeaders(request, WINHTTP_QUERY_CONTENT_LENGTH, nullptr,
                             value, &size, nullptr)) return E_FAIL;
    wchar_t* end = nullptr;
    const QWORD count = std::wcstoull(value, &end, 10);
    if (!count || *end || count > kMaxPosition) return E_FAIL;
    if (status == HTTP_STATUS_OK && !offset) {
      length = count;
    } else if (status == HTTP_STATUS_PARTIAL_CONTENT) {
      QWORD first = 0, last = 0;
      size = sizeof(value);
      if (!WinHttpQueryHeaders(request, WINHTTP_QUERY_CONTENT_RANGE, nullptr,
                               value, &size, nullptr) ||
          swscanf_s(value, L"bytes %llu-%llu/%llu", &first, &last, &length) != 3 ||
          first != offset || last < first || last >= length || length > kMaxPosition ||
          last + 1 != length || length - first != count) return E_FAIL;
    } else {
      return E_FAIL;
    }
    return S_OK;
  }
};

class HttpStream : public ComObject<IMFByteStream> {
 public:
  HttpStream(const wchar_t* url, const std::vector<std::wstring>& headers)
      : url_(url), headers_(headers) {}
  ~HttpStream() override {
    if (queue_) MFUnlockWorkQueue(queue_);
  }
  HRESULT Start() {
    return MFAllocateSerialWorkQueue(MFASYNC_CALLBACK_QUEUE_MULTITHREADED,
                                     &queue_);
  }
  STDMETHODIMP GetCapabilities(DWORD* flags) override {
    if (!flags) return E_POINTER;
    *flags = MFBYTESTREAM_IS_READABLE | MFBYTESTREAM_IS_SEEKABLE |
             MFBYTESTREAM_IS_REMOTE | MFBYTESTREAM_HAS_SLOW_SEEK;
    return S_OK;
  }
  STDMETHODIMP GetLength(QWORD* length) override {
    if (!length) return E_POINTER;
    std::unique_lock<std::mutex> lock(state_);
    if (closed_) return MF_E_SHUTDOWN;
    if (!length_) {
      lock.unlock();
      std::lock_guard<std::mutex> io(reader_);
      lock.lock();
      if (closed_) return MF_E_SHUTDOWN;
      if (!length_) {
        const HRESULT hr = Connect(lock);
        if (FAILED(hr)) return hr;
      }
    }
    *length = length_;
    return S_OK;
  }
  STDMETHODIMP IsEndOfStream(BOOL* eof) override {
    if (!eof) return E_POINTER;
    QWORD length = 0;
    const HRESULT hr = GetLength(&length);
    if (FAILED(hr)) return hr;
    std::lock_guard<std::mutex> lock(state_);
    *eof = position_ >= length;
    return closed_ ? MF_E_SHUTDOWN : S_OK;
  }
  STDMETHODIMP GetCurrentPosition(QWORD* position) override {
    if (!position) return E_POINTER;
    std::lock_guard<std::mutex> lock(state_);
    *position = position_;
    return closed_ ? MF_E_SHUTDOWN : S_OK;
  }
  STDMETHODIMP SetCurrentPosition(QWORD position) override {
    if (position > kMaxPosition) return E_INVALIDARG;
    return Seek(msoBegin, static_cast<LONGLONG>(position), 0, nullptr);
  }
  STDMETHODIMP Seek(MFBYTESTREAM_SEEK_ORIGIN origin, LONGLONG offset,
                    DWORD flags, QWORD* position) override {
    std::lock_guard<std::mutex> lock(state_);
    if (closed_) return MF_E_SHUTDOWN;
    if (origin != msoBegin && origin != msoCurrent) return E_INVALIDARG;
    const auto base = origin == msoBegin ? 0 : static_cast<LONGLONG>(position_);
    if (offset < -base || offset > MAXLONGLONG - base) return E_INVALIDARG;
    const auto target = static_cast<QWORD>(base + offset);
    if (target != position_ || (flags & MFBYTESTREAM_SEEK_FLAG_CANCEL_PENDING_IO)) {
      ++generation_;
      connection_.reset();
      position_ = target;
    }
    if (position) *position = position_;
    return S_OK;
  }
  STDMETHODIMP Close() override {
    std::lock_guard<std::mutex> lock(state_);
    closed_ = true;
    connection_.reset();
    return S_OK;
  }
  STDMETHODIMP Read(BYTE* buffer, ULONG count, ULONG* read) override {
    std::unique_lock<std::mutex> lock(state_);
    const auto generation = generation_;
    lock.unlock();
    return ReadAt(generation, buffer, count, read);
  }
  STDMETHODIMP BeginRead(BYTE*, ULONG, IMFAsyncCallback*, IUnknown*) override;
  STDMETHODIMP EndRead(IMFAsyncResult*, ULONG*) override;
  STDMETHODIMP Flush() override { return S_OK; }
  STDMETHODIMP SetLength(QWORD) override { return E_NOTIMPL; }
  STDMETHODIMP Write(const BYTE*, ULONG, ULONG*) override { return E_NOTIMPL; }
  STDMETHODIMP BeginWrite(const BYTE*, ULONG, IMFAsyncCallback*, IUnknown*) override {
    return E_NOTIMPL;
  }
  STDMETHODIMP EndWrite(IMFAsyncResult*, ULONG*) override { return E_NOTIMPL; }

 private:
  class Operation;
  const std::wstring url_;
  const std::vector<std::wstring> headers_;
  DWORD queue_ = 0;
  std::mutex state_, reader_;
  bool closed_ = false;
  QWORD length_ = 0, position_ = 0, generation_ = 0;
  std::shared_ptr<Connection> connection_;

  // Only reader_ spans network calls. Seek and Close must be able to
  // invalidate this request without waiting for the remote source.
  HRESULT Connect(std::unique_lock<std::mutex>& lock) {
    const auto generation = generation_;
    const auto offset = position_;
    auto next = std::make_shared<Connection>();
    lock.unlock();
    const HRESULT hr = next->Open(url_, headers_, offset);
    PlayerDiagnostic(offset ? "HTTP range" : "HTTP open", hr);
    lock.lock();
    if (closed_) return MF_E_SHUTDOWN;
    if (generation != generation_) return MF_E_OPERATION_CANCELLED;
    if (FAILED(hr)) return hr;
    if (length_ && length_ != next->length) return E_FAIL;
    length_ = next->length;
    connection_ = std::move(next);
    return S_OK;
  }

  HRESULT ReadAt(QWORD generation, BYTE* buffer, ULONG count, ULONG* read) {
    if (!read || !buffer) return E_POINTER;
    *read = 0;
    std::lock_guard<std::mutex> io(reader_);
    std::unique_lock<std::mutex> lock(state_);
    if (closed_) return MF_E_SHUTDOWN;
    if (generation != generation_) return MF_E_OPERATION_CANCELLED;
    if (!count || (length_ && position_ >= length_)) return S_OK;
    if (!connection_) {
      const HRESULT hr = Connect(lock);
      if (FAILED(hr)) return hr;
    }
    auto active = connection_;
    const QWORD remaining = length_ - position_;
    if (remaining < count) count = static_cast<ULONG>(remaining);
    ULONG total = 0;
    while (total < count) {
      DWORD n = 0;
      lock.unlock();
      const BOOL ok = WinHttpReadData(active->request, buffer + total,
                                      count - total, &n);
      const HRESULT hr = ok ? S_OK : HRESULT_FROM_WIN32(GetLastError());
      lock.lock();
      if (closed_) return MF_E_SHUTDOWN;
      if (generation != generation_) return MF_E_OPERATION_CANCELLED;
      if (FAILED(hr) || !n) {
        connection_.reset();
        const HRESULT error = FAILED(hr) ? hr : HRESULT_FROM_WIN32(ERROR_HANDLE_EOF);
        PlayerDiagnostic("HTTP read failed", error);
        return error;
      }
      total += n;
    }
    position_ += total;
    *read = total;
    return S_OK;
  }
};

// The work item owns the stream. The caller's async result owns the work item
// until EndRead, and the serial work queue retains both while reading.
class HttpStream::Operation : public ComObject<IMFAsyncCallback> {
 public:
  Operation(HttpStream* owner, QWORD generation, BYTE* buffer, ULONG count)
      : stream_(owner), generation_(generation), buffer_(buffer), count_(count) {}
  STDMETHODIMP GetParameters(DWORD*, DWORD*) override { return E_NOTIMPL; }
  STDMETHODIMP Invoke(IMFAsyncResult* work) override {
    auto* result = static_cast<IMFAsyncResult*>(work->GetStateNoAddRef());
    const HRESULT hr = stream_->ReadAt(generation_, buffer_, count_, &bytes);
    result->SetStatus(hr);
    return MFInvokeCallback(result);
  }
  ULONG bytes = 0;

 private:
  ComPtr<HttpStream> stream_;
  QWORD generation_;
  BYTE* buffer_;
  ULONG count_;
};

STDMETHODIMP HttpStream::BeginRead(BYTE* buffer, ULONG count,
                                   IMFAsyncCallback* callback, IUnknown* state) {
  if (!buffer || !callback) return E_POINTER;
  std::unique_lock<std::mutex> lock(state_);
  if (closed_) return MF_E_SHUTDOWN;
  const auto generation = generation_;
  lock.unlock();
  auto op = Make<Operation>(this, generation, buffer, count);
  if (!op) return E_OUTOFMEMORY;
  ComPtr<IMFAsyncResult> result;
  const HRESULT hr = MFCreateAsyncResult(op.Get(), callback, state, &result);
  if (FAILED(hr)) return hr;
  return MFPutWorkItem(queue_, op.Get(), result.Get());
}

STDMETHODIMP HttpStream::EndRead(IMFAsyncResult* result, ULONG* read) {
  if (!result || !read) return E_POINTER;
  *read = 0;
  const HRESULT status = result->GetStatus();
  if (FAILED(status)) return status;
  ComPtr<IUnknown> object;
  const HRESULT hr = result->GetObject(&object);
  if (FAILED(hr)) return hr;
  *read = static_cast<Operation*>(static_cast<IMFAsyncCallback*>(object.Get()))->bytes;
  return S_OK;
}
}  // namespace

HRESULT CreatePlayerStream(const wchar_t* url,
                           const std::vector<std::wstring>& headers,
                           IMFByteStream** output) {
  auto stream = Make<HttpStream>(url, headers);
  if (!stream) return E_OUTOFMEMORY;
  const HRESULT hr = stream->Start();
  if (FAILED(hr)) return hr;
  *output = stream.Detach();
  return S_OK;
}
