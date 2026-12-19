use crate::platform;
use futures_util::stream::{self, StreamExt};
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::sync::Arc;
use std::time::Duration;

pub const BUILTIN_SOURCES: &[(&str, &str)] = &[
  (
    "https://raw.githubusercontent.com/proxifly/free-proxy-list/main/proxies/all/data.txt",
    "",
  ),
  (
    "https://raw.githubusercontent.com/TheSpeedX/PROXY-List/master/socks5.txt",
    "socks5",
  ),
  (
    "https://raw.githubusercontent.com/TheSpeedX/PROXY-List/master/http.txt",
    "http",
  ),
  (
    "https://raw.githubusercontent.com/monosans/proxy-list/main/proxies/http.txt",
    "http",
  ),
  (
    "https://raw.githubusercontent.com/monosans/proxy-list/main/proxies/socks5.txt",
    "socks5",
  ),
];

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FreeProxyTestItem {
  pub proxy: String,
  pub ok: bool,
  pub latency_ms: u64,
  pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FreeProxyFetchResult {
  pub proxies: Vec<FreeProxyTestItem>,
  pub total_fetched: usize,
  pub alive_count: usize,
  pub sources_used: Vec<String>,
  pub fetched_at_ms: u64,
}

fn normalize_candidate(raw: &str, default_scheme: &str) -> Option<String> {
  let line = raw.trim();
  if line.is_empty() || line.starts_with('#') || line.contains(' ') {
    return None;
  }
  let candidate = if line.contains("://") {
    line.to_string()
  } else if default_scheme.is_empty() {
    format!("http://{}", line)
  } else {
    format!("{}://{}", default_scheme, line)
  };
  let parsed = platform::parse_account_proxy(&candidate).ok()??;
  Some(platform::format_account_proxy(&parsed))
}

fn parse_source_lines(text: &str, source_url: &str) -> Vec<String> {
  let default_scheme = if source_url.to_ascii_lowercase().contains("socks5") {
    "socks5"
  } else if source_url.to_ascii_lowercase().contains("http") {
    "http"
  } else {
    ""
  };
  let mut out = Vec::new();
  for line in text.lines() {
    if out.len() >= 400 {
      break;
    }
    if let Some(proxy) = normalize_candidate(line, default_scheme) {
      out.push(proxy);
    }
  }
  out
}

async fn fetch_source_text(client: &reqwest::Client, url: &str) -> Result<String, String> {
  let resp = client
    .get(url)
    .send()
    .await
    .map_err(|err| format!("请求失败: {err}"))?;
  if !resp.status().is_success() {
    return Err(format!("HTTP {}", resp.status().as_u16()));
  }
  resp.text().await.map_err(|err| format!("读取响应失败: {err}"))
}

pub async fn fetch_free_proxies(
  sources: &[String],
  max_nodes: usize,
  only_alive: bool,
) -> Result<FreeProxyFetchResult, String> {
  let source_list: Vec<(String, String)> = if sources.iter().all(|s| s.trim().is_empty()) {
    BUILTIN_SOURCES
      .iter()
      .map(|(url, scheme)| (url.to_string(), scheme.to_string()))
      .collect()
  } else {
    sources
      .iter()
      .map(|s| s.trim().to_string())
      .filter(|s| !s.is_empty())
      .map(|url| {
        let scheme = if url.to_ascii_lowercase().contains("socks5") {
          "socks5"
        } else if url.to_ascii_lowercase().contains("http") {
          "http"
        } else {
          ""
        };
        (url, scheme.to_string())
      })
      .collect()
  };
  if source_list.is_empty() {
    return Err("没有可用的免费代理源".to_string());
  }
  let client = platform::new_reqwest_client_builder()
    .user_agent("Mozilla/5.0 (Linux; Android 14) MAAM/1.0")
    .connect_timeout(Duration::from_secs(8))
    .timeout(Duration::from_secs(15))
    .redirect(reqwest::redirect::Policy::limited(2))
    .build()
    .map_err(|err| format!("初始化网络客户端失败: {err}"))?;

  let fetch_results = stream::iter(source_list.into_iter().map(|(url, _scheme)| {
    let client = client.clone();
    async move {
      let text = fetch_source_text(&client, &url).await;
      (url, text)
    }
  }))
  .buffer_unordered(source_list_len_guard())
  .collect::<Vec<_>>()
  .await;

  let mut sources_used = Vec::new();
  let mut seen = HashSet::new();
  let mut candidates = Vec::new();
  for (url, result) in fetch_results {
    let Ok(text) = result else {
      continue;
    };
    let parsed = parse_source_lines(&text, &url);
    if parsed.is_empty() {
      continue;
    }
    sources_used.push(url);
    for proxy in parsed {
      if seen.insert(proxy.clone()) {
        candidates.push(proxy);
      }
    }
    if candidates.len() >= 800 {
      break;
    }
  }
  if candidates.is_empty() {
    return Err("无法从免费代理源获取到代理列表，请检查网络连接".to_string());
  }
  let total_fetched = candidates.len();
  let max_keep = max_nodes.clamp(1, 200);
  let probe_limit = (max_keep.saturating_mul(8)).clamp(20, 480);
  let candidates: Vec<String> = candidates.into_iter().take(probe_limit).collect();

  let semaphore = Arc::new(tokio::sync::Semaphore::new(48));
  let items = stream::iter(candidates.into_iter().map(|proxy| {
    let semaphore = Arc::clone(&semaphore);
    async move {
      let Ok(permit) = semaphore.acquire_owned().await else {
        return FreeProxyTestItem {
          proxy,
          ok: false,
          latency_ms: 0,
          message: "并发队列已关闭".to_string(),
        };
      };
      let outcome = platform::test_proxy_node_latency(&proxy).await;
      drop(permit);
      match outcome {
        Ok(result) => FreeProxyTestItem {
          proxy,
          ok: result.ok,
          latency_ms: result.latency_ms,
          message: result.message,
        },
        Err(err) => FreeProxyTestItem {
          proxy,
          ok: false,
          latency_ms: 0,
          message: err,
        },
      }
    }
  }))
  .buffer_unordered(48)
  .collect::<Vec<_>>()
  .await;

  let alive_count = items.iter().filter(|item| item.ok).count();
  let mut ordered = items;
  ordered.sort_by(|a, b| match (a.ok, b.ok) {
    (true, false) => std::cmp::Ordering::Less,
    (false, true) => std::cmp::Ordering::Greater,
    (true, true) => a.latency_ms.cmp(&b.latency_ms),
    (false, false) => a.proxy.cmp(&b.proxy),
  });
  if only_alive {
    ordered.retain(|item| item.ok);
  }
  ordered.truncate(max_keep);
  Ok(FreeProxyFetchResult {
    proxies: ordered,
    total_fetched,
    alive_count,
    sources_used,
    fetched_at_ms: crate::storage::now_ms(),
  })
}

fn source_list_len_guard() -> usize {
  8
}
