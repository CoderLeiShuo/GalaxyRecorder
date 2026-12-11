//! Prints the fully expanded Tauri configuration as JSON.
//!
//! The Tauri CLI writes this file into the Android assets (`assets/tauri.conf.json`)
//! so the Kotlin side can read the plugin configuration at runtime
//! (`PluginManager.loadConfig`). The CLI does that as part of `tauri android build`,
//! but on a build machine without symlink rights that command cannot finish.
//! This helper produces the exact same document with the same `tauri-utils` version.
//!
//! Usage: tauri-config-expander <path to tauri.conf.json> [android|linux|windows|macos|ios]

use std::path::PathBuf;

use tauri_utils::platform::Target;

fn main() {
    let mut args = std::env::args().skip(1);
    let path = args.next().unwrap_or_else(|| {
        eprintln!("usage: tauri-config-expander <tauri.conf.json> [target]");
        std::process::exit(2);
    });
    let target = match args.next().as_deref() {
        Some("linux") => Target::Linux,
        Some("windows") => Target::Windows,
        Some("macos") => Target::MacOS,
        Some("ios") => Target::Ios,
        Some("android") | None => Target::Android,
        Some(other) => panic!("unknown target: {other}"),
    };

    let (config, _parent) = tauri_utils::config::parse::parse(target, PathBuf::from(path))
        .expect("failed to parse the Tauri configuration");
    let json = serde_json::to_string(&config).expect("failed to serialize the Tauri configuration");
    println!("{json}");
}
