#ifndef FLUTTER_PLUGIN_TRAY_MANAGER_PLUGIN_H_
#define FLUTTER_PLUGIN_TRAY_MANAGER_PLUGIN_H_

#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/plugin_registrar_windows.h>

#include <memory>

namespace tray_manager {

// Streams every mouse-button press on the desktop to Dart.
//
// The tray icon belongs to nativeapi and reports only whole left and right
// clicks; this adds the middle button, the modifier keys held during a click,
// and clicks anywhere else (to close a popup). The positions are left to Dart,
// which asks nativeapi where the cursor is, so they are in the same
// coordinates as the tray icon and windows.
class TrayManagerPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows *registrar);

  TrayManagerPlugin();
  virtual ~TrayManagerPlugin();

  // Disallow copy and assign.
  TrayManagerPlugin(const TrayManagerPlugin&) = delete;
  TrayManagerPlugin& operator=(const TrayManagerPlugin&) = delete;

 private:
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> channel_;
};

}  // namespace tray_manager

#endif  // FLUTTER_PLUGIN_TRAY_MANAGER_PLUGIN_H_
