#include "flutter_window.h"

#include <algorithm>
#include <optional>
#include <string>
#include <variant>
#include <vector>

#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "desktop_multi_window/desktop_multi_window_plugin.h"

#define WTERM_STRINGIFY_INNER(value) #value
#define WTERM_STRINGIFY(value) WTERM_STRINGIFY_INNER(value)

namespace {

int CALLBACK CollectFontFamily(const LOGFONTW* logfont, const TEXTMETRICW*,
                               DWORD, LPARAM lparam) {
  auto* families = reinterpret_cast<std::vector<std::string>*>(lparam);
  if (logfont->lfFaceName[0] == L'@') {
    return 1;
  }
  const int size = WideCharToMultiByte(CP_UTF8, 0, logfont->lfFaceName, -1,
                                       nullptr, 0, nullptr, nullptr);
  if (size > 1) {
    std::string name(static_cast<size_t>(size - 1), '\0');
    WideCharToMultiByte(CP_UTF8, 0, logfont->lfFaceName, -1, name.data(), size,
                        nullptr, nullptr);
    if (std::find(families->begin(), families->end(), name) ==
        families->end()) {
      families->push_back(name);
    }
  }
  return 1;
}

constexpr UINT kApplyAsciiInputMessage = WM_APP + 0x51;

bool IsEnglishLayout(HKL layout) {
  if (layout == nullptr) {
    return false;
  }
  const WORD language_id =
      LOWORD(reinterpret_cast<UINT_PTR>(layout));
  return PRIMARYLANGID(language_id) == LANG_ENGLISH;
}

bool SameLayout(HKL first, HKL second) {
  return reinterpret_cast<UINT_PTR>(first) ==
         reinterpret_cast<UINT_PTR>(second);
}

HKL FindEnglishKeyboardLayout() {
  const int count = GetKeyboardLayoutList(0, nullptr);
  if (count <= 0) {
    return nullptr;
  }
  std::vector<HKL> layouts(static_cast<size_t>(count));
  const int loaded = GetKeyboardLayoutList(count, layouts.data());
  HKL fallback = nullptr;
  for (int i = 0; i < loaded; ++i) {
    const HKL layout = layouts[static_cast<size_t>(i)];
    if (!IsEnglishLayout(layout)) {
      continue;
    }
    if (LOWORD(reinterpret_cast<UINT_PTR>(layout)) ==
        MAKELANGID(LANG_ENGLISH, SUBLANG_ENGLISH_US)) {
      return layout;
    }
    if (fallback == nullptr) {
      fallback = layout;
    }
  }
  return fallback;
}

std::vector<std::string> ListFontFamilies() {
  std::vector<std::string> families;
  HDC dc = GetDC(nullptr);
  if (dc != nullptr) {
    LOGFONTW filter = {};
    filter.lfCharSet = DEFAULT_CHARSET;
    EnumFontFamiliesExW(dc, &filter,
                        reinterpret_cast<FONTENUMPROCW>(CollectFontFamily),
                        reinterpret_cast<LPARAM>(&families), 0);
    ReleaseDC(nullptr, dc);
  }
  std::sort(families.begin(), families.end());
  return families;
}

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
  font_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "dev.wterm/fonts",
          &flutter::StandardMethodCodec::GetInstance());
  font_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() != "listFamilies") {
          result->NotImplemented();
          return;
        }
        flutter::EncodableList values;
        for (const auto& family : ListFontFamilies()) {
          values.push_back(flutter::EncodableValue(family));
        }
        result->Success(flutter::EncodableValue(values));
      });
  input_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "dev.wterm/biometrics",
          &flutter::StandardMethodCodec::GetInstance());
  input_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "buildVersion") {
          const std::string version =
              std::string(WTERM_STRINGIFY(FLUTTER_VERSION_MAJOR)) + "." +
              WTERM_STRINGIFY(FLUTTER_VERSION_MINOR) + "." +
              WTERM_STRINGIFY(FLUTTER_VERSION_PATCH) + " (" +
              WTERM_STRINGIFY(FLUTTER_VERSION_BUILD) + ")";
          result->Success(flutter::EncodableValue(version));
          return;
        }
        if (call.method_name() != "setAsciiInput") {
          result->NotImplemented();
          return;
        }
        const bool* ascii = std::get_if<bool>(call.arguments());
        ascii_input_wanted_ = ascii != nullptr && *ascii;
        if (ascii_input_wanted_) {
          ApplyAsciiInput();
        } else {
          RestorePreviousInputLayout();
        }
        result->Success();
      });
  DesktopMultiWindowSetWindowCreatedCallback([](void* controller) {
    auto* flutter_view_controller =
        reinterpret_cast<flutter::FlutterViewController*>(controller);
    RegisterPlugins(flutter_view_controller->engine());
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  // Fixed global shortcut; a second registration (detached window) fails
  // harmlessly because the main window owns the shortcut.
  RegisterHotKey(GetHandle(), 1, MOD_CONTROL | MOD_ALT, VK_SPACE);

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
  UnregisterHotKey(GetHandle(), 1);
  RestorePreviousInputLayout();
  input_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::ApplyAsciiInput() {
  if (!ascii_input_wanted_) {
    return;
  }
  HWND foreground = GetForegroundWindow();
  if (foreground == nullptr ||
      GetAncestor(foreground, GA_ROOT) != GetHandle()) {
    return;
  }
  HKL current = GetKeyboardLayout(0);
  if (IsEnglishLayout(current)) {
    return;
  }
  HKL english = FindEnglishKeyboardLayout();
  bool loaded_now = false;
  if (english == nullptr) {
    english = LoadKeyboardLayoutW(L"00000409", KLF_NOTELLSHELL);
    if (!IsEnglishLayout(english)) {
      return;
    }
    loaded_now = true;
  }
  if (!SameLayout(GetKeyboardLayout(0), english)) {
    ActivateKeyboardLayout(english, 0);
  }
  if (!SameLayout(GetKeyboardLayout(0), english)) {
    if (loaded_now) {
      UnloadKeyboardLayout(english);
    }
    return;
  }
  if (!has_previous_input_layout_) {
    previous_input_layout_ = current;
    has_previous_input_layout_ = true;
  }
  selected_english_layout_ = english;
  english_layout_loaded_by_us_ = loaded_now;
}

void FlutterWindow::RestorePreviousInputLayout() {
  if (!has_previous_input_layout_) {
    return;
  }
  const HKL previous = previous_input_layout_;
  const HKL selected = selected_english_layout_;
  const bool loaded_by_us = english_layout_loaded_by_us_;
  has_previous_input_layout_ = false;
  previous_input_layout_ = nullptr;
  selected_english_layout_ = nullptr;
  english_layout_loaded_by_us_ = false;
  const HKL current = GetKeyboardLayout(0);
  // Keep a manual keyboard layout change made while the terminal was focused.
  if (selected != nullptr && IsEnglishLayout(current) &&
      !SameLayout(current, selected)) {
    if (loaded_by_us) {
      UnloadKeyboardLayout(selected);
    }
    return;
  }
  if (selected == nullptr || SameLayout(current, selected)) {
    ActivateKeyboardLayout(previous, 0);
  }
  if (loaded_by_us && selected != nullptr) {
    UnloadKeyboardLayout(selected);
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_ACTIVATE) {
    if (LOWORD(wparam) == WA_INACTIVE) {
      RestorePreviousInputLayout();
    } else if (ascii_input_wanted_) {
      PostMessage(hwnd, kApplyAsciiInputMessage, 0, 0);
    }
  } else if (message == kApplyAsciiInputMessage) {
    ApplyAsciiInput();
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

  if (message == WM_HOTKEY && wparam == 1) {
    ShowWindow(hwnd, SW_RESTORE);
    SetForegroundWindow(hwnd);
    return 0;
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
