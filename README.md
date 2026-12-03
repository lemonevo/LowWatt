# LowWatt

原生 Swift + SwiftUI 编写的 macOS Apple Silicon 核心调度菜单栏工具，用于将指定进程（尤其是 Chromium 浏览器和 Electron 应用）调度至能效核（E-Core）以降低功耗、延长续航。

## 核心特点

- **原生 macOS 菜单栏弹窗**：采用 `NSStatusBar` + `NSPopover` 毛玻璃面板，不占 Dock 栏，关闭弹窗时自动释放 SwiftUI 视图树以降低常驻内存。
- **超低功耗事件驱动**：通过 `IOKit.ps` 监听电源切换，插电开启“仅电池模式”时后台零唤醒休眠；弹窗倒计时由 `TimelineView` 驱动，仅在可见时刷新。
- **内置实时搜索框**：支持输入关键字或正则回车添加，并自动联想当前正在运行的用户进程，一键点击 `+` 加入规则。
- **免权限前台检测**：通过原生 `NSWorkspace.shared.frontmostApplication` 获取前台进程，不再需要系统“自动化”权限弹窗。
- **电源检测与均衡模式**：默认插电自动暂停、电池供电自动生效；高 CPU 占用进程自动临时升至性能核，降载后自动回迁能效核。
- **无需安装 Xcode**：仅凭 macOS Command Line Tools 即可一键编译打包。

## 使用与构建

直接运行已打包好的应用：
```bash
open LowWatt.app
```

修改源码后一键重新打包：
```bash
./build.sh
open LowWatt.app
```

也可以通过 SwiftPM 直接运行：
```bash
swift run -c release
```

配置文件自动保存于 `~/Library/Application Support/LowWatt/config.json`（会自动兼容迁移旧版 `EfficiencyTool` 配置）。
