#include "my_application.h"

int main(int argc, char** argv) {
  // Avoid importing GStreamer GL textures into Flutter's GTK/EGL context.
  // This affects only WebKit video output, not Flutter or libmdk.
  g_setenv("WEBKIT_GST_DISABLE_GL_SINK", "1", FALSE);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
