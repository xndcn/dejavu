#include "challenge_browser.h"

#include <dlfcn.h>
#include <string.h>

// Flutter Linux has no AndroidView equivalent. Load WebKitGTK on demand so
// machines without it can still use the system-browser fallback.
namespace {
struct WebKitWebView;
struct WebKit {
  GType (*view_type)() = nullptr;
  GType (*policies_type)() = nullptr;
  void (*load_uri)(WebKitWebView*, const gchar*) = nullptr;
  void (*reload)(WebKitWebView*) = nullptr;
  void (*stop_loading)(WebKitWebView*) = nullptr;
  const gchar* (*get_uri)(WebKitWebView*) = nullptr;
  gpointer (*get_settings)(WebKitWebView*) = nullptr;
  gpointer (*get_website_data_manager)(WebKitWebView*) = nullptr;
  gpointer (*website_data_manager_get_cookie_manager)(gpointer) = nullptr;
  gpointer (*get_context)(WebKitWebView*) = nullptr;
  gpointer (*context_get_cookie_manager)(gpointer) = nullptr;
  void (*cookie_manager_get_cookies)(gpointer, const gchar*, GCancellable*,
                                     GAsyncReadyCallback, gpointer) = nullptr;
  GList* (*cookie_manager_get_cookies_finish)(gpointer, GAsyncResult*,
                                              GError**) = nullptr;
  void (*settings_set_user_agent)(gpointer, const gchar*) = nullptr;

  bool init() {
    if (view_type && policies_type && load_uri && reload && stop_loading &&
        get_uri && get_settings && cookie_manager_get_cookies &&
        cookie_manager_get_cookies_finish && settings_set_user_agent &&
        ((get_website_data_manager &&
          website_data_manager_get_cookie_manager) ||
         (get_context && context_get_cookie_manager))) {
      return true;
    }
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
    load_uri = reinterpret_cast<decltype(load_uri)>(
        dlsym(module, "webkit_web_view_load_uri"));
    reload = reinterpret_cast<decltype(reload)>(
        dlsym(module, "webkit_web_view_reload"));
    stop_loading = reinterpret_cast<decltype(stop_loading)>(
        dlsym(module, "webkit_web_view_stop_loading"));
    get_uri = reinterpret_cast<decltype(get_uri)>(
        dlsym(module, "webkit_web_view_get_uri"));
    get_settings = reinterpret_cast<decltype(get_settings)>(
        dlsym(module, "webkit_web_view_get_settings"));
    get_website_data_manager =
        reinterpret_cast<decltype(get_website_data_manager)>(
            dlsym(module, "webkit_web_view_get_website_data_manager"));
    website_data_manager_get_cookie_manager =
        reinterpret_cast<decltype(website_data_manager_get_cookie_manager)>(
            dlsym(module, "webkit_website_data_manager_get_cookie_manager"));
    get_context = reinterpret_cast<decltype(get_context)>(
        dlsym(module, "webkit_web_view_get_context"));
    context_get_cookie_manager =
        reinterpret_cast<decltype(context_get_cookie_manager)>(
            dlsym(module, "webkit_web_context_get_cookie_manager"));
    cookie_manager_get_cookies =
        reinterpret_cast<decltype(cookie_manager_get_cookies)>(
            dlsym(module, "webkit_cookie_manager_get_cookies"));
    cookie_manager_get_cookies_finish =
        reinterpret_cast<decltype(cookie_manager_get_cookies_finish)>(
            dlsym(module, "webkit_cookie_manager_get_cookies_finish"));
    settings_set_user_agent =
        reinterpret_cast<decltype(settings_set_user_agent)>(
            dlsym(module, "webkit_settings_set_user_agent"));
    return view_type && policies_type && load_uri && reload && stop_loading &&
           get_uri && get_settings && cookie_manager_get_cookies &&
           cookie_manager_get_cookies_finish && settings_set_user_agent &&
           ((get_website_data_manager &&
             website_data_manager_get_cookie_manager) ||
            (get_context && context_get_cookie_manager));
  }
};

void* soup_module() {
  static void* handle = [] {
    void* h = dlopen("libsoup-3.0.so.0", RTLD_NOW | RTLD_LOCAL);
    return h ? h : dlopen("libsoup-2.4.so.1", RTLD_NOW | RTLD_LOCAL);
  }();
  return handle;
}

const gchar* soup_cookie_name(gpointer cookie) {
  static auto fn = reinterpret_cast<const gchar* (*)(gpointer)>(
      soup_module() ? dlsym(soup_module(), "soup_cookie_get_name") : nullptr);
  return fn ? fn(cookie) : nullptr;
}

const gchar* soup_cookie_value(gpointer cookie) {
  static auto fn = reinterpret_cast<const gchar* (*)(gpointer)>(
      soup_module() ? dlsym(soup_module(), "soup_cookie_get_value") : nullptr);
  return fn ? fn(cookie) : nullptr;
}

void soup_cookie_free(gpointer cookie) {
  static auto fn = reinterpret_cast<void (*)(gpointer)>(
      soup_module() ? dlsym(soup_module(), "soup_cookie_free") : nullptr);
  if (fn) fn(cookie);
}

bool allowed_uri(const gchar* uri) {
  if (!uri) return false;
  return strstr(uri, "://www.4d4y.com") || strstr(uri, "://4d4y.com") ||
         strstr(uri, "://challenges.cloudflare.com");
}

gpointer cookie_manager_for(WebKit* api, WebKitWebView* view) {
  if (api->get_website_data_manager &&
      api->website_data_manager_get_cookie_manager) {
    gpointer manager = api->get_website_data_manager(view);
    if (manager) return api->website_data_manager_get_cookie_manager(manager);
  }
  if (api->get_context && api->context_get_cookie_manager) {
    return api->context_get_cookie_manager(api->get_context(view));
  }
  return nullptr;
}

struct CookieRequest {
  FlMethodCall* call;
  WebKit* api;
};

void on_cookies_ready(GObject* source, GAsyncResult* result, gpointer data) {
  auto* request = static_cast<CookieRequest*>(data);
  g_autoptr(GError) error = nullptr;
  GList* list = request->api->cookie_manager_get_cookies_finish(
      source, result, &error);
  g_autoptr(FlValue) map = fl_value_new_map();
  if (list) {
    for (GList* item = list; item; item = item->next) {
      const gchar* name = soup_cookie_name(item->data);
      const gchar* value = soup_cookie_value(item->data);
      if (name && value) {
        fl_value_set_string_take(map, name, fl_value_new_string(value));
      }
      soup_cookie_free(item->data);
    }
    g_list_free(list);
  }
  fl_method_call_respond_success(request->call, map, nullptr);
  g_object_unref(request->call);
  delete request;
}

struct Browser {
  GtkOverlay* overlay;
  FlMethodChannel* channel;
  WebKit api;
  GtkWidget* web = nullptr;
  gint64 id = 0;
  gchar* home_url = nullptr;

  void close() {
    if (web) gtk_widget_destroy(web);
    web = nullptr;
    g_clear_pointer(&home_url, g_free);
  }

  void report(const gchar* event) {
    g_autoptr(FlValue) value = fl_value_new_string(event);
    fl_method_channel_invoke_method(channel, "event", value, nullptr, nullptr,
                                    nullptr);
  }
};

void on_load_changed(GtkWidget* view, gint load_event, Browser* browser) {
  const gchar* uri = browser->api.get_uri(
      reinterpret_cast<WebKitWebView*>(view));
  if (load_event == 0 || load_event == 1) {
    g_autofree gchar* event =
        g_strdup_printf("%" G_GINT64_FORMAT ":loading", browser->id);
    browser->report(event);
    return;
  }
  if (load_event == 2 && uri && !allowed_uri(uri)) {
    browser->api.stop_loading(reinterpret_cast<WebKitWebView*>(view));
    if (browser->home_url) {
      browser->api.load_uri(reinterpret_cast<WebKitWebView*>(view),
                            browser->home_url);
    }
    return;
  }
  if (load_event == 3) {
    g_autofree gchar* event =
        g_strdup_printf("%" G_GINT64_FORMAT ":loaded", browser->id);
    browser->report(event);
  }
}

gboolean on_load_failed(GtkWidget*, gint, const gchar*, GError* error,
                        Browser* browser) {
  const gchar* message = error && error->message ? error->message : "load failed";
  g_autofree gchar* event = g_strdup_printf(
      "%" G_GINT64_FORMAT ":error:%s", browser->id, message);
  browser->report(event);
  return FALSE;
}

void on_method(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* browser = static_cast<Browser*>(data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  if (!args || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    fl_method_call_respond_error(call, "bad_args", "Missing arguments",
                                 nullptr, nullptr);
    return;
  }
  FlValue* id_value = fl_value_lookup_string(args, "id");
  if (!id_value || fl_value_get_type(id_value) != FL_VALUE_TYPE_INT) {
    fl_method_call_respond_error(call, "bad_args", "Missing id", nullptr,
                                 nullptr);
    return;
  }
  const auto id = fl_value_get_int(id_value);
  if (g_str_equal(method, "open")) {
    browser->close();
    if (!browser->api.init()) {
      fl_method_call_respond_error(call, "webkit", "WebKitGTK unavailable",
                                   nullptr, nullptr);
      return;
    }
    FlValue* url_value = fl_value_lookup_string(args, "url");
    FlValue* ua_value = fl_value_lookup_string(args, "userAgent");
    FlValue* top_value = fl_value_lookup_string(args, "top");
    if (!url_value || fl_value_get_type(url_value) != FL_VALUE_TYPE_STRING) {
      fl_method_call_respond_error(call, "bad_args", "Missing url", nullptr,
                                   nullptr);
      return;
    }
    browser->id = id;
    g_free(browser->home_url);
    browser->home_url = g_strdup(fl_value_get_string(url_value));
    g_autoptr(GObject) policies = G_OBJECT(
        g_object_new(browser->api.policies_type(), "autoplay", 0, nullptr));
    auto* web = browser->web =
        GTK_WIDGET(g_object_new(browser->api.view_type(), "website-policies",
                                policies, "is-ephemeral", TRUE, nullptr));
    gpointer settings = browser->api.get_settings(
        reinterpret_cast<WebKitWebView*>(web));
    if (settings && ua_value &&
        fl_value_get_type(ua_value) == FL_VALUE_TYPE_STRING) {
      browser->api.settings_set_user_agent(
          settings, fl_value_get_string(ua_value));
    }
    g_signal_connect(web, "destroy", G_CALLBACK(gtk_widget_destroyed),
                     &browser->web);
    g_signal_connect(web, "load-changed", G_CALLBACK(on_load_changed),
                     browser);
    g_signal_connect(web, "load-failed", G_CALLBACK(on_load_failed), browser);
    gtk_widget_set_margin_top(
        web, top_value ? fl_value_get_int(top_value) : 56);
    gtk_overlay_add_overlay(browser->overlay, web);
    gtk_widget_show(web);
    gtk_widget_grab_focus(web);
    browser->api.load_uri(reinterpret_cast<WebKitWebView*>(web),
                          browser->home_url);
  } else if (g_str_equal(method, "reload")) {
    if (browser->web && browser->id == id) {
      browser->api.reload(
          reinterpret_cast<WebKitWebView*>(browser->web));
    }
  } else if (g_str_equal(method, "close")) {
    if (browser->id == id) browser->close();
  } else if (g_str_equal(method, "cookies")) {
    FlValue* url_value = fl_value_lookup_string(args, "url");
    if (!browser->web || browser->id != id || !url_value ||
        fl_value_get_type(url_value) != FL_VALUE_TYPE_STRING) {
      g_autoptr(FlValue) empty = fl_value_new_map();
      fl_method_call_respond_success(call, empty, nullptr);
    } else {
      gpointer manager = cookie_manager_for(
          &browser->api, reinterpret_cast<WebKitWebView*>(browser->web));
      if (!manager) {
        g_autoptr(FlValue) empty = fl_value_new_map();
        fl_method_call_respond_success(call, empty, nullptr);
        return;
      }
      auto* request = new CookieRequest{
          FL_METHOD_CALL(g_object_ref(call)), &browser->api};
      browser->api.cookie_manager_get_cookies(
          manager, fl_value_get_string(url_value), nullptr, on_cookies_ready,
          request);
    }
    return;
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}
}  // namespace

void register_challenge_browser(FlView* view, GtkOverlay* overlay) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "dejavu/challenge_browser", FL_METHOD_CODEC(codec));
  auto* browser = new Browser{overlay, channel, {}, nullptr, 0, nullptr};
  fl_method_channel_set_method_call_handler(
      channel, on_method, browser, [](gpointer data) {
        auto* browser = static_cast<Browser*>(data);
        browser->close();
        delete browser;
      });
}
