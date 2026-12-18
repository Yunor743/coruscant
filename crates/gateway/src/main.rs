//! gateway - expose a remote LLM service on a local key-less port.
//!
//! Every Coruscant VM reaches the host's 127.0.0.1:11434 as localhost:11434
//! (hosts/common/host-port-forward.nix) and expects an OpenAI-compatible API
//! there. The gateway listens on that port (by default) and relays every
//! request to the upstream service, adding the API key itself: the key stays
//! on the host, the guests remain credential-less.
//!
//! It is a transparent HTTP reverse proxy (streaming responses included), so
//! any API served by the upstream works: OpenAI-compatible (/v1/...), Ollama
//! (/api/...), LiteLLM, OpenRouter.
//!
//! The only thing it adds is the `coruscant-default` model: a stable name the
//! guests can use whatever the upstream serves. It is listed first by
//! /v1/models (and Ollama's /api/tags) and requests naming it are rewritten
//! to the real model: --default-model, else the upstream's first model.

use std::env;
use std::error::Error;
use std::net::{IpAddr, SocketAddr};
use std::process::exit;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use axum::body::{to_bytes, Body};
use axum::extract::{Request, State};
use axum::http::header::{HeaderMap, HeaderValue, ACCEPT_ENCODING, AUTHORIZATION, CONTENT_LENGTH, CONTENT_TYPE, HOST};
use axum::http::{Method, StatusCode};
use axum::response::Response;
use axum::Router;
use serde_json::Value;
use url::Url;

const HELP: &str = "\
gateway - expose a remote LLM service on a local key-less port

Usage:
  gateway [--key <API key>] [--default-model <model>] <upstream> [<listen>]

Arguments:
  <upstream>  The LLM service to connect to:
                PORT             11434            -> http://127.0.0.1:11434
                IP[:PORT]        10.0.0.5         -> http://10.0.0.5:11434
                DOMAIN[:PORT]    llm.example.com  -> https://llm.example.com
                URL              https://openrouter.ai/api/v1
                openrouter       shortcut for https://openrouter.ai/api/v1
              Without a scheme: https for a domain without port (or with
              port 443), http otherwise; an IP / localhost without port gets
              port 11434. A trailing /v1 is optional.
  <listen>    INTERFACE:PORT (or just PORT) opened on this machine, serving
              the upstream WITHOUT any API key (default: 127.0.0.1:11434)

Options:
  -k, --key <API key>   Key of the upstream service, sent as
                        'Authorization: Bearer <key>' on every request
  --default-model <model>
                        Upstream model behind the 'coruscant-default' model
                        (default: the first model listed by the upstream)
  -h, --help            Show this help

The 'coruscant-default' model:
  Always exposed, first in GET /v1/models (and Ollama's /api/tags). Requests
  whose model is 'coruscant-default' are sent to the upstream with the real
  model name; every other model is relayed untouched.

Supported upstream APIs (the proxy is transparent, every path is relayed):
  OpenAI-compatible, Ollama, LiteLLM, OpenRouter

Environment:
  CORUSCANT_GATEWAY_KEY   Same as --key, without exposing it in ps / shell
                          history (--key wins when both are given)
";

// Model name always served by the gateway, whatever the upstream offers.
const ALIAS: &str = "coruscant-default";
const DEFAULT_LISTEN: &str = "127.0.0.1:11434";
// Port assumed for an IP / localhost upstream given without one (Ollama's).
const DEFAULT_LOCAL_PORT: u16 = 11434;
// Request bodies are buffered (chat payloads, possibly with inline images).
const MAX_REQUEST_BODY: usize = 256 * 1024 * 1024;

// Connection-scoped headers: never relayed in either direction.
const HOP_BY_HOP: &[&str] = &[
    "connection",
    "keep-alive",
    "proxy-authenticate",
    "proxy-authorization",
    "te",
    "trailer",
    "transfer-encoding",
    "upgrade",
];

struct Gateway {
    client: reqwest::Client,
    // Upstream origin + path prefix, without trailing slash nor /v1.
    base: String,
    auth: Option<HeaderValue>,
    // Target of the alias: --default-model...
    configured: Option<String>,
    // ...else the upstream's first model, resolved once (at startup, or on
    // first need when the upstream was not up yet) and then kept, so the
    // alias does not move when the upstream's list changes.
    discovered: Mutex<Option<String>>,
}

impl Gateway {
    fn known_default(&self) -> Option<String> {
        self.configured.clone().or_else(|| self.discovered.lock().unwrap().clone())
    }

    async fn default_model(&self) -> Option<String> {
        if let Some(m) = self.known_default() {
            return Some(m);
        }
        let mut req = self.client.get(format!("{}/v1/models", self.base)).timeout(Duration::from_secs(10));
        if let Some(auth) = &self.auth {
            req = req.header(AUTHORIZATION, auth.clone());
        }
        let resp = req.send().await.ok().filter(|r| r.status().is_success())?;
        let json: Value = serde_json::from_slice(&resp.bytes().await.ok()?).ok()?;
        let first = first_model(&json)?;
        Some(self.discovered.lock().unwrap().get_or_insert(first).clone())
    }
}

/// First id of an OpenAI-style model list (`{"data":[{"id":...}]}`).
fn first_model(list: &Value) -> Option<String> {
    list.get("data")?.as_array()?.iter().find_map(|m| m.get("id")?.as_str()).map(str::to_string)
}

/// Put the alias first in a model list (`field` = "data" for /v1/models,
/// "models" for Ollama's /api/tags; `keys` = the fields naming a model).
/// The entry is a copy of the target's one (context length, capabilities...)
/// under the alias name. Without a known `target`, the list's first model is
/// used. Returns the target, None when there is nothing to alias.
fn add_alias(list: &mut Value, field: &str, keys: &[&str], target: Option<String>) -> Option<String> {
    let models = list.get_mut(field)?.as_array_mut()?;
    let name = |m: &Value| m.get(keys[0]).and_then(Value::as_str).map(str::to_string);
    if models.iter().any(|m| name(m).as_deref() == Some(ALIAS)) {
        return target;
    }
    let target = target.or_else(|| models.iter().find_map(name))?;
    let mut entry = models
        .iter()
        .find(|m| name(m).as_deref() == Some(target.as_str()))
        .cloned()
        .unwrap_or_else(|| serde_json::json!({ "object": "model", "owned_by": "coruscant" }));
    for key in keys {
        entry[*key] = Value::from(ALIAS);
    }
    models.insert(0, entry);
    Some(target)
}

/// The parsed body when it is a JSON request for the alias model.
fn alias_request(body: &[u8]) -> Option<Value> {
    // Cheap pre-check: only bodies naming the alias are parsed at all.
    if !body.windows(ALIAS.len()).any(|w| w == ALIAS.as_bytes()) {
        return None;
    }
    let json: Value = serde_json::from_slice(body).ok()?;
    (json.get("model")?.as_str()? == ALIAS).then_some(json)
}

fn die(msg: &str) -> ! {
    eprintln!("[gateway] {msg}");
    exit(1);
}

/// Split `PORT[/path]` into the port digits and the (possibly empty) path.
fn bare_port(spec: &str) -> Option<(&str, &str)> {
    let end = spec.find('/').unwrap_or(spec.len());
    let (port, rest) = spec.split_at(end);
    (!port.is_empty() && port.bytes().all(|b| b.is_ascii_digit())).then_some((port, rest))
}

/// Resolve the `<upstream>` argument into the base every incoming path is
/// appended to. A trailing `/v1` is dropped: clients already send `/v1/...`
/// (OpenAI-compatible) or `/api/...` (Ollama) themselves.
fn parse_upstream(spec: &str) -> Result<String, String> {
    let spec = spec.trim();
    let parse = |s: String| s.parse::<Url>().map_err(|e| format!("invalid upstream '{spec}': {e}"));

    let mut url = if spec.eq_ignore_ascii_case("openrouter") {
        parse("https://openrouter.ai/api/v1".into())?
    } else if spec.contains("://") {
        parse(spec.to_string())?
    } else if let Some((port, rest)) = bare_port(spec) {
        // PORT[/path]: a bare number would otherwise parse as an IPv4 address.
        let port: u16 = port.parse().map_err(|_| format!("invalid upstream port '{port}'"))?;
        parse(format!("http://127.0.0.1:{port}{rest}"))?
    } else {
        // Url drops default ports, so the explicit port is read textually.
        let authority = spec.split('/').next().unwrap_or("");
        let port = authority
            .rsplit_once(':')
            .map(|(_, p)| p)
            .filter(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit()));
        match port {
            Some("443") => parse(format!("https://{spec}"))?,
            Some(_) => parse(format!("http://{spec}"))?,
            None => {
                let mut url = parse(format!("http://{spec}"))?;
                let local = match url.host() {
                    Some(url::Host::Domain(d)) => d == "localhost" || !d.contains('.'),
                    Some(_) => true,
                    None => return Err(format!("invalid upstream '{spec}': no host")),
                };
                if local {
                    let _ = url.set_port(Some(DEFAULT_LOCAL_PORT));
                    url
                } else {
                    parse(format!("https://{spec}"))?
                }
            }
        }
    };

    if !matches!(url.scheme(), "http" | "https") {
        return Err(format!("invalid upstream '{spec}': only http:// and https:// are supported"));
    }
    let Some(host) = url.host_str().map(str::to_ascii_lowercase) else {
        return Err(format!("invalid upstream '{spec}': no host"));
    };

    let mut prefix = url.path().trim_end_matches('/').to_string();
    if let Some(stripped) = prefix.strip_suffix("/v1") {
        prefix = stripped.to_string();
    }
    // OpenRouter serves its API under /api (https://openrouter.ai/api/v1).
    if prefix.is_empty() && (host == "openrouter.ai" || host == "www.openrouter.ai") {
        prefix = "/api".into();
    }
    url.set_path(&prefix);
    url.set_query(None);
    url.set_fragment(None);
    Ok(url.as_str().trim_end_matches('/').to_string())
}

/// `INTERFACE:PORT`, or just `PORT` (bound on 127.0.0.1).
async fn parse_listen(spec: &str) -> Result<SocketAddr, String> {
    if let Ok(port) = spec.parse::<u16>() {
        return Ok(SocketAddr::from(([127, 0, 0, 1], port)));
    }
    if let Ok(addr) = spec.parse::<SocketAddr>() {
        return Ok(addr);
    }
    tokio::net::lookup_host(spec)
        .await
        .ok()
        .and_then(|mut addrs| addrs.next())
        .ok_or_else(|| format!("invalid listen address '{spec}' (expect INTERFACE:PORT)"))
}

/// True when the upstream is the gateway's own listening socket (it would
/// relay to itself forever).
fn is_self(base: &str, listen: SocketAddr) -> bool {
    let Ok(url) = base.parse::<Url>() else { return false };
    if url.port_or_known_default() != Some(listen.port()) {
        return false;
    }
    let ip = match url.host() {
        Some(url::Host::Domain("localhost")) => return listen.ip().is_loopback() || listen.ip().is_unspecified(),
        Some(url::Host::Domain(_)) | None => return false,
        Some(url::Host::Ipv4(ip)) => IpAddr::V4(ip),
        Some(url::Host::Ipv6(ip)) => IpAddr::V6(ip),
    };
    ip == listen.ip() || (ip.is_loopback() && (listen.ip().is_loopback() || listen.ip().is_unspecified()))
}

/// reqwest's Display stops at "error sending request": append the causes
/// (connection refused, certificate error...).
fn error_chain(e: &dyn Error) -> String {
    let mut msg = e.to_string();
    let mut source = e.source();
    while let Some(s) = source {
        msg.push_str(": ");
        msg.push_str(&s.to_string());
        source = s.source();
    }
    msg
}

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out
}

/// Error produced by the gateway itself, in the OpenAI error envelope.
fn gateway_error(status: StatusCode, msg: &str) -> Response {
    let body = format!(
        "{{\"error\":{{\"message\":\"{}\",\"type\":\"gateway_error\",\"code\":{}}}}}",
        json_escape(msg),
        status.as_u16()
    );
    let mut resp = Response::new(Body::from(body));
    *resp.status_mut() = status;
    resp.headers_mut().insert(CONTENT_TYPE, HeaderValue::from_static("application/json"));
    resp
}

fn relayed(headers: &HeaderMap, also_skip: &[&str]) -> HeaderMap {
    let mut out = HeaderMap::with_capacity(headers.len());
    for (name, value) in headers {
        let n = name.as_str();
        if HOP_BY_HOP.contains(&n) || also_skip.contains(&n) {
            continue;
        }
        out.append(name.clone(), value.clone());
    }
    out
}

async fn forward(State(gw): State<Arc<Gateway>>, req: Request) -> Response {
    let (parts, body) = req.into_parts();
    let path = parts.uri.path_and_query().map(|p| p.as_str()).unwrap_or("/");
    let mut line = format!("{} {}", parts.method, parts.uri.path());
    // Model listings get the alias added (OpenAI: data[].id, Ollama: models[].name).
    let listing = match (&parts.method, parts.uri.path().trim_end_matches('/')) {
        (&Method::GET, "/v1/models") => Some(("data", &["id"][..])),
        (&Method::GET, "/api/tags") => Some(("models", &["name", "model"][..])),
        _ => None,
    };

    let body = match to_bytes(body, MAX_REQUEST_BODY).await {
        Ok(b) => b,
        Err(e) => {
            eprintln!("[gateway] {line} -> 413 (request body: {e})");
            return gateway_error(StatusCode::PAYLOAD_TOO_LARGE, &format!("gateway: cannot read request body: {e}"));
        }
    };

    let body = match alias_request(&body) {
        Some(mut json) if parts.method == Method::POST => {
            let Some(model) = gw.default_model().await else {
                eprintln!("[gateway] {line} -> 503 ({ALIAS} unresolved)");
                return gateway_error(
                    StatusCode::SERVICE_UNAVAILABLE,
                    &format!("gateway: cannot resolve '{ALIAS}': the upstream lists no model (GET /v1/models); start the gateway with --default-model"),
                );
            };
            line.push_str(&format!(" [{ALIAS} = {model}]"));
            json["model"] = Value::from(model);
            json.to_string().into()
        }
        _ => body,
    };

    // Host and Content-Length are recomputed for the upstream request.
    let mut skip = vec![HOST.as_str(), CONTENT_LENGTH.as_str()];
    if listing.is_some() {
        // The listing is edited: ask for it uncompressed.
        skip.push(ACCEPT_ENCODING.as_str());
    }
    let mut headers = relayed(&parts.headers, &skip);
    if let Some(auth) = &gw.auth {
        headers.insert(AUTHORIZATION, auth.clone());
    }

    let sent = gw
        .client
        .request(parts.method, format!("{}{}", gw.base, path))
        .headers(headers)
        .body(body)
        .send()
        .await;
    match sent {
        Ok(upstream) => {
            let status = upstream.status();
            eprintln!("[gateway] {line} -> {}", status.as_u16());
            if let Some((field, keys)) = listing.filter(|_| status.is_success()) {
                let headers = relayed(upstream.headers(), &[CONTENT_LENGTH.as_str()]);
                let raw = match upstream.bytes().await {
                    Ok(b) => b,
                    Err(e) => return gateway_error(StatusCode::BAD_GATEWAY, &format!("gateway: upstream reply interrupted: {}", error_chain(&e))),
                };
                // Anything that is not the expected JSON is relayed as is.
                let mut out = raw.clone();
                if let Ok(mut json) = serde_json::from_slice::<Value>(&raw) {
                    // Ollama's list has no "first model" convention of its own:
                    // the alias target comes from /v1/models there too.
                    let target = if field == "data" { gw.known_default() } else { gw.default_model().await };
                    if let Some(target) = add_alias(&mut json, field, keys, target) {
                        if gw.configured.is_none() {
                            gw.discovered.lock().unwrap().get_or_insert(target);
                        }
                        out = json.to_string().into();
                    }
                }
                let mut resp = Response::new(Body::from(out));
                *resp.status_mut() = status;
                *resp.headers_mut() = headers;
                return resp;
            }
            let headers = relayed(upstream.headers(), &[]);
            // Streamed as it arrives: SSE / NDJSON replies are not buffered.
            let mut resp = Response::new(Body::from_stream(upstream.bytes_stream()));
            *resp.status_mut() = status;
            *resp.headers_mut() = headers;
            resp
        }
        Err(e) => {
            let msg = error_chain(&e);
            eprintln!("[gateway] {line} -> 502 ({msg})");
            gateway_error(StatusCode::BAD_GATEWAY, &format!("gateway: upstream unreachable: {msg}"))
        }
    }
}

/// One GET /v1/models at startup: early, explicit feedback on a wrong
/// address or key. Never fatal - the upstream may simply not be up yet.
async fn probe(gw: &Gateway) {
    let mut req = gw.client.get(format!("{}/v1/models", gw.base)).timeout(Duration::from_secs(10));
    if let Some(auth) = &gw.auth {
        req = req.header(AUTHORIZATION, auth.clone());
    }
    match req.send().await {
        Ok(r) if r.status().is_success() => {
            eprintln!("[gateway] upstream reachable (GET /v1/models -> {})", r.status().as_u16());
            let list: Option<Value> = r.bytes().await.ok().and_then(|b| serde_json::from_slice(&b).ok());
            let served = |m: &str| list.as_ref().and_then(|l| l.get("data")?.as_array().map(|a| a.iter().any(|e| e.get("id").and_then(Value::as_str) == Some(m))));
            match (&gw.configured, list.as_ref().and_then(first_model)) {
                (Some(m), _) if served(m) == Some(false) => eprintln!("[gateway] WARNING: {ALIAS} -> {m} (--default-model), which the upstream does not list"),
                (Some(_), _) => {}
                (None, Some(first)) => {
                    eprintln!("[gateway] {ALIAS} -> {first} (first model of the upstream; choose another with --default-model)");
                    *gw.discovered.lock().unwrap() = Some(first);
                }
                (None, None) => eprintln!("[gateway] WARNING: {ALIAS} is unresolved: the upstream lists no model (retried on first use, or pass --default-model)"),
            }
        }
        Ok(r) if matches!(r.status().as_u16(), 401 | 403) => {
            let hint = if gw.auth.is_some() { "the upstream rejected the API key" } else { "the upstream wants an API key: pass --key or CORUSCANT_GATEWAY_KEY" };
            eprintln!("[gateway] WARNING: GET /v1/models -> {} ({hint})", r.status().as_u16());
        }
        Ok(r) => eprintln!("[gateway] WARNING: GET /v1/models -> {} (is this an OpenAI-compatible / Ollama endpoint?)", r.status().as_u16()),
        Err(e) => eprintln!("[gateway] WARNING: upstream unreachable for now: {}", error_chain(&e)),
    }
}

#[tokio::main]
async fn main() {
    let mut key = env::var("CORUSCANT_GATEWAY_KEY").ok().filter(|k| !k.is_empty());
    let mut default_model: Option<String> = None;
    let mut positional: Vec<String> = Vec::new();
    let mut args = env::args().skip(1);
    let mut flags = true;
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "-h" | "--help" if flags => {
                print!("{HELP}");
                return;
            }
            "-k" | "--key" if flags => match args.next() {
                Some(v) => key = Some(v),
                None => die("--key missing value"),
            },
            "--default-model" if flags => match args.next() {
                Some(v) => default_model = Some(v),
                None => die("--default-model missing value"),
            },
            "--" if flags => flags = false,
            a if flags && a.starts_with("--default-model=") => default_model = Some(a["--default-model=".len()..].to_string()),
            a if flags && a.starts_with("--key=") => key = Some(a["--key=".len()..].to_string()),
            a if flags && a.starts_with('-') => die(&format!("unknown option '{a}' (see --help)")),
            _ => positional.push(arg),
        }
    }
    if positional.is_empty() || positional.len() > 2 {
        eprint!("{HELP}");
        exit(1);
    }

    let base = parse_upstream(&positional[0]).unwrap_or_else(|e| die(&e));
    let listen = parse_listen(positional.get(1).map(String::as_str).unwrap_or(DEFAULT_LISTEN))
        .await
        .unwrap_or_else(|e| die(&e));
    if is_self(&base, listen) {
        die(&format!("upstream {base} is the gateway's own listen address {listen}: pick another <listen> port"));
    }

    let auth = key.filter(|k| !k.trim().is_empty()).map(|k| {
        let mut v = HeaderValue::from_str(&format!("Bearer {}", k.trim()))
            .unwrap_or_else(|_| die("the API key contains characters that are invalid in an HTTP header"));
        v.set_sensitive(true);
        v
    });

    // No overall timeout: a generation can legitimately run for a long time.
    // Redirects are returned to the client rather than followed.
    let client = reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(15))
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .unwrap_or_else(|e| die(&format!("cannot initialise the HTTP client: {}", error_chain(&e))));
    let configured = default_model.map(|m| m.trim().to_string()).filter(|m| !m.is_empty());
    if configured.as_deref() == Some(ALIAS) {
        die(&format!("--default-model cannot be '{ALIAS}' itself"));
    }
    let gw = Arc::new(Gateway { client, base, auth, configured, discovered: Mutex::new(None) });

    let listener = tokio::net::TcpListener::bind(listen)
        .await
        .unwrap_or_else(|e| die(&format!("cannot listen on {listen}: {e}")));

    eprintln!(
        "[gateway] http://{listen} -> {} ({})",
        gw.base,
        if gw.auth.is_some() { "API key injected" } else { "no API key" }
    );
    if let Some(m) = &gw.configured {
        eprintln!("[gateway] {ALIAS} -> {m} (--default-model)");
    }
    if !listen.ip().is_loopback() {
        eprintln!("[gateway] WARNING: {listen} is not a loopback address: every machine that can reach it uses the upstream (and its API key) without authentication");
    }
    probe(&gw).await;

    let app = Router::new().fallback(forward).with_state(gw);
    if let Err(e) = axum::serve(listener, app).await {
        die(&format!("server error: {e}"));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn up(spec: &str) -> String {
        parse_upstream(spec).unwrap()
    }

    #[test]
    fn upstream_forms() {
        assert_eq!(up("8080"), "http://127.0.0.1:8080");
        assert_eq!(up("8080/v1"), "http://127.0.0.1:8080");
        assert_eq!(up("8080/llm/v1/"), "http://127.0.0.1:8080/llm");
        assert_eq!(up("10.0.0.5"), "http://10.0.0.5:11434");
        assert_eq!(up("10.0.0.5:4000"), "http://10.0.0.5:4000");
        assert_eq!(up("localhost"), "http://localhost:11434");
        assert_eq!(up("gpu-box:8000"), "http://gpu-box:8000");
        assert_eq!(up("[::1]:8000"), "http://[::1]:8000");
        assert_eq!(up("llm.example.com"), "https://llm.example.com");
        assert_eq!(up("llm.example.com:443"), "https://llm.example.com");
        assert_eq!(up("llm.example.com:80"), "http://llm.example.com");
        assert_eq!(up("llm.example.com:4000/v1"), "http://llm.example.com:4000");
        assert_eq!(up("http://10.0.0.5:4000/v1/"), "http://10.0.0.5:4000");
        assert_eq!(up("https://llm.example.com/litellm"), "https://llm.example.com/litellm");
    }

    #[test]
    fn openrouter_prefix() {
        for spec in ["openrouter", "openrouter.ai", "https://openrouter.ai", "https://openrouter.ai/api/v1"] {
            assert_eq!(up(spec), "https://openrouter.ai/api", "{spec}");
        }
    }

    #[test]
    fn upstream_rejected() {
        assert!(parse_upstream("").is_err());
        assert!(parse_upstream("99999").is_err());
        assert!(parse_upstream("ftp://example.com").is_err());
    }

    #[test]
    fn self_loop() {
        let listen: SocketAddr = "127.0.0.1:11434".parse().unwrap();
        assert!(is_self(&up("11434"), listen));
        assert!(is_self(&up("localhost"), listen));
        assert!(is_self(&up("11434"), "0.0.0.0:11434".parse().unwrap()));
        assert!(!is_self(&up("11435"), listen));
        assert!(!is_self(&up("10.0.0.5"), listen));
    }

    #[test]
    fn alias_listed_first() {
        let list = || serde_json::json!({"object": "list", "data": [{"id": "a", "ctx": 1}, {"id": "b", "ctx": 2}]});
        let ids = |l: &Value| l["data"].as_array().unwrap().iter().map(|m| m["id"].as_str().unwrap().to_string()).collect::<Vec<_>>();

        // nothing configured: the first model, copied under the alias name
        let mut l = list();
        assert_eq!(add_alias(&mut l, "data", &["id"], None).as_deref(), Some("a"));
        assert_eq!(ids(&l), [ALIAS, "a", "b"]);
        assert_eq!(l["data"][0]["ctx"], 1);

        // configured target, listed or not
        let mut l = list();
        assert_eq!(add_alias(&mut l, "data", &["id"], Some("b".into())).as_deref(), Some("b"));
        assert_eq!(l["data"][0]["ctx"], 2);
        let mut l = list();
        add_alias(&mut l, "data", &["id"], Some("zzz".into()));
        assert_eq!(ids(&l), [ALIAS, "a", "b"]);

        // never twice (chained gateways), nothing to alias in an empty list
        add_alias(&mut l, "data", &["id"], None);
        assert_eq!(ids(&l).len(), 3);
        let mut empty = serde_json::json!({"data": []});
        assert_eq!(add_alias(&mut empty, "data", &["id"], None), None);
        assert_eq!(ids(&empty).len(), 0);

        // Ollama /api/tags
        let mut tags = serde_json::json!({"models": [{"name": "q:30b", "model": "q:30b", "size": 7}]});
        add_alias(&mut tags, "models", &["name", "model"], None);
        assert_eq!(tags["models"][0], serde_json::json!({"name": ALIAS, "model": ALIAS, "size": 7}));
    }

    #[test]
    fn alias_request_detection() {
        assert!(alias_request(br#"{"model":"coruscant-default","messages":[]}"#).is_some());
        assert!(alias_request(br#"{"model":"other","messages":[{"content":"coruscant-default"}]}"#).is_none());
        assert!(alias_request(b"coruscant-default not json").is_none());
        // key order is kept when the body is re-serialised
        let mut json = alias_request(br#"{"z":1,"model":"coruscant-default","a":0.7}"#).unwrap();
        json["model"] = Value::from("real");
        assert_eq!(json.to_string(), r#"{"z":1,"model":"real","a":0.7}"#);
    }

    #[test]
    fn error_body_is_json_safe() {
        assert_eq!(json_escape("a\"b\\c\n"), "a\\\"b\\\\c\\u000a");
    }
}
