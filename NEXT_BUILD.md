# 明天黑苹果编译/验证步骤（2026-12-30）

## 0. 环境确认

```sh
xcodebuild -version                     # 期望 Xcode 26.3 (17C529)
xcodebuild -showsdks | grep iphoneos    # 期望 iphoneos27.3
```
如果没看到 iphoneos27.3 → 打开 **Overtime**，确认 `Xcode 26.3 + macOS SDK 27.3` 开关是 Active，再重开终端。

代理（git 里已存 <local-proxy-port>，终端里补环境变量）：

```sh
export https_proxy=http://127.0.0.1:<local-proxy-port> http_proxy=http://127.0.0.1:<local-proxy-port> all_proxy=socks5://127.0.0.1:<local-proxy-port>
```

## 1. 同步 + 构建

```sh
cd ~/lara-f2
git pull
bash scripts/build_ipa.sh 2>&1 | tail -25
```

- 脚本会自动拉：zsign、OpenSSL、Cyanide(hotd0g)、Prometheus（Fluidity 壁纸缩放/SavedConfig/LiquidGlass 状态/本地化 2370）、
  Hvrizxn（TCVirtualFS/TCDeb + 3 个 shim）；
- 自动打补丁：`scripts/patch_laramgr.py`（SavedConfig record）+ `scripts/patch_lifecycle.py`
  （后台一律 `ds_suspend_carrier()`、resume 失败则 `ds_fini()` 复位、watcher 占用时 `run()` 拒绝）；
- 慢/拉不动时加镜像：`GITHUB_MIRROR=https://ghfast.top/https://github.com bash scripts/build_ipa.sh`；
- 跳过某些覆盖：`SKIP_PROMETHEUS=1` / `SKIP_TWEAKCORE=1`。

成功：`build/lara.ipa`（arm64，约 19–20 MB）
失败：`grep -n "error:" build/lara.ipa | head -40`（失败时这个文件就是 xcodebuild 日志）

## 2. 传到手机 + 签名安装

```sh
cd ~/lara-f2/build && python3 -m http.server 8000   # 查 IP: ipconfig getifaddr en0
```
iPhone Safari 打开 `http://<MacIP>:8000/lara.ipa` 下载 → LCSign 签名安装（或微信文件传输助手传）。
旧版本先卸载。注意这次包里多了 `TweakCoreShims/*.dylib`（3 个 shim）——若签名工具没把它们一起签，
后面 TweakCore 的 dlopen 会返回 0，再告诉我。

## 3. 真机验证清单

1. **启动**：App 能打开（arm64 构建，验证 ptrauth 修复没退化）。
2. **激活**：首页大按钮 → KRW → VFS → SBX → RemoteCall，状态条全绿 / 「全部就绪」。
3. **闪屏修复**：激活后 → 划到后台 → 从多任务划掉 → **不应 panic**；
   重新打开 App → 应显示未激活 → 点大按钮重跑激活链。
4. **TweakCore**（Cyanide 页 → TweakCore）：导入 `.deb` → 检查 → 安装 → 注入 SpringBoard。
5. **watcher**：TweakCore → 「启动/检查 watcher 守护进程」→ 应显示 pid + 状态；
   此时回首页点激活，应提示「watcher 正在持有 KRW，不用重复激活」。
6. **Facet 相关**：`FACET_PORT.md` 里列了要搬/不搬的清单，明天从 B-1（StatusBar 缺项 + Badge）开始。
7. 其他：首页「应用已保存配置」、Fluidity 壁纸缩放、三语 2370 条、文件页「下载 FilzaJailed27.ipa」。

## 4. 出问题发什么

- 构建失败：`grep -n "error:" build/lara.ipa | head -40`
- 崩溃：设置 → 隐私与安全性 → 分析与改进 → 分析数据 → 最新 `lara-*.ips`
- 行为异常：截图 / 页面提示文字 / `lara.log` 里的 `[lifecycle]` 行。

> 备注：每天 12:00 的定时任务仍会尝试触发 GitHub Actions 构建（runner capacity 恢复时能出 nightly/lara.ipa），
> 与本地构建互不影响。
