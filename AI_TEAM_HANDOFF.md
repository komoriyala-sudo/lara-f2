# Endorphin —— 单文件总交接（给多 AI 研发团队)

> **自包含**：不用再抓别的文档，这份就是全部。
> 仓库：https://github.com/komoriyala-sudo/lara-f2 （main，公开；raw 前缀
> `https://raw.githubusercontent.com/komoriyala-sudo/lara-f2/main/`）
> 目标机：**iPhone 17（`iPhone18,3`，A19）/ iOS 27.0.1（`24A446`）**
> 开发机：**黑苹果（2018 Intel）+ Xcode 26.3 (17C529) + Overtime 3.1.1（iOS SDK 27.3）+ Swift 6.4.4 工具链**

---

## 1. 当前状态（2026-12-29 深夜）

- 最后一次**成功编译并真机跑通**的是 commit `a567b9f` 之前那一版：
  arm64、19 MB、`CFBundleDisplayName = Endorphin`、bundle id `com.roooot.lara`；
  装到 iPhone 17 能启动、首页激活链跑通、`lara.log` 出现 `remote call initialized on SpringBoard`。
- **之后推的改动全部还没编译过**（见 §6 风险清单）：SavedConfig 回放、Prometheus overlay、
  TweakCore（deb 安装 + 注入）、watcher 守护进程、生命周期补丁（防划掉后台 panic）。
- 源码基线：fork 自 [Ping-2o/lara-f2](https://github.com/Ping-2o/lara-f2) v1.1.2（AGPL-3.0；含 Terminus GPL-3.0、
  worse_query GPL-3.0、Cyanide AGPL-3.0 代码）。仓库还有 `HANDOFF.md` / `NEXT_BUILD.md` / `FACET_PORT.md` /
  `GEMINI_HANDOFF.md` 为历史分档（内容与本文重叠，可忽略）。

## 2. App 结构与关键文件

7 个 tab（`lara/lara.swift`）：**首页 / Cyanide / 签名 / KRW / 文件 / Gestalt / 设置**。

自己写的文件：
- `lara/views/app/EndorphinHomeView.swift` — Dopamine 风大圆按钮、状态 chips（KRW/VFS/SBX/RC）、
  激活链 `mgr.run → vfsinit → sbxescape → rcinit(SpringBoard)`、**「应用已保存配置」**
  （`SavedConfigStore.apply` + `LiquidGlassStateStore.applySaved` + Fluidity）
- `lara/views/app/KRWView.swift` — exploit 控制、kread/kwrite 控制台、进程列表、工具入口（Decrypt/JIT/3App/Whitelist/VarClean/OTA/ScreenTime/HiddenIcons/Font）
- `lara/views/app/SignView.swift` — 仿 LCSign：导入 p12 + mobileprovision → 校验（走 `ZSignBridge.inspectCertificate`，zsign OpenSSL）
  → 选 IPA → 起名/改 Bundle ID → 调 `ZSignBridge.signIPA` → `Documents/Endorphin/Output/signed.ipa`
- `lara/views/app/FileManagerView.swift` — 文件/应用/清理 + 「下载 FilzaJailed27.ipa」（34306/FilzaJailed27 v3.8，下到
  `Documents/Endorphin/IPA/` 并自动设为签名页 IPA）
- `lara/views/app/TweakCoreView.swift` — deb 安装、已装包/已注册 tweak 列表（开关/卸载）、注入 SpringBoard、watcher 控制
- `lara/classes/ZSignBridge.{h,mm}` + `scripts/zsign_shim/zsign_shim.{h,cpp}` — zsign C ABI 封装（含 `zs_inspect_cert`）
- `lara/classes/wq/` — `worse_query.{h,m}`（forcequitOS 原版）、`WQAccessBridge.{h,mm}`（App Group → worse_query → hotd0g 回退）；
  `WQHotdog.{h,m}`、`file_access.{h,m}` 构建时从 Cyanide 复制
- `lara/classes/tc/TCInjector.{h,m}` — `r_alloc_str` + `r_dlsym_call(R_TIMEOUT,"dlopen",…)` 把 shim + tweak 注进 SpringBoard
- `lara/classes/watcher/EndorphinWatcher.swift` — `--tc-watcher` 脱离进程（`POSIX_SPAWN_SETSID`）：
  bootstrap 跑激活链 → TCP `127.0.0.1:47211` 文本协议 `PING/STATUS/LOGS/INSPECT <path>/INSTALL <path>/INJECT/SHUTDOWN`；
  `beginActivity` 保活；心跳 `<TCVirtualFS.root>/Runtime/watcher.heartbeat`；`ensureRunning()` 在 `dsready` 时拒绝 spawn
- `lara/views/tweaks/TweaksView.swift`（Cyanide）— 加了 TweakCore 入口
- 桥接头 `lara/lara-Bridging-Header.h` 加了 `classes/tc/{TCVirtualFS,TCDeb,TCInjector}.h`

**构建时从别的仓库复制进来（不在 git 里）**：`lara/classes/tc/TCVirtualFS.{h,m}`、`TCDeb.{h,m}`（Hvrizxn）、
`lara/classes/wq/WQHotdog.{h,m}`/`file_access.{h,m}`（Cyanide）、Prometheus 的 6 个文件（见 §3）。

## 3. 构建流水线 `scripts/build_ipa.sh`

- **`ARCH="${ARCH:-arm64}"`** —— 必须 arm64：开源 Swift 6.4.4 的 arm64e ptrauth 代码生成不完整 → 启动
  `EXC_ARM_PAC_FAIL`（`libobjc` 加载类元数据时 `autda` 失败）。arm64 机器码无 PAC，arm64e 设备可跑。
  （对照实验：开源 6.4.4+SDK27.3+arm64e 崩；+SDK26.2+arm64e 崩；Xcode 自带 Swift 6.2.4+SDK26.2+arm64e 正常；
  开源 6.4.4+SDK27.3+arm64 正常。别改回 arm64e，除非工具链修好；arm64 编时 `ptrauth_string_discriminator` 会变 0，
  `pac.m`/`rc.m` 的判别值已硬编码。）
- 拉依赖（全部 pin 了 SHA）：zsign `9299685`、OpenSSL(iphoneos 静态库) `6ae3de8`、Cyanide hotd0g `b068b61`
- **Prometheus overlay**（`PROM_SHA=9c975a3`，分支 `lara-f2-bundle`）：覆盖
  `lara/classes/SavedConfigStore.swift`、`lara/classes/fluidity/FluidityAnimationController.swift`、
  `lara/views/tweaks/fluidity/FluidityTweakView.swift`、`lara/views/tweaks/liquidglass/LiquidGlassStateStore.swift`、
  `lara/views/tweaks/liquidglass/LiquidGlassView.swift`、三语 `lara/{en,zh-Hans,zh-Hant}.lproj/Localizable.strings`（2370 条）
- **`scripts/patch_laramgr.py`**（构建时跑）：在 `laramgr.lara_overwritefile` 的 4 个成功返回点加
  `SavedConfigStore.shared.record(target:data:)`，然后调用 `patch_lifecycle.py`
- **`scripts/patch_lifecycle.py`**：
  1. `suspendForBackground()`：原来 Terminus/MTE 运行时会**保留 socket carrier**（为秒回前台）→ 改为**一律
     `ds_suspend_carrier()`**（否则切后台后被划掉 SIGKILL → 内核 `sbflush` panic，#94）
  2. `handleSceneBecameActive()` / `resumeAfterBackground()`：`ds_resume_carrier()` 失败（MTE carrier-only
     下打了就打不开）→ `ds_fini()` + 清 dsready/vfsready/sbxready/rcready/hasOffsets（回前台 = 未激活，点首页重跑）
  3. `run()` 开头：`if EndorphinWatcher.ping(0.15)` → 拒跑（防止 watcher 与主 App 同时跑两条激活链）
- **Hvrizxn overlay**（`HVR_SHA=5887bee`）：复制 `Hvrizxn/TweakCore/{TCVirtualFS,TCDeb}.{h,m}` → `lara/classes/tc/`；
  `Tweaks/TweakCore{PathShim,Compat,Hook}.m` → `.build/tc-shims/`；构建成功后用
  `clang -arch arm64e -dynamiclib -framework Foundation` 编译进 `lara.app/TweakCoreShims/*.dylib`
- Xcode≠27 时自动打 SDK 兼容补丁：删 `_Static_assert` 行、`HOST_VM_INFO64_COUNT → 0x68`、
  `vm_statistics64_data_t stats = {0}` → `uint32_t stats[0x68] = {0}`（`terminus_ane_read.m`/`terminus_bulk.m`）
- xcodebuild 参数在命令行：`-arch "$ARCH"`、`CODE_SIGNING_ALLOWED=NO`、`CODE_SIGN_ENTITLEMENTS=Config/lara.entitlements`、
  `HEADER_SEARCH_PATHS=$ROOT/lara $ROOT/lara/kexploit $VENDOR/zsign/include`、
  `LIBRARY_SEARCH_PATHS=…`、`OTHER_LDFLAGS="-framework IOKit -lcompression -lzsign -lssl -lcrypto -lz"`、
  `CLANG_CXX_LANGUAGE_STANDARD=c++17`、`GCC_ENABLE_CPP_EXCEPTIONS=YES`、`GCC_ENABLE_CPP_RTTI=YES`
- **失败时把 xcodebuild 日志拷成 `build/lara.ipa`**（调试通道）；成功时 `build/lara.ipa` 是 ~19–20MB 的 IPA
- 环境变量：`GITHUB_MIRROR=https://ghfast.top/https://github.com`（加速）、`SKIP_PROMETHEUS=1`、`SKIP_TWEAKCORE=1`
- 工程用 **PBXFileSystemSynchronizedRootGroup**：新 Swift 文件放进目录就自动编译（不用改 pbxproj）
- **不要用 Xcode GUI 直接 Run**（链接参数不在工程里）

## 4. 编译 + 安装步骤

```sh
xcodebuild -version                     # 期望 Xcode 26.3 (17C529)
xcodebuild -showsdks | grep iphoneos    # 期望 iphoneos27.3；没有 → 打开 Overtime 确认 Active 后重开终端
export https_proxy=http://127.0.0.1:7897 http_proxy=http://127.0.0.1:7897 all_proxy=socks5://127.0.0.1:7897

cd ~/lara-f2 && git pull
bash scripts/build_ipa.sh 2>&1 | tail -25
# 成功 → build/lara.ipa
# 失败 → grep -n "error:" build/lara.ipa | head -40
```
传手机/安装：
```sh
cd ~/lara-f2/build && python3 -m http.server 8000     # 查 IP：ipconfig getifaddr en0
# iPhone Safari: http://<MacIP>:8000/lara.ipa → LCSign 签名安装（或微信文件传输助手）
```
- 手机与 Mac 已 CoreDevice 无线配对：`xcrun devicectl device install app --device <udid> <x.app>`；
  证书在 iCloud Drive `Downloads/证书_00008150-001A2D460C85401C/`
- 先卸载旧版；关注 `TweakCoreShims/*.dylib` 是否被签名工具一起签（没签 → dlopen 返回 0）

## 5. 真机验证清单

1. 启动（arm64 没退化）→ 首页大按钮激活，KRW→VFS→SBX→RC 全绿
2. **激活后 → 切后台 → 多任务划掉 → 不应 panic**；重开 App 显示未激活 → 点大按钮重跑
3. Cyanide → TweakCore：导入 .deb → 检查 → 安装 → 注入 SpringBoard
4. TweakCore →「启动/检查 watcher 守护进程」→ 显示 pid + 状态；此时回首页点激活应提示“watcher 持有 KRW”
5. 首页「应用已保存配置」、Fluidity 壁纸缩放、三语 2370 条、文件页「下载 FilzaJailed27.ipa」
6. 签名页：校验证书（zsign OpenSSL）→ 签一个 IPA 产出 `signed.ipa`
7. Facet 移植（见 §8）

## 6. 尚未编译验证（接手先做）

1. `EndorphinHomeView` SavedConfig 回放按钮
2. Prometheus overlay：Fluidity `wallpaperZoom`、LiquidGlassStateStore、本地化 2370
3. `TweakCoreView` + `TCInjector`（依赖 build 时复制进 `lara/classes/tc/` 的 TCDeb/TCVirtualFS 头 —— **开 Xcode 前必须跑过 build**）
4. `TweakCoreShims/*.dylib` 的签名 + SpringBoard dlopen
5. `EndorphinWatcher`：`lara.init()` 里 `RunLoop.main.run()` 阻塞主线程；系统可能挂起/杀掉它（已加 `beginActivity`）
6. `patch_lifecycle.py` 三处替换（已在 efork2 的 laramgr 上本地用 py 验证：3 处命中、幂等）
7. 划掉后台不 panic 的验证

## 7. 已修复过的问题（别改回去）

- 启动 PAC 崩：见 §3 第 1 条（arm64 + 硬编码判别值）
- Swift 6.4 报 `conditional downcast to CoreFoundation type 'SecIdentity' will always succeed` → `as! SecIdentity`
- ObjC++ 调 C 函数 `worse_query/wq_hotdog_token/SecTask*` 缺 `extern "C"` → 链接 undefined symbols
- ObjC++ 里 `ProcessInfo` 应为 `NSProcessInfo`
- 删了 `UIDocumentPickerViewController` 的 Swift category + swizzle（当时误判为 PAC 崩原因，已删）
- `HOST_VM_INFO64` 常量在 Xcode 26 SDK 下不同（见 §3）
- 汉化：`zh-Hans.lproj/Localizable.strings` 原来一个中文弯引号导致 469 条被系统丢弃，已修；三语 2018 条（现被 Prometheus 2370 覆盖）
- 证书校验：`SecPKCS12Import` 对 PBES2/AES p12 返回 errSecDecode → 改走 zsign OpenSSL `zs_inspect_cert()`
- iPhone 17 / 24A446 的 RemoteCall 修复：移植 upstream PR #256 的 7 个文件 hunks（CHRemote、RemoteCall、vm、
  krw_bridge、libkrw、offsets_profile、utils）
- 后台划掉 panic：`patch_lifecycle.py`（见 §3）

## 8. 待办：Facet 功能移植（GPL-3.0-only，来源 https://github.com/huami1314/Facet）

**不能整包 vendor**：50+ Swift 文件/700KB，自带 AppModel、Hotd0gShim(AirBeep XPC)、PlistStore、ZIPFoundation、
`@main CardFaceApp`，且全局 `func L(_:)`、`ShareSheet`、`RemoteCall`、`SpringBoard`、`PlistDomain` 与我们的符号撞名。
要一个工具一批、在 Mac 上编译过再下一批。要加一个 **Cyanide → Facet hub 页**，两个 Section：**需要 KRW** / **hotd0g**。

**需要 KRW（Terminus ANE/socket）**：
- **缺 → 搬**：System Files & Fonts（`SystemFontTool`/`SystemFontPorter`、`DesktopMaterialTool`；我们只有简易 `FontPicker`+`SystemColor`）
- 重复，不搬：RemoteCall 那套（我们有 `RemoteView`）、Hidden SpringBoard plists（`HiddenSettingsView`）、KernelConsole/KRWFileSelfTest

**hotd0g / plist 类**：
- **缺 → 搬**：Wallet Card Face（`CardView` 是 PDF 卡不是 Wallet 卡面）、CarPlay Wallpaper、App Badges、
  Shortcuts & Control Center（App Intents）、ClockFont、DesktopMaterial、WeTypeSkin、CarIconTool/LockScreenTool/HomeOrganizerTool；
  StatusBar、SystemTweaks 只搬我们缺的项
- 重复，删/不搬：AirDrop 超时（`SystemTweaksCatalog` 已有）、Watch Pairing（`WatchPairingOverrideView`）、Liquid Glass、
  Passcode Theme、Custom App Icons、Camera switches、Call Recording Tones（`CallRecordingSoundView`）、SpringBoard respring、
  MobileGestalt、OTA、Screen Time、VarClean、3 App Bypass、Unblacklist、JIT、App Decrypt

**分批**：B-1（StatusBar 缺项 + BadgeTool/BadgeStore）→ B-2（WalletCardTool+CardStore、CarPlayWallpaperTool）→
B-3（ClockFontTool / DesktopMaterialTool / WeTypeSkinTool）→ A（SystemFontTool）→ Facet hub 页。

## 9. 坑 / 注意

- 别用 Xcode GUI Run；`ARCH` 别改回 arm64e
- 后台一律 suspend carrier 后：**切后台回来要重新点激活**（MTE carrier-only 打不开载体）
- 全局 `L()`/`LF()` 在 `lara/classes/Localization.swift`（Facet 代码里也有 `L(_:)`，搬时改名）
- `lara/classes/tc/TC*`、`lara/classes/wq/WQHotdog.*` 等是构建时复制进来的，不在 git
- `git` 代理已配 `http.proxy=http://127.0.0.1:7897`；代理端口 7897（Clash Verge）
- 定时任务：每天 12:00（Asia/Shanghai）自动推 `ENDORPHIN.md` 触发 GitHub Actions（macOS runner 容量常爆，多数失败）
- 许可：AGPL-3.0（lara-f2/lara）；GPL-3.0（Terminus、worse_query、Hvrizxn）、AGPL-3.0（Cyanide）、GPL-3.0-only（Facet）、
  MIT（zsign、OpenSSL、ZIPFoundation）。对外分发保持开源 + 署名。
