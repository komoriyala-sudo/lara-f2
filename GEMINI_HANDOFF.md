# GEMINI 交接文档 —— Endorphin（2026-12-29 深夜）

> 项目：**Endorphin**，个人版 iOS 27 半越狱工具箱（fork 自 [Ping-2o/lara-f2](https://github.com/Ping-2o/lara-f2)）
> 仓库：<https://github.com/komoriyala-sudo/lara-f2>（main）
> 目标机：**iPhone 17（`iPhone18,3`，A19）/ iOS 27.0.1（`24A446`）**
> 开发机：**黑苹果（2018 Intel）+ Xcode 26.3 (17C529) + Overtime 3.1.1（挂 iOS SDK 27.3）+ Swift 6.4.4 工具链**
> 当前**最后一次成功编译**：`a567b9f` 之前的版本（arm64，19 MB，用 LCSign 重签后装上能启动、首页激活链跑通、
> RemoteCall 在 SpringBoard 就绪）。**之后推的改动（TweakCore / watcher / 生命周期补丁 / Prometheus overlay 等）都还没编译过**。

## 1. 已有文档

| 文件 | 内容 |
| --- | --- |
| `HANDOFF.md` | 早期交接（状态/构建环境/arm64 根因/PR#256/汉化/证书校验） |
| `NEXT_BUILD.md` | 次日黑苹果编译 + 真机验证步骤（照着做） |
| `FACET_PORT.md` | Facet 功能分类（需要 KRW / hotd0g）+ 去重清单 + 分批计划 |
| `ENDORPHIN.md` | 触发 CI 用的说明（可忽略） |

## 2. 仓库结构与关键改动

App 7 个 tab（`lara/lara.swift`）：首页 / Cyanide / 签名 / KRW / 文件 / Gestalt / 设置。

我们自己写的文件：
- `lara/views/app/EndorphinHomeView.swift` — Dopamine 风大圆按钮、状态 chips、激活链（mgr.run → vfsinit → sbxescape → rcinit）、
  「应用已保存配置」按钮（SavedConfigStore + LiquidGlassStateStore + Fluidity）
- `lara/views/app/KRWView.swift` — kread/kwrite 控制台、进程列表、工具入口
- `lara/views/app/SignView.swift` — LCSign 风签名页（p12 + mobileprovision → `ZSignBridge.signIPA` → signed.ipa）；
  证书校验走 `ZSignBridge.inspectCertificate`（zsign OpenSSL，绕开 SecPKCS12Import 的 PBES2 失败）
- `lara/views/app/FileManagerView.swift` — 文件/应用/清理 + 「下载 FilzaJailed27.ipa」(v3.8)
- `lara/views/app/TweakCoreView.swift` — deb 安装 / tweak 列表 / 注入 SpringBoard / watcher 控制
- `lara/classes/ZSignBridge.{h,mm}`、`scripts/zsign_shim/zsign_shim.{h,cpp}`
- `lara/classes/wq/` — `worse_query.{h,m}`（GPL-3.0）、`WQAccessBridge.{h,mm}`（worse_query → hotd0g 回退）
- `lara/classes/tc/TCInjector.{h,m}` — 用 `r_alloc_str` + `r_dlsym_call("dlopen")` 把 shim + tweak 注入 SpringBoard
- `lara/classes/watcher/EndorphinWatcher.swift` — `--tc-watcher` 脱离进程：bootstrap 激活链 + TCP 127.0.0.1:47211
  协议（PING/STATUS/LOGS/INSPECT/INSTALL/INJECT/SHUTDOWN）+ 心跳文件 `<root>/Runtime/watcher.heartbeat` +
  `beginActivity` 保活；`ensureRunning()` 会拒绝在主 App `dsready` 时 spawn
- `lara/views/app/TweakCoreView.swift`（见上）、`lara/views/tweaks/TweaksView.swift` 加了 TweakCore 入口

构建脚本 `scripts/build_ipa.sh`（重点）：
- `ARCH="${ARCH:-arm64}"`（**必须 arm64**：开源 Swift 6.4.4 的 arm64e ptrauth 代码生成不完整 → 启动
  `EXC_ARM_PAC_FAIL`；apple 官方 Swift 6.2.4 + arm64e 正常，但 SDK 27.3 要 Swift 6.4）
- 拉 zsign（pin `9299685`）+ OpenSSL（`6ae3de8`）+ Cyanide hotd0g（`b068b61`）
- **Prometheus overlay**（`PROM_SHA=9c975a3`，分支 `lara-f2-bundle`）：`SavedConfigStore.swift`、`FluidityAnimationController.swift`、
  `FluidityTweakView.swift`、`LiquidGlassStateStore.swift`、`LiquidGlassView.swift`、三语 `Localizable.strings`(2370 条)
- **`scripts/patch_laramgr.py`**：给 `laramgr.lara_overwritefile` 4 处成功返回插 `SavedConfigStore.shared.record(...)`；
  并调用 `patch_lifecycle.py`
- **`scripts/patch_lifecycle.py`**：① `suspendForBackground` 一律 `ds_suspend_carrier()`（修“划掉后台 panic”）；
  ② resume 失败 → `ds_fini()` + 清 dsready/vfsready/sbxready/rcready（回前台后点大按钮重跑）；
  ③ `run()` 开头若 `EndorphinWatcher.ping(0.15)` 成功则拒绝（防双激活链）
- **Hvrizxn overlay**（`HVR_SHA=5887bee`）：`TCVirtualFS.{h,m}`、`TCDeb.{h,m}` → `lara/classes/tc/`；
  `TweakCorePathShim.m`/`TweakCoreCompat.m`/`TweakCoreHook.m` → `.build/tc-shims/` → 构建后用
  `clang -arch arm64e -dynamiclib` 编进 `lara.app/TweakCoreShims/`
- Xcode 26 兼容：sed 掉 `_Static_assert`、`HOST_VM_INFO64_COUNT→0x68`、`vm_statistics64_data_t stats→uint32_t stats[0x68]`
- 失败时把 xcodebuild 日志写到 `build/lara.ipa`（调试通道）
- 环境变量：`GITHUB_MIRROR`（镜像）、`SKIP_PROMETHEUS=1`、`SKIP_TWEAKCORE=1`

## 3. 构建 / 安装（详细见 `NEXT_BUILD.md`）

```sh
export https_proxy=http://127.0.0.1:7897 http_proxy=http://127.0.0.1:7897 all_proxy=socks5://127.0.0.1:7897
cd ~/lara-f2 && git pull && bash scripts/build_ipa.sh 2>&1 | tail -25
# 成功 → build/lara.ipa ；失败 → grep -n "error:" build/lara.ipa | head -40
```
传手机：`cd build && python3 -m http.server 8000`，iPhone Safari 下 `http://<MacIP>:8000/lara.ipa`，LCSign 签名安装。
手机与 Mac 已 CoreDevice 无线配对，可 `xcrun devicectl device install app --device <udid> <x.app>`；
证书在 iCloud Drive `Downloads/证书_00008150-001A2D460C85401C/`。

## 4. 尚未编译验证的改动（接手后第一件事）

1. `EndorphinHomeView` 的 SavedConfig 回放按钮
2. Prometheus overlay 的 Fluidity `wallpaperZoom`、LiquidGlassStateStore、本地化 2370
3. `TweakCoreView` + `TCInjector`（依赖 `TCDeb/TCVirtualFS` 头在构建时被复制进 `lara/classes/tc/` —— 开 Xcode 前必须先跑过 build）
4. `TweakCoreShims/*.dylib` 是否能被 LCSign 一并签名并被 SpringBoard dlopen
5. `EndorphinWatcher`（`--tc-watcher` 在 `lara.init()` 里 `RunLoop.main.run()` 阻塞主线程；可能被系统挂起/杀）
6. `patch_lifecycle.py` 的三处替换（本地已用 python 在 efork2 的 laramgr 上验证过命中 + 幂等）
7. 划掉后台不再 panic 的验证（激活 → 切后台 → 划掉）

## 5. 下一步（按 `FACET_PORT.md`）

- B-1：StatusBar 缺项 + Badge；B-2：WalletCard、CarPlayWallpaper；B-3：ClockFont/DesktopMaterial/WeTypeSkin；
  A：SystemFontTool；最后做 Cyanide → Facet hub 页（两个 Section：需要 KRW / hotd0g，重复项不放）
- Facet 代码是 50+ 文件、700KB、GPL-3.0-only，自带 `L()`（与我们重名）、ShareSheet、RemoteCall、SpringBoard、PlistDomain、
  Hotd0gShim（AirBeep XPC）；**不能整包 vendor**，要一个工具一批、在 Mac 编译过再下一批。

## 6. 坑 / 注意事项

- 别用 Xcode GUI 直接 Run：链接参数（`-lzsign -lssl -lcrypto -lz`、HEADER_SEARCH_PATHS 等）都在 build 脚本命令行里。
- arm64 编译时 `ptrauth_string_discriminator` 会变 0；`pac.m`/`rc.m` 里的判别值已硬编码，别再改回宏。
- 不开源 Swift 工具链修好 ptrauth 前，**不要** `ARCH=arm64e`。
- `L()`/`LF()` 是全局函数（`lara/classes/Localization.swift`），Facet 代码里也有同名 `L(_:)`，搬 Facet 时注意冲突。
- 后台一律 suspend carrier 之后：切后台回来要重新点激活（MTE carrier-only 模式载体关了打不开）。
- 本地 `lara/classes/tc/TCVirtualFS.*`、`TCDeb.*` 与 `lara/classes/wq/WQHotdog.*` 等都是**构建时从别的仓库复制进来**的，
  不在 git 里（gitignore 里没写但也没有提交）——别以为丢了。
- 项目用 PBXFileSystemSynchronizedRootGroup，新 Swift 文件放对目录会自动编译。
- 许可：AGPL-3.0 + GPL-3.0（worse_query/Terminus/Cyanide/Hvrizxn/Facet）。
- 定时任务：每天 12:00（Asia/Shanghai）自动推 `ENDORPHIN.md` 触发 GitHub Actions 构建（macOS runner 容量紧张，经常失败）。
