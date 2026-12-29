# Facet 功能移植清单（分类 + 去重）

来源：<https://github.com/huami1314/Facet>（GPL-3.0-only，huamidev），同样基于 hotd0g + Terminus 栈。
目标：把 **Endorphin 还没有的** Facet 工具搬进来，并按「需要 KRW」/「hotd0g / plist」分成两类展示。

## 为什么不能整包合并

- Facet 是 50+ 个 Swift 文件（约 700 KB 源码）的独立 App：自带 `AppModel`、`Hotd0g`（AirBeep XPC shim
  `Hotd0gShim.{h,m}`）、`PlistStore`、`ZIPFoundation` vendored、独立 `@main CardFaceApp`、独立 lproj；
- 命名冲突：全局 `func L(_:)`、`ShareSheet`、`RemoteCall`、`SpringBoard`、`PlistDomain` 等与我们重名；
- 直接整体 vendor 会在编译期炸一片，只能**按工具分批搬**（每批文件 → 加进 lara target → 在 Mac 上过编译）。

## A 类：需要 KRW（Terminus ANE / socket carrier）

| Facet 工具 | 我们现有的 | 处理 |
| --- | --- | --- |
| System Files & Fonts（系统字体替换、系统文件读写、物料预设） | `FontPicker`（简易 Font Overwrite）+ `SystemColor` | **缺 → 搬**（Facet 的 `SystemFontTool` / `DesktopMaterialTool` 更全） |
| RemoteCall（socket-only SpringBoard：状态栏时间格式、隐藏图标标签、dock 列、home grid、倒置、HUD 等） | `RemoteView`（RemoteCall Customizer） | 重复 → 不搬 |
| Hidden SpringBoard plists | `HiddenSettingsView` | 重复 → 不搬 |
| KernelConsole / KRWFileSelfTest | KRW 页的 kread/kwrite 控制台 + exploit 自检 | 重复 → 不搬 |

## B 类：hotd0g / plist（不需要 KRW）

| Facet 工具 | 我们现有的 | 处理 |
| --- | --- | --- |
| Wallet Card Face（卡面/批量/备份） | `CardView`（是 PDF 卡片，不是 Wallet 卡面） | **缺 → 搬** |
| CarPlay Wallpaper（`.cpbitmap` 深浅色） | 只有 `CarPlayWithoutSiriView` | **缺 → 搬** |
| App Badges（改角标数字/文本、清全部） | 无 | **缺 → 搬** |
| Shortcuts & Control Center（App Intents / iOS 18+ 控制中心组件） | 无 | **缺 → 搬** |
| ClockFont（时钟字体）/ DesktopMaterial（材质调色）/ WeTypeSkin（微信输入法皮肤） | 无 | **缺 → 搬** |
| CarIconTool / LockScreenTool / HomeOrganizerTool | 只有零散锁屏/桌面 tweak | **按缺的项搬** |
| Status Bar（运营商/网络类型/电量%/隐藏图标） | `StatBarView` + `HiddenSettingsView` 部分覆盖 | 先对比，只搬我们缺的项 |
| System Tweaks（显示秒 / build 版本 / 冻结时钟 / Metal HUD / accessory 开发者模式） | `SystemTweaksView` / `FeatureFlagsView` 部分覆盖 | 只搬缺的项 |
| AirDrop 超时 | `SystemTweaksCatalog` 已有 “Keep AirDrop on Everyone” | 重复 → 不搬 |
| Watch Pairing | `WatchPairingOverrideView` | 重复 → 不搬 |
| Liquid Glass | `LiquidGlassView` | 重复 → 不搬 |
| Passcode Theme | `PasscodeView` | 重复 → 不搬 |
| Custom App Icons | `IconThemeManager` + TweakLoader（IconShapes/IconBounce/Snow） | 重复 → 不搬 |
| Camera switches | `CameraTweaksView` | 重复 → 不搬 |
| Call Recording Tones | `CallRecordingSoundView` | 重复 → 不搬 |
| Refresh SpringBoard | `mgr.respring()` | 重复 → 不搬 |
| MobileGestalt | `GestaltView` | 重复 → 不搬 |
| OTA / Screen Time / VarClean / 3 App Bypass / Unblacklist / JIT / App Decrypt | 都有 | 重复 → 不搬 |

## 分批（每批都在 Mac 上编译验证后再下一批）

1. **B 批 1**：AirDrop 已删；先搬最独立的 `StatusBarTool`（对比后取缺项）+ `BadgeTool`/`BadgeStore`。
2. **B 批 2**：`WalletCardTool`+`CardStore`、`CarPlayWallpaperTool`+store。
3. **B 批 3**：`ClockFontTool` / `DesktopMaterialTool` / `WeTypeSkinTool`。
4. **A 批**：`SystemFontTool`+`SystemFontPorter`、`DesktopMaterialTool`。
5. 新 UI：Cyanide → **Facet** hub 页，两个 Section：**需要 KRW** / **hotd0g**；重复项一律不放。

## 许可注意

Facet 是 GPL-3.0-only；GPLv3 与 AGPLv3 兼容（组合作品按 AGPL-3.0 处理）。搬运的每个文件保留
`SPDX-License-Identifier: GPL-3.0-only` 头与 huamidev 署名。
