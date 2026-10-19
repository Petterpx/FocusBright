<p align="center">
  <img src="images/app-icon.png" width="128" alt="FocusBright 图标">
</p>

<h1 align="center">FocusBright</h1>

<p align="center">键盘亮度键调的是你正在用的那块屏幕，而不是永远只调 MacBook。</p>

<p align="center">
  <a href="https://github.com/Petterpx/FocusBright/releases/latest"><img src="https://img.shields.io/github/v/release/Petterpx/FocusBright?label=%E4%B8%8B%E8%BD%BD&color=F07F12" alt="最新版本"></a>
  <a href="https://github.com/Petterpx/FocusBright/actions/workflows/ci.yml"><img src="https://github.com/Petterpx/FocusBright/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-15%2B-blue" alt="macOS 15+">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/Petterpx/FocusBright?color=green" alt="MIT License"></a>
</p>

---

## 解决什么

MacBook 接了 Studio Display 之后，按键盘上的亮度键（F1 / F2）永远只调 MacBook 自带屏。想调外接屏，只能去控制中心拖滑条。

FocusBright 在菜单栏里守着：按亮度键时，看当前焦点窗口在哪块屏上，就调哪块屏。

- 焦点在外接屏：FocusBright 接管，按 1/16 一格调亮度，Option+Shift 细调 1/64 一格，和系统一致
- 焦点在 MacBook 屏：原样交给系统，系统自带的亮度提示照常显示
- 单按 Option + 亮度键依旧打开「显示器」设置

## 支持的显示器

亮度通过系统私有框架 DisplayServices 读写，控制中心的亮度滑条走的也是它。

- ✅ MacBook 自带屏
- ✅ Apple Studio Display、Pro Display XDR 等 Apple 显示器
- ❌ 走 DDC/CI 的第三方显示器：FocusBright 会把按键原样交给系统

在 macOS 27 上实测通过。

## 安装

1. 到 [Releases](https://github.com/Petterpx/FocusBright/releases/latest) 下载 dmg，打开后把 FocusBright 拖到「应用程序」。
2. 首次打开会被 Gatekeeper 拦下（本地签名，未经 Apple 公证）。右键点击应用选「打开」，或在终端执行：

   ```bash
   xattr -d com.apple.quarantine /Applications/FocusBright.app
   ```

3. 按提示在「系统设置 → 隐私与安全性 → 辅助功能」里打开 FocusBright。拦截亮度键需要这个权限，授权后几秒内自动生效，不用重启。

要求 macOS 15 或更新。

## 使用

打开后菜单栏出现太阳图标。之后照常按亮度键即可。

| 菜单项 | 说明 |
|---|---|
| 屏幕滑条 | 每块屏一个亮度滑条，标着「亮度键」的是现在按键会调的那块 |
| 亮度键调节 | 跟随焦点窗口所在屏幕（默认），或跟随鼠标所在屏幕 |
| 暂停接管亮度键 | 勾上后亮度键回到系统默认行为 |
| 开机启动 | 登录时自动运行 |
| 打开日志 | `~/Library/Logs/FocusBright/runtime.log`，只记录调了哪块屏、从多少到多少 |

焦点窗口的位置用 CGWindowList 读取，只读窗口边框，不读标题和内容，所以不需要屏幕录制权限。

## 构建与发布

```bash
swift test                                          # 跑测试
Scripts/build-app.sh && Scripts/make-dmg.sh         # 本地打包到 build/
.build/debug/FocusBright --probe                    # 打印屏幕、亮度和当前焦点判断，排查问题用
```

本地签名每次重新构建都会变，重新构建后要在「辅助功能」里把 FocusBright 删掉再重新授权。

发版：改 `Resources/Info.plist` 里的版本号并推到 main，然后在 GitHub 上用 `v<版本号>` 作 tag 发布 Release。
Actions 会自动测试、打 dmg、上传到这个 Release，并在说明末尾补上安装步骤。版本号以 tag 为准。

## License

[MIT](LICENSE)
