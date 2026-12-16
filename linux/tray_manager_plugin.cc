#include "include/tray_manager/tray_manager_plugin.h"

#include <X11/Xlib.h>
#include <X11/extensions/XInput2.h>
#include <flutter_linux/flutter_linux.h>
#include <glib-unix.h>
#include <gtk/gtk.h>

// Streams every mouse-button press on the desktop to Dart.
//
// The tray icon belongs to nativeapi, and on Linux the panel keeps its clicks.
// This listens for raw button presses on the X server (XInput2), which covers
// presses in any X11 client, and sends the button and modifier keys; Dart asks
// nativeapi where the cursor is, so positions match the tray icon and windows.
// A Wayland compositor does not hand presses to other clients, so there the
// stream stays silent.
//
// Everything runs on the GLib main loop: the plugin's own X connection is a
// file descriptor source, so there is no thread to start, stop or race with,
// and Xlib is only ever used from the thread GTK uses it from.

#define TRAY_MANAGER_PLUGIN(obj)                                     \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), tray_manager_plugin_get_type(), \
                              TrayManagerPlugin))

struct _TrayManagerPlugin {
  GObject parent_instance;
  FlEventChannel* channel;
  Display* display;  // null while nobody listens
  Window root;
  int xi_opcode;
  guint source;  // the main loop source for the display's connection, or 0
};

G_DEFINE_TYPE(TrayManagerPlugin, tray_manager_plugin, g_object_get_type())

namespace {

// Xlib's default error handler ends the process, and GDK's aborts it for an
// error on a connection it does not know. Our own requests are checked with
// this one instead, for just as long as they take.
bool g_x_error = false;
int OnXError(Display*, XErrorEvent*) {
  g_x_error = true;
  return 0;
}

// 0 left, 1 right, 2 middle, 3 other; -1 for the scroll wheel.
int ButtonOf(int detail) {
  switch (detail) {
    case 1:
      return 0;
    case 3:
      return 1;
    case 2:
      return 2;
    case 4:
    case 5:
    case 6:
    case 7:
      return -1;
    default:
      return 3;
  }
}

void SendPress(TrayManagerPlugin* self, int button, int modifiers) {
  if (self->channel == nullptr) {
    return;
  }
  g_autoptr(FlValue) event = fl_value_new_map();
  fl_value_set_string_take(event, "button", fl_value_new_int(button));
  fl_value_set_string_take(event, "modifiers", fl_value_new_int(modifiers));
  g_autoptr(GError) error = nullptr;
  fl_event_channel_send(self->channel, event, nullptr, &error);
}

// Reads every event the connection has queued.
void Drain(TrayManagerPlugin* self) {
  Display* display = self->display;
  // Stop closes the display; nothing here may use it after that.
  while (self->display == display && XPending(display) > 0) {
    XEvent event;
    XNextEvent(display, &event);
    XGenericEventCookie* cookie = &event.xcookie;
    if (cookie->type != GenericEvent || cookie->extension != self->xi_opcode ||
        !XGetEventData(display, cookie)) {
      continue;
    }
    if (cookie->evtype == XI_RawButtonPress && cookie->data != nullptr) {
      const XIRawEvent* raw = static_cast<XIRawEvent*>(cookie->data);
      const int button = ButtonOf(raw->detail);
      if (button >= 0) {
        Window root_return, child_return;
        int root_x, root_y, win_x, win_y;
        unsigned int state = 0;
        XQueryPointer(display, self->root, &root_return, &child_return,
                      &root_x, &root_y, &win_x, &win_y, &state);
        int modifiers = 0;
        if (state & ShiftMask) modifiers |= 1;
        if (state & ControlMask) modifiers |= 2;
        if (state & Mod1Mask) modifiers |= 4;
        if (state & Mod4Mask) modifiers |= 8;
        SendPress(self, button, modifiers);
      }
    }
    XFreeEventData(display, cookie);
  }
}

void CloseDisplay(TrayManagerPlugin* self) {
  if (self->display != nullptr) {
    XCloseDisplay(self->display);
    self->display = nullptr;
  }
}

void Stop(TrayManagerPlugin* self) {
  if (self->source != 0) {
    g_source_remove(self->source);
    self->source = 0;
  }
  CloseDisplay(self);
}

gboolean OnReadable(gint fd, GIOCondition condition, gpointer data) {
  TrayManagerPlugin* self = TRAY_MANAGER_PLUGIN(data);
  if (condition & (G_IO_HUP | G_IO_ERR | G_IO_NVAL)) {
    // The connection is gone; the source ends by this return, not by Stop.
    // XCloseDisplay would flush to a dead socket, and Xlib answers that with
    // exit(): the small leak of the connection is the better of the two.
    self->source = 0;
    self->display = nullptr;
    return G_SOURCE_REMOVE;
  }
  Drain(self);
  return G_SOURCE_CONTINUE;
}

FlMethodErrorResponse* OnListen(FlEventChannel* channel, FlValue* args,
                                gpointer user_data) {
  TrayManagerPlugin* self = TRAY_MANAGER_PLUGIN(user_data);
  Stop(self);  // listening again without cancelling, as a hot restart does

  Display* display = XOpenDisplay(nullptr);
  if (display == nullptr) {
    // No X server (a Wayland session without XWayland): nothing to listen to.
    return fl_method_error_response_new(
        "unavailable", "No X11 display; mouse presses are not visible here.",
        nullptr);
  }

  int first_event = 0, first_error = 0, major = 2, minor = 0;
  if (!XQueryExtension(display, "XInputExtension", &self->xi_opcode,
                       &first_event, &first_error) ||
      XIQueryVersion(display, &major, &minor) != Success) {
    XCloseDisplay(display);
    return fl_method_error_response_new(
        "unavailable", "The X server has no XInput 2.", nullptr);
  }

  const gchar* session = g_getenv("XDG_SESSION_TYPE");
  if (g_strcmp0(session, "wayland") == 0) {
    // XWayland only reports presses on X11 windows, not on native Wayland ones.
    g_message(
        "tray_manager: on Wayland, only clicks on X11 windows are seen; use "
        "hideOnBlur for dismissing popups.");
  }

  unsigned char mask[XIMaskLen(XI_LASTEVENT)] = {0};
  XISetMask(mask, XI_RawButtonPress);
  XIEventMask event_mask;
  event_mask.deviceid = XIAllMasterDevices;
  event_mask.mask_len = sizeof(mask);
  event_mask.mask = mask;
  self->root = DefaultRootWindow(display);
  g_x_error = false;
  XErrorHandler previous = XSetErrorHandler(OnXError);
  XISelectEvents(display, self->root, &event_mask, 1);
  XSync(display, False);
  XSetErrorHandler(previous);
  if (g_x_error) {
    XCloseDisplay(display);
    return fl_method_error_response_new(
        "unavailable", "The X server refused to report mouse presses.",
        nullptr);
  }

  self->display = display;
  self->source = g_unix_fd_add(ConnectionNumber(display),
                               static_cast<GIOCondition>(
                                   G_IO_IN | G_IO_HUP | G_IO_ERR | G_IO_NVAL),
                               OnReadable, self);
  return nullptr;
}

FlMethodErrorResponse* OnCancel(FlEventChannel* channel, FlValue* args,
                                gpointer user_data) {
  Stop(TRAY_MANAGER_PLUGIN(user_data));
  return nullptr;
}

}  // namespace

static void tray_manager_plugin_dispose(GObject* object) {
  TrayManagerPlugin* self = TRAY_MANAGER_PLUGIN(object);
  Stop(self);
  g_clear_object(&self->channel);
  G_OBJECT_CLASS(tray_manager_plugin_parent_class)->dispose(object);
}

static void tray_manager_plugin_class_init(TrayManagerPluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = tray_manager_plugin_dispose;
}

static void tray_manager_plugin_init(TrayManagerPlugin* self) {}

void tray_manager_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  TrayManagerPlugin* plugin =
      TRAY_MANAGER_PLUGIN(g_object_new(tray_manager_plugin_get_type(), nullptr));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  plugin->channel = fl_event_channel_new(
      fl_plugin_registrar_get_messenger(registrar), "tray_manager/mouse",
      FL_METHOD_CODEC(codec));
  // The channel keeps the plugin alive and the plugin keeps the channel. The
  // engine's messenger holds the channel until it closes it at shutdown, which
  // drops the plugin and with it the channel, the X connection and the source:
  // a callback can never reach a freed plugin, and nothing is left running.
  fl_event_channel_set_stream_handlers(plugin->channel, OnListen, OnCancel,
                                       g_object_ref(plugin), g_object_unref);

  g_object_unref(plugin);
}
