use crate::storage::{ProxyPool, RelayProxyConfig, VpnConfig};
use serde::{Deserialize, Serialize};
use std::sync::Mutex;
use url::Url;

#[cfg(target_os = "android")]
use std::time::Duration;

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct VpnStatusInfo {
  pub running: bool,
  pub mixed_url: Option<String>,
  pub label: Option<String>,
  pub error: Option<String>,
}

#[cfg(target_os = "android")]
struct VpnRuntime {
  engine: Option<crate::singbox_sidecar::TunEngine>,
  mixed_port: u16,
  label: String,
}

struct VpnState {
  #[cfg(target_os = "android")]
  runtime: Option<VpnRuntime>,
  generation: u64,
}

impl VpnState {
  const fn new() -> Self {
    Self {
      #[cfg(target_os = "android")]
      runtime: None,
      generation: 0,
    }
  }
}

static VPN_STATE: Mutex<VpnState> = Mutex::new(VpnState::new());
static LAST_ERROR: Mutex<Option<String>> = Mutex::new(None);

fn set_last_error(error: Option<String>) {
  if let Ok(mut guard) = LAST_ERROR.lock() {
    *guard = error;
  }
}

pub fn mixed_proxy_url() -> Option<Url> {
  #[cfg(target_os = "android")]
  {
    let guard = VPN_STATE.lock().ok()?;
    let runtime = guard.runtime.as_ref()?;
    Url::parse(&format!("http://127.0.0.1:{}", runtime.mixed_port)).ok()
  }
  #[cfg(not(target_os = "android"))]
  {
    None
  }
}

#[cfg(target_os = "android")]
fn allocate_mixed_port() -> Result<u16, String> {
  let listener = std::net::TcpListener::bind("127.0.0.1:0")
    .map_err(|err| format!("分配 VPN 本地代理端口失败: {err}"))?;
  listener
    .local_addr()
    .map(|addr| addr.port())
    .map_err(|err| format!("读取 VPN 本地代理端口失败: {err}"))
}

#[cfg(target_os = "android")]
async fn stop_engine_blocking() {
  let previous = VPN_STATE.lock().ok().and_then(|mut guard| {
    guard.generation = guard.generation.wrapping_add(1);
    guard.runtime.take()
  });
  if let Some(mut runtime) = previous {
    let _ = tokio::task::spawn_blocking(move || {
      drop(runtime.engine.take());
    })
    .await;
  }
}

pub async fn start(
  app: &tauri::AppHandle,
  cfg: &VpnConfig,
  pools: &[ProxyPool],
) -> Result<VpnStatusInfo, String> {
  #[cfg(target_os = "android")]
  {
    let relay_cfg = RelayProxyConfig {
      enabled: true,
      pool_id: cfg.pool_id.clone(),
      node_id: cfg.node_id.clone(),
      manual_url: cfg.manual_url.clone(),
      bypass_tun: false,
      enable_ipv6: cfg.enable_ipv6,
    };
    let spec = crate::singbox_sidecar::resolve_relay_outbound(&relay_cfg, pools)
      .ok_or_else(|| "请选择可用的 VPN 节点（代理池节点或手动代理）".to_string())?;
    let granted = crate::platform::mobile::prepare_vpn(app).await?;
    if !granted {
      return Err("用户未授权 VPN 权限".to_string());
    }
    stop_engine_blocking().await;
    let mixed_port = allocate_mixed_port()?;
    let payload = serde_json::json!({
      "ipv4Address": "172.19.0.1",
      "ipv4Prefix": 30,
      "ipv6Address": if cfg.enable_ipv6 { serde_json::Value::String("fdfe:dcba:9876::1".to_string()) } else { serde_json::Value::Null },
      "ipv6Prefix": 126,
      "dnsServer": "172.19.0.2",
      "mtu": if cfg.mtu >= 1280 { cfg.mtu } else { 9000 },
      "sessionName": "MAAM VPN",
      "disallowedApps": cfg.bypass_packages,
    });
    let start_resp = match tokio::time::timeout(
      Duration::from_secs(20),
      crate::platform::mobile::start_vpn_tun(app, payload),
    )
    .await
    {
      Ok(result) => result?,
      Err(_) => return Err("启动 Android VPN 服务超时".to_string()),
    };
    if start_resp.fd <= 0 {
      return Err("Android VPN 未返回有效文件描述符".to_string());
    }
    let config = crate::singbox_sidecar::build_singbox_vpn_config(
      spec.outbound.clone(),
      cfg.enable_ipv6,
      mixed_port,
      cfg.mtu,
    );
    let fd = start_resp.fd;
    let engine_result =
      tokio::task::spawn_blocking(move || crate::singbox_sidecar::start_tun_engine(config, fd)).await;
    let engine = match engine_result {
      Ok(Ok(engine)) => engine,
      Ok(Err(err)) => {
        let _ = crate::platform::mobile::stop_vpn_tun(app).await;
        set_last_error(Some(err.clone()));
        return Err(err);
      }
      Err(err) => {
        let _ = crate::platform::mobile::stop_vpn_tun(app).await;
        let msg = format!("VPN 引擎任务失败: {err}");
        set_last_error(Some(msg.clone()));
        return Err(msg);
      }
    };
    let mut guard = VPN_STATE
      .lock()
      .map_err(|_| "VPN 状态锁异常".to_string())?;
    guard.generation = guard.generation.wrapping_add(1);
    guard.runtime = Some(VpnRuntime {
      engine: Some(engine),
      mixed_port,
      label: spec.label.clone(),
    });
    set_last_error(None);
    Ok(VpnStatusInfo {
      running: true,
      mixed_url: Some(format!("http://127.0.0.1:{mixed_port}")),
      label: Some(spec.label),
      error: None,
    })
  }
  #[cfg(not(target_os = "android"))]
  {
    let _ = (app, cfg, pools);
    Err("当前平台不支持系统 VPN（仅 Android）".to_string())
  }
}

pub async fn stop(app: &tauri::AppHandle) -> Result<(), String> {
  #[cfg(target_os = "android")]
  {
    stop_engine_blocking().await;
    let result = tokio::time::timeout(
      Duration::from_secs(10),
      crate::platform::mobile::stop_vpn_tun(app),
    )
    .await;
    match result {
      Ok(inner) => inner?,
      Err(_) => {}
    }
    set_last_error(None);
    Ok(())
  }
  #[cfg(not(target_os = "android"))]
  {
    let _ = app;
    Ok(())
  }
}

pub async fn status(app: &tauri::AppHandle) -> VpnStatusInfo {
  #[cfg(target_os = "android")]
  {
    let (mixed_url, label) = VPN_STATE
      .lock()
      .ok()
      .and_then(|guard| {
        guard.runtime.as_ref().map(|runtime| {
          (
            Some(format!("http://127.0.0.1:{}", runtime.mixed_port)),
            Some(runtime.label.clone()),
          )
        })
      })
      .unwrap_or((None, None));
    let local_running = mixed_url.is_some();
    let platform_running = crate::platform::mobile::vpn_status(app)
      .await
      .map(|resp| resp.running)
      .unwrap_or(false);
    let running = local_running && platform_running;
    let error = LAST_ERROR.lock().ok().and_then(|guard| guard.clone());
    let error = if local_running && !platform_running {
      Some("VPN 已被系统或用户断开".to_string())
    } else {
      error
    };
    VpnStatusInfo {
      running,
      mixed_url,
      label,
      error,
    }
  }
  #[cfg(not(target_os = "android"))]
  {
    let _ = app;
    VpnStatusInfo {
      running: false,
      mixed_url: None,
      label: None,
      error: Some("当前平台不支持系统 VPN（仅 Android）".to_string()),
    }
  }
}

pub async fn test_exit_ip() -> Result<serde_json::Value, String> {
  #[cfg(target_os = "android")]
  {
    let proxy_url = mixed_proxy_url().ok_or_else(|| "VPN 尚未连接".to_string())?;
    let proxy = proxy_url.to_string();
    let (latency, exit_info) = tokio::join!(
      crate::platform::test_proxy_node_latency(&proxy),
      crate::platform::probe_proxy_exit_ip(&proxy)
    );
    let (exit_ip, exit_location) = match exit_info {
      Some((ip, loc)) => (Some(ip), loc),
      None => (None, None),
    };
    let (ok, latency_ms, message) = match latency {
      Ok(result) => (result.ok, Some(result.latency_ms), Some(result.message)),
      Err(err) => (false, None, Some(err)),
    };
    Ok(serde_json::json!({
      "ok": ok,
      "latencyMs": latency_ms,
      "message": message,
      "exitIp": exit_ip,
      "exitLocation": exit_location,
    }))
  }
  #[cfg(not(target_os = "android"))]
  {
    Err("当前平台不支持系统 VPN（仅 Android）".to_string())
  }
}

pub fn shutdown_blocking() {
  #[cfg(target_os = "android")]
  {
    let previous = VPN_STATE.lock().ok().and_then(|mut guard| {
      guard.generation = guard.generation.wrapping_add(1);
      guard.runtime.take()
    });
    drop(previous);
  }
  #[cfg(not(target_os = "android"))]
  {
    if let Ok(mut guard) = VPN_STATE.lock() {
      guard.generation = guard.generation.wrapping_add(1);
    }
  }
}
