# Builds the Android arm64 release APK for GalaxyRecorder on Windows.
#
# Why this script exists instead of a plain `tauri android build`:
#
#   1. The repository lives under a path with non-ASCII characters
#      (C:\Users\...\默认项目\...). The NDK's `ld.lld` cannot open files whose
#      path contains characters outside the active ANSI code page, so any
#      absolute path handed to the linker fails with
#      "cannot open ...: 文件路径包含不能处理的Unicode字符".
#      Fix: keep the *cargo target directory* on a pure-ASCII path. Every
#      intermediate artifact (rlibs, .o files, the version script) then lives
#      under that ASCII root and the link succeeds.
#
#   2. cargo-mobile2 publishes the native library into the Gradle project by
#      creating a *symbolic link* (app/src/main/jniLibs/<abi>/lib*.so). Creating
#      symlinks on Windows requires Developer Mode or an elevated shell, which
#      is not available on a normal build agent. Fix: copy the library into the
#      jniLibs folder ourselves and skip the `rustBuild*` Gradle task, which
#      would otherwise try (and fail) to create that symlink.
#
# Usage (from the repository root):
#   powershell -ExecutionPolicy Bypass -File tools\build_android.ps1
#
# Environment variables (all optional):
#   GALAXY_TEST_SIGNING=1   sign the release APK with the debug key (local testing)
#   GALAXY_TARGET_DIR       cargo target directory; defaults to
#                           %LOCALAPPDATA%\Temp\GalaxyRecorderTarget (ASCII path)
#   GALAXY_ANDROID_SDK      Android SDK root; defaults to %LOCALAPPDATA%\Android\Sdk
#   GALAXY_NDK_VERSION      NDK version; defaults to 29.0.13846066
#   GALAXY_JAVA_HOME        JDK 17 home

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$RepoRoot = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
$env:PATH = "$env:USERPROFILE\.cargo\bin;$env:PATH"

# ---------------------------------------------------------------- toolchain --
$sdk = if ($env:GALAXY_ANDROID_SDK) { $env:GALAXY_ANDROID_SDK } else { "$env:LOCALAPPDATA\Android\Sdk" }
$ndkVersion = if ($env:GALAXY_NDK_VERSION) { $env:GALAXY_NDK_VERSION } else { '29.0.13846066' }
$ndk = "$sdk\ndk\$ndkVersion"
$llvm = "$ndk\toolchains\llvm\prebuilt\windows-x86_64"

$javaHome = if ($env:GALAXY_JAVA_HOME) {
    $env:GALAXY_JAVA_HOME
} elseif ($env:JAVA_HOME) {
    $env:JAVA_HOME
} else {
    (Get-ChildItem 'C:\Program Files\Microsoft' -Directory -Filter 'jdk-17*' -ErrorAction SilentlyContinue |
        Select-Object -First 1).FullName
}

$env:JAVA_HOME = $javaHome
$env:ANDROID_HOME = $sdk
$env:ANDROID_SDK_ROOT = $sdk
$env:NDK_HOME = $ndk
$env:PATH = "$javaHome\bin;$env:USERPROFILE\.cargo\bin;$sdk\platform-tools;$env:PATH"

# Host C toolchain (gcc/ar/dlltool) used by `cc`-based build scripts.
$hostToolchain = if ($env:GALAXY_HOST_TOOLCHAIN) {
    $env:GALAXY_HOST_TOOLCHAIN
} else {
    Join-Path $env:LOCALAPPDATA 'Temp\opencode\w64\w64devkit\bin'
}
if (Test-Path $hostToolchain) {
    $env:PATH = "$hostToolchain;$env:PATH"
}

# Host toolchain: rust-lld from the Rust toolchain avoids the missing MSVC
# linker, w64devkit provides the host gcc used by build scripts.
$toolchain = "$env:USERPROFILE\.rustup\toolchains\stable-x86_64-pc-windows-gnu"
$hostLld = "$toolchain\lib\rustlib\x86_64-pc-windows-gnu\bin\rust-lld.exe"
if (Test-Path $hostLld) {
    $env:RUSTUP_TOOLCHAIN = 'stable-x86_64-pc-windows-gnu'
    $env:RUSTC_BOOTSTRAP = '1'
    $env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER = $hostLld
    $env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_RUSTFLAGS = '-Z unstable-options -C linker-flavor=gnu-lld'
}

# ------------------------------------------------------- android cargo setup --
# Pure-ASCII target directory: the NDK linker cannot handle non-ASCII paths.
$targetDir = if ($env:GALAXY_TARGET_DIR) {
    $env:GALAXY_TARGET_DIR
} else {
    Join-Path $env:LOCALAPPDATA 'Temp\GalaxyRecorderTarget'
}
$targetDir = [IO.Path]::GetFullPath($targetDir)
if ($targetDir -match '[^\x00-\x7F]') {
    throw "GALAXY_TARGET_DIR must be a pure-ASCII path, got: $targetDir"
}
$env:CARGO_TARGET_DIR = $targetDir

# Call the NDK clang directly (not the aarch64-linux-androidNN-clang.cmd
# wrapper) and pass --target explicitly; the batch wrapper re-encodes its
# arguments through the console code page and corrupts non-ASCII paths.
$env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER = "$llvm\bin\clang.exe"
$env:CC_aarch64_linux_android = "$llvm\bin\clang.exe"
$env:AR_aarch64_linux_android = "$llvm\bin\llvm-ar.exe"
$sysrootLib = ($llvm + '\sysroot\usr\lib\aarch64-linux-android\26') -replace '\\', '/'
$env:CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS = @(
    '-C', 'link-arg=--target=aarch64-linux-android26'
    '-C', 'link-arg=-landroid'
    '-C', 'link-arg=-llog'
    '-C', 'link-arg=-lOpenSLES'
    '-C', "link-arg=-L$sysrootLib"
) -join ' '
$env:ANDROID_NATIVE_API_LEVEL = '26'

# ------------------------------------------------------- tauri config asset --
# The Tauri CLI writes the fully expanded configuration into
# `app/src/main/assets/tauri.conf.json`; the Kotlin PluginManager reads it at
# runtime (`PluginManager.loadConfig`). `tauri android build` cannot finish on a
# machine without symlink rights, so the file is generated here with the same
# tauri-utils version the app uses. The output is byte-identical to the CLI's.
$androidProject = Join-Path $RepoRoot 'src-tauri\gen\android'
$androidAssets = Join-Path $androidProject 'app\src\main\assets'
New-Item -ItemType Directory -Force -Path $androidAssets | Out-Null
$configAsset = Join-Path $androidAssets 'tauri.conf.json'
Write-Host '==> Expanding the Tauri configuration for the Android assets'
Push-Location $RepoRoot
try {
    $expanded = cargo run --quiet `
        --manifest-path (Join-Path $RepoRoot 'tools\tauri-config\Cargo.toml') `
        -- (Join-Path $RepoRoot 'src-tauri\tauri.conf.json') android
    if ($LASTEXITCODE -ne 0) { throw "failed to expand the Tauri configuration" }
} finally {
    Pop-Location
}
# `println!` adds a newline, the CLI writes the document without one.
[IO.File]::WriteAllText($configAsset, ($expanded -join "`n").TrimEnd("`r", "`n"), [Text.UTF8Encoding]::new($false))

# tauri/wry build script needs these to (re)generate the Kotlin glue.
$env:WRY_ANDROID_PACKAGE = 'com.leishuo.galaxyrecorder'
$env:WRY_ANDROID_LIBRARY = 'galaxy_recorder_lib'
$env:TAURI_ANDROID_PACKAGE_UNESCAPED = 'com.leishuo.galaxyrecorder'
$env:TAURI_ANDROID_PROJECT_PATH = $androidProject
$env:WRY_ANDROID_KOTLIN_FILES_OUT_DIR = Join-Path $androidProject 'app\src\main\java\com\leishuo\galaxyrecorder\generated'

Write-Host "==> Building the Rust library (target dir: $targetDir)"
Push-Location $RepoRoot
try {
    # `tauri/custom-protocol` is what the Tauri CLI adds for production builds.
    # Without it `tauri-macros` compiles with `dev = true`, so the frontend is
    # NOT embedded into the native library and the app would show a blank page.
    cargo build `
        --package galaxy-recorder `
        --manifest-path (Join-Path $RepoRoot 'src-tauri\Cargo.toml') `
        --target aarch64-linux-android `
        --release `
        --lib `
        --features 'tauri/custom-protocol'
    if ($LASTEXITCODE -ne 0) { throw "cargo build failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}

# ------------------------------------------------------------ publish .so ----
$abi = 'arm64-v8a'
$soName = 'libgalaxy_recorder_lib.so'
$builtSo = Join-Path $targetDir "aarch64-linux-android\release\$soName"
if (-not (Test-Path $builtSo)) { throw "native library not found: $builtSo" }

$jniLibs = Join-Path $androidProject "app\src\main\jniLibs\$abi"
New-Item -ItemType Directory -Force -Path $jniLibs | Out-Null
Copy-Item $builtSo (Join-Path $jniLibs $soName) -Force
Write-Host "==> Published $soName into $jniLibs"

# libc++_shared.so is only needed when the library links against the C++ runtime.
$readelf = "$llvm\bin\llvm-readelf.exe"
if (Test-Path $readelf) {
    $needed = & $readelf -d $builtSo 2>$null | Select-String 'libc\+\+_shared'
    if ($needed) {
        $cxx = "$llvm\sysroot\usr\lib\aarch64-linux-android\26\libc++_shared.so"
        Copy-Item $cxx (Join-Path $jniLibs 'libc++_shared.so') -Force
        Write-Host '==> Published libc++_shared.so'
    }
}

# ------------------------------------------------------------------ gradle ---
# The release build only gets a signing config when GALAXY_TEST_SIGNING=1, and then
# it reuses the standard Android debug key. The key is created once and kept, so
# every later build on this machine keeps the same signature. Set GALAXY_TEST_SIGNING=0
# to produce an unsigned APK.
if (-not $env:GALAXY_TEST_SIGNING) {
    $env:GALAXY_TEST_SIGNING = '1'
}
if ($env:GALAXY_TEST_SIGNING -eq '1') {
    $debugKeystore = Join-Path $env:USERPROFILE '.android\debug.keystore'
    if (-not (Test-Path $debugKeystore)) {
        Write-Host '==> Creating the Android debug keystore'
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $debugKeystore) | Out-Null
        & keytool -genkeypair -v `
            -keystore $debugKeystore `
            -storepass android `
            -alias androiddebugkey `
            -keypass android `
            -keyalg RSA -keysize 2048 -validity 10000 `
            -dname 'CN=Android Debug,O=Android,C=US'
        if ($LASTEXITCODE -ne 0) { throw "keytool failed with exit code $LASTEXITCODE" }
    }
} else {
    Write-Warning 'GALAXY_TEST_SIGNING is not 1: the release APK will stay unsigned.'
}

Write-Host '==> Running Gradle (arm64 release)'
Push-Location $androidProject
try {
    # The Android Gradle Plugin refuses to run from a path that contains non-ASCII
    # characters. The repository lives under a Chinese folder name, so the check is
    # switched off explicitly (the flag only guards Windows path handling).
    & "$androidProject\gradlew.bat" ':app:assembleArm64Release' `
        '-x' 'rustBuildArm64Release' `
        '-x' 'rustBuildUniversalRelease' `
        '-Pandroid.overridePathCheck=true' `
        '--no-daemon' `
        '--stacktrace'
    if ($LASTEXITCODE -ne 0) { throw "gradle failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}

$apk = Get-ChildItem (Join-Path $androidProject 'app\build\outputs\apk') -Recurse -Filter '*.apk' -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($apk) {
    Write-Host "==> APK: $($apk.FullName)"
} else {
    Write-Warning 'no APK found under app\build\outputs\apk'
}
