# 手机平台配置

自动脚本必须在 flutter create 后运行。它是模板补丁，不代替生成工程。

## Android

compileSdk 至少 35（本机已安装 37，可用 Flutter 默认 SDK 设置）；Java 17+。
android/app/build.gradle.kts 的 compileOptions 加：

```kotlin
isCoreLibraryDesugaringEnabled = true
```

顶层 dependencies 加：

```kotlin
dependencies { coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4") }
```

Manifest 需 INTERNET、POST_NOTIFICATIONS、RECEIVE_BOOT_COMPLETED 权限。application 加 ScheduledNotificationReceiver 与 ScheduledNotificationBootReceiver，按插件官方文档配置开机 action；自动脚本含完整内容。
通知小图标为 android/app/src/main/res/drawable/ic_stat_record.xml。相机/相册由 image_picker 使用系统流程，不请求宽泛存储权限。

## iOS

deployment target 至少 iOS 13。Info.plist 添加 NSCameraUsageDescription、NSPhotoLibraryUsageDescription。AppDelegate.swift 在 GeneratedPluginRegistrant.register 前设置：

```swift
UNUserNotificationCenter.current().delegate = self
```

相机、相册和通知的授权在使用功能时申请。本地通知不需要 APNs 密钥；未来加入后台远程同步通知则需要推送平台与 APNs。

## v0.3 新增的平台设置（配置脚本会自动加）

- iOS `Info.plist`：`NSMicrophoneUsageDescription`（看病录音）、`UIBackgroundModes` 加 `audio`（锁屏后继续录音），相机、相册说明文字更新。
- Android `AndroidManifest.xml`：`RECORD_AUDIO` 权限；`<queries>` 里声明可以用浏览器或阅读器打开 https 链接（查看 PDF 原件）。
- 部分安卓手机会在后台限制录音，录音时请保持 App 在前台或把它加入电池白名单。
