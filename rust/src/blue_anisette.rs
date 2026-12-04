//! Blue: anisette with backup servers.
//!
//! Signing in to Apple needs anisette data, which RustPush fetches from a
//! community anisette v3 server. Upstream uses a single hard-coded server, so
//! when it goes down (or its certificate lapses, as ani.sidestore.io's did on
//! 2026-12-04) nobody can sign in. This provider tries each server in turn and
//! sticks with the first one that works.
//!
//! Upstream's client also panics (unwrap) when Apple rejects what a server
//! sends, as happened with ani.sidestore.zip on 2026-12-04. A panic from one
//! server is caught and treated like any other failure.
//!
//! The servers are stateless: the device's provisioning data (adi.pb) lives in
//! our own state file, which every server shares, so switching is safe.

use std::{collections::HashMap, panic::AssertUnwindSafe, path::PathBuf, sync::Arc};

use futures::FutureExt;
use log::warn;
use omnisette::{remote_anisette_v3::RemoteAnisetteProviderV3, AnisetteClient, AnisetteError, AnisetteProvider};
use rustpush::{ArcAnisetteClient, LoginClientInfo};
use tokio::sync::Mutex;

/// Tried in order. All are run by the SideStore project and listed in
/// https://github.com/SideStore/anisette-servers, on separate domains and
/// certificates so one lapse can't take them all out.
pub const ANISETTE_SERVERS: &[&str] = &[
    "https://ani.sidestore.io",
    "https://ani.sidestore.zip",
    "https://ani.846969.xyz",
];

pub struct BlueAnisetteProvider {
    servers: Vec<(&'static str, RemoteAnisetteProviderV3)>,
    /// The server that last worked; tried first next time.
    current: usize,
}

pub type DefaultAnisetteProvider = BlueAnisetteProvider;

pub fn default_provider(info: LoginClientInfo, path: PathBuf) -> ArcAnisetteClient<DefaultAnisetteProvider> {
    let servers = ANISETTE_SERVERS
        .iter()
        .map(|url| (*url, RemoteAnisetteProviderV3::new(url.to_string(), info.clone(), path.clone())))
        .collect();
    Arc::new(Mutex::new(AnisetteClient::new(BlueAnisetteProvider { servers, current: 0 })))
}

impl AnisetteProvider for BlueAnisetteProvider {
    async fn get_anisette_headers(&mut self) -> Result<HashMap<String, String>, AnisetteError> {
        let count = self.servers.len();
        let mut last_error = None;
        for attempt in 0..count {
            let index = (self.current + attempt) % count;
            let (url, server) = &mut self.servers[index];
            let result = AssertUnwindSafe(server.get_anisette_headers()).catch_unwind().await;
            match result {
                Ok(Ok(headers)) => {
                    self.current = index;
                    return Ok(headers);
                }
                Ok(Err(err)) => {
                    warn!("Anisette server {url} failed, trying the next one: {err}");
                    last_error = Some(err);
                }
                Err(panic) => {
                    let message = panic
                        .downcast_ref::<&str>()
                        .map(|s| s.to_string())
                        .or_else(|| panic.downcast_ref::<String>().cloned())
                        .unwrap_or_else(|| "unknown panic".to_string());
                    warn!("Anisette server {url} crashed, trying the next one: {message}");
                    // Drop its half-finished state; the next try reloads it from disk.
                    server.state = None;
                    last_error = Some(AnisetteError::InvalidArgument(format!("Anisette server {url} failed: {message}")));
                }
            }
        }
        Err(last_error.expect("at least one anisette server"))
    }
}
