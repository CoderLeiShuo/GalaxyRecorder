# 0.8.5（扫码修正版）：扫码连接车机热点

## 改动

- 二维码解析按原版 0.8.6（`com.galaxy.dvrtransfer`）的 `WifiQr.parse` 规则重写：保留加密类型
  `T`（`WPA/WPA2/WPA3/SAE/NOPASS`）与隐藏标志 `H`，缺省类型按「有口令 → WPA、无口令 → NOPASS」
  处理，非 NOPASS 时校验口令 8–63 位，热点名按 UTF-8 不超过 32 字节。
- 原生连接按原版 `NetworkSession.join` 的行为改造：`setIsHiddenSsid` 支持隐藏热点，
  `WPA3/SAE` 走 `setWpa3Passphrase`，其余走 `setWpa2Passphrase`，NOPASS 不设口令；
  系统给出网络即视为热点已连上并绑定进程，请求超时由 30 秒放宽到 60 秒。
- 热点已加入但地址尚未下发时，上报 `pending` 而不是退回蜂窝网络，Rust 侧按 300/700/1500/3000
  毫秒重试等待地址；发现记录仪的重试窗口延长到约 10 秒，Rust 命令超时放宽到 120 秒。
- 扫码失败时界面显示系统返回的真实原因（例如「请在系统弹窗中确认」），用户主动取消扫码不再报错。
- 新增纯 Kotlin 对象 `RecorderHotspot.kt` 集中处理类型/隐藏/口令映射，并附 JVM 单元测试
  `RecorderHotspotTest.kt`；逻辑与原生插件分离，便于单独验证。
- 扫码界面改成应用内浮层：半透明遮罩盖在当前界面上，中间是居中的正方形圆角取景卡片，
  不再启动 zxing 自带的全屏 `CaptureActivity`（库清单把它固定成 `sensorLandscape`，横屏下
  取景框会变成扁横条）。取景框统一由 `RecorderScanFrame.square()` 按短边计算，横竖屏都是正方形，
  并且画框与解码裁剪区使用同一套几何。相机权限改走插件权限（新增 `camera` 别名），
  点遮罩、点「取消」或按返回键都算用户取消，不再报错。
- 新增记录仪车型图片库：「更换记录仪图片」可按 15 个适配车型选择官方透明底车图，点选即应用；
  仍支持上传自己的 PNG/WebP 与恢复默认图。预置图以静态 WebP 存放（15 张约 452 KB），
  后端只接受 15 个固定路径，自定义图片继续走原有 PNG data URL 校验。详见
  [车型图库说明](VEHICLE-IMAGE-GALLERY.md)。

## 本轮验证

- 前端 40 项单元测试与生产构建通过；界面检查连接状态 17、车型 22（含新增的 15 张车型图选择）、
  媒体 37、原生播放器 14、日期分组 16、工作流 13，共 119 项通过。车型图库弹窗截图见
  `analysis/vehicle-gallery-dialog.png`。
- Rust 侧 `cargo check --target aarch64-linux-android` 通过；`RecorderHotspotTest` 用独立
  kotlinc 2.2.10 + JUnit 4.13.2 运行，2 项用例通过。
- 扫码浮层：新增 `RecorderScanFrameTest`（4 项：竖屏正方形、横屏正方形、居中计算、空容器），
  同样用独立 kotlinc + JUnit 跑通；`:app:compileArm64ReleaseKotlin` 编译通过。
  Gradle 的 `:app:testArm64DebugUnitTest` 在本机对所有测试类都报 `ClassNotFoundException`
  （既有测试同样失败，AGP 9 的单测运行时类路径没带上 Kotlin 产物目录），属既有工程问题。
- 本机搭好 JDK 17、Android SDK 36、NDK 29.0.13846066 与 Rust Android 工具链，产出 arm64
  Release APK：签名校验通过、ZIP CRC 通过、16 KB ZIP 对齐通过、原生库 ELF 段对齐 16384、
  包内原生库与本次构建一致、前端资源已内嵌原生库、`assets/tauri.conf.json` 存在。
  15 张车型图与默认记录仪图、背景图共 17 张 WebP 均已压缩嵌入原生库，解压后与 `dist` 中
  文件逐字节一致。明细见 `output/build-info-0.8.5-wifi-qr.json`。
- 未安装到手机，Android 原生连接行为与扫码浮层外观仍需实车验收。

### 银河 TT 下载兼容性核对（对照原版 0.8.7）

- 原版 0.8.6 的 `DownloadService.download` 只接受 HTTP 200；记录仪返回 206 时会直接抛
  「下载失败，记录仪返回状态码 206」。0.8.7 新增 `HttpRange.fullDownloadLength`：200 取
  `Content-Length`，206 改从 `Content-Range` 的 `/total` 取完整长度。这正是
  「银河 TT 无法下载视频」的修复点。
- 本重写版 `src-tauri/src/resume.rs` 的下载器本来就同时接受 200 与 206：206 时解析
  `Content-Range: bytes start-end/total`，要求 `start` 与断点一致、`end + 1 == total`，
  并用 `total` 作为完整长度；总长为 `*` 或只返回一段的 206 会明确报错，不会把片段当成
  完整录像落盘。因此不存在 0.8.6 的同类问题，下载实现无需改动。
- 新增回归测试：`accepts_full_partial_content_without_range_request`（TT 式整文件 206
  可正常下载）、`rejects_segmented_206_instead_of_publishing_short_file`（分段 206 或
  `*` 必须拒绝且不创建文件）。
- 本机没有 MSVC 链接器，全量 `cargo test` 会被 `tauri-build` 的 windres 中文路径问题挡住；
  把 `src-tauri/src/resume.rs` 原样放入独立最小 crate（reqwest / tokio / axum / serde /
  uuid）运行，8 项测试全部通过。此次只新增 `#[cfg(test)]` 代码，Release 二进制与当前
  APK 不受影响，无需重新出包。
- 其余仍只接受 200 的路径是列表/连接探测；TT 能列出录像即说明该路径正常。`metadata.rs`
  在 `start > 0` 时要求 206（读取录像时长索引），失败只影响时长显示，不影响下载。

### 出包环境的三个坑（已固化为 `tools/build_android.ps1`）

1. **仓库路径含中文会让 NDK 链接失败**：`ld.lld` 打不开路径中含非 ASCII 字符的文件，报
   `cannot open ...: 文件路径包含不能处理的Unicode字符`。最小 crate 在中文目录能过是因为
   rustc 传的是相对路径；真实工程有两百多个来自不同 crate 的 rlib，必须传绝对路径。解法是
   把 cargo target 目录放到纯 ASCII 路径。
2. **缺少 `tauri/custom-protocol` 特性会让前端不内嵌**：`tauri-macros` 用
   `cfg!(not(feature = "custom-protocol"))` 判断是否开发模式，不开该特性时 `generate_context!`
   生成的资源表为空，APK 打开是白屏。Tauri CLI 在生产构建时自动追加该特性，手工调用 cargo
   必须补上 `--features tauri/custom-protocol`。
3. **cargo-mobile2 用符号链接发布原生库**，Windows 需要开发者模式或提权；脚本改为自行复制
   `.so` 到 `app/src/main/jniLibs/arm64-v8a/`，并用 `-x rustBuildArm64Release` 跳过建链接的
   Gradle 任务。`assets/tauri.conf.json` 由 `tools/tauri-config` 用同版本 tauri-utils 生成，
   与 CLI 输出逐字节一致。

## 仍需实车确认

- 车机热点二维码实际使用的 `T` 与 `H` 取值，可用「设置与帮助 → 运行日志」或抓取二维码原文核对。
- `H:true` 时系统选择器能否完成连接。
- 扫码后 10 秒内是否稳定拿到热点地址并找到记录仪。
- 扫码浮层：是否呈现为「半透明遮罩 + 正方形取景框」，横竖屏取景框是否都是正方形，
  点遮罩/取消/返回键是否都能正常退出且不报错。

## 安装

安装包：`output/jixing-yingji-0.8.5-wifi-qr-fix-arm64-test.apk`，13,623,072 字节（12.99 MiB）。
SHA-256：`1cbab53521af0adfa21fe7471a7b100ae2211321a291d79b5ba71b76b46f846d`。版本号 0.8.5 / 8005。

**签名与之前的 0.8.5 测试包不同**（本机首次生成 debug 密钥，证书 SHA-256 为
`65afc40f1bf3e3aa68eed64235c196f2ccd5f983a3b8c963360bc5877dcd3ad5`，旧包为
`c05531d9229ed474d85cbb2c32f8bfe8ee775a5e3711c448315490a3ce345c0e`）。覆盖安装会被系统拒绝，
需要先卸载旧测试版；卸载会清除应用内设置与下载记录，已保存到系统相册的录像不受影响。
本机之后的构建会复用同一个 debug 密钥，签名保持一致——因此**本轮带扫码浮层的包可以直接覆盖
上一轮的扫码修正版安装**，不需要再次卸载。
