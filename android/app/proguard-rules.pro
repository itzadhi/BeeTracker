# Keep notification receiver classes
-keep class com.beetracker.app.NotificationReceiver { *; }
-keep class com.beetracker.app.NotificationClickReceiver { *; }
-keep class com.beetracker.app.MainActivity { *; }

# Keep all BroadcastReceiver subclasses
-keep public class * extends android.content.BroadcastReceiver

# Keep notification-related methods
-keepclassmembers class com.beetracker.app.** {
    public void onReceive(android.content.Context, android.content.Intent);
}

# Keep Flutter notification plugin classes
-keep class io.flutter.** { *; }
-keep class com.dexterous.** { *; }

# Keep flutter_local_notifications plugin classes
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keep class com.dexterous.flutterlocalnotifications.FlutterLocalNotificationsPlugin { *; }

# Keep notification plugin method signatures and generics
-keepclassmembers class com.dexterous.flutterlocalnotifications.** {
    public *;
}

# Preserve generic signatures for plugin methods
-keepattributes Signature
-keepattributes InnerClasses
-keepattributes EnclosingMethod

# Keep timezone data for notifications
-keep class net.danlew.android.joda.** { *; }

# Keep notification-related enum classes
-keep class * extends java.lang.Enum { *; }

# Keep notification channel related classes
-keep class android.app.NotificationChannel { *; }
-keep class android.app.NotificationManager { *; }
-keep class androidx.core.app.NotificationCompat** { *; }

# Keep alarm manager classes
-keep class android.app.AlarmManager { *; }
-keep class android.app.PendingIntent { *; }

# Keep method channel related classes
-keep class io.flutter.plugin.common.** { *; }

# Keep dialog and UI related classes (prevent APK installer crash)
-keep class android.app.AlertDialog { *; }
-keep class android.app.Dialog { *; }
-keep class android.content.DialogInterface { *; }
-keep class androidx.appcompat.app.AlertDialog { *; }

# Keep file provider classes (related to APK installation)
-keep class androidx.core.content.FileProvider { *; }
-keep class android.support.v4.content.FileProvider { *; }

# Keep package installer classes
-keep class android.content.pm.PackageInstaller { *; }
-keep class android.content.pm.PackageManager { *; }

# Keep Intent related classes for APK installation
-keep class android.content.Intent { *; }
-keep class android.net.Uri { *; }

# Keep OpenFilex plugin classes (used for APK installation)
-keep class com.crazecoder.openfile.** { *; }

# Keep all FileProvider related classes and methods (prevent obfuscation from affecting APK installation)
-keep class androidx.core.content.FileProvider { *; }
-keep class androidx.core.content.FileProvider$** { *; }
-keepclassmembers class androidx.core.content.FileProvider {
    public *;
    private *;
}

# Keep XML parser related classes (fix IncompatibleClassChangeError)
-keep class android.content.res.XmlBlock { *; }
-keep class android.content.res.XmlBlock$Parser { *; }
-keep interface android.content.res.XmlResourceParser { *; }
-keep interface org.xmlpull.v1.XmlPullParser { *; }

# Keep XML parsing implementation classes
-keep class org.xmlpull.v1.** { *; }
-dontwarn org.xmlpull.v1.**

# Keep method signatures for file provider paths
-keepattributes *Annotation*
-keep class * extends androidx.core.content.FileProvider

# Prevent obfuscation of authority strings
-keepclassmembers class ** {
    @androidx.core.content.FileProvider$* <fields>;
}

# Protect Android system XML interfaces from obfuscation (critical fix)
-keep interface android.content.res.** { *; }
-keep class android.content.res.** { *; }

# Preserve line numbers for debugging crashes
-keepattributes SourceFile,LineNumberTable

# Keep custom application classes
-keep public class * extends android.app.Application
-keep public class * extends android.app.Activity
-keep public class * extends android.app.Service

# Ignore missing Google Play Core classes (not needed for direct APK distribution)
-dontwarn com.google.android.play.core.**
-keep class com.google.android.play.core.** { *; }

# Ignore Flutter Play Store related classes
-dontwarn io.flutter.app.FlutterPlayStoreSplitApplication
-dontwarn io.flutter.embedding.engine.deferredcomponents.PlayStoreDeferredComponentManager**

# After v3.2.1 removed OCR (google_mlkit_text_recognition + GoogleMLKit/TextRecognitionChinese
# Android/iOS side dependencies), the original mlkit keep / dontwarn rules here are no longer needed,
# and the R8 shrinker will no longer hit mlkit classes.

# TensorFlow Lite - temporarily commented out local model dependency, use cloud API only
-dontwarn org.tensorflow.lite.**
-dontwarn org.tensorflow.lite.gpu.**

# OkHttp - required by uCrop 2.2.11 (image_cropper 10.0.0)
-dontwarn okhttp3.**
-keep class okhttp3.** { *; }

# Keep OAuth deep-link, browser launch, and secure storage plugins for release builds
-keep class com.llfbandit.app_links.** { *; }
-keep class io.flutter.plugins.urllauncher.** { *; }
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class androidx.browser.** { *; }
-dontwarn com.google.crypto.tink.**
-keep class com.google.crypto.tink.** { *; }