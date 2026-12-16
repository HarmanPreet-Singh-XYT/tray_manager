#include "tray_manager_plugin.h"

#include <windows.h>

#include <flutter/event_stream_handler_functions.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <map>
#include <memory>
#include <mutex>
#include <utility>
#include <vector>

namespace tray_manager {

namespace {

using Sink = flutter::EventSink<flutter::EncodableValue>;
using StreamError = flutter::StreamHandlerError<flutter::EncodableValue>;

// A low-level hook is not tied to a window or an engine. It is called on the
// thread that installed it, and a sink may only be called on the thread of its
// engine, so each thread that has a listener installs a hook, and that hook only
// serves the listeners of its own thread. Normally that is the platform thread
// and so one hook for the process, but engines on other threads are possible.
// The lists are guarded; the lock is only held to copy or change them, never
// while a sink is called.
struct Listener {
  const void* owner;
  std::shared_ptr<Sink> sink;
  DWORD thread;
};

std::mutex g_mutex;
std::map<DWORD, HHOOK> g_hooks;  // by the thread that installed the hook
std::vector<Listener> g_listeners;

// The physical state of the key. GetKeyState would give the state as of the
// last message this thread read, which inside a hook can be one press behind.
bool IsDown(int virtual_key) {
  return (GetAsyncKeyState(virtual_key) & 0x8000) != 0;
}

// 0 left, 1 right, 2 middle, 3 other; -1 for everything that is not a press.
int ButtonOf(WPARAM message) {
  switch (message) {
    case WM_LBUTTONDOWN:
      return 0;
    case WM_RBUTTONDOWN:
      return 1;
    case WM_MBUTTONDOWN:
      return 2;
    case WM_XBUTTONDOWN:
      return 3;
    default:
      return -1;
  }
}

// Keep it short and never throw: Windows drops a hook that is slow, and an
// exception that leaves a hook procedure leaves through Windows' own frames.
LRESULT CALLBACK MouseProc(int code, WPARAM wparam, LPARAM lparam) {
  if (code == HC_ACTION) {
    const int button = ButtonOf(wparam);
    if (button >= 0) {
      try {
        // A copy of this thread's sinks, so a listener that goes away while a
        // sink is being called cannot pull one out from under the loop.
        const DWORD thread = GetCurrentThreadId();
        std::vector<std::shared_ptr<Sink>> sinks;
        {
          std::lock_guard<std::mutex> lock(g_mutex);
          for (const Listener& listener : g_listeners) {
            if (listener.thread == thread) {
              sinks.push_back(listener.sink);
            }
          }
        }
        if (sinks.empty()) {
          return CallNextHookEx(nullptr, code, wparam, lparam);
        }

        int modifiers = 0;
        if (IsDown(VK_SHIFT)) modifiers |= 1;
        if (IsDown(VK_CONTROL)) modifiers |= 2;
        if (IsDown(VK_MENU)) modifiers |= 4;
        if (IsDown(VK_LWIN) || IsDown(VK_RWIN)) modifiers |= 8;

        flutter::EncodableMap map;
        map[flutter::EncodableValue("button")] = flutter::EncodableValue(button);
        map[flutter::EncodableValue("modifiers")] =
            flutter::EncodableValue(modifiers);
        const flutter::EncodableValue event(map);

        for (const auto& sink : sinks) {
          sink->Success(event);
        }
      } catch (...) {
      }
    }
  }
  return CallNextHookEx(nullptr, code, wparam, lparam);
}

void RemoveListener(const void* owner) {
  std::lock_guard<std::mutex> lock(g_mutex);
  g_listeners.erase(
      std::remove_if(g_listeners.begin(), g_listeners.end(),
                     [owner](const Listener& l) { return l.owner == owner; }),
      g_listeners.end());
  // A hook whose thread has no listener left has nobody to serve.
  for (auto it = g_hooks.begin(); it != g_hooks.end();) {
    const DWORD thread = it->first;
    const bool used =
        std::any_of(g_listeners.begin(), g_listeners.end(),
                    [thread](const Listener& l) { return l.thread == thread; });
    if (used) {
      ++it;
    } else {
      UnhookWindowsHookEx(it->second);
      it = g_hooks.erase(it);
    }
  }
}

// False if the hook could not be installed.
bool AddListener(const void* owner, std::shared_ptr<Sink> sink) {
  RemoveListener(owner);  // listening again without cancelling
  std::lock_guard<std::mutex> lock(g_mutex);
  const DWORD thread = GetCurrentThreadId();
  g_listeners.push_back({owner, std::move(sink), thread});
  if (g_hooks.find(thread) == g_hooks.end()) {
    HHOOK hook = SetWindowsHookExW(WH_MOUSE_LL, MouseProc,
                                   GetModuleHandleW(nullptr), 0);
    if (hook == nullptr) {
      g_listeners.pop_back();
      return false;
    }
    g_hooks[thread] = hook;
  }
  return true;
}

}  // namespace

// static
void TrayManagerPlugin::RegisterWithRegistrar(
    flutter::PluginRegistrarWindows *registrar) {
  auto plugin = std::make_unique<TrayManagerPlugin>();
  const void* owner = plugin.get();

  plugin->channel_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          registrar->messenger(), "tray_manager/mouse",
          &flutter::StandardMethodCodec::GetInstance());

  auto handler =
      std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [owner](const flutter::EncodableValue *arguments,
                  std::unique_ptr<Sink> &&events)
              -> std::unique_ptr<StreamError> {
            if (!AddListener(owner, std::shared_ptr<Sink>(std::move(events)))) {
              return std::make_unique<StreamError>(
                  "hook_failed", "SetWindowsHookEx failed", nullptr);
            }
            return nullptr;
          },
          [owner](const flutter::EncodableValue *arguments)
              -> std::unique_ptr<StreamError> {
            RemoveListener(owner);
            return nullptr;
          });
  plugin->channel_->SetStreamHandler(std::move(handler));

  registrar->AddPlugin(std::move(plugin));
}

TrayManagerPlugin::TrayManagerPlugin() {}

// The hook must not outlive the plugin: it would call into an unloaded DLL.
TrayManagerPlugin::~TrayManagerPlugin() { RemoveListener(this); }

}  // namespace tray_manager
