#include "cs_locale_plugin.h"

// This must be included before many other Windows headers.
#include <windows.h>

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <cwchar>
#include <memory>
#include <optional>
#include <utility>

namespace cs_locale {

// static
void CsLocalePlugin::RegisterWithRegistrar(
    flutter::PluginRegistrarWindows *registrar) {
  auto channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          registrar->messenger(), "cs_locale",
          &flutter::StandardMethodCodec::GetInstance());

  registrar->AddPlugin(
      std::make_unique<CsLocalePlugin>(registrar, std::move(channel)));
}

CsLocalePlugin::CsLocalePlugin(
    flutter::PluginRegistrarWindows *registrar,
    std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel)
    : registrar_(registrar), channel_(std::move(channel)) {
  channel_->SetMethodCallHandler(
      [this](const auto &call, auto result) {
        HandleMethodCall(call, std::move(result));
      });
  window_proc_id_ = registrar_->RegisterTopLevelWindowProcDelegate(
      [this](HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
        return HandleWindowProc(hwnd, message, wparam, lparam);
      });
}

CsLocalePlugin::~CsLocalePlugin() {
  // The method call handler stays set, as in Flutter's template: the engine
  // destroys its plugins after it has let go of the messenger, which can no
  // longer be told to clear a handler then.
  registrar_->UnregisterTopLevelWindowProcDelegate(window_proc_id_);
}

void CsLocalePlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue> &method_call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (method_call.method_name() == "watch") {
    watching_ = true;
    result->Success();
  } else if (method_call.method_name() == "unwatch") {
    watching_ = false;
    result->Success();
  } else {
    result->NotImplemented();
  }
}

std::optional<LRESULT> CsLocalePlugin::HandleWindowProc(HWND /*hwnd*/,
                                                        UINT message,
                                                        WPARAM /*wparam*/,
                                                        LPARAM lparam) {
  // Windows sends WM_SETTINGCHANGE naming "intl" to every top-level window
  // when the regional format, one of its separators or the language changes.
  // Some senders name nothing, which can mean any setting. The Dart side
  // reads the settings again and compares, so one message too many costs
  // little.
  //
  // A regional format chosen in the Settings app brings the message twice,
  // and the settings read then are already the new ones.
  //
  // Separators customized with SetLocaleInfoW and announced were read at
  // once on Windows 11 build 26300, while the app ran.
  //
  // TODO: Confirm the same for separators customized in the Region
  // settings, which Windows 11 26H2 stored without applying.
  if (watching_ && message == WM_SETTINGCHANGE &&
      (lparam == 0 ||
       std::wcscmp(reinterpret_cast<const wchar_t *>(lparam), L"intl") == 0)) {
    channel_->InvokeMethod("changed", nullptr);
  }
  // The message stays unhandled: the window and other plugins need it too.
  return std::nullopt;
}

}  // namespace cs_locale
