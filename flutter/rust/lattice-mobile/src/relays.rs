//! The relay servers the transport uses, and their addresses. Their late
//! address-check packets look like incoming connections that then fail.

use std::net::IpAddr;
use std::time::Duration;

use tokio::sync::Mutex;
use tokio::task::JoinSet;
use tokio::time::{timeout_at, Instant};

/// Shortest time between two rounds of address lookups.
pub(crate) const LOOKUP_INTERVAL: Duration = Duration::from_secs(60);
/// Longest time one round of lookups may take.
pub(crate) const LOOKUP_TIMEOUT: Duration = Duration::from_secs(5);

/// Host names of the relay servers the transport is configured with.
pub(crate) fn configured_hosts() -> Vec<String> {
    let urls: Vec<iroh::RelayUrl> = iroh::RelayMode::Default.relay_map().urls();
    urls.iter()
        .filter_map(|url| url.host_str())
        // An IPv6 literal is written in brackets in a URL.
        .map(|host| host.trim_matches(['[', ']']).to_owned())
        .collect()
}

/// The relay servers and their last known IP addresses.
pub(crate) struct RelayServers {
    hosts: Vec<String>,
    /// Held for a whole round, so that concurrent callers share its result.
    state: Mutex<State>,
}

struct State {
    /// When the last round of lookups started.
    started: Option<Instant>,
    /// Addresses of each host, in the order of `hosts`.
    addrs: Vec<Vec<IpAddr>>,
}

impl RelayServers {
    pub(crate) fn new(hosts: Vec<String>) -> Self {
        let state = State {
            started: None,
            addrs: vec![Vec::new(); hosts.len()],
        };
        Self {
            hosts,
            state: Mutex::new(state),
        }
    }

    /// Whether `ip` is an address of a relay server. Looks the hosts up first
    /// if the last round started at least LOOKUP_INTERVAL ago, or never ran.
    pub(crate) async fn contains(&self, ip: IpAddr) -> bool {
        let mut state = self.state.lock().await;
        let due = match state.started {
            Some(at) => at.elapsed() >= LOOKUP_INTERVAL,
            None => true,
        };
        if due && !self.hosts.is_empty() {
            self.look_up(&mut state).await;
        }
        let ip = ip.to_canonical();
        state.addrs.iter().flatten().any(|known| *known == ip)
    }

    /// One round: all hosts at once, keeping what arrives in time. A host that
    /// fails or gives nothing keeps its earlier addresses.
    async fn look_up(&self, state: &mut State) {
        let started = Instant::now();
        state.started = Some(started);
        let mut lookups = JoinSet::new();
        for (i, host) in self.hosts.iter().cloned().enumerate() {
            lookups.spawn(async move {
                let found: Vec<IpAddr> = match tokio::net::lookup_host((host.as_str(), 0)).await {
                    Ok(addrs) => addrs.map(|a| a.ip().to_canonical()).collect(),
                    Err(_) => Vec::new(),
                };
                (i, found)
            });
        }
        // Lookups still running at the deadline are dropped with the set.
        while let Ok(Some(done)) = timeout_at(started + LOOKUP_TIMEOUT, lookups.join_next()).await {
            if let Ok((i, found)) = done {
                if !found.is_empty() {
                    state.addrs[i] = found;
                }
            }
        }
    }
}

// Every host here is a literal address or cannot be looked up: no DNS needed.
#[cfg(test)]
mod tests {
    use super::*;

    fn servers(hosts: &[&str]) -> RelayServers {
        RelayServers::new(hosts.iter().map(|h| h.to_string()).collect())
    }

    fn ip(s: &str) -> IpAddr {
        s.parse().unwrap()
    }

    #[tokio::test]
    async fn contains_matches_exact_addresses_only() {
        let relays = servers(&["192.0.2.10", "2001:db8::10"]);
        for known in ["192.0.2.10", "::ffff:192.0.2.10", "2001:db8::10"] {
            assert!(relays.contains(ip(known)).await, "{known}");
        }
        for other in ["192.0.2.11", "2001:db8::11"] {
            assert!(!relays.contains(ip(other)).await, "{other}");
        }
    }

    #[tokio::test]
    async fn no_hosts_contain_nothing() {
        let relays = servers(&[]);
        for any in ["192.0.2.10", "2001:db8::10"] {
            assert!(!relays.contains(ip(any)).await, "{any}");
        }
    }

    #[tokio::test]
    async fn a_failed_lookup_keeps_the_earlier_address() {
        let mut relays = servers(&["192.0.2.10"]);
        assert!(relays.contains(ip("192.0.2.10")).await);
        // A name with a NUL byte is refused without a query.
        relays.hosts = vec!["bad\0host".into()];
        relays.state.lock().await.started = None;
        assert!(relays.contains(ip("192.0.2.10")).await);
        assert!(relays.state.lock().await.started.is_some(), "a round ran");
    }

    #[tokio::test(start_paused = true)]
    async fn a_new_round_starts_only_after_the_interval() {
        let mut relays = servers(&["192.0.2.10"]);
        assert!(relays.contains(ip("192.0.2.10")).await);
        relays.hosts = vec!["192.0.2.11".into()];

        tokio::time::advance(LOOKUP_INTERVAL - Duration::from_secs(1)).await;
        assert!(!relays.contains(ip("192.0.2.11")).await);

        tokio::time::advance(Duration::from_secs(1)).await;
        assert!(relays.contains(ip("192.0.2.11")).await);
        assert!(!relays.contains(ip("192.0.2.10")).await, "replaced");
    }

    #[test]
    fn configured_hosts_are_bare_hosts() {
        let hosts = configured_hosts();
        assert!(!hosts.is_empty());
        for host in hosts {
            assert!(!host.is_empty());
            assert!(!host.contains(['/', '[', ']']), "{host}");
        }
    }
}
