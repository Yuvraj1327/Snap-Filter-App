# Keep rules for on-device face tracking (MediaPipe Tasks Vision 1.5.0). See docs/MEDIAPIPE_FACE_TRACKING.md.
#
# Without these, a RELEASE build (R8) renames the fields of MediaPipe's generated protobuf-lite messages while the library
# reads them by name at runtime, and FaceLandmarker creation fails with
#   RuntimeException: Field platform_ for G4.B not found. Known fields are [...]
# (reproduced on an arm64 emulator with the release build; the debug build is not minified and was not affected).
# The AAR's own consumer rules only cover the mask tracker and NativeResultCallback, so this is needed.

# JNI looks classes, methods and fields up by name, so MediaPipe is kept whole (its code is native-heavy; the Java part is
# small).
-keep class com.google.mediapipe.** { *; }
-dontwarn com.google.mediapipe.**

# Generated protobuf-lite messages (MediaPipe's protos): their fields are read reflectively by name.
-keepclassmembers class * extends com.google.protobuf.GeneratedMessageLite {
    <fields>;
}

# MediaPipe logs through Flogger, which finds its caller by walking the stack for the FluentLogger frames. R8 inlining and
# renaming remove those frames and class initialisation of MediaPipe's Graph then dies with
#   ExceptionInInitializerError <- IllegalStateException: no caller found on the stack for: R3.d   (R3.d = FluentLogger)
# (reproduced on an arm64 emulator with the release build).
-keep class com.google.common.flogger.** { *; }
-dontwarn com.google.common.flogger.**
