# R8 obfuscation & shrinking rules for Pairzee Android release builds
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod

# Keep Flutter embedding, plugin registrant & security MethodChannel entrypoints
-keep class app.pairzee.pairzee.MainActivity { *; }
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.embedding.** { *; }

# Keep AndroidX Startup, ProfileInstaller & Security Crypto / Tink
-keep class androidx.startup.** { *; }
-keep class androidx.profileinstaller.** { *; }
-keep class com.google.crypto.tink.** { *; }
-keep class androidx.security.crypto.** { *; }
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-dontwarn com.google.crypto.tink.**

# Keep WebRTC, Audio, Record & Plugin JNI hooks
-keep class org.webrtc.** { *; }
-dontwarn org.webrtc.**
-keep class com.cloudwebrtc.** { *; }
-keep class com.llfbandit.** { *; }
-keep class xyz.luan.** { *; }

# Keep Firebase Messaging & Google Sign-In classes
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.android.gms.**
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-dontwarn com.dexterous.flutterlocalnotifications.**

# Play Core deferred components are not used in Pairzee direct-APK builds
-dontwarn com.google.android.play.core.**
