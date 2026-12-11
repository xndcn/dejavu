# App-specific R8 / ProGuard rules for Dejavu Android release builds.
# Flutter embedding, AndroidX, and plugin consumer rules (including jni/jni_flutter)
# are merged automatically by AGP — do not blanket-keep io.flutter.** (which forces
# R8 to retain unused Play Store deferred-components classes).

# Keep Android components declared in AndroidManifest.xml / invoked via reflection.
-keep class com.dejavu.reader.dejavu.MainActivity { *; }
-keep class com.dejavu.reader.dejavu.AiRunForegroundService { *; }
-keep class com.dejavu.reader.dejavu.AttachmentFileProvider { *; }
