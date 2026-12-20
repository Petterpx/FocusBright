# FocusBright · 项目说明

macOS 菜单栏工具（SwiftPM，macOS 15+）：按当前焦点窗口所在屏幕接管键盘亮度键（F1/F2）。功能与架构说明见 [README.md](README.md)。

## 核心约束

- **系统原生行为一致**：焦点在内建屏幕时原样透传给系统（保留原生 OSD）；焦点在外接屏时按 `1/16` 步进（`Option+Shift` 细调 `1/64`），单按 `Option + 亮度键` 照常打开系统「显示器」设置。
- **硬件通道分流**：Apple 外接屏走 `DisplayServices`，第三方外接屏走 DDC/CI VCP `0x10`（亮度）。
- **构建与测试**：使用 `swift build` / `swift test` 验证；公开发布遵循 MIT 协议与 `.github/workflows/ci.yml`。
