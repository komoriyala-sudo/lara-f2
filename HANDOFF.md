# Endorphin 交接文档（2026-12-29）

个人版 iOS 27 半越狱工具箱 —— 目标机 **iPhone 17（`iPhone18,3`）/ iOS 27.0.1（`24A446`）**。
仓库：<https://github.com/komoriyala-sudo/lara-f2>（fork 自 [Ping-2o/lara-f2](https://github.com/Ping-2o/lara-f2) v1.1.2，
AGPL-3.0；另含 Terminus GPL-3.0、worse_query GPL-3.0、Cyanide AGPL-3.0 的代码）。

## 当前状态（2026-12-29 晚）

**已实现并成功编译出 IPA**（19 MB，`CFBundleDisplayName = Endorphin`，bundle id `com.roooot.lara`）：

- 7 个 Tab：**首页 / Cyanide / 签名 / KRW / 文件 / Gestalt / 设置**
- **首页**（`lara/views/app/EndorphinHomeView.swift`）：Dopamine 风格大圆按钮 + 进度环 + 状态条（KRW/VFS/SBX/RC），
  一键链：ANE KRW → VFS → 沙盒逃逸 → RemoteCall
- **Cyanide**（`TweaksView.swift`，只是把标题改成 Cyanide）：lara 原有 tweak 列表
- **签名**（`lara/views/app/SignView.swift`）：导入自己的 p12 + mobileprovision（`SecPKCS12Import` 校验、取 Team ID）、
  选 IPA、改显示名/Bundle ID、移除 Watch 开关、**zsign 本地重签**（`ZSignBridge` → `scripts/zsign_shim/`），
  输出 `Documents/Endorphin/Output/signed.ipa`
- **KRW**（`lara/views/app/KRWView.swift`）：运行/取消 exploit、显示 kernel base/slide、Initialize VFS/Sandbox、
  RemoteCall 初始化/销毁、**kread/kwrite 控制台**、进程列表（`proclist`）、工具入口（App Decrypt、JIT、3 App Bypass、
  Unblacklist、VarClean、OTA、Screen Time、Show Hidden Icons、Font Overwrite）
- **文件**（`lara/views/app/FileManagerView.swift`，仿 WQ Files）：前往路径/收藏/最近/快捷位置、应用数据列表、
  缓存扫描清理；打开目录前通过 `WQAccessBridge` 申请沙盒扩展（worse_query → hotd0g 回退），
  然后复用 lara 的 `santanderdirview` / `santanderfileview` 浏览/编辑
- **Gestalt / 设置**：复用 lara 的 `GestaltView` / `SettingsView`
- **沙盒逃逸层**（`lara/classes/wq/`）：`worse_query.{h,m}`（forcequitOS 原版 GPL-3.0）、
  `WQAccessBridge.{h,mm}`（App Group 读取 → worse_query → hotd0g `wq_hotdog_token`）、
  `WQHotdog.{h,m}` / `file_access.{h,m}` 在 CI/脚本里从 Cyanide 源码拉取
- **构建脚本**（`scripts/build_ipa.sh`）：自动拉 zsign / OpenSSL(iOS 静态库) / Cyanide hotd0g 源码；
  检测到 Xcode 26 时自动打 Terminus `HOST_VM_INFO64` 兼容补丁；ldid 可选；
  `GITHUB_MIRROR=https://ghfast.top/https://github.com` 可选加速；失败时把 xcodebuild 日志写到 `build/lara.ipa`
- **Xcode 26 兼容修复已推送**：`SecIdentity` CF 转换、`extern "C"` 修饰（`worse_query` / `wq_hotdog_token` / `SecTask`）、
  ObjC++ 的 `NSProcessInfo`、删除 `UIDocumentPickerViewController` 的 Swift category
- **启动崩溃已定位并修复（见下）**：开源 Swift 6.4.4 工具链 arm64e ptrauth 代码生成不完整；
  构建改为 arm64

## 构建环境（这台黑苹果）

- **Xcode 26.3**（17C529）+ **Overtime 3.1.1**（`Xcode 26.3 + macOS SDK 27.3`，`xcodebuild -showsdks` 里有 `iphoneos27.3`）
- Swift 6.4.4 工具链（Overtime 装的 `~/Library/Developer/Toolchains/swift-6.4.4-RELEASE.xctoolchain`）
- git 代理已配：`http.proxy = http://127.0.0.1:7897`（Clash Verge 端口）
- 构建命令：

```sh
cd ~/lara-f2
git pull
bash scripts/build_ipa.sh 2>&1 | tail -20
```

- 成功：`build/lara.ipa`（19 MB 左右，**arm64**；`ARCH=arm64e` 仅用于工具链修好后的回归）
- 真机安装/启动验证（无需 USB）：手机与这台 Mac 已 CoreDevice 无线配对，可用
  `xcrun devicectl device install app --device <udid> <x.app>` /
  `xcrun devicectl device process launch --device <udid> <bundleid>`；
  签名证书在 iCloud Drive `Downloads/证书_00008150-001A2D460C85401C/`
- 失败：`build/lara.ipa` 是 xcodebuild 日志 → `grep -n "error:" build/lara.ipa | head -40`
- **不要用 Xcode GUI 直接 Run**：链接参数（`-lzsign -lssl -lcrypto -lz`、`HEADER_SEARCH_PATHS` 加 `Vendor/zsign/include`、
  C++17/exceptions 等）是 `build_ipa.sh` 通过 xcodebuild 命令行覆盖传的，工程文件里没有

## 安装

- 把 `build/lara.ipa` 传到手机（LCSign / 微信文件传输助手 / 局域网 `python3 -m http.server 8000`）
- LCSign：导入 p12 + mobileprovision → 选 IPA → 签名 → 安装（或 AltStore/SideStore）
- 注意：**worse_query 需要描述文件里带 App Group**；没有时回退 hotd0g 或依赖 KRW 的 VFS/SBX

## 启动崩溃：根因与修复（2026-12-29 晚，已验证）

- 之前怀疑的 Swift category（`UIDocumentPickerViewController`）**不是根因**；删掉后仍 `EXC_ARM_PAC_FAIL`。
- 真实根因：构建用的是 Overtime 安装的**开源 Swift 6.4.4 工具链**
  （`~/Library/Developer/Toolchains/swift-6.4.4-RELEASE.xctoolchain`），
  它的 arm64e 指针认证代码生成不完整（对应 swiftlang/swift PR #93528，尚未合入）：
  设备系统运行时（libobjc `readClass` / libswiftCore `swift_getSingletonMetadata`）
  用 `autda` 校验类/类型元数据指针，而开源编译器生成的代码没有签名 → 启动即 PAC 失败。
  崩溃报告里 Faulting 地址 `0xdac11a30` 只是 `autda x16, x17` 的指令编码，不是数据地址。
- 最小 UIKit App 对照实验（真机 iPhone 17 / iOS 27.0.1）：
  - 开源 Swift 6.4.4 + SDK 27.3 + arm64e：启动崩
  - 开源 Swift 6.4.4 + SDK 26.2 + arm64e：启动崩
  - Xcode 自带 Swift 6.2.4 + SDK 26.2 + arm64e：正常
  - 开源 Swift 6.4.4 + SDK 27.3 + **arm64**：正常
- 修复（已提交）：`scripts/build_ipa.sh` 默认构建 **arm64**（`ARCH="${ARCH:-arm64}"`）。
  arm64 机器码不生成 PAC 指令，arm64e 设备可直接运行，且继续用 SDK 27.3。
  同时把 `pac.m` / `rc.m` 里依赖编译期 ptrauth 宏的地方改成硬编码判别值
  （arm64 编译时 `ptrauth_string_discriminator` 会变成 0）。
- 验证：新 `build/lara.ipa`（arm64，19.3 MB）用 iCloud 里的 p12 + 描述文件经 zsign 重签，
  通过 `xcrun devicectl`（手机与这台 Mac 已 CoreDevice 无线配对）安装到 iPhone 17，
  launch 后进程持续存活、无新崩溃日志。
- **不要**在没有修好的工具链上切回 `ARCH=arm64e`；等开源 Swift 合入 ptrauth 修复
  （或换用 Apple 自带 Swift 工具链）后再考虑。
- 以下功能项仍待真机上逐项点验：首页激活链（ANE KRW → VFS → SBX → RemoteCall）、
  KRW 页 kread/kwrite、Cyanide tweaks、文件页（WQAccessBridge）、Gestalt、
  签名页 zsign 重签产出 `signed.ipa`、去掉 swizzle 后的 `.fileImporter` 选 p12/描述文件/IPA。

## 待办 / 后续方向

1. 验证删除 category 后能启动；跑通「首页 → 激活 → VFS/SBX/RemoteCall」
2. Gestalt 页接入 WQ 授权（当前 Gestalt 写 plist 依赖 `mgr.sbxready`，即需要 KRW + Initialize System）
3. 验证签名页 zsign 链路（选 IPA → 签 → 产出 `signed.ipa`），确认 `SecPKCS12Import` 在真机可用
4. 去掉 picker swizzle 后，确认 `.fileImporter` 选 p12/mobileprovision/IPA 能用（不能就改回 ObjC swizzle）
5. 可按需加：应用图标 / 启动图 / App 名称（改 `lara/Info.plist` 与 `src/assets.xcassets`）
6. 清理无用入口（原 lara 文件管理 tab 隐藏等）

## 关键文件地图

```
lara/lara.swift                      入口，7 个 tab
lara/Info.plist                      Endorphin 显示名 + URL scheme
lara/views/app/EndorphinHomeView.swift
lara/views/app/KRWView.swift
lara/views/app/SignView.swift
lara/views/app/FileManagerView.swift
lara/classes/ZSignBridge.{h,mm}      zsign 桥
lara/classes/wq/WQAccessBridge.{h,mm} worse_query/hotd0g 桥
lara/classes/wq/worse_query.{h,m}     worse_query 实现（GPL-3.0）
scripts/build_ipa.sh                  构建脚本（zsign/OpenSSL/Cyanide 拉取 + 编译 + 打包）
scripts/zsign_shim/zsign_shim.{h,cpp} zsign C 封装
```

## 许可

AGPL-3.0（fork 自 lara-f2 / lara）；含 GPL-3.0（Terminus、worse_query）与 AGPL-3.0（Cyanide）代码。
自用不分发无妨；对外分发需保持开源并保留上游署名。


## 2026-12-29 晚：汉化、证书校验、RemoteCall for iPhone 17（PR #256 移植）

### 汉化
- `zh-Hans.lproj/Localizable.strings` 原第 307 行把引号写成了中文弯引号（`“Go back to the homepage…”`），
  解析到该行后整段（G–Z 开头约 469 条）全部被系统丢弃，这是“大部分界面还是英文”的主要原因；已改为合法引号。
- 三语表统一补齐到 2018 条：`zh-Hans`（简体译文）、`en`（英文原文）、`zh-Hant`（OpenCC s2t 转换）。
  新增条目覆盖 Endorphin 页面、Cyanide tools/status/home、System/Camera/Animation 调整目录、Daemon 管理、
  Hidden Settings、Credits、设置页等；并补齐 30 条格式串（`%lld`/`%@`/`%d`）。
- 目录型数据（`PreferenceTweak.title/detail/note`、`entry.group`、`intro`、`navigationTitle`、`footerText`、
  `model.status`、`HiddenPrefToggle.title`、`DaemonGroup.title/summary`）显示处已包 `L()`，否则 `Text(String)`
  不会查 Localizable 表。
- 尚未覆盖：由变量/状态机的英文日志型提示（`Text(var)` 且未包 `L()`）与部分插值文案（已处理常见 `%lld`/`%@` 格式）。
  后续看到漏网的英文，优先在源码处补 `L()` 并往三语表加条目。

### 证书校验（sign 页“校验证书”）
- 现象：导入 p12 和 mobileprovision、密码正确，但“校验证书”显示解析失败。
- 根因：`SecPKCS12Import` 对 OpenSSL 3 生成的 PBES2/AES p12 返回 `errSecDecode (-26275)`；同一文件用 OpenSSL 解析正常。
- 修复：新增 `zs_inspect_cert()`（`scripts/zsign_shim/zsign_shim.cpp`，走 zsign 自带 OpenSSL 的 `ZSignAsset::Init`），
  `ZSignBridge.inspectCertificate` 暴露给 Swift，`SignView.verifyCertificate()` 改为调用它，从 p12 + mobileprovision
  读出 CN / Team ID / App ID；现在“校验证书”会先要求导入 mobileprovision。
- 需要重签/重装后生效：已随本次 arm64 构建编入。

### PR #256 移植（upstream `Ping-2o/lara-f2#256`，原 PR 基于 `terminus-only` v2.0.4）
- 目的：修复 iPhone 17（iPhone18,3）/ 24A446 上 RemoteCall 初始化失败（“RemoteCall 未就绪”）。
- 已移植 7 个文件的 hunks：`CHRemote.m`（r_alloc_str 写入失败不再使用垃圾指针）、
  `TaskRop/RemoteCall.m`（wide-VA canonical 指针、`rc_self_thread_by_port`、退出进程检测、spill 全栈扫描、
  `rc_same_ptr` 比较、wide-VA expectPort 放宽）、`TaskRop/vm.m`（vmmapfindentry 去 tag）、
  `krw_bridge.m`（42-bit SMR 解码）、`libkrw.m`（aperture/mapping 指针、PTOV 64 位 pages、socket setup 兼容）、
  `offsets_profile.m`、`utils.m`（Terminus proc 回退链：proc_listpids、sysctl、内核 p_list/p_name 遍历、pid hash 回退）。
- 跳过 2 个 v2 专属文件（我们树中无同名 socket/util 实现）：`terminus_core_socket.m`、`terminus_core_util.m`；
  其等价逻辑已在 `libkrw.m` 的 aperture 补丁与现有 `KRWIsCanonicalKernelAddress` 中覆盖。
- 需要适配的点：`utils.m` 里的 `gTerminusProfile.*` 改为本树字段（`lara_profile_ready()`；pid hash 偏移沿用
  本树 `utils_proc_by_pid_hash` 的 `linkOff=0xa0`、`pidOff=0x60`；descriptor 用 `gCarrierOffsets.socket_pid_hash_descriptor`）。
- 验证：arm64 构建通过、安装、启动存活；真机点首页激活链后 `lara.log` 出现
  `initializing remote call on SpringBoard...` → `remote call initialized on SpringBoard`，
  界面显示“全部就绪”。证书“校验证书”走 zsign OpenSSL 正常，汉化生效。

