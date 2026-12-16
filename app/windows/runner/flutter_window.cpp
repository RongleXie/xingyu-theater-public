#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kExitReady = WM_APP + 42;
constexpr UINT_PTR kExitTimer = 0x5859;
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // An IME can own another top-level window in this process. In that case
  // Flutter's last-window check skips the framework exit request entirely.
  if (message == WM_CLOSE && flutter_controller_) {
    if (exit_timer_ != 0) return 0;
    exit_timer_ = ::SetTimer(hwnd, kExitTimer, 6000, nullptr);
    if (exit_timer_ != 0) {
      constexpr uint8_t request = 1;
      flutter_controller_->engine()->messenger()->Send(
          "studio.xingyu/prepare_exit", &request, sizeof(request),
          [hwnd](const uint8_t*, size_t) {
            // Leave the engine callback before destroying the controller.
            ::PostMessage(hwnd, kExitReady, 0, 0);
          });
      return 0;
    }
  }
  if (exit_timer_ != 0 &&
      (message == kExitReady || (message == WM_TIMER && wparam == exit_timer_))) {
    ::KillTimer(hwnd, exit_timer_);
    exit_timer_ = 0;
    ::DestroyWindow(hwnd);
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
