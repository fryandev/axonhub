# AxonHub 鸿蒙版（AxonHub Harmony）

AxonHub 在鸿蒙 PC / 平板（OpenHarmony arm64）上的原生应用壳：ArkTS UI 内置 ArkWeb 加载管理台，Go 后端编译为 `libaxonhub_core.so`（c-shared）通过 NAPI 加载，同进程内监听 `127.0.0.1:8090`。

- 包名：`com.axonhub.hmos`，应用名：`AxonHub`
- 管理台入口：`http://127.0.0.1:8090/channels`（应用内直接显示，无需外部浏览器）

## 核心行为

- **关窗保活**：点右上角 × 触发 `UIAbility.onPrepareToTerminate`（需权限 `ohos.permission.PREPARE_APP_TERMINATE`，normal 级自动授予），取消终止并最小化窗口。主进程与 Go 网关持续运行，8090 不断。注意不可同时注册 `windowStage.on('windowStageClose')`（会覆盖前者）。
- **后台长时任务**：`KEEP_BACKGROUND_RUNNING` + `backgroundModes: ["taskKeeping"]` + `startBackgroundRunning`。
- **状态栏托盘**：`statusBarManager.addToStatusBar` + `StatusBarViewExtensionAbility`（`type: statusBarView`）。
  - 左键托盘图标：弹出小卡片，点「打开管理台」重新拉起主窗口。
  - 右键托盘图标：菜单「显示主窗口」或「退出服务并停止网关」（后者通过 `notifyOnly` + `statusBarManager.on('rightMenuClick', ...)` 回调真正终止进程并停止网关）。
- **跨渠道模型路由**：复用 fork 仓的补丁（火山网关 Bearer 认证、超大图片压缩、reasoning 去重、思考 token 兜底）。
- **配置库导入**：支持 `aa start -a EntryAbility -b com.axonhub.hmos --ps importUrl http://127.0.0.1:18095` 在首次启动时下载 SQLite 库替换本地 `axonhub.db`（原库自动备份 `.bak-时间戳`）。

## 构建步骤

### 1. 编译 Go 内核 `libaxonhub_core.so`（体积约 186 MB，不入库）

Go 源码与 HAP 壳源码都在本仓库的同一分支下：Go 入口为 `cmd/axonhub-hmos/main.go`，HAP 壳工程位于 `harmonyos/` 子目录。

需要 OpenHarmony Go fork 工具链 `go1.27.5-hmos`（提供 TLSDESC 支持，避免 musl dlopen 报 initial-exec TLS）：

```bash
# 在仓库根目录执行：
export PATH=$HOME/go/bin:$PATH
NDK=/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/native/llvm/bin
GOTOOLCHAIN=local CGO_ENABLED=1 GOOS=openharmony GOARCH=arm64 \
  CC=$NDK/aarch64-unknown-linux-ohos-clang CXX=$NDK/aarch64-unknown-linux-ohos-clang++ \
  CGO_CFLAGS="-ftls-model=global-dynamic" \
  go1.27.5-hmos build -ldflags "-s -w" -buildmode=c-shared -o /tmp/axonhub_ohos.so ./cmd/axonhub-hmos

mkdir -p harmonyos/entry/libs/arm64-v8a
cp /tmp/axonhub_ohos.so harmonyos/entry/libs/arm64-v8a/libaxonhub_core.so
```

### 2. 配置签名并打包 HAP

`build-profile.json5` 中的 `signingConfigs` 未提交（含本机证书路径和加密密码）。请用 DevEco Studio 打开本工程，在「项目结构 → 签名配置」中勾选自动生成签名，或用你自己的证书填写 `signingConfigs`。

注意：重新生成签名后若不想把证书密码推到远端，请只暂存脱敏后的 `build-profile.json5`。

打包命令：

```bash
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
export PATH=/Applications/DevEco-Studio.app/Contents/tools/node/bin:/Applications/DevEco-Studio.app/Contents/tools/ohpm/bin:/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin:$PATH
ohpm install
hvigorw --mode module -p product=default assembleHap --analyze=normal --parallel --incremental --no-daemon
# 产物：entry/build/default/outputs/default/entry-default-signed.hap
```

### 3. 安装与启动

```bash
hdc -t <设备序列号> install -r entry/build/default/outputs/default/entry-default-signed.hap
hdc -t <设备序列号> shell "aa start -a EntryAbility -b com.axonhub.hmos"
```

如需开机自启，请在系统设置「应用启动管理」中手动为 AxonHub（`com.axonhub.hmos`）开启。
