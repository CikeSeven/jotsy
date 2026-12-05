#include "my_application.h"

#include <cstring>
#if defined(__GLIBC__)
#include <malloc.h>
#endif
#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"
#include "window_state_gtk.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlMethodChannel* desktop_window_channel;
  FlMethodChannel* memory_channel;
  FlMethodChannel* lan_sync_channel;
  GtkWindow* main_window;
  GtkWidget* header_bar;
  gboolean is_fullscreen;
  gboolean entered_fullscreen_by_app;
  gboolean is_iconified;
  guint background_trim_timer_id;
  GNetworkMonitor* network_monitor;
  gulong network_monitor_handler_id;
  GDBusConnection* system_bus;
  guint login1_sleep_sub_id;
  GCancellable* system_bus_cancellable;
#if GLIB_CHECK_VERSION(2, 64, 0)
  GMemoryMonitor* memory_monitor;
  gulong memory_monitor_handler_id;
#endif
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Default and minimum window size in logical pixels. Below 400 wide the phone
// layout starts to clip, so the window is not allowed to shrink further.
static const gint kDefaultWindowWidth = 1280;
static const gint kDefaultWindowHeight = 800;
static const gint kMinWindowWidth = 400;
static const gint kMinWindowHeight = 600;
static const gchar kDesktopWindowChannelName[] =
    "com.jotsy.diary/desktop_window";
static const gchar kMemoryChannelName[] = "com.jotsy.diary/memory";
static const gchar kLanSyncChannelName[] = "com.jotsy.diary/lan_sync";
static const guint kBackgroundTrimDelaySeconds = 3;

static void notify_dart_lan_sync(MyApplication* self, const gchar* method) {
  if (self->lan_sync_channel == nullptr) {
    return;
  }
  fl_method_channel_invoke_method(self->lan_sync_channel, method, nullptr,
                                  nullptr, nullptr, nullptr);
}

static void on_network_changed(GNetworkMonitor* monitor,
                               gboolean network_available,
                               gpointer user_data) {
  (void)monitor;
  (void)network_available;
  MyApplication* self = MY_APPLICATION(user_data);
  notify_dart_lan_sync(self, "onNetworkChanged");
}

static void on_login1_prepare_for_sleep(GDBusConnection* connection,
                                        const gchar* sender_name,
                                        const gchar* object_path,
                                        const gchar* interface_name,
                                        const gchar* signal_name,
                                        GVariant* parameters,
                                        gpointer user_data) {
  (void)connection;
  (void)sender_name;
  (void)object_path;
  (void)interface_name;
  (void)signal_name;
  MyApplication* self = MY_APPLICATION(user_data);
  if (parameters != nullptr &&
      g_variant_is_of_type(parameters, G_VARIANT_TYPE("(b)"))) {
    gboolean going_to_sleep = FALSE;
    g_variant_get(parameters, "(b)", &going_to_sleep);
    if (!going_to_sleep) {
      notify_dart_lan_sync(self, "onSystemWake");
    }
  }
}

static void on_system_bus_ready(GObject* source_object,
                                GAsyncResult* res,
                                gpointer user_data) {
  (void)source_object;
  g_autoptr(MyApplication) self = MY_APPLICATION(user_data);
  g_autoptr(GError) error = nullptr;
  GDBusConnection* bus = g_bus_get_finish(res, &error);
  if (bus == nullptr) {
    return;
  }
  if (self->lan_sync_channel == nullptr) {
    g_object_unref(bus);
    return;
  }
  self->system_bus = bus;
  self->login1_sleep_sub_id = g_dbus_connection_signal_subscribe(
      self->system_bus, "org.freedesktop.login1",
      "org.freedesktop.login1.Manager", "PrepareForSleep",
      "/org/freedesktop/login1", nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
      on_login1_prepare_for_sleep, self, nullptr);
}

static void lan_sync_method_call_cb(FlMethodChannel* channel,
                                    FlMethodCall* method_call,
                                    gpointer user_data) {
  (void)channel;
  (void)user_data;
  g_autoptr(FlMethodResponse) response = nullptr;
  const gchar* method = fl_method_call_get_name(method_call);
  if (std::strcmp(method, "setBackgroundKeepAlive") == 0) {
    g_autoptr(FlValue) ok = fl_value_new_bool(TRUE);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(ok));
  } else if (std::strcmp(method, "updateBackgroundNotice") == 0 ||
             std::strcmp(method, "setTransferActive") == 0) {
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond(method_call, response, &error)) {
    g_warning("Failed to respond to lan_sync method call: %s", error->message);
  }
}

static void teardown_lan_sync(MyApplication* self) {
  if (self->system_bus_cancellable != nullptr) {
    g_cancellable_cancel(self->system_bus_cancellable);
    g_clear_object(&self->system_bus_cancellable);
  }
  if (self->system_bus != nullptr) {
    if (self->login1_sleep_sub_id != 0) {
      g_dbus_connection_signal_unsubscribe(self->system_bus,
                                           self->login1_sleep_sub_id);
      self->login1_sleep_sub_id = 0;
    }
    g_clear_object(&self->system_bus);
  }
  if (self->network_monitor != nullptr) {
    if (self->network_monitor_handler_id != 0) {
      g_signal_handler_disconnect(self->network_monitor,
                                  self->network_monitor_handler_id);
      self->network_monitor_handler_id = 0;
    }
    // g_network_monitor_get_default() returns a borrowed singleton (transfer none).
    self->network_monitor = nullptr;
  }
  if (self->lan_sync_channel != nullptr) {
    fl_method_channel_set_method_call_handler(self->lan_sync_channel, nullptr,
                                              nullptr, nullptr);
    g_clear_object(&self->lan_sync_channel);
  }
}

static void trim_native_heap() {
#if defined(__GLIBC__)
  malloc_trim(0);
#endif
}

static void notify_dart_memory_pressure(MyApplication* self,
                                        const gchar* level) {
  if (self->memory_channel == nullptr) {
    return;
  }
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "level", fl_value_new_string(level));
  fl_method_channel_invoke_method(self->memory_channel, "onMemoryPressure",
                                  args, nullptr, nullptr, nullptr);
}

static void cancel_background_trim_timer(MyApplication* self) {
  if (self->background_trim_timer_id != 0) {
    g_source_remove(self->background_trim_timer_id);
    self->background_trim_timer_id = 0;
  }
}

static gboolean on_background_trim_timeout(gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  self->background_trim_timer_id = 0;
  if (self->is_iconified) {
    notify_dart_memory_pressure(self, "background");
    trim_native_heap();
  }
  return G_SOURCE_REMOVE;
}

#if GLIB_CHECK_VERSION(2, 64, 0)
static void on_low_memory_warning(GMemoryMonitor* monitor,
                                  GMemoryMonitorWarningLevel level,
                                  gpointer user_data) {
  (void)monitor;
  (void)level;
  MyApplication* self = MY_APPLICATION(user_data);
  notify_dart_memory_pressure(self, "pressure");
  trim_native_heap();
}
#endif

static void memory_method_call_cb(FlMethodChannel* channel,
                                  FlMethodCall* method_call,
                                  gpointer user_data) {
  (void)channel;
  (void)user_data;
  g_autoptr(FlMethodResponse) response = nullptr;
  const gchar* method = fl_method_call_get_name(method_call);
  if (std::strcmp(method, "trimMemory") == 0) {
    trim_native_heap();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond(method_call, response, &error)) {
    g_warning("Failed to respond to memory method call: %s", error->message);
  }
}

static gboolean is_window_fullscreen(MyApplication* self) {
  if (self->is_fullscreen) {
    return TRUE;
  }
  if (self->main_window == nullptr) {
    return FALSE;
  }
  GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(self->main_window));
  if (gdk_window == nullptr) {
    return FALSE;
  }
  return (gdk_window_get_state(gdk_window) & GDK_WINDOW_STATE_FULLSCREEN) != 0;
}

static gboolean on_main_window_state_event(GtkWidget* widget,
                                           GdkEventWindowState* event,
                                           gpointer user_data) {
  (void)widget;
  MyApplication* self = MY_APPLICATION(user_data);
  const gboolean was_fullscreen = self->is_fullscreen;
  const gboolean fullscreen =
      (event->new_window_state & GDK_WINDOW_STATE_FULLSCREEN) != 0;
  self->is_fullscreen = fullscreen;
  if (was_fullscreen && !fullscreen) {
    // Only clear the app-owned flag when leaving an active fullscreen state so
    // an older queued non-fullscreen event cannot race with gtk_window_fullscreen.
    self->entered_fullscreen_by_app = FALSE;
  }
  if (self->header_bar != nullptr && fullscreen != was_fullscreen) {
    // GTK3 does not automatically hide a custom GtkHeaderBar titlebar in
    // fullscreen mode; toggle its visibility alongside the fullscreen state.
    gtk_widget_set_visible(self->header_bar, !fullscreen);
  }
  const gboolean iconified =
      (event->new_window_state & GDK_WINDOW_STATE_ICONIFIED) != 0;
  if (iconified != self->is_iconified) {
    self->is_iconified = iconified;
    if (iconified) {
      cancel_background_trim_timer(self);
      self->background_trim_timer_id = g_timeout_add_seconds(
          kBackgroundTrimDelaySeconds, on_background_trim_timeout, self);
    } else {
      cancel_background_trim_timer(self);
    }
  }
  return FALSE;
}

static void on_main_window_destroy(GtkWidget* widget, gpointer user_data) {
  (void)widget;
  MyApplication* self = MY_APPLICATION(user_data);
  cancel_background_trim_timer(self);
  teardown_lan_sync(self);
  if (self->desktop_window_channel != nullptr) {
    fl_method_channel_set_method_call_handler(self->desktop_window_channel,
                                              nullptr, nullptr, nullptr);
    g_clear_object(&self->desktop_window_channel);
  }
  if (self->memory_channel != nullptr) {
    fl_method_channel_set_method_call_handler(self->memory_channel, nullptr,
                                              nullptr, nullptr);
    g_clear_object(&self->memory_channel);
  }
  self->main_window = nullptr;
  self->header_bar = nullptr;
  self->is_fullscreen = FALSE;
  self->entered_fullscreen_by_app = FALSE;
  self->is_iconified = FALSE;
}

static void set_linux_fullscreen(MyApplication* self, gboolean enabled) {
  if (self->main_window == nullptr) {
    return;
  }
  const gboolean currently_fullscreen = is_window_fullscreen(self);
  if (enabled) {
    if (currently_fullscreen) {
      if (self->header_bar != nullptr) {
        gtk_widget_hide(self->header_bar);
      }
      return;
    }
    self->entered_fullscreen_by_app = TRUE;
    if (self->header_bar != nullptr) {
      gtk_widget_hide(self->header_bar);
    }
    gtk_window_fullscreen(self->main_window);
  } else {
    if (!self->entered_fullscreen_by_app) {
      return;
    }
    self->entered_fullscreen_by_app = FALSE;
    if (self->header_bar != nullptr) {
      gtk_widget_show(self->header_bar);
    }
    gtk_window_unfullscreen(self->main_window);
  }
}

static void desktop_window_method_call_cb(FlMethodChannel* channel,
                                          FlMethodCall* method_call,
                                          gpointer user_data) {
  (void)channel;
  MyApplication* self = MY_APPLICATION(user_data);
  g_autoptr(FlMethodResponse) response = nullptr;
  const gchar* method = fl_method_call_get_name(method_call);
  if (std::strcmp(method, "setFullScreen") == 0) {
    FlValue* args = fl_method_call_get_args(method_call);
    FlValue* enabled_value =
        (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP)
            ? fl_value_lookup_string(args, "enabled")
            : nullptr;
    if (enabled_value == nullptr ||
        fl_value_get_type(enabled_value) != FL_VALUE_TYPE_BOOL) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          "INVALID_ARGS", "Expected a map with boolean 'enabled'.", nullptr));
    } else {
      set_linux_fullscreen(self, fl_value_get_bool(enabled_value));
      response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
    }
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond(method_call, response, &error)) {
    g_warning("Failed to respond to desktop_window method call: %s",
              error->message);
  }
}

// Sets the window icon from data/app_icon.png next to the executable (the
// bundle layout produced by linux/CMakeLists.txt). X11 window managers use
// this icon; on Wayland the compositor looks the icon up through the .desktop
// file matching APPLICATION_ID instead. A missing or unreadable icon is not an
// error: the window simply keeps the default icon.
static void set_window_icon(GtkWindow* window) {
  g_autofree gchar* exe_path = g_file_read_link("/proc/self/exe", nullptr);
  if (exe_path == nullptr) {
    return;
  }
  g_autofree gchar* exe_dir = g_path_get_dirname(exe_path);
  g_autofree gchar* icon_path =
      g_build_filename(exe_dir, "data", "app_icon.png", nullptr);
  gtk_window_set_icon_from_file(window, icon_path, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  // GApplication forwards a second launch to the existing process. Keep its
  // editor and pending saves intact, and bring that window back instead of
  // creating another engine with an independent connection to the same data.
  GtkWindow* existing =
      gtk_application_get_active_window(GTK_APPLICATION(application));
  if (existing != nullptr) {
    gtk_window_present(existing);
    return;
  }
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  self->main_window = window;
  self->header_bar = nullptr;
  self->is_fullscreen = FALSE;
  self->entered_fullscreen_by_app = FALSE;
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "Jotsy");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
    self->header_bar = GTK_WIDGET(header_bar);
  } else {
    gtk_window_set_title(window, "Jotsy");
  }

  g_signal_connect(window, "window-state-event",
                   G_CALLBACK(on_main_window_state_event), self);
  g_signal_connect(window, "destroy", G_CALLBACK(on_main_window_destroy), self);

  // Geometry hints are honoured by both X11 window managers and Wayland
  // compositors (GTK forwards them as xdg_toplevel min size).
  GdkGeometry geometry = {};
  geometry.min_width = kMinWindowWidth;
  geometry.min_height = kMinWindowHeight;
  gtk_window_set_geometry_hints(window, nullptr, &geometry, GDK_HINT_MIN_SIZE);
  RestoreAndTrackLinuxWindowState(window, kDefaultWindowWidth,
                                  kDefaultWindowHeight, kMinWindowWidth,
                                  kMinWindowHeight);
  set_window_icon(window);
  gtk_widget_show(GTK_WIDGET(window));

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlBinaryMessenger* messenger =
      fl_engine_get_binary_messenger(fl_view_get_engine(view));
  self->desktop_window_channel = fl_method_channel_new(
      messenger, kDesktopWindowChannelName, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->desktop_window_channel,
                                            desktop_window_method_call_cb, self,
                                            nullptr);
  self->memory_channel = fl_method_channel_new(messenger, kMemoryChannelName,
                                               FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->memory_channel, memory_method_call_cb, self, nullptr);
  self->lan_sync_channel = fl_method_channel_new(
      messenger, kLanSyncChannelName, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->lan_sync_channel, lan_sync_method_call_cb, self, nullptr);

  if (self->network_monitor == nullptr) {
    self->network_monitor = g_network_monitor_get_default();
    if (self->network_monitor != nullptr) {
      self->network_monitor_handler_id = g_signal_connect(
          self->network_monitor, "network-changed",
          G_CALLBACK(on_network_changed), self);
    }
  }
  if (self->system_bus == nullptr && self->system_bus_cancellable == nullptr) {
    self->system_bus_cancellable = g_cancellable_new();
    g_bus_get(G_BUS_TYPE_SYSTEM, self->system_bus_cancellable,
              on_system_bus_ready, g_object_ref(self));
  }

#if GLIB_CHECK_VERSION(2, 64, 0)
  if (self->memory_monitor == nullptr) {
    self->memory_monitor = g_memory_monitor_dup_default();
    if (self->memory_monitor != nullptr) {
      self->memory_monitor_handler_id = g_signal_connect(
          self->memory_monitor, "low-memory-warning",
          G_CALLBACK(on_low_memory_warning), self);
    }
  }
#endif

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application, gchar*** arguments, int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
     g_warning("Failed to register: %s", error->message);
     *exit_status = 1;
     return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  cancel_background_trim_timer(self);
  teardown_lan_sync(self);
#if GLIB_CHECK_VERSION(2, 64, 0)
  if (self->memory_monitor != nullptr) {
    if (self->memory_monitor_handler_id != 0) {
      g_signal_handler_disconnect(self->memory_monitor,
                                  self->memory_monitor_handler_id);
      self->memory_monitor_handler_id = 0;
    }
    g_clear_object(&self->memory_monitor);
  }
#endif
  if (self->desktop_window_channel != nullptr) {
    fl_method_channel_set_method_call_handler(self->desktop_window_channel,
                                              nullptr, nullptr, nullptr);
    g_clear_object(&self->desktop_window_channel);
  }
  if (self->memory_channel != nullptr) {
    fl_method_channel_set_method_call_handler(self->memory_channel, nullptr,
                                              nullptr, nullptr);
    g_clear_object(&self->memory_channel);
  }
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line = my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID,
                                     "flags", G_APPLICATION_DEFAULT_FLAGS,
                                     nullptr));
}


