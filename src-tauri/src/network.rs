use serde::{Deserialize, Serialize};
#[cfg(not(any(target_os = "android", target_os = "ios")))]
use std::net::Ipv4Addr;
use tauri::{
    plugin::{Builder, TauriPlugin},
    AppHandle, Runtime,
};
#[cfg(target_os = "android")]
use tauri::{Emitter, Manager};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WifiLink {
    pub id: String,
    pub interface_name: String,
    pub ip: String,
    pub prefix_length: u8,
    pub gateway: Option<String>,
    #[serde(default)]
    pub fingerprint: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NetworkInfo {
    pub platform: String,
    pub available: bool,
    pub selected: Option<WifiLink>,
    pub networks: Vec<WifiLink>,
    pub bound: bool,
    pub default_transport: String,
    pub message: String,
    /// True while a QR hotspot joined but the system has not assigned an address yet.
    #[serde(default)]
    pub pending: bool,
}

#[cfg(target_os = "android")]
struct MobileNetwork<R: Runtime>(tauri::plugin::PluginHandle<R>);

pub fn init<R: Runtime>() -> TauriPlugin<R> {
    Builder::new("recorder-network")
        .setup(|app, api| {
            #[cfg(target_os = "android")]
            {
                let plugin = api.register_android_plugin(
                    "com.leishuo.galaxyrecorder",
                    "RecorderNetworkPlugin",
                )?;
                let emitter = app.clone();
                let handler = tauri::ipc::Channel::<serde_json::Value>::new(move |body| {
                    if let tauri::ipc::InvokeResponseBody::Json(json) = body {
                        if let Ok(value) = serde_json::from_str::<serde_json::Value>(&json) {
                            let _ = emitter.emit("recorder-network", value);
                        }
                    }
                    Ok(())
                });
                let listener = plugin.clone();
                tauri::async_runtime::spawn(async move {
                    let _: Result<serde_json::Value, _> = listener
                        .run_mobile_plugin_async(
                            "registerListener",
                            serde_json::json!({"event":"network","handler":handler}),
                        )
                        .await;
                });
                app.manage(MobileNetwork(plugin));
            }
            #[cfg(not(target_os = "android"))]
            let _ = (app, api);
            Ok(())
        })
        .build()
}

#[cfg(target_os = "android")]
async fn mobile_call<T: serde::de::DeserializeOwned>(
    app: &AppHandle,
    command: &str,
    payload: serde_json::Value,
) -> Result<T, String> {
    let plugin = app.state::<MobileNetwork<tauri::Wry>>().0.clone();
    tokio::time::timeout(
        std::time::Duration::from_secs(5),
        plugin.run_mobile_plugin_async(command, payload),
    )
    .await
    .map_err(|_| "手机 Wi-Fi 网络接口响应超时，请重新打开应用".to_string())?
    .map_err(|error| format!("手机 Wi-Fi 网络接口失败：{error}"))
}

pub async fn inspect(app: &AppHandle) -> Result<NetworkInfo, String> {
    #[cfg(target_os = "ios")]
    {
        serde_json::from_value(crate::mobile::call(app, "network", serde_json::json!({})).await?)
            .map_err(|e| e.to_string())
    }
    #[cfg(target_os = "android")]
    {
        mobile_call(app, "inspect", serde_json::json!({})).await
    }
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    {
        let _ = app;
        desktop_info()
    }
}

async fn prepare_info(app: &AppHandle, multicast: bool) -> Result<NetworkInfo, String> {
    #[cfg(target_os = "ios")]
    {
        let _ = multicast;
        inspect(app).await
    }
    #[cfg(target_os = "android")]
    {
        let info: NetworkInfo =
            mobile_call(app, "prepare", serde_json::json!({"multicast":multicast})).await?;
        Ok(info)
    }
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    {
        let _ = (app, multicast);
        desktop_info()
    }
}

fn validate(info: NetworkInfo) -> Result<NetworkInfo, String> {
    if !info.available {
        return Err(info.message);
    }
    #[cfg(target_os = "android")]
    if !info.bound {
        return Err("无法将记录仪请求切换到 Wi-Fi，请重新连接车机热点".into());
    }
    Ok(info)
}

pub async fn prepare(app: &AppHandle, multicast: bool) -> Result<NetworkInfo, String> {
    validate(prepare_info(app, multicast).await?)
}

/// Binds the app to the hotspot. The system may still be handing out an address right
/// after a QR connection, so the caller can retry instead of falling back to cellular.
pub async fn prepare_retry(
    app: &AppHandle,
    multicast: bool,
    delays: &[u64],
) -> Result<NetworkInfo, String> {
    let mut result = prepare_info(app, multicast).await;
    for delay in delays {
        match &result {
            Ok(info) if info.pending => {}
            _ => break,
        }
        tokio::time::sleep(std::time::Duration::from_millis(*delay)).await;
        result = prepare_info(app, multicast).await;
    }
    validate(result?)
}

pub async fn end_discovery(app: &AppHandle) {
    #[cfg(target_os = "android")]
    {
        let _: Result<serde_json::Value, _> =
            mobile_call(app, "endDiscovery", serde_json::json!({})).await;
    }
    #[cfg(not(target_os = "android"))]
    let _ = app;
}

pub async fn release(app: &AppHandle) -> Result<(), String> {
    #[cfg(target_os = "android")]
    {
        let _: serde_json::Value = mobile_call(app, "release", serde_json::json!({})).await?;
    }
    #[cfg(not(target_os = "android"))]
    let _ = app;
    Ok(())
}

#[cfg(not(any(target_os = "android", target_os = "ios")))]
fn desktop_info() -> Result<NetworkInfo, String> {
    let socket = std::net::UdpSocket::bind("0.0.0.0:0").map_err(|e| e.to_string())?;
    socket
        .connect("192.168.43.1:9")
        .map_err(|_| "请先连接车机热点".to_string())?;
    let ip = socket
        .local_addr()
        .map_err(|e| e.to_string())?
        .ip()
        .to_string();
    let available = ip.parse::<Ipv4Addr>().is_ok_and(|ip| {
        ip.is_private() || matches!(ip.octets(), [193, 168, 0, _] | [192, 72, 1, _])
    });
    let selected = available.then(|| WifiLink {
        id: "system-route".into(),
        interface_name: "system".into(),
        ip,
        prefix_length: 24,
        gateway: None,
        fingerprint: None,
    });
    Ok(NetworkInfo {
        platform: "desktop".into(),
        available,
        networks: selected.clone().into_iter().collect(),
        selected,
        bound: false,
        default_transport: "system".into(),
        message: if available {
            "将使用电脑当前局域网连接".into()
        } else {
            "请先连接车机热点".into()
        },
        pending: false,
    })
}
