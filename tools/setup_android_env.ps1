<#
.SYNOPSIS
准备在 Windows 上构建吉行影记 Android 包所需的环境变量。

.DESCRIPTION
检测本机的 Android SDK / NDK、JDK 17+ 与 Rust 工具链，然后输出可直接
`dot-source` 的环境变量。仓库路径含中文时，MinGW 的 gcc/ld 无法打开中文路径，
脚本会自动改用 Rust 自带的 rust-lld 链接器（支持 Unicode 路径）。

.EXAMPLE
. .\tools\setup_android_env.ps1
npm run tauri -- android build --target aarch64 --apk --ci
#>
param(
  [string]$SdkRoot = $env:ANDROID_HOME,
  [string]$JdkHome = $env:JAVA_HOME,
  [string]$NdkVersion = ''
)

$ErrorActionPreference = 'Stop'

function Resolve-SdkRoot {
  if ($SdkRoot -and (Test-Path $SdkRoot)) { return $SdkRoot }
  $candidates = @(
    "$env:LOCALAPPDATA\Android\Sdk",
    "$env:USERPROFILE\AppData\Local\Android\Sdk",
    'C:\Android\Sdk',
    'D:\Android\Sdk'
  ) | Where-Object { Test-Path $_ }
  if (-not $candidates) { throw '找不到 Android SDK，请先安装 cmdline-tools 并用 sdkmanager 安装 platform-tools、platforms;android-36、build-tools;36.0.0 与 ndk。' }
  return $candidates[0]
}

function Resolve-Ndk {
  $ndkRoot = Join-Path $SdkRoot 'ndk'
  if (-not (Test-Path $ndkRoot)) { throw "找不到 NDK：$ndkRoot" }
  if ($NdkVersion) {
    $exact = Join-Path $ndkRoot $NdkVersion
    if (Test-Path $exact) { return $exact }
  }
  $versions = Get-ChildItem $ndkRoot -Directory | Sort-Object Name -Descending
  if (-not $versions) { throw "找不到 NDK：$ndkRoot" }
  return $versions[0].FullName
}

function Resolve-Jdk {
  if ($JdkHome -and (Test-Path (Join-Path $JdkHome 'bin\java.exe'))) { return $JdkHome }
  $found = Get-ChildItem 'C:\Program Files\Microsoft' -Directory -Filter 'jdk-*' -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 1
  if ($found) { return $found.FullName }
  $studio = 'C:\Program Files\Android\Android Studio\jbr'
  if (Test-Path $studio) { return $studio }
  throw '找不到 JDK 17+，请先安装 Microsoft Build of OpenJDK 17。'
}

$sdk = Resolve-SdkRoot
$ndk = Resolve-Ndk
$jdk = Resolve-Jdk
$llvm = Join-Path $ndk 'toolchains\llvm\prebuilt\windows-x86_64'

$env:JAVA_HOME = $jdk
$env:ANDROID_HOME = $sdk
$env:ANDROID_SDK_ROOT = $sdk
$env:NDK_HOME = $ndk
$env:PATH = "$jdk\bin;$env:USERPROFILE\.cargo\bin;$sdk\platform-tools;$env:PATH"

# Rust：优先使用 MSVC；没有 MSVC 链接器时改用 GNU 工具链 + rust-lld。
$msvc = Get-Command link.exe -ErrorAction SilentlyContinue
$gnu = Join-Path $env:USERPROFILE '.rustup\toolchains\stable-x86_64-pc-windows-gnu'
$lld = Join-Path $gnu 'lib\rustlib\x86_64-pc-windows-gnu\bin\rust-lld.exe'
if (-not $msvc -and (Test-Path $lld)) {
  $env:RUSTUP_TOOLCHAIN = 'stable-x86_64-pc-windows-gnu'
  $env:RUSTC_BOOTSTRAP = '1'
  $env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER = $lld
  $env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_RUSTFLAGS = '-Z unstable-options -C linker-flavor=gnu-lld'
  # proc-macro 动态库需要 dlltool 生成导入库。
  $dlltool = Get-Command dlltool.exe -ErrorAction SilentlyContinue
  if (-not $dlltool) {
    $devkit = Get-ChildItem "$env:LOCALAPPDATA\Programs", "$env:USERPROFILE\scoop\apps" -Recurse -Filter 'dlltool.exe' -ErrorAction SilentlyContinue |
      Select-Object -First 1
    if ($devkit) { $env:PATH = "$($devkit.DirectoryName);$env:PATH" }
  }
}

$env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER = Join-Path $llvm 'bin\clang.exe'
$env:CC_aarch64_linux_android = $env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER
$env:AR_aarch64_linux_android = Join-Path $llvm 'bin\llvm-ar.exe'
# NDK 的 aarch64-linux-androidNN-clang.cmd 是批处理包装器，%* 会按控制台代码页重新编码参数，
# 仓库路径含中文时会被破坏，ld.lld 因此报 "cannot open ... Unicode ..."。直接调用 clang.exe
# 并显式传 --target 即可正确处理 UTF-8 路径。
$apiLevel = 26
$sysrootLib = (Join-Path $llvm "sysroot\usr\lib\aarch64-linux-android\$apiLevel") -replace '\\', '/'
$env:CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS = "-C link-arg=--target=aarch64-linux-android$apiLevel -C link-arg=-L$sysrootLib"

# cargo 的产物目录必须放在纯 ASCII 路径：NDK 的 ld.lld 打不开含非 ASCII 字符的路径，
# 真实工程有上百个来自不同 crate 的 rlib，rustc 必须传绝对路径，仓库在中文目录下必失败。
$targetDir = if ($env:GALAXY_TARGET_DIR) { $env:GALAXY_TARGET_DIR } else { Join-Path $env:LOCALAPPDATA 'Temp\GalaxyRecorderTarget' }
$env:CARGO_TARGET_DIR = $targetDir

Write-Host "ANDROID_HOME = $sdk"
Write-Host "NDK_HOME     = $ndk"
Write-Host "JAVA_HOME    = $jdk"
Write-Host "RUST_TOOLCHAIN = $($env:RUSTUP_TOOLCHAIN)"
Write-Host "CARGO_TARGET_DIR = $targetDir"
Write-Host '提示：直接用 tools\build_android.ps1 出包，它还处理了自定义协议特性与符号链接权限问题。'
