# 在 Windows 上编译运行（第一次）

这份源码没有在 Claude 的环境里编译过（那里没有 Flutter，也不能联网）。请按下面步骤在你自己的电脑上跑，遇到报错把**完整的红色报错文字**复制回来。

## 1. 准备工具（只做一次）

1. 安装 Flutter SDK（稳定版，3.38 或更新），解压到例如 `D:\flutter`，把 `D:\flutter\bin` 加到系统 PATH。
2. 安装 Android Studio，打开后在 SDK Manager 里装好 Android SDK、命令行工具（Command-line Tools）和一个模拟器。
3. 安装 Python 3（运行配置脚本用）。
4. 打开命令行，运行 `flutter doctor`，按提示处理到 Android 一栏打勾。需要接受许可时运行 `flutter doctor --android-licenses`。

国内网络下载依赖慢或超时，可以在当前命令行窗口先设置镜像再执行后面的命令：

```bat
set PUB_HOSTED_URL=https://pub.flutter-io.cn
set FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
```

Android 构建还要从 Google 的 Maven 仓库下载，之前遇到的 `maven.google.com` 超时也是这个原因，需要能稳定访问，或在 `android/build.gradle.kts` 里配置国内镜像（例如阿里云 Maven 镜像）。

## 2. 生成工程外壳

把源码解压到不含中文和空格的路径，例如 `D:\Projects\illness_record`，在这个目录打开命令行：

```bat
flutter create --platforms=android,ios --org com.example --project-name illness_record .
python tools\configure_platforms.py
flutter pub get
```

- `flutter create` 会补齐 android、ios 等文件夹，不会覆盖 lib 里的代码。如果问要不要覆盖，选不覆盖。
- 删除自动生成的 `test\widget_test.dart`（它测试的是 Flutter 自带的计数器示例，会报错）。

## 3. 先做静态检查和测试（不需要云端）

```bat
flutter analyze
flutter test
```

`flutter analyze` 里的 info 和 warning 不影响运行，**error** 才需要处理。`flutter test` 应全部通过。

## 4. 配置云端后运行

按 README 第二节建好 Supabase 项目，把 `config.example.json` 复制成 `config.json` 填好，再运行：

```bat
flutter run --dart-define-from-file=config.json
```

没有手机时可以只编译安装包：

```bat
flutter build apk --debug --dart-define-from-file=config.json
```

生成的文件在 `build\app\outputs\flutter-apk\app-debug.apk`，可以发到安卓手机上安装。

## 5. iOS

iOS 只能在 Mac 上用 Xcode 编译。Windows 上可以先把安卓跑通。

## 更省事的办法

在电脑上安装 Claude Code，让它直接在这个文件夹里运行上面的命令、看报错、改代码，再重复，直到编译通过。
