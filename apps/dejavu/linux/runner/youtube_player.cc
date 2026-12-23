#include "youtube_player.h"

#include <dlfcn.h>

// Flutter Linux has no AndroidView equivalent. Only load WebKitGTK on play,
// so machines without it can still run the reader and use external playback.
namespace {
struct WebKitWebView;
struct WebKit {
  GType (*view_type)() = nullptr;
  GType (*policies_type)() = nullptr;
  void (*load)(WebKitWebView*, const gchar*, const gchar*) = nullptr;
  void (*run)(WebKitWebView*, const gchar*, GCancellable*, GAsyncReadyCallback,
              gpointer) = nullptr;
  gpointer (*get_settings)(WebKitWebView*) = nullptr;

  bool init() {
    if (view_type && policies_type && load && run && get_settings) return true;
    // GTypes registered by WebKit must stay loaded for the application
    // lifetime.
    static void* module = [] {
      void* handle = dlopen("libwebkit2gtk-4.1.so.0", RTLD_NOW | RTLD_LOCAL);
      return handle ? handle
                    : dlopen("libwebkit2gtk-4.0.so.37", RTLD_NOW | RTLD_LOCAL);
    }();
    if (!module) return false;
    view_type = reinterpret_cast<decltype(view_type)>(
        dlsym(module, "webkit_web_view_get_type"));
    policies_type = reinterpret_cast<decltype(policies_type)>(
        dlsym(module, "webkit_website_policies_get_type"));
    load = reinterpret_cast<decltype(load)>(
        dlsym(module, "webkit_web_view_load_html"));
    run = reinterpret_cast<decltype(run)>(
        dlsym(module, "webkit_web_view_run_javascript"));
    get_settings = reinterpret_cast<decltype(get_settings)>(
        dlsym(module, "webkit_web_view_get_settings"));
    return view_type && policies_type && load && run && get_settings;
  }
};

struct Player {
  GtkOverlay* overlay;
  FlMethodChannel* channel;
  WebKit api;
  GtkWidget* web = nullptr;
  gint64 id = 0;

  void close() {
    if (web) gtk_widget_destroy(web);
  }

  void report(const gchar* event) {
    g_autoptr(FlValue) value = fl_value_new_string(event);
    fl_method_channel_invoke_method(channel, "event", value, nullptr, nullptr,
                                    nullptr);
  }
};

void on_title(GtkWidget* view, GParamSpec*, Player* player) {
  g_autofree gchar* title = nullptr;
  g_object_get(view, "title", &title, nullptr);
  if (title) player->report(title);
}

gboolean on_key(GtkWidget*, GdkEventKey* key, Player* player) {
  if (key->keyval != GDK_KEY_Escape) return FALSE;
  g_autofree gchar* event =
      g_strdup_printf("%" G_GINT64_FORMAT ":escape", player->id);
  player->report(event);
  return TRUE;
}

void on_method(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* player = static_cast<Player*>(data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  const auto id = fl_value_get_int(fl_value_lookup_string(args, "id"));
  if (g_str_equal(method, "show")) {
    player->close();
    if (!player->api.init()) {
      fl_method_call_respond_error(call, "webkit", "WebKitGTK unavailable",
                                   nullptr, nullptr);
      return;
    }
    player->id = id;
    // Created only after a play gesture. WEBKIT_AUTOPLAY_ALLOW = 0.
    g_autoptr(GObject) policies = G_OBJECT(
        g_object_new(player->api.policies_type(), "autoplay", 0, nullptr));
    auto* web = player->web =
        GTK_WIDGET(g_object_new(player->api.view_type(), "website-policies",
                                policies, "is-ephemeral", TRUE, nullptr));
    gpointer settings = player->api.get_settings(
        reinterpret_cast<WebKitWebView*>(web));
    if (settings) {
      g_object_set(settings, "media-playback-requires-user-gesture", FALSE,
                   "enable-mediasource", TRUE, nullptr);
    }
    g_signal_connect(web, "destroy", G_CALLBACK(gtk_widget_destroyed),
                     &player->web);
    g_signal_connect(web, "notify::title", G_CALLBACK(on_title), player);
    g_signal_connect(web, "key-press-event", G_CALLBACK(on_key), player);
    gtk_widget_set_margin_top(
        web, fl_value_get_int(fl_value_lookup_string(args, "top")));
    gtk_overlay_add_overlay(player->overlay, web);
    gtk_widget_show(web);
    gtk_widget_grab_focus(web);
    player->api.load(
        reinterpret_cast<WebKitWebView*>(web),
        fl_value_get_string(fl_value_lookup_string(args, "html")),
        fl_value_get_string(fl_value_lookup_string(args, "origin")));
  } else if (g_str_equal(method, "close")) {
    if (player->id == id) player->close();
  } else if (g_str_equal(method, "command")) {
    if (player->web && player->id == id) {
      player->api.run(
          reinterpret_cast<WebKitWebView*>(player->web),
          fl_value_get_string(fl_value_lookup_string(args, "script")), nullptr,
          nullptr, nullptr);
    }
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}
}  // namespace

void register_youtube_player(FlView* view, GtkOverlay* overlay) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "dejavu/youtube", FL_METHOD_CODEC(codec));
  auto* player = new Player{overlay, channel, {}};
  fl_method_channel_set_method_call_handler(
      channel, on_method, player, [](gpointer data) {
        auto* player = static_cast<Player*>(data);
        player->close();
        delete player;
      });
}
