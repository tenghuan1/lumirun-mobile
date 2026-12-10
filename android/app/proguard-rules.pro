# Flutter
-keep class io.flutter.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }

# 忽略 Flutter 延迟组件（DeferredComponents）对 Google Play Core 的引用
# 项目未集成 Play Core 动态交付，缺失类不影响功能
-dontwarn com.google.android.play.core.**

# MediaPipe Tasks（端侧人脸检测 + 静默活体）
-keep class com.google.mediapipe.** { *; }
-keep class com.google.protobuf.** { *; }
-dontwarn com.google.protobuf.**
-dontwarn com.google.common.**
-dontwarn javax.annotation.**
-dontwarn javax.inject.**
-dontwarn javax.lang.model.**
-dontwarn sun.misc.**
# MediaPipe AAR 未打包的可选 proto/注解处理类（R8 缺类抑制，运行时不触达）
-dontwarn com.google.mediapipe.proto.**

# JSON
-keep class com.alibaba.fastjson2.** { *; }
-keep class com.fasterxml.jackson.** { *; }

# Keep model classes
-keep class com.smartrun.common.entity.** { *; }
-keep class com.smartrun.common.vo.** { *; }