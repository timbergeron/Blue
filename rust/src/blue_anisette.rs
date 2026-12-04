//! Blue: anisette with backup servers.
//!
//! Signing in to Apple needs anisette data, which RustPush fetches from a
//! community anisette v3 server. Upstream uses a single hard-coded server, so
//! when it goes down (its certificate lapsed on 2026-12-04) or Apple stops
//! accepting it (also 2026-12-04, see ANISETTE_SERVERS) nobody can sign in. This provider tries each server in turn and
//! sticks with the first one that works.
//!
//! Each server emulates one particular Mac. Apple refuses machine provisioning
//! (error -29003, "possible environment mismatch") when the request claims to
//! come from a different Mac than the one the server emulates, and upstream's
//! client sends the user's own Mac identity. As the v3 protocol intends, Blue
//! asks each server for its identity (/v3/client_info) and provisions with it.
//!
//! Upstream's client also panics (unwrap) when Apple rejects a provisioning
//! step. A panic from one server is caught and treated like any other failure.
//!
//! The servers are stateless: the device's provisioning data (adi.pb) lives in
//! our own state file, which every server shares, so switching is safe.

use std::{collections::HashMap, panic::AssertUnwindSafe, path::PathBuf, sync::Arc, time::Duration};

use futures::FutureExt;
use log::{info, warn};
use omnisette::{remote_anisette_v3::RemoteAnisetteProviderV3, AnisetteClient, AnisetteError, AnisetteProvider};
use rustpush::{ArcAnisetteClient, LoginClientInfo};
use serde::Deserialize;
use tokio::sync::Mutex;

/// Tried in order; all listed in https://github.com/SideStore/anisette-servers.
///
/// Only the newer "akd" style servers work: as of 2026-12-04 Apple rejects
/// machine provisioning from every older Xcode-style server (ani.sidestore.io
/// and its mirrors, ani.npeg.us, ...) with -29003 "possible environment
/// mismatch". Each of these was checked to complete provisioning that day.
/// They're on separate operators and certificates, so one outage can't take
/// them all out.
pub const ANISETTE_SERVERS: &[&str] = &[
    "https://new.ani.sidestore.io",   // SideStore
    "https://mac-ani.jkcoxson.com",   // jkcoxson (SideStore developer)
    "https://anisette.lillq.me",      // community
];

struct Server {
    url: &'static str,
    /// Built on first use, once we know which Mac the server emulates.
    provider: Option<RemoteAnisetteProviderV3>,
}

pub struct BlueAnisetteProvider {
    servers: Vec<Server>,
    info: LoginClientInfo,
    path: PathBuf,
    /// The server that last worked; tried first next time.
    current: usize,
}

pub type DefaultAnisetteProvider = BlueAnisetteProvider;

pub fn default_provider(info: LoginClientInfo, path: PathBuf) -> ArcAnisetteClient<DefaultAnisetteProvider> {
    let servers = ANISETTE_SERVERS.iter().map(|url| Server { url, provider: None }).collect();
    Arc::new(Mutex::new(AnisetteClient::new(BlueAnisetteProvider { servers, info, path, current: 0 })))
}

#[derive(Deserialize)]
struct ServerIdentity {
    client_info: String,
    user_agent: String,
}

/// The Mac identity a v3 server emulates.
async fn server_identity(url: &str) -> Result<ServerIdentity, AnisetteError> {
    let client = reqwest::Client::builder().timeout(Duration::from_secs(20)).build()?;
    Ok(client.get(format!("{url}/v3/client_info")).send().await?.error_for_status()?.json().await?)
}

/// Our login info, but presenting the server's Mac identity to Apple.
fn info_for_server(info: &LoginClientInfo, identity: ServerIdentity) -> LoginClientInfo {
    let mut info = info.clone();
    info.mme_client_info = identity.client_info;
    info.akd_user_agent = identity.user_agent;
    // Hardware headers (our Mac's serial number) would contradict the server's Mac.
    info.hardware_headers = HashMap::new();
    info
}

fn panic_message(panic: &(dyn std::any::Any + Send)) -> String {
    panic
        .downcast_ref::<&str>()
        .map(|s| s.to_string())
        .or_else(|| panic.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "unknown panic".to_string())
}

impl AnisetteProvider for BlueAnisetteProvider {
    async fn get_anisette_headers(&mut self) -> Result<HashMap<String, String>, AnisetteError> {
        let count = self.servers.len();
        let mut last_error = None;
        for attempt in 0..count {
            let index = (self.current + attempt) % count;
            let server = &mut self.servers[index];
            let url = server.url;

            if server.provider.is_none() {
                match server_identity(url).await {
                    Ok(identity) => {
                        info!("Anisette server {url} emulates {} ({})", identity.client_info, identity.user_agent);
                        let info = info_for_server(&self.info, identity);
                        server.provider = Some(RemoteAnisetteProviderV3::new(url.to_string(), info, self.path.clone()));
                    }
                    Err(err) => {
                        warn!("Anisette server {url} is unreachable, trying the next one: {err}");
                        last_error = Some(err);
                        continue;
                    }
                }
            }
            let provider = server.provider.as_mut().unwrap();

            match AssertUnwindSafe(provider.get_anisette_headers()).catch_unwind().await {
                Ok(Ok(headers)) => {
                    self.current = index;
                    return Ok(headers);
                }
                Ok(Err(err)) => {
                    warn!("Anisette server {url} failed, trying the next one: {err}");
                    last_error = Some(err);
                }
                Err(panic) => {
                    let message = panic_message(&*panic);
                    warn!("Anisette server {url} crashed, trying the next one: {message}");
                    // Drop its half-finished state; the next try reloads it from disk.
                    provider.state = None;
                    last_error = Some(AnisetteError::InvalidArgument(format!("Anisette server {url} failed: {message}")));
                }
            }
        }
        Err(last_error.expect("at least one anisette server"))
    }
}
