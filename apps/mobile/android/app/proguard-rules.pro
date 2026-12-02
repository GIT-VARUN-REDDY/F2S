# R8 obfuscation & shrinking rules for Pairzee Android release builds
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod

# Keep Flutter embedding, plugin registrant & security MethodChannel entrypoints
-keep class app.pairzee.pairzee.MainActivity { *; }
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.embedding.** { *; }

# Keep AndroidX Security Crypto / Tink & FlutterSecureStorage
-keep class com.google.crypto.tink.** { *; }
-keep class androidx.security.crypto.** { *; }
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-dontwarn com.google.crypto.tink.**

# Keep WebRTC native JNI hooks
-keep class org.webrtc.** { *; }
-dontwarn org.webrtc.**

# Keep Firebase Messaging & Google Sign-In classes
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.android.gms.**
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-dontwarn com.dexterous.flutterlocalnotifications.**

# Play Core deferred components are not used in Pairzee direct-APK builds
-dontwarn com.google.android.play.core.**
