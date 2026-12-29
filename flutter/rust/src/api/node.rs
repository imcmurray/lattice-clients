//! FRB-bridged surface for the Lattice Node client.
//!
//! Thin wrappers over the `lattice-mobile` facade. Heavy crypto (scrypt KDF, PQ
//! keygen) is pushed onto the runtime's blocking pool so the UI never stalls;
//! async transport work is bridged onto the facade's tokio runtime. Logic and
//! cryptography live below this layer.

use std::future::Future;
use std::sync::Arc;

use flutter_rust_bridge::frb;
use lattice_mobile::{self as lm, runtime, LatticeNode, NodeEvent};

use crate::frb_generated::StreamSink;

/// flutter_rust_bridge initialization hook.
#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Await an async future on the node's tokio runtime from FRB's executor.
async fn on_rt<F, T>(fut: F) -> T
where
    F: Future<Output = T> + Send + 'static,
    T: Send + 'static,
{
    let (tx, rx) = futures::channel::oneshot::channel();
    runtime().spawn(async move {
        let _ = tx.send(fut.await);
    });
    rx.await.expect("runtime task dropped before completing")
}

/// Run a blocking (CPU-bound) closure on the runtime's blocking pool — for
/// scrypt KDF and PQ keygen, which would otherwise stall FRB's worker.
async fn blocking<F, T>(f: F) -> T
where
    F: FnOnce() -> T + Send + 'static,
    T: Send + 'static,
{
    let (tx, rx) = futures::channel::oneshot::channel();
    runtime().spawn_blocking(move || {
        let _ = tx.send(f());
    });
    rx.await.expect("blocking task dropped before completing")
}

// ===========================================================================
// Identity (onboarding / unlock)
// ===========================================================================

/// A freshly generated identity — mnemonic shown once, then stored.
/// `peer_id_hex` is the ROOT PeerId; `fingerprint` the ROOT fingerprint.
pub struct NewIdentity {
    pub mnemonic: String,
    pub peer_id_hex: String,
    pub fingerprint: String,
}

/// Public, non-secret summary of an identity: the ROOT PeerId and ROOT fingerprint.
pub struct IdentitySummary {
    pub peer_id_hex: String,
    pub fingerprint: String,
}

impl From<lm::NewIdentity> for NewIdentity {
    fn from(n: lm::NewIdentity) -> Self {
        Self {
            mnemonic: n.mnemonic,
            peer_id_hex: n.peer_id_hex,
            fingerprint: n.fingerprint,
        }
    }
}

impl From<lm::IdentitySummary> for IdentitySummary {
    fn from(s: lm::IdentitySummary) -> Self {
        Self {
            peer_id_hex: s.peer_id_hex,
            fingerprint: s.fingerprint,
        }
    }
}

/// Generate a brand-new PQ-hybrid identity (not yet persisted).
pub async fn generate_identity() -> Result<NewIdentity, String> {
    blocking(|| lm::generate_identity().map(NewIdentity::from).map_err(|e| e.to_string())).await
}

/// Validate a mnemonic and preview its identity (recovery / confirmation).
pub async fn summarize_mnemonic(mnemonic: String) -> Result<IdentitySummary, String> {
    blocking(move || {
        lm::summarize_mnemonic(&mnemonic)
            .map(IdentitySummary::from)
            .map_err(|e| e.to_string())
    })
    .await
}

/// Encrypt + persist `mnemonic` under `passphrase` to `<dir>/identity.age`.
pub async fn store_identity(
    dir: String,
    mnemonic: String,
    passphrase: String,
) -> Result<IdentitySummary, String> {
    blocking(move || {
        lm::store_identity(&dir, &mnemonic, &passphrase)
            .map(IdentitySummary::from)
            .map_err(|e| e.to_string())
    })
    .await
}

/// Whether an encrypted identity already exists at `dir`.
#[frb(sync)]
pub fn identity_exists(dir: String) -> bool {
    lm::identity_exists(&dir)
}

// ===========================================================================
// Node
// ===========================================================================

/// Opaque handle to a loaded Lattice node, held by the Dart side.
#[frb(opaque)]
pub struct Node {
    inner: Arc<LatticeNode>,
}

impl Node {
    /// Unlock: decrypt the stored identity in `dir` with `passphrase` and build
    /// a node. Network binds lazily on `startListening`/`connect`.
    pub async fn open(dir: String, passphrase: String) -> Result<Node, String> {
        blocking(move || {
            LatticeNode::load(&dir, &passphrase)
                .map(|inner| Node { inner })
                .map_err(|e| e.to_string())
        })
        .await
    }

    /// This node's stable ROOT PeerId, hex-encoded.
    #[frb(sync)]
    pub fn peer_id_hex(&self) -> String {
        self.inner.peer_id_hex()
    }

    /// The ROOT fingerprint (10 groups of 4 hex) — what peers compare out of band.
    #[frb(sync)]
    pub fn fingerprint(&self) -> String {
        self.inner.fingerprint()
    }

    /// The 24-word backup mnemonic — gate behind biometric + explicit intent.
    #[frb(sync)]
    pub fn mnemonic(&self) -> String {
        self.inner.mnemonic()
    }

    /// The dial ticket for this node (binds the transport if needed). Render as QR.
    pub async fn my_ticket(&self) -> Result<String, String> {
        let inner = Arc::clone(&self.inner);
        on_rt(async move { inner.my_ticket().await.map_err(|e| e.to_string()) }).await
    }

    /// Go online + accept connections; emits a `Listening` event with the ticket.
    #[frb(sync)]
    pub fn start_listening(&self) {
        self.inner.start_listening();
    }

    /// Stop accepting new connections; emits `ListeningStopped`.
    #[frb(sync)]
    pub fn stop_listening(&self) {
        self.inner.stop_listening();
    }

    /// Report that the device's network may have changed (needed on Android).
    /// Returns at once and does nothing while the node is offline.
    #[frb(sync)]
    pub fn network_change(&self) {
        let inner = Arc::clone(&self.inner);
        runtime().spawn(async move { inner.network_change().await });
    }

    /// Dial a peer by ticket (runs in the background; watch the event stream).
    #[frb(sync)]
    pub fn connect(&self, ticket: String) {
        self.inner.connect(ticket);
    }

    /// Send a UTF-8 message to a connected peer (by its DEVICE PeerId hex, as in events).
    pub async fn send(&self, peer_id_hex: String, body: String) -> Result<(), String> {
        let inner = Arc::clone(&self.inner);
        on_rt(async move { inner.send(peer_id_hex, body).await.map_err(|e| e.to_string()) }).await
    }

    /// The verified contacts, in the order they were added.
    #[frb(sync)]
    pub fn contacts(&self) -> Result<Vec<ContactInfo>, ContactError> {
        let list = self.inner.contacts().map_err(ContactError::from)?;
        Ok(list.into_iter().map(ContactInfo::from).collect())
    }

    /// Why the contacts could not be loaded, if they could not.
    #[frb(sync)]
    pub fn contacts_error(&self) -> Option<String> {
        self.inner.contacts_error()
    }

    /// After a failed load, set the unreadable file aside and start an empty list.
    pub async fn start_new_contacts(&self) -> Result<(), ContactError> {
        let inner = Arc::clone(&self.inner);
        blocking(move || inner.start_new_contacts().map_err(ContactError::from)).await
    }

    /// Add the root `root_id_hex`, which must have authenticated since the node
    /// was opened, as a contact. Call it only after the user compared the
    /// safety number.
    pub async fn mark_verified(
        &self,
        root_id_hex: String,
        name: String,
    ) -> Result<(), ContactError> {
        let inner = Arc::clone(&self.inner);
        blocking(move || {
            inner
                .mark_verified(&root_id_hex, &name)
                .map_err(ContactError::from)
        })
        .await
    }

    /// Rename a contact.
    pub async fn rename_contact(
        &self,
        root_id_hex: String,
        name: String,
    ) -> Result<(), ContactError> {
        let inner = Arc::clone(&self.inner);
        blocking(move || {
            inner
                .rename_contact(&root_id_hex, &name)
                .map_err(ContactError::from)
        })
        .await
    }

    /// Remove a contact.
    pub async fn remove_contact(&self, root_id_hex: String) -> Result<(), ContactError> {
        let inner = Arc::clone(&self.inner);
        blocking(move || inner.remove_contact(&root_id_hex).map_err(ContactError::from)).await
    }

    /// Whose root `ticket` names, without going online. The error is the text
    /// `connect` reports for the same ticket.
    #[frb(sync)]
    pub fn ticket_owner(&self, ticket: String) -> Result<TicketOwner, String> {
        self.inner.ticket_owner(&ticket).map(TicketOwner::from)
    }

    /// Subscribe to the node's event stream. Spawns a forwarder on the runtime
    /// that pushes each event into Dart until the node is torn down.
    #[frb(sync)]
    pub fn events(&self, sink: StreamSink<LatticeEvent>) {
        let inner = Arc::clone(&self.inner);
        runtime().spawn(async move {
            while let Some(ev) = inner.next_event().await {
                if sink.add(bridge_event(ev)).is_err() {
                    break;
                }
            }
        });
    }
}

// ===========================================================================
// Trust and contacts
// ===========================================================================

/// How far a peer's root is trusted.
pub enum TrustState {
    /// The peer's root is our own root.
    Own,
    /// The root is a contact.
    Verified { name: String },
    /// This device was seen under that contact's root, now has another root.
    KeyChanged { name: String },
    Unverified,
}

impl From<lm::TrustState> for TrustState {
    fn from(t: lm::TrustState) -> Self {
        match t {
            lm::TrustState::Own => Self::Own,
            lm::TrustState::Verified { name } => Self::Verified { name },
            lm::TrustState::KeyChanged { name } => Self::KeyChanged { name },
            lm::TrustState::Unverified => Self::Unverified,
        }
    }
}

/// One verified contact. `verified_at` is in Unix seconds.
pub struct ContactInfo {
    pub root_id_hex: String,
    pub name: String,
    pub fingerprint: String,
    pub verified_at: i64,
}

impl From<lm::ContactInfo> for ContactInfo {
    fn from(c: lm::ContactInfo) -> Self {
        Self {
            root_id_hex: c.root_id_hex,
            name: c.name,
            fingerprint: c.fingerprint,
            verified_at: i64::try_from(c.verified_at).unwrap_or(i64::MAX),
        }
    }
}

/// Why a contacts operation was refused or failed.
pub enum ContactError {
    /// Another root has this name.
    NameTaken {
        existing_fingerprint: String,
        new_fingerprint: String,
    },
    /// The root has not authenticated since the node was opened.
    NotAuthenticated,
    /// The contacts could not be loaded; see `contactsError`.
    NotLoaded,
    /// Anything else, as text.
    Other { message: String },
}

impl From<lm::ContactError> for ContactError {
    fn from(e: lm::ContactError) -> Self {
        match e {
            lm::ContactError::NameTaken {
                existing_fingerprint,
                new_fingerprint,
            } => Self::NameTaken {
                existing_fingerprint,
                new_fingerprint,
            },
            lm::ContactError::NotAuthenticated => Self::NotAuthenticated,
            lm::ContactError::NotLoaded => Self::NotLoaded,
            e @ lm::ContactError::Other(_) => Self::Other {
                message: e.to_string(),
            },
        }
    }
}

/// Whose root a ticket names.
pub enum TicketOwner {
    /// Our own root.
    Own,
    /// A contact's root.
    Contact { name: String, fingerprint: String },
    /// Any other root.
    Other { fingerprint: String },
}

impl From<lm::TicketOwner> for TicketOwner {
    fn from(o: lm::TicketOwner) -> Self {
        match o {
            lm::TicketOwner::Own => Self::Own,
            lm::TicketOwner::Contact { name, fingerprint } => Self::Contact { name, fingerprint },
            lm::TicketOwner::Other { fingerprint } => Self::Other { fingerprint },
        }
    }
}

/// Dart-facing mirror of [`lattice_mobile::NodeEvent`]. Session events'
/// `peer_id_hex` is the peer's DEVICE PeerId (the key `send` takes); the
/// peer's ROOT shows up as `root_id_hex` (the key the contact calls take),
/// `root_fingerprint` and in `safety_number`.
pub enum LatticeEvent {
    Listening { ticket: String },
    ListeningStopped,
    /// An authenticated session is up (fresh or resumed). `trust` says whether
    /// the peer's root is a contact; the safety number is for comparing.
    PeerConnected {
        peer_id_hex: String,
        root_fingerprint: String,
        safety_number: String,
        root_id_hex: String,
        trust: TrustState,
    },
    /// A dropped session was resumed without re-handshaking.
    Resumed {
        peer_id_hex: String,
        root_fingerprint: String,
        safety_number: String,
        root_id_hex: String,
        trust: TrustState,
    },
    /// The trust state of a connected peer changed.
    TrustChanged { peer_id_hex: String, trust: TrustState },
    Reconnecting { peer_id_hex: String },
    Link {
        peer_id_hex: String,
        direct: bool,
        rtt_ms: Option<u32>,
    },
    Message { peer_id_hex: String, body: String },
    PeerDisconnected { peer_id_hex: String },
    Error { message: String },
    /// The peer failed authentication (forged handshake, bad resume proof,
    /// bad certificate chain, identity/ticket mismatch) — distinct from a
    /// generic connect error.
    AuthFailed { peer_id_hex: String, message: String },
    /// The peer runs an incompatible Lattice wire version (not retried).
    VersionMismatch { peer_id_hex: String, message: String },
    /// The listener replied busy; the dialer retries with backoff.
    PeerBusy { peer_id_hex: String },
    /// `connect` got a malformed or old-version ticket; nothing was dialed.
    BadTicket { message: String },
    /// A dial ran out of time; attempt number `attempt` follows after the backoff.
    Retrying { peer_id_hex: String, attempt: u32 },
}

/// Max outgoing message size in UTF-8 bytes (for the UI's pre-check).
#[frb(sync)]
pub fn max_message_bytes() -> u32 {
    lm::MAX_MESSAGE_BYTES as u32
}

fn bridge_event(e: NodeEvent) -> LatticeEvent {
    match e {
        NodeEvent::Listening { ticket } => LatticeEvent::Listening { ticket },
        NodeEvent::ListeningStopped => LatticeEvent::ListeningStopped,
        NodeEvent::PeerConnected {
            peer_id_hex,
            root_fingerprint,
            safety_number,
            root_id_hex,
            trust,
        } => LatticeEvent::PeerConnected {
            peer_id_hex,
            root_fingerprint,
            safety_number,
            root_id_hex,
            trust: trust.into(),
        },
        NodeEvent::Resumed {
            peer_id_hex,
            root_fingerprint,
            safety_number,
            root_id_hex,
            trust,
        } => LatticeEvent::Resumed {
            peer_id_hex,
            root_fingerprint,
            safety_number,
            root_id_hex,
            trust: trust.into(),
        },
        NodeEvent::TrustChanged { peer_id_hex, trust } => LatticeEvent::TrustChanged {
            peer_id_hex,
            trust: trust.into(),
        },
        NodeEvent::Reconnecting { peer_id_hex } => LatticeEvent::Reconnecting { peer_id_hex },
        NodeEvent::Link {
            peer_id_hex,
            direct,
            rtt_ms,
        } => LatticeEvent::Link {
            peer_id_hex,
            direct,
            rtt_ms,
        },
        NodeEvent::Message { peer_id_hex, body } => LatticeEvent::Message { peer_id_hex, body },
        NodeEvent::PeerDisconnected { peer_id_hex } => {
            LatticeEvent::PeerDisconnected { peer_id_hex }
        }
        NodeEvent::Error { message } => LatticeEvent::Error { message },
        NodeEvent::AuthFailed { peer_id_hex, message } => {
            LatticeEvent::AuthFailed { peer_id_hex, message }
        }
        NodeEvent::VersionMismatch { peer_id_hex, message } => {
            LatticeEvent::VersionMismatch { peer_id_hex, message }
        }
        NodeEvent::PeerBusy { peer_id_hex } => LatticeEvent::PeerBusy { peer_id_hex },
        NodeEvent::BadTicket { message } => LatticeEvent::BadTicket { message },
        NodeEvent::Retrying { peer_id_hex, attempt } => {
            LatticeEvent::Retrying { peer_id_hex, attempt }
        }
    }
}
