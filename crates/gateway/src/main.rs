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

use std::env;
use std::error::Error;
use std::net::{IpAddr, SocketAddr};
use std::process::exit;
use std::sync::Arc;
use std::time::Duration;

use axum::body::{to_bytes, Body};
use axum::extract::{Request, State};
use axum::http::header::{HeaderMap, HeaderValue, AUTHORIZATION, CONTENT_LENGTH, CONTENT_TYPE, HOST};
use axum::http::StatusCode;
use axum::response::Response;
use axum::Router;
use url::Url;

const HELP: &str = "\
gateway - expose a remote LLM service on a local key-less port

Usage:
  gateway [--key <API key>] <upstream> [<listen>]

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
  -h, --help            Show this help

Supported upstream APIs (the proxy is transparent, every path is relayed):
  OpenAI-compatible, Ollama, LiteLLM, OpenRouter

Environment:
  CORUSCANT_GATEWAY_KEY   Same as --key, without exposing it in ps / shell
                          history (--key wins when both are given)
";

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
    let line = format!("{} {}", parts.method, parts.uri.path());

    let body = match to_bytes(body, MAX_REQUEST_BODY).await {
        Ok(b) => b,
        Err(e) => {
            eprintln!("[gateway] {line} -> 413 (request body: {e})");
            return gateway_error(StatusCode::PAYLOAD_TOO_LARGE, &format!("gateway: cannot read request body: {e}"));
        }
    };

    // Host and Content-Length are recomputed for the upstream request.
    let mut headers = relayed(&parts.headers, &[HOST.as_str(), CONTENT_LENGTH.as_str()]);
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
        Ok(r) if r.status().is_success() => eprintln!("[gateway] upstream reachable (GET /v1/models -> {})", r.status().as_u16()),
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
            "--" if flags => flags = false,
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
    let gw = Arc::new(Gateway { client, base, auth });

    let listener = tokio::net::TcpListener::bind(listen)
        .await
        .unwrap_or_else(|e| die(&format!("cannot listen on {listen}: {e}")));

    eprintln!(
        "[gateway] http://{listen} -> {} ({})",
        gw.base,
        if gw.auth.is_some() { "API key injected" } else { "no API key" }
    );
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
    fn error_body_is_json_safe() {
        assert_eq!(json_escape("a\"b\\c\n"), "a\\\"b\\\\c\\u000a");
    }
}
