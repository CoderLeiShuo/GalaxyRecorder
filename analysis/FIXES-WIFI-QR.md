# 修正：扫码连接车机热点失败（0.8.5）

## 现象

手机端「扫码连接」扫描车机热点二维码后无法连上热点，常见表现是提示连接未完成，
或者停留在「请在系统设置中连接此加密类型的热点」。系统设置里手动连接同一个热点
通常正常。

## 原因

对照原 APP 0.8.6（`com.galaxy.dvrtransfer`）反汇编，原版扫码链路是：

- `WifiQr.parse(String)`：解析 `WIFI:` 二维码，得到 `ssid`、`password`、`type`、`hidden` 四个字段。
  允许的 `type` 为 `WPA`、`WPA2`、`WPA3`、`SAE`、`NOPASS`；`H:true` 表示隐藏热点。
- `NetworkSession.join(WifiQr, Listener)`：Android 10 及以上使用 `WifiNetworkSpecifier`，
  调用 `setSsid(ssid)`、`setIsHiddenSsid(hidden)`，`WPA3/SAE` 用 `setWpa3Passphrase`，
  其余加密方式用 `setWpa2Passphrase`，并以 60 秒超时 `requestNetwork`。
  Android 9 及以下走 `WifiConfiguration`，同时写入 `hiddenSSID`。

0.8.5 的实现与原版有四处差距，都会直接导致扫码连不上：

| 位置 | 0.8.5 | 原版 | 影响 |
| --- | --- | --- | --- |
| `src/lib/media.ts` `parseWifiQr` | 只允许 `WPA/WPA2/nopass`，`T:WPA3`、`T:SAE` 直接报错 | 允许 `WPA3/SAE` | WPA3 热点扫码后无法继续 |
| `src/lib/media.ts` `parseWifiQr` | 只返回 `ssid`、`password`，丢弃 `T` 与 `H` | 保留 `type` 与 `hidden` | 原生层无法区分 WPA3，也无法设置隐藏热点 |
| `RecorderMediaPlugin.kt` `connectWifi` | 统一 `setWpa2Passphrase`，从不调用 `setIsHiddenSsid` | 按类型选择口令方式并设置隐藏标志 | 隐藏热点无法被发现；WPA3 热点握手失败 |
| `RecorderMediaPlugin.kt` `connectWifi` | 要求链属性里出现局域网地址才判定连接成功，15 秒后报「热点尚未准备好」 | 系统给出网络即视为连接成功 | 地址下发稍慢时直接判失败 |

另外，`requestNetwork` 超时 30 秒短于原版的 60 秒，`RecorderNetworkPlugin` 在热点
刚接入、地址尚未下发时会退回蜂窝网络，并把记录仪流量发到移动数据上。

## 修改

- `src/lib/media.ts`：`parseWifiQr` 按原版 `WifiQr.parse` 的规则解析，返回
  `{ssid, password, type, hidden}`；接受 `WPA/WPA2/WPA3/SAE/NOPASS`，校验热点名称
  长度与口令长度，保留 `H:true`。
- `src-tauri/gen/android/.../RecorderHotspot.kt`（新增）：集中处理二维码类型、隐藏标志
  与系统口令方式的对应关系，附 JVM 单元测试 `RecorderHotspotTest.kt`。
- `RecorderMediaPlugin.kt`：`connectWifi` 按二维码类型选择 `setWpa3Passphrase` /
  `setWpa2Passphrase` / 无口令，隐藏热点调用 `setIsHiddenSsid`，旧系统写入
  `hiddenSSID`；系统给出网络即绑定进程并返回成功，请求超时 60 秒。
- `RecorderNetworkPlugin.kt`：热点刚接入但地址未下发时上报 `pending`，不再退回蜂窝网络。
- `src-tauri/src/network.rs`：`NetworkInfo` 增加 `pending` 字段，`prepare_retry` 在待分配
  状态下按给定间隔重试；`src-tauri/src/connection.rs` 的发现流程等待时间延长到约 10 秒。
- `src-tauri/src/mobile.rs`：`connectWifi` / `searchRecorderWifi` 超时从 60 秒放宽到 120 秒。
- `src/ConnectDialog.tsx`：扫码失败时显示系统返回的真实原因，不再统一替换成笼统提示；
  用户主动取消扫码不再报错；连接中提示「请在系统弹窗中确认」。

## 验证

- 前端单元测试 37 项通过，新增二维码类型与隐藏标志用例；`npm run build` 生产构建通过。
- 界面检查：连接状态 17 项、车型 21 项、媒体 37 项、原生播放器 14 项、工作流 13 项，
  共 102 项通过；其中包含「扫码连接热点后自动查找记录仪」。
- Rust 侧：`cargo check --manifest-path src-tauri/Cargo.toml --target aarch64-linux-android`
  通过（exit 0），确认 `pending` / `prepare_retry` 等 `#[cfg(target_os = "android")]`
  分支可编译。
- Kotlin 侧：新增的 `RecorderHotspot.kt` 用独立 kotlinc 2.2.10 + JUnit 4.13.2 编译并运行
  `RecorderHotspotTest`，2 项用例通过（类型映射与隐藏标志）。
- Android 出包：本机搭好 JDK 17 + Android SDK 36 / NDK 29.0.13846066 + Rust
  `aarch64-linux-android` 工具链，产出 arm64 Release APK，校验记录见
  `output/build-info-0.8.5-wifi-qr.json` 与 `analysis/RELEASE-0.8.5-wifi-qr.md`。
- 本机未安装到手机，Android 原生连接行为仍需实车扫码验收。

### 出包过程中的三个环境坑（已写成 `tools/build_android.ps1`）

1. **仓库路径含中文会让 NDK 链接失败**。NDK 的 `ld.lld` 无法打开路径中含非 ASCII 字符的
   文件，链接时报 `cannot open ...: 文件路径包含不能处理的Unicode字符`。最小 crate 在
   中文目录下能链接成功，是因为它的 rlib 与输出都在同一个 out 目录，rustc 传的是相对路径；
   真实工程有 200 多个来自不同 crate 的 rlib，必须传绝对路径，因此必然踩中。解决办法是
   把 **cargo target 目录放到纯 ASCII 路径**（`%LOCALAPPDATA%\Temp\GalaxyRecorderTarget`），
   所有中间产物就都在 ASCII 根下。
2. **缺少 `tauri/custom-protocol` 特性会让前端不内嵌，APK 打开是白屏**。
   `tauri-macros/src/context.rs` 用 `cfg!(not(feature = "custom-protocol"))` 判断是否开发模式，
   不开该特性时 `generate_context!()` 生成的资源表为空，原生库里找不到 `dist` 的任何文件。
   Tauri CLI 在生产构建时通过 `interface/rust.rs` 的 `build_options` 自动追加
   `--features tauri/custom-protocol`，手工调用 cargo 必须补上。
3. **cargo-mobile2 用符号链接发布原生库**，而 Windows 创建符号链接需要开发者模式或提权，
   普通构建机没有权限会直接失败。脚本改为自行把 `.so` 复制进
   `app/src/main/jniLibs/arm64-v8a/`，并用 `-x rustBuildArm64Release` 跳过会建符号链接的
   Gradle 任务。`assets/tauri.conf.json`（Kotlin `PluginManager` 运行时读取）由
   `tools/tauri-config` 用与工程相同版本的 tauri-utils 生成，与 CLI 输出逐字节一致。

## 扫码界面：正方形取景框 + 半透明背景

### 现象

点「扫码连接」后界面自动变成横屏全屏，取景框是一条扁横条，看起来像在扫条形码。

### 原因

0.8.5 用的是 zxing-android-embedded 4.3.0 自带的 `com.journeyapps.barcodescanner.CaptureActivity`：

1. 库的清单把 `CaptureActivity` 固定成 `android:screenOrientation="sensorLandscape"`，应用清单没有覆盖它，
   于是扫码页一打开就是横屏，而且是一个独立的全屏页面（原来的界面被完全盖住）。
2. `CameraPreview.calculateFramingRect` 只做「取景框不高于容器宽度」的修正。横屏时容器是宽的，
   高度按宽度一裁就变成扁横矩形，于是取景框看起来像在扫条形码。
3. 库的取景框遮罩默认是 `zxing_viewfinder_mask` = `#60000000`，本身已经是半透明，问题是整页全屏。

### 修改

- 新增 `RecorderScanner.kt`（应用内浮层）：不再启动独立的 `CaptureActivity`，而是把扫码器作为浮层
  加到当前 Activity 的 `android.R.id.content` 上。
  - 遮罩 `0x8c000000`（半透明黑），原界面在后面仍然可见，也不再出现「自动全屏」；
  - 中间是居中的正方形圆角卡片，边长按屏幕宽高自适应（`CARD_WIDTH_RATIO` / `CARD_HEIGHT_RATIO`）；
    相机预览用 TextureView（`setUseTextureView(true)`），这样才能被圆角裁剪并与遮罩正常合成；
  - 取景框由 `RecorderScanFrame.square()` 统一计算：边长 = 容器短边 × `RATIO`（0.72），横竖屏都是正方形。
    同一套几何同时用于 `CameraPreview.setFramingRectSize`（决定解码裁剪区）与四角标记绘制，
    保证画出来的框和真正解码的区域一致；设置时机在相机预览尺寸回调之前，避免 zxing 退回默认扁框；
  - 相机权限走 Tauri 插件权限（新增 `camera` 别名），授权后自动继续扫码；
  - 点遮罩、点「取消」或按返回键都算用户取消，不再报错；相机被占用或初始化失败时给出明确原因，
    不会把应用带崩；
  - Tauri 的插件命令不一定在主线程触发，浮层的视图与相机操作统一切回主线程执行；
    浮层还抬高了 `elevation`，确保盖在 WebView 之上。
- `RecorderMediaPlugin.kt`：`scan` 分支改为打开浮层，删除旧的 `startActivityForResult` 扫码链路；
  活动暂停时释放相机、恢复时重新打开。
- `RecorderScanFrame.kt`：纯 Kotlin 几何计算，附 JVM 单元测试 `RecorderScanFrameTest.kt`（4 项用例）。

### 验证

- `RecorderScanFrameTest` 用独立 kotlinc 2.2.10 + JUnit 4.13.2 运行，4 项用例通过
  （竖屏正方形、横屏正方形、居中计算、空容器）；`RecorderHotspotTest` 2 项仍通过。
- `:app:compileArm64ReleaseKotlin` 编译通过。
- Gradle 的 `:app:testArm64DebugUnitTest` 在本机对**所有**测试类都报
  `ClassNotFoundException`（既有测试同样失败，AGP 9 的单测运行时类路径没有带上
  `build/tmp/kotlin-classes/arm64DebugUnitTest`），属于既有工程问题，因此 Android 侧 JVM 单测
  仍沿用独立 kotlinc + JUnit 的跑法。
- 取景框形状、遮罩透明度与浮层是否遮挡，需要在真机上看实际效果。

## 仍需实车确认

- 车机热点二维码实际使用的 `T` 与 `H` 取值，可用「设置与帮助 → 运行日志」或抓取
  二维码原文核对。
- `H:true` 时系统选择器能否完成连接。
- 扫码后 10 秒内是否稳定拿到热点地址并找到记录仪。
- 扫码浮层：是否呈现为「半透明遮罩 + 正方形取景框」，横竖屏取景框是否都是正方形。
