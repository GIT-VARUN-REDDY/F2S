# R8 obfuscation & shrinking rules for Pairzee Android release builds
-repackageclasses 'o'
-allowaccessmodification
-optimizationpasses 5

# Keep Flutter embedding & security MethodChannel entrypoints
-keep class app.pairzee.pairzee.MainActivity { *; }
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.embedding.** { *; }
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod

# Keep WebRTC native JNI hooks
-keep class org.webrtc.** { *; }
-dontwarn org.webrtc.**

# Keep Firebase Messaging & Google Sign-In classes when bundled
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-dontwarn com.dexterous.flutterlocalnotifications.**

# Play Core deferred components are not used in Pairzee direct-APK builds
-dontwarn com.google.android.play.core.**

# Strip debug logs in release
-assumenosideeffects class android.util.Log {
    public static boolean isLoggable(java.lang.String, int);
    public static int v(...);
    public static int d(...);
    public static int i(...);
}

