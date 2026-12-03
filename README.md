<p align="center">
  <img src="Assets/AppIcon.png" width="112" height="112" alt="LowWatt Icon">
</p>

<h1 align="center">LowWatt</h1>

<p align="center">
  轻量级原生 macOS（Apple Silicon）菜单栏核心调度工具，自动将高耗电后台进程调度至能效核（E-Core），降低整机功耗与发热、延长电池续航。
</p>

---

## 功能特性

- **原生菜单栏体验**：基于 Swift 与 SwiftUI 构建，常驻系统菜单栏，不占用 Dock 栏；自动适配系统浅色 / 深色模式。
- **超低内存与功耗开销**：
  - 弹窗关闭时自动销毁 SwiftUI 视图树与缓存，降低后台常驻内存占用。
  - 通过原生 `IOKit.ps` 事件通知监听电源状态，插电暂停时后台零 CPU 唤醒。
  - 倒计时仅在弹窗打开可见时按秒刷新，隐藏后不产生后台定时唤醒。
- **智能进程调度与均衡模式**：
  - 通过系统 `taskpolicy` 将匹配进程（默认涵盖 `Renderer|bilibili|wine`，如 Chromium 浏览器与 Electron 应用）调度至能效核。
  - 开启均衡模式后，当系统整体负载或单进程 CPU 占用超过阈值时自动临时升回性能核（P-Core），负载回落后自动迁回能效核。
  - 停止调度或退出应用时自动恢复所有受管进程至默认性能核策略。
- **实时进程搜索与规则管理**：内置搜索框支持实时联想当前运行中的用户进程，一键添加或删除自定义关键字 / 正则规则。
- **免权限前台检测**：基于 `NSWorkspace.shared.frontmostApplication` 检测当前前台窗口，无需申请“自动化”或“辅助功能”权限。
- **中英双语界面**：默认跟随系统语言，支持在弹窗顶部一键切换中文 / English。

## 系统要求

- **芯片**：Apple Silicon（M1 / M2 / M3 / M4 及更新机型）
- **系统**：macOS 14.0（Sonoma）及以上
- **从源码构建**：仅需安装 macOS Command Line Tools（无需完整 Xcode）

## 快速开始

### 直接运行

如果仓库中已包含构建好的 `LowWatt.app`，可直接启动或将其拖入「应用程序」文件夹：

```bash
open LowWatt.app
```

### 从源码构建

1. 克隆仓库并进入目录：

```bash
git clone <your-repo-url>
cd LowWatt
```

2. 一键编译并打包 `LowWatt.app`（自动嵌入应用图标与 `Info.plist`）：

```bash
./build.sh
open LowWatt.app
```

也可以通过 Swift Package Manager 直接运行：

```bash
swift run -c release
```

## 使用说明

- **左键点击菜单栏图标**：打开主面板，查看实时受管进程、调整调度选项与查看运行日志。
- **右键点击菜单栏图标**：呼出快捷菜单，快速开始/停止调度或退出 LowWatt。
- **添加规则**：在顶部搜索框中输入进程关键字或正则表达式后回车，或直接点击下方联想出的运行中进程标签加入规则列表。
- **常用调度选项**：
  - **电源适配器检测（默认开启）**：仅在电池供电时生效，连接电源适配器后自动休眠暂停。
  - **均衡模式（默认开启）**：可自定义单进程升核阈值（默认 `100%`）与系统 CPU 触发阈值（默认 `20%`）。
  - **前台检测**：可选将当前前台应用进程一并纳入调度。
  - **全量模式**：将当前用户的全部进程纳入能效核调度。
  - **自定义大核模式**：反向将匹配规则的进程优先调度至性能核。

## 项目结构

```text
.
├── Assets/
│   ├── AppIcon.icns          # macOS 应用图标
│   └── AppIcon.png           # 1024×1024 高清源图
├── Sources/
│   └── LowWatt/
│       ├── main.swift        # 菜单栏入口与弹窗懒加载生命周期管理
│       ├── PopoverView.swift # SwiftUI 菜单栏弹窗界面
│       ├── Engine.swift      # 核心调度引擎、均衡循环与状态管理
│       ├── MacOSBridge.swift # IOKit 电源监听、进程列表与 taskpolicy 封装
│       └── Config.swift      # 配置模型与 JSON 持久化
├── Package.swift             # SwiftPM 包清单
├── build.sh                  # 一键编译打包脚本（无 Xcode 依赖）
└── LICENSE
```

## 配置文件

应用设置与自定义规则自动保存为 JSON 文件，位于：

```text
~/Library/Application Support/LowWatt/config.json
```

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
