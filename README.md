# 爱家影视 (aijia-player)

<div align="center">

![Logo](logo.png)

**一款简洁、流畅的跨平台视频播放应用**

[![Flutter](https://img.shields.io/badge/Flutter-3.4.3-blue?logo=flutter)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20iOS%20%7C%20Windows%20%7C%20macOS-green?logo=windows)](https://flutter.dev)
[![License](https://img.shields.io/badge/License-MIT-yellow?logo=github)](LICENSE)

**English** | [中文](README_CN.md)

</div>

---

## 功能特性

### 影视点播
- **电影、电视剧、综艺、动漫** - 丰富的影视内容分类浏览
- **多源播放** - 支持多个视频源智能切换
- **播放记录** - 自动记录播放进度，一键续播
- **收藏夹** - 收藏喜欢的影片，随时观看

### 直播功能
- **电视直播** - 支持多个电视频道
- **频道切换** - 快速切换频道，流畅播放

### 播放器
- **硬解播放** - 硬件解码，低功耗流畅播放
- **倍速播放** - 0.5x ~ 3.0x 多种倍速选择
- **画中画 (PiP)** - 悬浮小窗口，边看边做其他事
- **亮度/音量调节** - 滑动调节，操作便捷
- **手势控制** - 支持快进快退、调节进度

### 体验优化
- **深色/浅色主题** - 跟随系统或手动切换
- **搜索功能** - 快速搜索影视内容
- **订阅推送** - 订阅内容更新提醒
- **跨平台支持** - Android / iOS / Windows / macOS

---

## 界面预览

| 首页 | 搜索 | 播放 |
|:---:|:---:|:---:|
| ![Home](screenshots/home.png) | ![Search](screenshots/search.png) | ![Player](screenshots/player.png) |

---

## 技术栈

| 分类 | 技术 |
|------|------|
| 框架 | Flutter 3.4.3 |
| 播放器 | media_kit + media_kit_video |
| 状态管理 | Provider |
| 协议 | M3U8 / HLS |
| 画中画 | android_pip |
| UI | Material Design 3 |

---

## 快速开始

### 环境要求

- Flutter SDK >= 3.4.3
- Dart SDK >= 3.4.0
- Android SDK (Android 开发)
- Xcode (iOS 开发，可选)

### 安装依赖

```bash
flutter pub get
```

### 运行应用

```bash
# Android
flutter run

# iOS (macOS)
flutter run -d ios

# Windows
flutter run -d windows

# macOS
flutter run -d macos
```

### 构建安装包

```bash
# Android APK
flutter build apk --debug
flutter build apk --release

# Android App Bundle
flutter build appbundle --release

# iOS
flutter build ios --release

# Windows
flutter build windows --release
```

---

## 项目结构

```
lib/
├── main.dart                 # 应用入口
├── models/                   # 数据模型
├── screens/                  # 页面
│   ├── home_screen.dart      # 首页
│   ├── movie_screen.dart     # 电影
│   ├── tv_screen.dart        # 电视剧
│   ├── anime_screen.dart     # 动漫
│   ├── live_screen.dart      # 直播
│   ├── search_screen.dart    # 搜索
│   └── player_screen.dart    # 播放器
├── services/                 # 服务层
│   ├── api_service.dart      # API 通信
│   ├── player_state_manager.dart  # 播放状态
│   └── live_service.dart     # 直播服务
└── widgets/                  # 组件
    ├── video_player_widget.dart    # 播放器组件
    ├── mobile_player_controls.dart # 移动端控制
    └── pc_player_controls.dart     # PC端控制
```

---

## 数据来源

本应用仅提供视频播放功能，视频内容来源于用户配置的第三方源。请确保在使用时遵守各平台的服务条款。

---

## 许可证

本项目基于 [MIT License](LICENSE) 开源。

---

## 贡献

欢迎提交 Issue 和 Pull Request！

---

## 联系方式

- GitHub Issues: [提交问题](https://github.com/sammaosamsam/aijia-video-app/issues)
- 项目地址: https://github.com/sammaosamsam/aijia-video-app

---

<div align="center">

**如果这个项目对你有帮助，请给个 Star ⭐**

</div>
