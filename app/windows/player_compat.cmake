# video_player_win 3.3.2 requires a DXGI adapter with video support. Flutter
# may provide no adapter on virtual desktops. Keep the package cache intact
# and compile a private copy with a WARP fallback for those machines.
set(player_target video_player_win_plugin)
get_target_property(player_dir ${player_target} SOURCE_DIR)
get_target_property(player_sources ${player_target} SOURCES)
set(grabber "${player_dir}/my_grabber_player.cpp")
set(http_stream "${player_dir}/my_http_bytestream.cpp")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${grabber}")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${http_stream}")
file(READ "${grabber}" player_code)
file(READ "${http_stream}" http_code)

function(replace_player_code before after)
  string(FIND "${player_code}" "${before}" offset)
  if(offset EQUAL -1)
    message(FATAL_ERROR "Review video_player_win compatibility after plugin update")
  endif()
  string(REPLACE "${before}" "${after}" result "${player_code}")
  set(player_code "${result}" PARENT_SCOPE)
endfunction()

function(replace_http_code before after)
  string(FIND "${http_code}" "${before}" offset)
  if(offset EQUAL -1)
    message(FATAL_ERROR "Review video_player_win HTTP compatibility after plugin update")
  endif()
  string(REPLACE "${before}" "${after}" result "${http_code}")
  set(http_code "${result}" PARENT_SCOPE)
endfunction()

replace_player_code("HRESULT MyPlayer::initD3D11()" [=[
#include "player_diagnostics.h"
HRESULT MyPlayer::initD3D11()]=])
replace_player_code("    CHECK_HR(hr);" [=[
    if (FAILED(hr)) {
        PlayerDiagnostic("Default D3D11 device failed, trying WARP", hr);
        hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr,
            D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0, D3D11_SDK_VERSION,
            &pDX11Device, nullptr, nullptr);
        PlayerDiagnostic("WARP device", hr);
    }
    CHECK_HR(hr);]=])
# A software device may have no attached display. Pace frames even when
# the original adapter is missing or its output disappears during playback.
replace_player_code("m_adapter->EnumOutputs(0, &pDXGIOutput);" [=[
    if (PlayerHasDisplay() && m_adapter.get() != nullptr) {
        HRESULT outputResult = m_adapter->EnumOutputs(0, &pDXGIOutput);
        if (FAILED(outputResult)) pDXGIOutput.reset();
    }]=])
replace_player_code("pDXGIOutput->WaitForVBlank();" [=[
        if (!pDXGIOutput || FAILED(pDXGIOutput->WaitForVBlank())) {
            Sleep(16);
        }]=])
replace_player_code("printErrorMessage(param1);" [=[
            PlayerDiagnostic("Media Engine error", static_cast<HRESULT>(param2));
            printErrorMessage(param1);]=])
replace_player_code("m_loadCallback(SUCCEEDED(hr));" [=[
        PlayerDiagnostic("OpenURL failed", hr);
        m_loadCallback(SUCCEEDED(hr));]=])
replace_player_code("m_loadCallback(true);" [=[
            PlayerDiagnostic("Media Engine can play", S_OK);
            m_loadCallback(true);]=])

# The bundled byte stream is also used for the application's loopback relay.
# Its upstream implementation assumed HTTPS on port 443, which makes a
# dynamic HTTP loopback route fail before Media Foundation sees the MP4 bytes.
# Keep the source private to this build and derive the port and security flag
# from the actual URL.
replace_player_code("if (!httpHeaders.empty() && wcsncmp(pszFileName, L\"http\", 4) == 0) {" [=[
    if ((wcsncmp(pszFileName, L"http://127.0.0.1:", 17) == 0) ||
        (!httpHeaders.empty() && wcsncmp(pszFileName, L"http", 4) == 0)) {]=])

replace_http_code("    hSession = WinHttpOpen(L\"A WinHTTP Example Program/1.0\",\n        WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,\n        WINHTTP_NO_PROXY_NAME,\n        WINHTTP_NO_PROXY_BYPASS, 0);" [=[
    const bool isSecure = urlComp.nScheme == INTERNET_SCHEME_HTTPS;
    const bool isLoopback = hostName == L"127.0.0.1";
    hSession = WinHttpOpen(L"A WinHTTP Example Program/1.0",
        isLoopback ? WINHTTP_ACCESS_TYPE_NO_PROXY
                   : WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
        WINHTTP_NO_PROXY_NAME,
        WINHTTP_NO_PROXY_BYPASS, 0);]=])
replace_http_code("    hConnect = WinHttpConnect(hSession, hostName.c_str(),\n        INTERNET_DEFAULT_HTTPS_PORT, 0);" [=[
    hConnect = WinHttpConnect(hSession, hostName.c_str(), urlComp.nPort, 0);]=])
replace_http_code("    hRequest = WinHttpOpenRequest(hConnect, L\"GET\", urlPath.c_str(),\n        NULL, WINHTTP_NO_REFERER,\n        NULL, WINHTTP_FLAG_SECURE);" [=[
    hRequest = WinHttpOpenRequest(hConnect, L"GET", urlPath.c_str(),
        NULL, WINHTTP_NO_REFERER,
        NULL, isSecure ? WINHTTP_FLAG_SECURE : 0);]=])
replace_http_code("        swprintf(rangeHeader, sizeof(rangeHeader) / sizeof(wchar_t), L\"Range: bytes=%d-\", (int)startPosition);" [=[
        swprintf_s(rangeHeader, sizeof(rangeHeader) / sizeof(wchar_t),
            L"Range: bytes=%llu-",
            static_cast<unsigned long long>(startPosition));]=])
replace_http_code("    if (!mConnection) delete mConnection;" [=[
    if (mConnection) {
        delete mConnection;
        mConnection = NULL;
    }]=])

set(local_grabber "${CMAKE_CURRENT_BINARY_DIR}/player_compat.cpp")
file(WRITE "${local_grabber}" "${player_code}")
list(REMOVE_ITEM player_sources my_grabber_player.cpp)
list(REMOVE_ITEM player_sources my_http_bytestream.cpp)
list(APPEND player_sources "${local_grabber}")
set(local_http_stream "${CMAKE_CURRENT_BINARY_DIR}/player_http_compat.cpp")
file(WRITE "${local_http_stream}" "${http_code}")
list(APPEND player_sources "${local_http_stream}")
set_property(TARGET ${player_target} PROPERTY SOURCES "${player_sources}")
target_include_directories(${player_target} PRIVATE "${player_dir}" "${CMAKE_CURRENT_LIST_DIR}")
