//! `lattice-mobile` — an FFI-safe facade over the Lattice P2P framework.
//!
//! Two concerns, deliberately separated:
//!
//! * **Identity at rest** — free functions that generate / recover a ROOT
//!   identity and encrypt its BIP39 mnemonic under a passphrase (age scrypt) to
//!   `<dir>/identity.age`. Pure crypto + disk: no network, no async. The
//!   passphrase itself is held by the platform keystore on the Dart side. Next
//!   to it, [`LatticeNode::load`] keeps a separate Hybrid DEVICE key
//!   (`device.age`, the device mnemonic) and its root-signed `DeviceCert`
//!   (`device.cert.age`, 30-day lifetime, renewed at load within 7 days of
//!   expiry), both age-encrypted under the same passphrase.
//! * **The live node** — [`LatticeNode`] owns the tokio runtime, the iroh
//!   transport (bound lazily), and the live peer sessions, and emits a
//!   [`NodeEvent`] stream. Transport binding is decoupled from identity load so
//!   the UI can show the identity instantly and go online only when asked.
//!
//! All cryptography and transport live in the audited Lattice crates; this is
//! glue only. The wire protocol is exactly `lattice-net`'s (WIRE_VERSION 2, see
//! the `wire` module), so mobile and `lattice-net` nodes interoperate:
//!
//! * The ticket (v3) is the iroh address plus our ROOT and DEVICE PeerIds.
//! * The dialer's preamble is `[2] ‖ [mode] ‖ nonce[32] ‖ device identity`; the
//!   listener always answers with a hello (its device identity plus an auth
//!   bundle: root identity, device cert, optional revocation list), which the
//!   dialer checks against the ticket's ids before sending anything else.
//! * Then either a fresh device-key handshake followed by a sealed auth-bundle
//!   exchange, or a resume with mutual HMAC proofs. Both are bound to the two
//!   iroh endpoint ids (`lattice-net-cb-v1`).
//! * A listener with no room replies `[3]` (busy); a preamble of another wire
//!   version gets `[4, 2]`.
//!
//! The UI compares the peer's ROOT fingerprint and a safety number derived
//! from both roots out of band; nothing is marked verified automatically.
//! Roots the caller marks ([`LatticeNode::mark_verified`]) are kept as named
//! contacts in `<dir>/contacts.age`, under the same passphrase, together with
//! their revocation lists and the devices seen under them. A peer's
//! [`TrustState`] is decided by its root: our own, else a contact's; failing
//! that, a device previously seen under a contact is reported as
//! [`TrustState::KeyChanged`], and anything else is unverified.
//! Inbound attempts pass the `lattice-net` flood limiter (`flood` module)
//! before any task is spawned.
#![forbid(unsafe_code)]

mod contacts;
mod flood;
mod limits;
mod relays;
mod wire;

use std::collections::HashMap;
use std::net::IpAddr;
use std::path::{Path, PathBuf};
use std::sync::{Arc, OnceLock, Weak};
use std::time::{SystemTime, UNIX_EPOCH};

use lattice::identity::safety_number;
use lattice::prelude::*;
use lattice::transport::{
    encode_ticket, parse_ticket, read_frame, write_frame, IncomingConn, IrohConn, IrohTransport,
    ParsedTicket, TicketAddr,
};
use tokio::runtime::Runtime;
use tokio::sync::{mpsc, Mutex, Notify, Semaphore};
use tokio::task::AbortHandle;
use zeroize::Zeroizing;

use contacts::{ContactList, ContactStore, ContactsError};
use wire::{
    channel_binding, check_endpoint, classify_failure, lock, CertStatus, DeviceCreds,
    FailureKind, KeptPeer, KeptSessions, ListenGuard, PeerAuth, RevocationCache, SourceKey,
};

/// 32-byte PeerId, used as the session map key.
type PeerKey = [u8; 32];

/// Core `read_frame` cap.
pub const MAX_FRAME_BYTES: usize = 64 * 1024;
/// Max outgoing plaintext (UTF-8 bytes) per message: 60 KiB, a 4 KiB margin for
/// `SecureSession` framing overhead.
pub const MAX_MESSAGE_BYTES: usize = 60 * 1024;
const IDENTITY_FILE: &str = "identity.age";
/// age(passphrase, device mnemonic UTF-8).
const DEVICE_FILE: &str = "device.age";
/// age(passphrase, `DeviceCert::to_bytes()`).
const DEVICE_CERT_FILE: &str = "device.cert.age";
/// Most identities remembered as authenticated in this run.
const MAX_RECENT_IDENTITIES: usize = 64;
/// Most devices remembered per such identity.
const MAX_RECENT_DEVICES: usize = 16;

static RUNTIME: OnceLock<Runtime> = OnceLock::new();

/// The shared multi-thread tokio runtime that drives all node I/O. Owning our
/// own runtime keeps this facade independent of the FFI layer's executor.
pub fn runtime() -> &'static Runtime {
    RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .build()
            .expect("failed to build tokio runtime")
    })
}

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

// ===========================================================================
// Identity at rest (offline)
// ===========================================================================

/// A freshly generated identity, not yet persisted. The mnemonic is the only
/// way to recover it — show it once, confirm it, then [`store_identity`].
/// `peer_id_hex` / `fingerprint` describe the ROOT identity.
pub struct NewIdentity {
    pub mnemonic: String,
    pub peer_id_hex: String,
    pub fingerprint: String,
}

/// Public, non-secret summary of a ROOT identity: its PeerId hex and
/// `PeerId::fingerprint()` (10 groups of 4 hex).
pub struct IdentitySummary {
    pub peer_id_hex: String,
    pub fingerprint: String,
}

/// Generate a brand-new PQ-hybrid root identity. Pure crypto: no network, no disk.
pub fn generate_identity() -> Result<NewIdentity> {
    let kp = Keypair::generate(CryptoSuite::Hybrid)?;
    Ok(NewIdentity {
        mnemonic: kp.mnemonic().to_string(),
        peer_id_hex: peer_hex(&kp),
        fingerprint: kp.peer_id().fingerprint(),
    })
}

/// Validate a mnemonic and derive its identity summary (recovery preview /
/// onboarding confirmation). Errors if the phrase isn't a valid identity.
pub fn summarize_mnemonic(mnemonic: &str) -> Result<IdentitySummary> {
    let kp = Keypair::from_mnemonic(CryptoSuite::Hybrid, mnemonic)?;
    Ok(IdentitySummary {
        peer_id_hex: peer_hex(&kp),
        fingerprint: kp.peer_id().fingerprint(),
    })
}

/// Encrypt `mnemonic` under `passphrase` (age scrypt) to `<dir>/identity.age`,
/// `0600`. Validates the mnemonic first so we never persist garbage. Returns
/// the resulting identity summary.
///
/// Fails closed (mirrors Lattice's identity store): it never overwrites an
/// existing identity, so a lost or failed keystore can't silently replace the
/// root mnemonic. The file is written atomically (temp file, fsync, rename),
/// so a crash can't leave a truncated identity behind.
pub fn store_identity(dir: &str, mnemonic: &str, passphrase: &str) -> Result<IdentitySummary> {
    validate_passphrase(passphrase)?;
    let summary = summarize_mnemonic(mnemonic)?;
    if identity_exists(dir) {
        return Err(Error::Other(
            "an identity already exists on this device; refusing to overwrite it".into(),
        ));
    }
    std::fs::create_dir_all(dir).map_err(|e| Error::Other(format!("create dir: {e}")))?;
    let ct = encrypt(passphrase, mnemonic.as_bytes())?;
    write_file_0600(&identity_path(dir), &ct, WriteMode::Replace)?;
    Ok(summary)
}

/// Reject empty or whitespace-only passphrases (any Unicode whitespace).
pub(crate) fn validate_passphrase(passphrase: &str) -> Result<()> {
    if passphrase.trim().is_empty() {
        return Err(Error::Other("passphrase must not be empty".into()));
    }
    Ok(())
}

/// Reject outgoing messages larger than [`MAX_MESSAGE_BYTES`] (UTF-8 bytes).
pub fn check_message_size(len: usize) -> Result<()> {
    if len > MAX_MESSAGE_BYTES {
        return Err(Error::Other(format!(
            "message too large: {len} bytes (max {MAX_MESSAGE_BYTES} bytes)"
        )));
    }
    Ok(())
}

/// Whether an encrypted identity already exists at `dir`.
pub fn identity_exists(dir: &str) -> bool {
    identity_path(dir).exists()
}

fn identity_path(dir: &str) -> PathBuf {
    Path::new(dir).join(IDENTITY_FILE)
}

fn device_path(dir: &str) -> PathBuf {
    Path::new(dir).join(DEVICE_FILE)
}

fn device_cert_path(dir: &str) -> PathBuf {
    Path::new(dir).join(DEVICE_CERT_FILE)
}

fn load_mnemonic(dir: &str, passphrase: &str) -> Result<Zeroizing<String>> {
    let pt = decrypt_file(&identity_path(dir), passphrase, "identity")?;
    String::from_utf8(pt.to_vec())
        .map(Zeroizing::new)
        .map_err(|_| Error::Crypto("stored identity is not valid UTF-8".into()))
}

fn secret(p: &str) -> age::secrecy::SecretString {
    age::secrecy::SecretString::from(p.to_owned())
}

/// age-scrypt encrypt `plaintext` under `passphrase`.
fn encrypt(passphrase: &str, plaintext: &[u8]) -> Result<Vec<u8>> {
    let recipient = age::scrypt::Recipient::new(secret(passphrase));
    age::encrypt(&recipient, plaintext).map_err(|e| Error::Crypto(format!("age encrypt: {e}")))
}

/// Read and age-scrypt decrypt `path` (`what` names it in errors).
fn decrypt_file(path: &Path, passphrase: &str, what: &str) -> Result<Zeroizing<Vec<u8>>> {
    let ct = std::fs::read(path).map_err(|e| Error::Other(format!("read {what}: {e}")))?;
    let identity = age::scrypt::Identity::new(secret(passphrase));
    age::decrypt(&identity, &ct)
        .map(Zeroizing::new)
        .map_err(|e| Error::Crypto(format!("decrypt failed (wrong passphrase?): {e}")))
}

fn peer_hex(kp: &Keypair) -> String {
    hex::encode(kp.peer_id().0)
}

/// How [`write_file_0600`] puts the finished temp file in place.
#[derive(Clone, Copy, PartialEq, Eq)]
enum WriteMode {
    /// Rename over any existing file (atomic replace).
    Replace,
    /// Create only: fail if the target exists, never overwrite it.
    CreateNew,
}

/// The sibling temp file for `path`: its file name plus `.tmp`
/// (`identity.age.tmp`, `device.age.tmp`, `device.cert.age.tmp`).
fn temp_path(path: &Path) -> PathBuf {
    let mut s = path.as_os_str().to_owned();
    s.push(".tmp");
    PathBuf::from(s)
}

/// Atomically write `path` (mode `0600` on unix) with `bytes`: write a sibling
/// temp file, fsync it, then move it into place. A crash leaves either no
/// file or the complete one, never a truncated file. With
/// [`WriteMode::CreateNew`] the move is a hard link that fails if `path`
/// already exists (falling back to an exists check plus rename where hard
/// links are unavailable), so an existing file is never replaced.
fn write_file_0600(path: &Path, bytes: &[u8], mode: WriteMode) -> Result<()> {
    use std::io::Write;
    let name = path
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| path.display().to_string());
    let tmp = temp_path(path);
    let _ = std::fs::remove_file(&tmp); // stale temp from an earlier crash
    let mut opts = std::fs::OpenOptions::new();
    opts.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        opts.mode(0o600);
    }
    let written = (|| {
        let mut f = opts.open(&tmp)?;
        f.write_all(bytes)?;
        f.sync_all()?;
        match mode {
            WriteMode::Replace => std::fs::rename(&tmp, path)?,
            WriteMode::CreateNew => {
                match std::fs::hard_link(&tmp, path) {
                    Ok(()) => {}
                    Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => return Err(e),
                    // Hard links can be unavailable (e.g. denied by Android's
                    // SELinux policy for app data): re-check, then rename.
                    // The check-then-rename has a TOCTOU window; that is
                    // acceptable because only this single app process writes
                    // these files.
                    Err(_) => {
                        if path.exists() {
                            return Err(std::io::Error::from(std::io::ErrorKind::AlreadyExists));
                        }
                        std::fs::rename(&tmp, path)?;
                    }
                }
                let _ = std::fs::remove_file(&tmp);
            }
        }
        #[cfg(unix)]
        if let Some(parent) = path.parent() {
            std::fs::File::open(parent)?.sync_all()?; // persist the rename
        }
        Ok::<(), std::io::Error>(())
    })();
    if let Err(e) = written {
        let _ = std::fs::remove_file(&tmp);
        if e.kind() == std::io::ErrorKind::AlreadyExists {
            return Err(Error::Other(format!(
                "{name} already exists; refusing to overwrite it"
            )));
        }
        return Err(Error::Other(format!("write {name}: {e}")));
    }
    Ok(())
}

/// Load this install's device key and certificate, provisioning them if the
/// install has none yet (migration of root-only installs) and renewing the
/// certificate within [`wire::DEVICE_RENEW_WINDOW`] of expiry (or once expired).
///
/// Fails closed: a `device.age` that does not decrypt or parse, an orphan
/// `device.cert.age`, or a certificate for another device / root (or with a bad
/// signature) is an error and nothing is regenerated. `device.age` is never
/// overwritten; certificate renewal is the only replacement of an existing file.
pub(crate) fn load_or_provision_device(
    dir: &str,
    passphrase: &str,
    root: &Keypair,
    now: u64,
) -> Result<DeviceCreds> {
    validate_passphrase(passphrase)?;
    let dev_path = device_path(dir);
    let cert_path = device_cert_path(dir);
    let lifetime = wire::DEVICE_CERT_LIFETIME.as_secs();

    let device = if dev_path.exists() {
        let pt = decrypt_file(&dev_path, passphrase, "device key")?;
        let mnemonic = std::str::from_utf8(&pt)
            .map_err(|_| Error::Crypto("stored device key is not valid UTF-8".into()))?;
        Keypair::from_mnemonic(CryptoSuite::Hybrid, mnemonic)
            .map_err(|e| Error::Crypto(format!("stored device key is invalid: {e}")))?
    } else {
        if cert_path.exists() {
            return Err(Error::Other(format!(
                "{DEVICE_CERT_FILE} exists without {DEVICE_FILE}; refusing to provision a new device key"
            )));
        }
        let device = Keypair::generate(CryptoSuite::Hybrid)?;
        if device.peer_id() == root.peer_id() {
            return Err(Error::Crypto("device key must differ from the root".into()));
        }
        std::fs::create_dir_all(dir).map_err(|e| Error::Other(format!("create dir: {e}")))?;
        let ct = encrypt(passphrase, device.mnemonic().as_bytes())?;
        write_file_0600(&dev_path, &ct, WriteMode::CreateNew)?;
        device
    };

    let cert = if cert_path.exists() {
        let pt = decrypt_file(&cert_path, passphrase, "device certificate")?;
        let cert = DeviceCert::from_bytes(&pt)
            .map_err(|e| Error::Crypto(format!("stored device certificate is invalid: {e}")))?;
        if cert.device().peer_id() != device.peer_id() {
            return Err(Error::Verify(
                "stored device certificate is for a different device".into(),
            ));
        }
        if *cert.root() != root.peer_id() {
            return Err(Error::Verify(
                "stored device certificate is from a different root".into(),
            ));
        }
        if !cert.verify(root.public(), 0) {
            return Err(Error::Verify(
                "stored device certificate does not verify under the root".into(),
            ));
        }
        cert
    } else {
        let cert = root.authorize_device(device.public(), now + lifetime)?;
        let ct = encrypt(passphrase, &cert.to_bytes())?;
        write_file_0600(&cert_path, &ct, WriteMode::CreateNew)?;
        cert
    };

    let status = wire::cert_status(now, cert.not_after(), wire::DEVICE_RENEW_WINDOW.as_secs());
    let cert = if status == CertStatus::Valid {
        cert
    } else {
        let renewed = root.authorize_device(device.public(), now + lifetime)?;
        let ct = encrypt(passphrase, &renewed.to_bytes())?;
        write_file_0600(&cert_path, &ct, WriteMode::Replace)?;
        renewed
    };

    Ok(DeviceCreds {
        device,
        root: root.public().clone(),
        cert,
        revocation: None,
    })
}

/// The v3 dial ticket: `addr` plus our root and device PeerIds.
pub(crate) fn ticket_for(addr: &TicketAddr, creds: &DeviceCreds) -> Result<String> {
    encode_ticket(addr, &creds.root.peer_id().0, &creds.device.peer_id().0)
}

// ===========================================================================
// Trust and contacts
// ===========================================================================

/// How far a peer's root is trusted.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum TrustState {
    /// The peer's root is our own root.
    Own,
    /// The root is a contact.
    Verified { name: String },
    /// This device was seen under that contact's root, now has another root.
    KeyChanged { name: String },
    Unverified,
}

/// One verified contact, as shown to the caller.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ContactInfo {
    pub root_id_hex: String,
    pub name: String,
    /// `PeerId::fingerprint()` of the root.
    pub fingerprint: String,
    /// Unix seconds.
    pub verified_at: u64,
}

/// Whose root a ticket names.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum TicketOwner {
    /// Our own root.
    Own,
    /// A contact's root.
    Contact { name: String, fingerprint: String },
    /// Any other root.
    Other { fingerprint: String },
}

/// Why a contacts operation was refused or failed.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ContactError {
    /// Another root has this name.
    NameTaken {
        existing_fingerprint: String,
        new_fingerprint: String,
    },
    /// The root has not authenticated since the node was loaded (or is no
    /// longer remembered).
    NotAuthenticated,
    /// The contacts could not be loaded; see
    /// [`LatticeNode::contacts_error`].
    NotLoaded,
    /// Anything else, as text.
    Other(String),
}

impl std::fmt::Display for ContactError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NameTaken {
                existing_fingerprint,
                new_fingerprint,
            } => write!(
                f,
                "this name belongs to {existing_fingerprint}; it cannot also name {new_fingerprint}"
            ),
            Self::NotAuthenticated => {
                f.write_str("this identity has not authenticated since the app started")
            }
            Self::NotLoaded => f.write_str("the contacts are not loaded"),
            Self::Other(m) if m.is_empty() => f.write_str("the contacts operation failed"),
            Self::Other(m) => f.write_str(m),
        }
    }
}

impl std::error::Error for ContactError {}

/// The public form of `e`, from a change concerning `root`.
fn contact_error(e: ContactsError, root: &PeerId) -> ContactError {
    match e {
        ContactsError::NotLoaded => ContactError::NotLoaded,
        ContactsError::NameTaken { existing } => ContactError::NameTaken {
            existing_fingerprint: existing.fingerprint(),
            new_fingerprint: root.fingerprint(),
        },
        e => ContactError::Other(e.to_string()),
    }
}

fn decode_root_id(root_id_hex: &str) -> std::result::Result<[u8; 32], ContactError> {
    decode_peer_key(root_id_hex)
        .map_err(|_| ContactError::Other("a root id must be 32 bytes of hex".into()))
}

/// The contact in `list` whose root id is `root_id_hex`.
fn find_contact(
    list: &ContactList,
    root_id_hex: &str,
) -> std::result::Result<PeerId, ContactError> {
    let id = decode_root_id(root_id_hex)?;
    list.contacts()
        .iter()
        .map(|c| c.root.peer_id())
        .find(|root| root.0 == id)
        .ok_or_else(|| ContactError::Other(ContactsError::NotFound.to_string()))
}

/// The trust state of `device` authenticated under `root`.
fn trust_in(list: Option<&ContactList>, own: &PeerId, root: &PeerId, device: &PeerId) -> TrustState {
    if root == own {
        return TrustState::Own;
    }
    let Some(list) = list else {
        return TrustState::Unverified;
    };
    if let Some(c) = list.get(root) {
        TrustState::Verified {
            name: c.name.clone(),
        }
    } else if let Some(c) = list.device_contact(device, root) {
        TrustState::KeyChanged {
            name: c.name.clone(),
        }
    } else {
        TrustState::Unverified
    }
}

/// What the node knows about trust, for brief synchronous use.
#[derive(Default)]
struct Book {
    /// Snapshot of the stored list; `None` = not loaded.
    list: Option<Arc<ContactList>>,
    /// Why the list could not be loaded.
    error: Option<String>,
    /// Roots that authenticated in this run with their devices, newest last.
    recent: Vec<(PublicIdentity, Vec<PeerId>)>,
    /// Live sessions by session id.
    live: HashMap<u64, LivePeer>,
    next_session: u64,
}

impl Book {
    /// Move `root` and `device` to the newest place among the recent ones.
    fn remember(&mut self, root: &PublicIdentity, device: PeerId) {
        let id = root.peer_id();
        let mut devices = match self.recent.iter().position(|(r, _)| r.peer_id() == id) {
            Some(i) => self.recent.remove(i).1,
            None => Vec::new(),
        };
        devices.retain(|d| *d != device);
        devices.push(device);
        if devices.len() > MAX_RECENT_DEVICES {
            devices.remove(0);
        }
        self.recent.push((root.clone(), devices));
        if self.recent.len() > MAX_RECENT_IDENTITIES {
            self.recent.remove(0);
        }
    }

    fn recent_of(&self, root: &[u8; 32]) -> Option<&(PublicIdentity, Vec<PeerId>)> {
        self.recent.iter().find(|(r, _)| r.peer_id().0 == *root)
    }
}

struct LivePeer {
    device: PeerId,
    root: PeerId,
    /// The state last reported for this session.
    trust: TrustState,
}

/// A registered live session; unregisters on drop.
struct LiveSession<'a> {
    node: &'a LatticeNode,
    id: u64,
}

impl Drop for LiveSession<'_> {
    fn drop(&mut self) {
        lock(&self.node.book).live.remove(&self.id);
    }
}

/// Save what the cache accepted (`stored`) and what authentication found
/// (`learned`), one at a time, until the node is dropped.
async fn save_loop(
    node: Weak<LatticeNode>,
    mut stored: mpsc::UnboundedReceiver<PeerId>,
    mut learned: mpsc::UnboundedReceiver<(PeerId, PeerId)>,
) {
    loop {
        let (root, device) = tokio::select! {
            Some(root) = stored.recv() => (root, None),
            Some((root, device)) = learned.recv() => (root, Some(device)),
            else => break,
        };
        let Some(node) = node.upgrade() else { break };
        // A panic in one save must not stop later ones.
        let _ = runtime()
            .spawn_blocking(move || node.save_learned(&root, device.as_ref()))
            .await;
    }
}

// ===========================================================================
// Live node (transport + sessions)
// ===========================================================================

/// Everything the UI observes from the node, as a single event stream.
#[derive(Clone, Debug)]
pub enum NodeEvent {
    /// Now accepting connections; `ticket` is the blob a peer dials (render as QR).
    Listening { ticket: String },
    /// The accept loop was stopped (listen toggle off, or accepting failed).
    ListeningStopped,
    /// A secure, authenticated session is up (fresh or resumed). `peer_id_hex`
    /// is the peer's DEVICE PeerId hex (the session key used by `send`);
    /// `root_fingerprint` is the peer's ROOT fingerprint and `safety_number`
    /// is derived from both roots (compare both out of band).
    PeerConnected {
        peer_id_hex: String,
        root_fingerprint: String,
        safety_number: String,
        root_id_hex: String,
        trust: TrustState,
    },
    /// A dropped session was resumed without re-handshaking (ratchet preserved).
    Resumed {
        peer_id_hex: String,
        root_fingerprint: String,
        safety_number: String,
        root_id_hex: String,
        trust: TrustState,
    },
    /// The trust state of a connected peer changed (`peer_id_hex` = DEVICE id).
    TrustChanged {
        peer_id_hex: String,
        trust: TrustState,
    },
    /// The dialer lost a peer and is retrying (with resume on success).
    Reconnecting { peer_id_hex: String },
    /// Live link health for a peer: whether the selected path is direct (vs
    /// relayed) and its round-trip time in ms (once measured).
    Link {
        peer_id_hex: String,
        direct: bool,
        rtt_ms: Option<u32>,
    },
    /// A decrypted application message arrived.
    Message { peer_id_hex: String, body: String },
    /// A peer's session ended (transport drop or local teardown).
    PeerDisconnected { peer_id_hex: String },
    /// A non-fatal error worth surfacing in the diagnostics console.
    Error { message: String },
    /// The peer failed authentication: a forged handshake, a bad resume proof,
    /// a bad certificate chain, or an identity that doesn't match the ticket.
    AuthFailed { peer_id_hex: String, message: String },
    /// Peer speaks another wire version ("the peer runs an incompatible Lattice version").
    VersionMismatch { peer_id_hex: String, message: String },
    /// The listener replied BUSY; the dialer retries with backoff.
    PeerBusy { peer_id_hex: String },
    /// connect() got a malformed or old-version ticket; nothing was dialed.
    BadTicket { message: String },
    /// A dial ran out of time; attempt number `attempt` follows after the backoff.
    Retrying { peer_id_hex: String, attempt: u32 },
}

/// A loaded Lattice node. Build with [`LatticeNode::load`], subscribe via
/// [`next_event`](Self::next_event), then drive [`start_listening`](Self::start_listening)
/// / [`connect`](Self::connect). The transport binds lazily on first use.
pub struct LatticeNode {
    /// The ROOT identity (from the mnemonic): shown to the user, issues certs.
    root: Keypair,
    /// The DEVICE key + root-signed cert that sign handshakes.
    creds: Arc<DeviceCreds>,
    transport: Arc<Mutex<Option<Arc<IrohTransport>>>>,
    /// Live sessions by the peer's DEVICE PeerId.
    peers: Arc<Mutex<HashMap<PeerKey, mpsc::UnboundedSender<Vec<u8>>>>>,
    listen_task: Arc<Mutex<Option<AbortHandle>>>,
    /// The single active outbound dial loop (replaced on each `connect`).
    dial_task: Arc<Mutex<Option<AbortHandle>>>,
    /// Ratchet sessions kept across drops so a reconnecting peer can resume
    /// without a fresh handshake (the listener side of resumption). Locked only
    /// in synchronous sections.
    kept: std::sync::Mutex<KeptSessions>,
    /// Highest-seq verified revocation list per root, shared by the listener
    /// and dialer paths. Contacts' lists are also stored in `contacts.age`.
    cache: std::sync::Mutex<RevocationCache>,
    /// The contacts file. Held during scrypt and disk I/O, so never locked in
    /// async code. Lock order: store → book, store → cache; `book` and `cache`
    /// are never held together.
    store: std::sync::Mutex<ContactStore>,
    /// Contact snapshot, recent identities and live sessions.
    book: std::sync::Mutex<Book>,
    /// Requests from `authenticated` to the saver task: (root, device).
    learned_tx: mpsc::UnboundedSender<(PeerId, PeerId)>,
    /// Inbound negotiations + sessions that may run at once; beyond it, BUSY.
    inbound: Arc<Semaphore>,
    events_tx: mpsc::UnboundedSender<NodeEvent>,
    events_rx: Mutex<Option<mpsc::UnboundedReceiver<NodeEvent>>>,
}

impl LatticeNode {
    /// Decrypt the stored root identity at `dir` with `passphrase`, load (or
    /// provision / renew) the device key and certificate, and build a node.
    /// No network yet — the transport binds on first `start_listening`/`connect`.
    ///
    /// Also loads the contacts. If they cannot be read the node still opens:
    /// see [`contacts_error`](Self::contacts_error).
    pub fn load(dir: &str, passphrase: &str) -> Result<Arc<Self>> {
        validate_passphrase(passphrase)?;
        let mnemonic = load_mnemonic(dir, passphrase)?;
        let root = Keypair::from_mnemonic(CryptoSuite::Hybrid, &mnemonic)?;
        let creds = load_or_provision_device(dir, passphrase, &root, now_secs())?;
        let (events_tx, events_rx) = mpsc::unbounded_channel();
        let mut cache = RevocationCache::new();
        cache.protect(creds.root.peer_id());
        let mut store =
            ContactStore::new(dir, passphrase).map_err(|e| Error::Other(e.to_string()))?;
        let mut book = Book::default();
        match store.load() {
            Ok(()) => book.list = store.list(),
            Err(e) => book.error = Some(e.to_string()),
        }
        if let Some(list) = &book.list {
            for c in list.contacts() {
                cache.protect(c.root.peer_id());
            }
            for l in list.contacts().iter().filter_map(|c| c.revocation.as_ref()) {
                cache.observe(l.clone());
            }
        } else {
            // Which roots are contacts is unknown, so drop no list.
            cache.set_eviction(false);
        }
        let (stored_tx, stored_rx) = mpsc::unbounded_channel();
        cache.notify_stored(stored_tx);
        let (learned_tx, learned_rx) = mpsc::unbounded_channel();
        let node = Arc::new(Self {
            root,
            creds: Arc::new(creds),
            transport: Arc::new(Mutex::new(None)),
            peers: Arc::new(Mutex::new(HashMap::new())),
            listen_task: Arc::new(Mutex::new(None)),
            dial_task: Arc::new(Mutex::new(None)),
            kept: std::sync::Mutex::new(KeptSessions::new()),
            cache: std::sync::Mutex::new(cache),
            store: std::sync::Mutex::new(store),
            book: std::sync::Mutex::new(book),
            learned_tx,
            inbound: Arc::new(Semaphore::new(wire::MAX_LIVE_INBOUND)),
            events_tx,
            events_rx: Mutex::new(Some(events_rx)),
        });
        runtime().spawn(save_loop(Arc::downgrade(&node), stored_rx, learned_rx));
        Ok(node)
    }

    // --- contacts ----------------------------------------------------------

    /// The contacts, in the order they were added.
    pub fn contacts(&self) -> std::result::Result<Vec<ContactInfo>, ContactError> {
        let list = lock(&self.book).list.clone();
        let list = list.ok_or(ContactError::NotLoaded)?;
        Ok(list
            .contacts()
            .iter()
            .map(|c| {
                let root = c.root.peer_id();
                ContactInfo {
                    root_id_hex: hex::encode(root.0),
                    name: c.name.clone(),
                    fingerprint: root.fingerprint(),
                    verified_at: c.verified_at,
                }
            })
            .collect())
    }

    /// Why the contacts could not be loaded, if they could not.
    pub fn contacts_error(&self) -> Option<String> {
        lock(&self.book).error.clone()
    }

    /// After a failed load, set the unreadable file aside and start an empty
    /// list. Blocking (disk I/O): run it off the async runtime's worker threads.
    pub fn start_new_contacts(&self) -> std::result::Result<(), ContactError> {
        let mut store = lock(&self.store);
        store
            .start_new(now_secs())
            .map_err(|e| ContactError::Other(e.to_string()))?;
        lock(&self.cache).set_eviction(true);
        self.publish(&mut lock(&self.book), store.list());
        Ok(())
    }

    /// Add the root `root_id_hex`, which must have authenticated in this run,
    /// as a contact named `name`. Blocking (scrypt + fsync): run it off the
    /// async runtime's worker threads.
    pub fn mark_verified(
        &self,
        root_id_hex: &str,
        name: &str,
    ) -> std::result::Result<(), ContactError> {
        let mut store = lock(&self.store);
        let list = store.list().ok_or(ContactError::NotLoaded)?;
        let id = decode_root_id(root_id_hex)?;
        if id == self.creds.root.peer_id().0 {
            return Err(ContactError::Other(
                "your own identity cannot be a contact".into(),
            ));
        }
        let (identity, devices) = lock(&self.book)
            .recent_of(&id)
            .cloned()
            .ok_or(ContactError::NotAuthenticated)?;
        let root = identity.peer_id();
        let was_contact = list.get(&root).is_some();
        // Protect first: a list accepted from here on is reported to the saver.
        let cached = {
            let mut cache = lock(&self.cache);
            cache.protect(root.clone());
            cache.get(&root).cloned()
        };
        let added = store.update(|next| {
            next.add(identity, name, now_secs())?;
            if let Some(l) = cached {
                next.set_revocation(l);
            }
            for d in &devices {
                next.note_device(&root, d);
            }
            Ok(())
        });
        if let Err(e) = added {
            if !was_contact {
                lock(&self.cache).unprotect(&root);
            }
            return Err(contact_error(e, &root));
        }
        let mut book = lock(&self.book);
        self.publish(&mut book, store.list());
        // Devices that authenticated while the file was being written saw no
        // contact, so queue them here.
        if let Some((_, now)) = book.recent_of(&id) {
            for d in now.iter().filter(|d| !devices.contains(d)) {
                let _ = self.learned_tx.send((root.clone(), d.clone()));
            }
        }
        Ok(())
    }

    /// Rename a contact. Blocking (scrypt + fsync): run it off the async
    /// runtime's worker threads.
    pub fn rename_contact(
        &self,
        root_id_hex: &str,
        name: &str,
    ) -> std::result::Result<(), ContactError> {
        let mut store = lock(&self.store);
        let list = store.list().ok_or(ContactError::NotLoaded)?;
        let root = find_contact(&list, root_id_hex)?;
        let written = store
            .update(|next| next.rename(&root, name))
            .map_err(|e| contact_error(e, &root))?;
        if written {
            self.publish(&mut lock(&self.book), store.list());
        }
        Ok(())
    }

    /// Remove a contact. Blocking (scrypt + fsync): run it off the async
    /// runtime's worker threads.
    pub fn remove_contact(&self, root_id_hex: &str) -> std::result::Result<(), ContactError> {
        let mut store = lock(&self.store);
        let list = store.list().ok_or(ContactError::NotLoaded)?;
        let root = find_contact(&list, root_id_hex)?;
        store
            .update(|next| next.remove(&root))
            .map_err(|e| contact_error(e, &root))?;
        if root != self.creds.root.peer_id() {
            lock(&self.cache).unprotect(&root);
        }
        self.publish(&mut lock(&self.book), store.list());
        Ok(())
    }

    /// Replace the snapshot and report every live peer whose state changed.
    /// Call with `store` held, so that snapshots arrive in order.
    fn publish(&self, book: &mut Book, list: Option<Arc<ContactList>>) {
        let own = self.creds.root.peer_id();
        book.list = list;
        book.error = None;
        let mut told: Vec<PeerId> = Vec::new();
        for peer in book.live.values_mut() {
            let trust = trust_in(book.list.as_deref(), &own, &peer.root, &peer.device);
            if trust == peer.trust {
                continue;
            }
            peer.trust = trust.clone();
            if !told.contains(&peer.device) {
                told.push(peer.device.clone());
                self.emit(NodeEvent::TrustChanged {
                    peer_id_hex: hex::encode(peer.device.0),
                    trust,
                });
            }
        }
    }

    /// Remember an authenticated peer and queue a save if a contact has
    /// something new. Never adds a contact.
    fn authenticated(&self, auth: &PeerAuth) {
        let root = auth.root.peer_id();
        let device = auth.device.peer_id();
        let cached = lock(&self.cache).get(&root).cloned();
        let mut book = lock(&self.book);
        if root != self.creds.root.peer_id() {
            book.remember(&auth.root, device.clone());
        }
        let Some(list) = book.list.as_deref() else {
            return;
        };
        let Some(contact) = list.get(&root) else {
            return;
        };
        let newer = match (&cached, &contact.revocation) {
            (Some(new), Some(old)) => new.supersedes(old),
            (new, _) => new.is_some(),
        };
        if newer || !list.has_device(&root, &device) {
            let _ = self.learned_tx.send((root, device));
        }
    }

    fn trust_state(&self, auth: &PeerAuth) -> TrustState {
        trust_in(
            lock(&self.book).list.as_deref(),
            &self.creds.root.peer_id(),
            &auth.root.peer_id(),
            &auth.device.peer_id(),
        )
    }

    /// The root to pass to `record_success`: our own root or a contact's.
    fn verified_root(&self, auth: &PeerAuth) -> Option<PeerId> {
        match self.trust_state(auth) {
            TrustState::Own | TrustState::Verified { .. } => Some(auth.root.peer_id()),
            TrustState::KeyChanged { .. } | TrustState::Unverified => None,
        }
    }

    /// Register a live session and emit `PeerConnected`, in one `book` lock so
    /// that a concurrent change is seen in it or in a later `TrustChanged`.
    fn session_up(&self, auth: &PeerAuth) -> LiveSession<'_> {
        let (root_fingerprint, safety_number) = self.trust_of(auth);
        let root = auth.root.peer_id();
        let device = auth.device.peer_id();
        let mut book = lock(&self.book);
        let trust = trust_in(
            book.list.as_deref(),
            &self.creds.root.peer_id(),
            &root,
            &device,
        );
        self.emit(NodeEvent::PeerConnected {
            peer_id_hex: hex::encode(device.0),
            root_fingerprint,
            safety_number,
            root_id_hex: hex::encode(root.0),
            trust: trust.clone(),
        });
        let id = book.next_session;
        book.next_session += 1;
        book.live.insert(
            id,
            LivePeer {
                device,
                root,
                trust,
            },
        );
        LiveSession { node: self, id }
    }

    /// Blocking: store the cached list (and `device`) with the contact `root`,
    /// if new.
    fn save_learned(&self, root: &PeerId, device: Option<&PeerId>) {
        let mut store = lock(&self.store);
        let Some(list) = store.list() else { return };
        let Some(contact) = list.get(root) else {
            return;
        };
        let cached = lock(&self.cache).get(root).cloned();
        let new_list = match (&cached, &contact.revocation) {
            (Some(new), Some(old)) => new.supersedes(old),
            (new, _) => new.is_some(),
        };
        let written = store.update(|next| {
            if let Some(l) = cached {
                next.set_revocation(l);
            }
            if let Some(d) = device {
                next.note_device(root, d);
            }
            Ok(())
        });
        match written {
            Ok(true) => self.publish(&mut lock(&self.book), store.list()),
            Ok(false) => {}
            Err(e) => {
                let what = if new_list {
                    "revocation list"
                } else {
                    "device"
                };
                self.emit_err(format!(
                    "{what} of contact \"{}\" not saved: {e}",
                    contact.name
                ));
            }
        }
    }

    /// This node's stable ROOT PeerId, hex-encoded.
    pub fn peer_id_hex(&self) -> String {
        peer_hex(&self.root)
    }

    /// The ROOT fingerprint (`PeerId::fingerprint()`, 10 groups of 4 hex).
    pub fn fingerprint(&self) -> String {
        self.root.peer_id().fingerprint()
    }

    /// The 24-word BIP39 ROOT backup mnemonic. Gate behind biometric + explicit intent.
    pub fn mnemonic(&self) -> String {
        self.root.mnemonic().to_string()
    }

    /// Pull the next event (drives the Dart-side stream). `None` once torn down.
    pub async fn next_event(&self) -> Option<NodeEvent> {
        let mut guard = self.events_rx.lock().await;
        match guard.as_mut() {
            Some(rx) => rx.recv().await,
            None => None,
        }
    }

    /// Bind the iroh transport if not already online; returns the shared handle.
    async fn ensure_online(&self) -> Result<Arc<IrohTransport>> {
        let mut g = self.transport.lock().await;
        if let Some(t) = g.as_ref() {
            return Ok(Arc::clone(t));
        }
        let t = Arc::new(IrohTransport::bind().await?);
        *g = Some(Arc::clone(&t));
        Ok(t)
    }

    /// The v3 dial ticket for this node (binds the transport if needed):
    /// the iroh address plus our root and device PeerIds — small enough for a
    /// QR. The dialer checks our hello (device identity + cert chain) against it.
    pub async fn my_ticket(&self) -> Result<String> {
        let t = self.ensure_online().await?;
        ticket_for(&t.ticket_addr().await?, &self.creds)
    }

    /// Go online and start accepting inbound connections. Emits `Listening`
    /// with the ticket, then runs an abortable acceptor loop.
    pub fn start_listening(self: &Arc<Self>) {
        let node = Arc::clone(self);
        runtime().spawn(async move {
            let t = match node.ensure_online().await {
                Ok(t) => t,
                Err(e) => return node.emit_err(format!("go online: {e}")),
            };
            let ticket = match t.ticket_addr().await {
                Ok(addr) => ticket_for(&addr, &node.creds),
                Err(e) => Err(e),
            };
            match ticket {
                Ok(ticket) => node.emit(NodeEvent::Listening { ticket }),
                Err(e) => return node.emit_err(format!("ticket: {e}")),
            }

            // Replace any prior accept loop.
            if let Some(h) = node.listen_task.lock().await.take() {
                h.abort();
            }
            let n2 = Arc::clone(&node);
            let handle = runtime().spawn(async move { n2.accept_loop(t).await });
            *node.listen_task.lock().await = Some(handle.abort_handle());
        });
    }

    /// Stop accepting new connections (existing sessions stay up). Emits
    /// `ListeningStopped`.
    pub fn stop_listening(self: &Arc<Self>) {
        let node = Arc::clone(self);
        runtime().spawn(async move {
            if let Some(h) = node.listen_task.lock().await.take() {
                h.abort();
            }
            node.emit(NodeEvent::ListeningStopped);
        });
    }

    /// Tell the transport that the device's network may have changed, so that it
    /// checks its addresses and paths again. Android apps must call this: native
    /// code cannot see the change there. Does nothing while the node is offline.
    pub async fn network_change(&self) {
        let transport = self.transport.lock().await.clone();
        if let Some(t) = transport {
            t.network_change().await;
        }
    }

    /// Whose root `ticket` names. Nothing is dialed or bound. A ticket that
    /// `connect` would refuse gives the text of its `BadTicket` event.
    pub fn ticket_owner(&self, ticket: &str) -> std::result::Result<TicketOwner, String> {
        let root = PeerId(parse_ticket(ticket).map_err(|e| err_text(&e))?.root_id);
        if root == self.creds.root.peer_id() {
            return Ok(TicketOwner::Own);
        }
        let fingerprint = root.fingerprint();
        let list = lock(&self.book).list.clone();
        Ok(match list.as_deref().and_then(|l| l.get(&root)) {
            Some(c) => TicketOwner::Contact {
                name: c.name.clone(),
                fingerprint,
            },
            None => TicketOwner::Other { fingerprint },
        })
    }

    /// Dial a peer by ticket and keep the session alive across drops: on a
    /// disconnect it re-dials with resume (falling back to a fresh handshake if
    /// the peer can't resume), with exponential backoff while unreachable.
    ///
    /// The ticket is parsed first, synchronously: a malformed or old-version
    /// ticket emits `BadTicket` and nothing else happens (no transport bind,
    /// the existing dial loop is left alone).
    pub fn connect(self: &Arc<Self>, ticket: String) {
        let parsed = match parse_ticket(&ticket) {
            Ok(p) => p,
            Err(e) => {
                return self.emit(NodeEvent::BadTicket {
                    message: err_text(&e),
                })
            }
        };
        let node = Arc::clone(self);
        runtime().spawn(async move {
            // Replace any existing dial loop so repeated taps don't stack
            // reconnect loops (which would race + spam transport timeouts).
            if let Some(h) = node.dial_task.lock().await.take() {
                h.abort();
            }
            let runner = Arc::clone(&node);
            let handle = runtime().spawn(async move { runner.dial_loop(ticket, parsed).await });
            *node.dial_task.lock().await = Some(handle.abort_handle());
        });
    }

    /// Send a UTF-8 message to a connected peer (by its DEVICE PeerId hex).
    pub async fn send(&self, peer_id_hex: String, body: String) -> Result<()> {
        check_message_size(body.len())?;
        let key = decode_peer_key(&peer_id_hex)?;
        let tx = self.peers.lock().await.get(&key).cloned();
        match tx {
            Some(tx) => tx
                .send(body.into_bytes())
                .map_err(|_| Error::Other("peer session closed".into())),
            None => Err(Error::Other("no live session with that peer".into())),
        }
    }

    // --- internals: listener ----------------------------------------------

    /// Acceptor: take each incoming attempt, apply the source / global flood
    /// limits and take a pending-accept slot before spawning anything.
    async fn accept_loop(self: Arc<Self>, t: Arc<IrohTransport>) {
        let pool = flood::SlotPool::new(wire::MAX_PENDING_ACCEPTS, wire::RESERVED_VERIFIED_SLOTS);
        let guard: Arc<std::sync::Mutex<ListenGuard>> = Arc::new(std::sync::Mutex::new(
            flood::FloodGuard::new(flood::MonotonicClock::new(), wire::listener_limits()),
        ));
        let busy = Arc::new(Semaphore::new(wire::MAX_BUSY_REPLIES));
        let relays = Arc::new(relays::RelayServers::new(relays::configured_hosts()));
        loop {
            let incoming = match t.accept_incoming().await {
                Ok(i) => i,
                Err(e) => {
                    self.emit_err(format!("accept failed: {e} — no longer accepting"));
                    self.emit(NodeEvent::ListeningStopped);
                    break;
                }
            };
            let source = incoming.remote_source();
            let from = wire::direct_ip(&source);
            let src = wire::source_key(source);
            let (node, guard_task, busy_task, t_task, relays_task) = (
                Arc::clone(&self),
                Arc::clone(&guard),
                Arc::clone(&busy),
                Arc::clone(&t),
                Arc::clone(&relays),
            );
            let events_tx = self.events_tx.clone();
            // On refusal `incoming` (owned by the unused closure) is dropped,
            // which refuses the attempt; the drop was already counted.
            let _ = wire::spawn_admitted_with(
                &guard,
                &pool,
                &src,
                move |line| {
                    let _ = events_tx.send(NodeEvent::Error { message: line });
                },
                move |slot| async move {
                    node.accept_task(
                        incoming,
                        slot,
                        src,
                        from,
                        guard_task,
                        busy_task,
                        t_task,
                        relays_task,
                    )
                    .await
                },
            );
        }
    }

    /// One admitted inbound attempt: bounded `finish`, per-endpoint admission,
    /// slot classification, then dispatch (negotiate, busy reply, or drop).
    /// The pending-accept slot is held until this returns, except that a failed
    /// handshake releases it before being reported.
    #[allow(clippy::too_many_arguments)]
    async fn accept_task(
        self: Arc<Self>,
        incoming: IncomingConn,
        slot: flood::Slot,
        src: SourceKey,
        from: Option<IpAddr>,
        guard: Arc<std::sync::Mutex<ListenGuard>>,
        busy: Arc<Semaphore>,
        t: Arc<IrohTransport>,
        relays: Arc<relays::RelayServers>,
    ) {
        let limit = match slot.kind() {
            flood::SlotKind::General => wire::NEGOTIATION_TIMEOUT,
            flood::SlotKind::Reserved => wire::PROVISIONAL_HANDSHAKE_TIMEOUT,
        };
        let conn = match wire::accept_within(limit, incoming.finish()).await {
            Ok(c) => c,
            Err(e) => {
                // A slow address lookup must not hold the slot.
                drop(slot);
                self.handshake_failed(&guard, &src, from, &relays, &e).await;
                return;
            }
        };
        let ep = conn.remote_endpoint_id();
        let admitted = lock(&guard).admit_endpoint(&ep);
        let verified = match admitted {
            Ok(v) => v,
            Err(reason) => return self.note_drop(&guard, reason),
        };
        let Some(_slot) = slot.classify(verified) else {
            return self.note_drop(&guard, flood::DropReason::StrangerInReservedSlot);
        };
        match Arc::clone(&self.inbound).try_acquire_owned() {
            Ok(permit) => {
                let node = Arc::clone(&self);
                tokio::spawn(async move {
                    let _permit = permit; // held until the session ends
                    node.handle_incoming(conn, src, ep, guard, t).await;
                });
            }
            Err(_) => {
                // No room: a bounded one-byte busy reply, else drop `conn`.
                let _ = wire::spawn_bounded(&busy, async move {
                    let _ =
                        tokio::time::timeout(wire::NEGOTIATION_TIMEOUT, wire::reply_busy(conn))
                            .await;
                });
            }
        }
    }

    /// Log and count an incoming attempt whose handshake failed.
    async fn handshake_failed(
        &self,
        guard: &std::sync::Mutex<ListenGuard>,
        src: &SourceKey,
        from: Option<IpAddr>,
        relays: &relays::RelayServers,
        e: &Error,
    ) {
        lock(guard).record_failure(src, None);
        if let Some(ip) = from {
            if relays.contains(ip).await {
                log::debug!("late address-check packet from relay server {ip} ignored");
                return;
            }
        }
        wire::log_if_timed_out(e);
        self.note_drop(guard, flood::DropReason::Failed);
    }

    /// Responder: negotiate (resume or fresh + auth exchange), run the
    /// session, and keep the recovered ratchet for a future resume.
    async fn handle_incoming(
        self: Arc<Self>,
        conn: IrohConn,
        src: SourceKey,
        ep: [u8; 32],
        guard: Arc<std::sync::Mutex<ListenGuard>>,
        t: Arc<IrohTransport>,
    ) {
        let binding = channel_binding(&conn.remote_endpoint_id(), &t.endpoint_id_bytes());
        let mut claimed: Option<PeerId> = None;
        let mut resumed = false;
        let res = self
            .negotiate_in(conn, &binding, &mut claimed, &mut resumed)
            .await;
        let (auth, cs) = match res {
            Ok(x) => x,
            Err(e) => {
                wire::log_if_timed_out(&e);
                lock(&guard).record_failure(&src, Some(&ep));
                let peer_id_hex = claimed.map(|p| hex::encode(p.0)).unwrap_or_default();
                return match classify_failure(&e) {
                    FailureKind::Version => self.emit(NodeEvent::VersionMismatch {
                        peer_id_hex,
                        message: err_text(&e),
                    }),
                    FailureKind::Auth => self.emit(NodeEvent::AuthFailed {
                        peer_id_hex,
                        message: err_text(&e),
                    }),
                    _ => self.emit_err(format!("negotiation: {e}")),
                };
            }
        };
        // Our own root and contacts' roots count as "verified" for slot
        // reservation.
        let verified_root = self.verified_root(&auth);
        lock(&guard).record_success(&src, &ep, verified_root);

        if resumed {
            self.emit_resumed(&auth);
        }
        if let Some(session) = self.run_session(&auth, cs, true).await {
            // Keep for a future resume (least recently used are evicted).
            let _evicted = lock(&self.kept).insert(auth.device.peer_id(), KeptPeer { session, auth });
        }
    }

    // --- internals: dialer -------------------------------------------------

    /// Dialer reconnect loop for one ticket. Runs until aborted (a new
    /// `connect`) or a wire-version mismatch; each iteration dials, runs the
    /// session, then re-dials.
    async fn dial_loop(self: Arc<Self>, ticket: String, parsed: ParsedTicket) {
        let mut kept: Option<KeptPeer> = None;
        let mut backoff = 1u64;
        // The number of the dial about to be made, counted since the last session.
        let mut attempt = 1u32;
        let ticket_device_hex = hex::encode(parsed.device_id);
        loop {
            match self.dial_once(&ticket, &parsed, &mut kept).await {
                Ok(peer_id_hex) => {
                    backoff = 1;
                    attempt = 1;
                    self.emit(NodeEvent::Reconnecting { peer_id_hex });
                    tokio::time::sleep(std::time::Duration::from_secs(1)).await;
                    continue;
                }
                Err(e) => {
                    attempt = attempt.saturating_add(1);
                    if !self.dial_failed(&e, &ticket_device_hex, backoff, attempt) {
                        return;
                    }
                }
            }
            tokio::time::sleep(std::time::Duration::from_secs(backoff)).await;
            backoff = (backoff * 2).min(30);
        }
    }

    /// Report a failed dial. Returns whether to dial again.
    fn dial_failed(&self, e: &Error, device_hex: &str, backoff: u64, next_attempt: u32) -> bool {
        let peer_id_hex = device_hex.to_owned();
        match classify_failure(e) {
            FailureKind::Version => {
                // The peer runs an incompatible version: retrying won't help.
                self.emit(NodeEvent::VersionMismatch {
                    peer_id_hex,
                    message: err_text(e),
                });
                return false;
            }
            FailureKind::Busy => self.emit(NodeEvent::PeerBusy { peer_id_hex }),
            FailureKind::Auth => self.emit(NodeEvent::AuthFailed {
                peer_id_hex,
                message: err_text(e),
            }),
            FailureKind::Timeout => {
                log::info!("dial failed: {e}; retrying in {backoff}s");
                self.emit(NodeEvent::Retrying {
                    peer_id_hex,
                    attempt: next_attempt,
                });
            }
            FailureKind::Other => self.emit_err(format!("connect: {e} — retrying in {backoff}s")),
        }
        true
    }

    /// One dial: connect, check the endpoint, negotiate (resume or fresh), run
    /// the session, stash the recovered ratchet into `kept` for the next
    /// attempt. Returns the peer's device hex id.
    async fn dial_once(
        &self,
        ticket: &str,
        parsed: &ParsedTicket,
        kept: &mut Option<KeptPeer>,
    ) -> Result<String> {
        let t = self.ensure_online().await?;
        let (dialed, conn) = t.connect_ticket(ticket).await?;
        // The ticket we dialed must be the one we parsed, and we must have
        // reached the endpoint it names.
        if dialed != *parsed {
            return Err(Error::Verify("ticket changed".into()));
        }
        check_endpoint(&parsed.endpoint_id, &conn.remote_endpoint_id())?;
        let binding = channel_binding(&t.endpoint_id_bytes(), &conn.remote_endpoint_id());
        let mut resumed = false;
        let (auth, cs) = self
            .negotiate_out(
                conn,
                &parsed.root_id,
                &parsed.device_id,
                kept,
                &binding,
                &mut resumed,
            )
            .await?;
        let peer_id_hex = hex::encode(auth.device.peer_id().0);
        if resumed {
            self.emit_resumed(&auth);
        }
        let recovered = self.run_session(&auth, cs, false).await;
        *kept = recovered.map(|session| KeptPeer { session, auth });
        Ok(peer_id_hex)
    }

    // --- internals: negotiation --------------------------------------------

    /// Listener negotiation, then `authenticated` on success.
    async fn negotiate_in<C: Connection>(
        &self,
        conn: C,
        binding: &[u8],
        claimed: &mut Option<PeerId>,
        resumed: &mut bool,
    ) -> Result<(PeerAuth, ConnectedSession<C>)> {
        let (auth, cs) = wire::negotiate_accept_tracked(
            conn,
            &self.creds,
            &self.kept,
            binding,
            now_secs(),
            &self.cache,
            claimed,
            wire::NEGOTIATION_TIMEOUT,
            resumed,
        )
        .await?;
        self.authenticated(&auth);
        Ok((auth, cs))
    }

    /// Dialer negotiation, then `authenticated` on success.
    async fn negotiate_out<C: Connection>(
        &self,
        conn: C,
        ticket_root: &[u8; 32],
        ticket_device: &[u8; 32],
        kept: &mut Option<KeptPeer>,
        binding: &[u8],
        resumed: &mut bool,
    ) -> Result<(PeerAuth, ConnectedSession<C>)> {
        let (auth, cs) = wire::negotiate_dial_within_tracked(
            conn,
            &self.creds,
            ticket_root,
            ticket_device,
            kept,
            binding,
            now_secs(),
            &self.cache,
            wire::NEGOTIATION_TIMEOUT,
            resumed,
        )
        .await?;
        self.authenticated(&auth);
        Ok((auth, cs))
    }

    // --- internals: session ------------------------------------------------

    fn emit_resumed(&self, auth: &PeerAuth) {
        let (root_fingerprint, safety_number) = self.trust_of(auth);
        self.emit(NodeEvent::Resumed {
            peer_id_hex: hex::encode(auth.device.peer_id().0),
            root_fingerprint,
            safety_number,
            root_id_hex: hex::encode(auth.root.peer_id().0),
            trust: self.trust_state(auth),
        });
    }

    /// The peer's root fingerprint and the safety number of both roots.
    fn trust_of(&self, auth: &PeerAuth) -> (String, String) {
        (
            auth.root.peer_id().fingerprint(),
            safety_number(&self.creds.root, &auth.root),
        )
    }

    /// Full-duplex pump over one session: a reader task decrypts inbound frames
    /// into events while this task encrypts outbound messages from the peer's
    /// channel. The ratchet is shared behind a brief-hold mutex.
    /// Returns the recovered [`SecureSession`] (if the ratchet survived the drop
    /// intact) so the caller can resume it on the next connection. An `inbound`
    /// session is also closed when it is idle or stalled (see `limits`).
    async fn run_session(
        &self,
        auth: &PeerAuth,
        cs: ConnectedSession<IrohConn>,
        inbound: bool,
    ) -> Option<SecureSession> {
        let key = auth.device.peer_id().0;
        let hex = hex::encode(key);

        let (out_tx, mut out_rx) = mpsc::unbounded_channel::<Vec<u8>>();
        self.peers.lock().await.insert(key, out_tx);
        let live = self.session_up(auth);

        let (conn, secure) = cs.into_parts();
        let link_handle = conn.handle();
        let (mut send, mut recv) = conn.into_split();
        let secure = Arc::new(Mutex::new(secure));

        // Poll link health (direct-vs-relay + RTT) into the event stream.
        let poller = {
            let events_tx = self.events_tx.clone();
            let hex = hex.clone();
            runtime().spawn(async move {
                loop {
                    let info = link_handle.link();
                    let _ = events_tx.send(NodeEvent::Link {
                        peer_id_hex: hex.clone(),
                        direct: info.direct,
                        rtt_ms: info.rtt_ms.map(|v| v as u32),
                    });
                    tokio::time::sleep(std::time::Duration::from_secs(2)).await;
                }
            })
        };

        let lost = Arc::new(Notify::new());
        let activity = Arc::new(limits::Activity::new());
        let reader = {
            let activity = Arc::clone(&activity);
            let secure = Arc::clone(&secure);
            let lost = Arc::clone(&lost);
            let events_tx = self.events_tx.clone();
            let hex = hex.clone();
            runtime().spawn(async move {
                loop {
                    let read = if inbound {
                        limits::read_frame_within_limits(&mut recv, &activity)
                            .await
                            .ok()
                    } else {
                        read_frame(&mut recv).await.ok()
                    };
                    let Some(frame) = read else { break };
                    let opened = secure.lock().await.open(&frame);
                    match opened {
                        Ok(pt) => {
                            let _ = events_tx.send(NodeEvent::Message {
                                peer_id_hex: hex.clone(),
                                body: String::from_utf8_lossy(&pt).into_owned(),
                            });
                        }
                        Err(e) => {
                            let _ = events_tx
                                .send(NodeEvent::Error { message: format!("decrypt: {e}") });
                            break;
                        }
                    }
                }
                lost.notify_one();
            })
        };

        loop {
            tokio::select! {
                maybe = out_rx.recv() => match maybe {
                    Some(bytes) => {
                        let sealed = secure.lock().await.seal(&bytes);
                        let frame = match sealed {
                            Ok(f) => f,
                            Err(e) => { self.emit_err(format!("encrypt: {e}")); break; }
                        };
                        // A peer that stops reading must not keep us from
                        // seeing that the reader ended.
                        let written = tokio::select! {
                            r = write_frame(&mut send, &frame) => r,
                            _ = lost.notified() => break,
                        };
                        if written.is_err() {
                            break;
                        }
                        activity.touch();
                    }
                    None => break,
                },
                _ = lost.notified() => break,
            }
        }

        reader.abort();
        poller.abort();
        let _ = reader.await;
        let _ = poller.await;
        self.peers.lock().await.remove(&key);
        drop(live);
        self.emit(NodeEvent::PeerDisconnected { peer_id_hex: hex });
        // Reclaim sole ownership of the ratchet so a reconnect can resume it.
        Arc::try_unwrap(secure).ok().map(|m| m.into_inner())
    }

    fn emit(&self, e: NodeEvent) {
        let _ = self.events_tx.send(e);
    }

    fn emit_err(&self, message: String) {
        self.emit(NodeEvent::Error { message });
    }

    /// Count a dropped inbound attempt; surface the aggregated summary line
    /// (at most one per `DROP_WARN_INTERVAL`) as an `Error` event.
    fn note_drop(&self, guard: &std::sync::Mutex<ListenGuard>, reason: flood::DropReason) {
        if let Some(line) = wire::note_drop(guard, reason) {
            self.emit_err(line);
        }
    }
}

/// The user-facing text of an error: the inner message for verification and
/// transport errors (no "verification failed:" prefix), else its display.
fn err_text(e: &Error) -> String {
    match e {
        Error::Verify(m) | Error::Transport(m) | Error::Other(m) => m.clone(),
        e => e.to_string(),
    }
}

fn decode_peer_key(peer_id_hex: &str) -> Result<PeerKey> {
    let bytes =
        hex::decode(peer_id_hex).map_err(|e| Error::Other(format!("bad peer id hex: {e}")))?;
    bytes
        .as_slice()
        .try_into()
        .map_err(|_| Error::Other("peer id must be 32 bytes".into()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmp_dir(tag: &str) -> String {
        std::env::temp_dir()
            .join(format!("lattice-m2-{tag}-{}", std::process::id()))
            .to_string_lossy()
            .into_owned()
    }

    fn kp() -> Keypair {
        Keypair::generate(CryptoSuite::Hybrid).expect("keygen")
    }

    #[test]
    fn identity_generate_store_load_roundtrip() {
        let dir = tmp_dir("roundtrip");
        let _ = std::fs::remove_dir_all(&dir);
        let pass = "correct horse battery staple";

        assert!(!identity_exists(&dir), "nothing stored yet");

        let generated = generate_identity().expect("generate");
        let stored = store_identity(&dir, &generated.mnemonic, pass).expect("store");
        assert_eq!(generated.peer_id_hex, stored.peer_id_hex);
        assert!(identity_exists(&dir), "identity.age written");

        // Load decrypts the same identity (the M2 priority round-trip).
        let node = LatticeNode::load(&dir, pass).expect("load");
        assert_eq!(node.peer_id_hex(), generated.peer_id_hex);
        assert_eq!(node.fingerprint(), generated.fingerprint);

        // A wrong passphrase must not decrypt.
        assert!(LatticeNode::load(&dir, "wrong passphrase").is_err());

        let _ = std::fs::remove_dir_all(&dir);
    }

    /// An age scrypt file written by age 0.11.5 (work factor 10). Never regenerate it:
    /// it proves that files written by older apps still open.
    /// sha256 of the bytes: 63e0b38c4a2c94135a3be6f5a8aa80b23c29cb4c78582e7a3723e983022b3a0b
    const AGE_0_11_FIXTURE_HEX: &str = "6167652d656e6372797074696f6e2e6f72672f76310a2d3e20736372797074205078425a4b3966382f3479714c437234397547632b772031300a734d7839626b5946416b696b6c34426b4146534f524f714e5962416b2b7a392f3261796e704f6f6579724d0a2d2d2d20744f492f2b57642f55302b6c2b7842684c544a3341754d6141676d766b3068477a6c6c6e4179412b494d490a2de5cb678f0bd9e62c23d6e56e30666d67329d2f0300dfaed66b055e8e6d98092c04edad23c9ecf10ae043fa12c238ee1f6ade2fa03ef273e1e8aa5e2ca8f8be3277a78e9faceb72a66693beda4510d5ce2c42eb85b5d7e0a548bfd67d6b8f486daa640beff5f839fc5edf6bf68ad418338d06b30df2eb97e32c69f349";

    fn age_0_11_fixture() -> Vec<u8> {
        hex::decode(AGE_0_11_FIXTURE_HEX).expect("fixture hex")
    }

    #[test]
    fn age_0_11_identity_file_still_opens() {
        let dir = tmp_dir("age011-open");
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");

        let fixture = age_0_11_fixture();
        assert_eq!(fixture.len(), 275);
        assert!(fixture.starts_with(b"age-encryption.org/v1\n"));
        std::fs::write(identity_path(&dir), &fixture).expect("write fixture");

        let loaded = load_mnemonic(&dir, "lattice fixture passphrase").expect("load");
        assert_eq!(
            loaded.as_str(),
            "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"
        );

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn age_0_11_identity_file_rejects_wrong_passphrase() {
        let dir = tmp_dir("age011-wrong-pass");
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");
        std::fs::write(identity_path(&dir), age_0_11_fixture()).expect("write fixture");

        match load_mnemonic(&dir, "not the passphrase") {
            Err(Error::Crypto(msg)) => {
                assert!(msg.contains("decrypt failed (wrong passphrase?)"), "{msg}")
            }
            Err(e) => panic!("expected Error::Crypto, got {e}"),
            Ok(_) => panic!("wrong passphrase must not decrypt"),
        }

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn encrypt_then_decrypt_file_roundtrips() {
        let dir = tmp_dir("age-roundtrip");
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");

        let pass = "correct horse battery staple";
        let plaintext = b"some secret bytes \x00\xff";
        let path = Path::new(&dir).join("roundtrip.age");
        std::fs::write(&path, encrypt(pass, plaintext).expect("encrypt")).expect("write");

        let decrypted = decrypt_file(&path, pass, "identity").expect("decrypt");
        assert_eq!(decrypted.as_slice(), plaintext);

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn recover_summary_matches_generated() {
        let generated = generate_identity().expect("generate");
        let summary = summarize_mnemonic(&generated.mnemonic).expect("summarize");
        assert_eq!(summary.peer_id_hex, generated.peer_id_hex);
        assert_eq!(summary.fingerprint, generated.fingerprint);
        assert!(summarize_mnemonic("not a valid mnemonic phrase").is_err());
    }

    #[test]
    fn decode_peer_key_accepts_32_bytes_rejects_junk() {
        let good = "ab".repeat(32); // 64 hex chars = 32 bytes
        assert!(decode_peer_key(&good).is_ok());
        assert!(decode_peer_key("zz").is_err()); // not hex
        assert!(decode_peer_key("abcd").is_err()); // wrong length
        assert!(decode_peer_key("").is_err());
    }

    // --- passphrase / size ---------------------------------------------------

    #[test]
    fn store_identity_rejects_blank_passphrase() {
        let dir = tmp_dir("blank-store");
        let _ = std::fs::remove_dir_all(&dir);
        let id = generate_identity().unwrap();
        for bad in ["", " \t\n"] {
            let err = store_identity(&dir, &id.mnemonic, bad).err().expect("must fail");
            assert!(err.to_string().contains("passphrase must not be empty"));
            assert!(!identity_exists(&dir));
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn store_identity_refuses_to_overwrite() {
        let dir = tmp_dir("no-overwrite");
        let _ = std::fs::remove_dir_all(&dir);
        let first = generate_identity().unwrap();
        store_identity(&dir, &first.mnemonic, "pass one").unwrap();
        let before = std::fs::read(identity_path(&dir)).unwrap();

        let second = generate_identity().unwrap();
        let err = store_identity(&dir, &second.mnemonic, "pass two").err().expect("must refuse");
        assert!(err.to_string().contains("refusing to overwrite"));
        assert_eq!(std::fs::read(identity_path(&dir)).unwrap(), before, "file untouched");
        let node = LatticeNode::load(&dir, "pass one").expect("original still loads");
        assert_eq!(node.peer_id_hex(), first.peer_id_hex);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn store_identity_writes_atomically_0600() {
        let dir = tmp_dir("atomic");
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        // A stale temp file from an earlier crash must not block or leak through.
        std::fs::write(identity_path(&dir).with_extension("age.tmp"), b"junk").unwrap();
        let id = generate_identity().unwrap();
        store_identity(&dir, &id.mnemonic, "a passphrase").unwrap();
        assert!(!identity_path(&dir).with_extension("age.tmp").exists(), "temp file renamed away");
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = std::fs::metadata(identity_path(&dir)).unwrap().permissions().mode();
            assert_eq!(mode & 0o777, 0o600);
        }
        assert!(LatticeNode::load(&dir, "a passphrase").is_ok());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn load_rejects_blank_passphrase() {
        let dir = tmp_dir("blank-load");
        let _ = std::fs::remove_dir_all(&dir);
        let id = generate_identity().unwrap();
        store_identity(&dir, &id.mnemonic, "real passphrase").unwrap();
        assert!(LatticeNode::load(&dir, "").is_err());
        assert!(LatticeNode::load(&dir, "   ").is_err());
        assert!(LatticeNode::load(&dir, "real passphrase").is_ok());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn message_size_limit() {
        assert!(check_message_size(MAX_MESSAGE_BYTES).is_ok());
        let err = check_message_size(MAX_MESSAGE_BYTES + 1).err().expect("too large");
        assert!(err.to_string().contains("too large"));
    }

    #[tokio::test]
    async fn send_rejects_oversized_message() {
        let dir = tmp_dir("send-big");
        let _ = std::fs::remove_dir_all(&dir);
        let id = generate_identity().unwrap();
        store_identity(&dir, &id.mnemonic, "real passphrase").unwrap();
        let node = LatticeNode::load(&dir, "real passphrase").unwrap();
        let err = node
            .send("ab".repeat(32), "x".repeat(MAX_MESSAGE_BYTES + 1))
            .await
            .err()
            .expect("oversized must fail");
        assert!(err.to_string().contains("too large"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// A fresh handshake pair (device keys, no transport): (a's session, b's session).
    fn session_pair(a: &Keypair, b: &Keypair) -> (SecureSession, SecureSession) {
        let (m1, pending) = SecureSession::initiate(a, b.public(), b"").unwrap();
        let (m2, sb) = SecureSession::respond(b, a.public(), b"", &m1).unwrap();
        (pending.finish(&m2).unwrap(), sb)
    }

    #[test]
    fn sealed_max_message_fits_frame() {
        let big = vec![0xabu8; MAX_MESSAGE_BYTES];
        let (alice, bob) = (kp(), kp());

        // First message on a fresh pair, from each side in turn.
        let (mut sa, _sb) = session_pair(&alice, &bob);
        assert!(sa.seal(&big).unwrap().len() <= MAX_FRAME_BYTES);
        let (_sa, mut sb) = session_pair(&alice, &bob);
        assert!(sb.seal(&big).unwrap().len() <= MAX_FRAME_BYTES);

        // After one message in each direction.
        let (mut sa, mut sb) = session_pair(&alice, &bob);
        let ct = sa.seal(b"ping").unwrap();
        sb.open(&ct).unwrap();
        let ct = sb.seal(b"pong").unwrap();
        sa.open(&ct).unwrap();
        assert!(sa.seal(&big).unwrap().len() <= MAX_FRAME_BYTES);
        assert!(sb.seal(&big).unwrap().len() <= MAX_FRAME_BYTES);
    }

    // --- root fingerprint ----------------------------------------------------

    #[test]
    fn generated_fingerprint_is_the_root_fingerprint() {
        let generated = generate_identity().unwrap();
        let root = Keypair::from_mnemonic(CryptoSuite::Hybrid, &generated.mnemonic).unwrap();
        assert_eq!(generated.fingerprint, root.peer_id().fingerprint());
        assert_eq!(generated.peer_id_hex, hex::encode(root.peer_id().0));
        let fp = &generated.fingerprint;
        assert_eq!(fp.len(), 49, "{fp}");
        let groups: Vec<&str> = fp.split(' ').collect();
        assert_eq!(groups.len(), 10, "{fp}");
        for g in groups {
            assert_eq!(g.len(), 4, "{fp}");
            assert!(
                g.chars().all(|c| c.is_ascii_digit() || ('a'..='f').contains(&c)),
                "{fp}"
            );
        }
        let summary = summarize_mnemonic(&generated.mnemonic).unwrap();
        assert_eq!(summary.fingerprint, generated.fingerprint);
    }

    // --- device key at rest --------------------------------------------------

    const PASS: &str = "device passphrase";
    const T0: u64 = 1_700_000_000;

    fn lifetime() -> u64 {
        wire::DEVICE_CERT_LIFETIME.as_secs()
    }

    fn window() -> u64 {
        wire::DEVICE_RENEW_WINDOW.as_secs()
    }

    fn fresh_dir(tag: &str) -> String {
        let dir = tmp_dir(tag);
        let _ = std::fs::remove_dir_all(&dir);
        dir
    }

    fn read_both(dir: &str) -> (Vec<u8>, Vec<u8>) {
        (
            std::fs::read(device_path(dir)).unwrap(),
            std::fs::read(device_cert_path(dir)).unwrap(),
        )
    }

    #[test]
    fn device_provisioned_on_fresh_dir_0600_and_verifies() {
        let dir = fresh_dir("dev-fresh");
        let root = kp();
        let c = load_or_provision_device(&dir, PASS, &root, T0).unwrap();
        assert!(device_path(&dir).exists());
        assert!(device_cert_path(&dir).exists());
        assert!(!temp_path(&device_path(&dir)).exists());
        assert!(!temp_path(&device_cert_path(&dir)).exists());
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            for p in [device_path(&dir), device_cert_path(&dir)] {
                let mode = std::fs::metadata(&p).unwrap().permissions().mode();
                assert_eq!(mode & 0o777, 0o600, "{}", p.display());
            }
        }
        assert_ne!(c.device.peer_id(), root.peer_id());
        assert_eq!(c.root.peer_id(), root.peer_id());
        assert!(c.cert.verify(root.public(), T0));
        assert_eq!(c.cert.device().peer_id(), c.device.peer_id());
        assert_eq!(c.cert.not_after(), T0 + lifetime());
        assert!(c.revocation.is_none());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn device_reload_is_stable() {
        let dir = fresh_dir("dev-stable");
        let root = kp();
        let a = load_or_provision_device(&dir, PASS, &root, T0).unwrap();
        let before = read_both(&dir);
        let b = load_or_provision_device(&dir, PASS, &root, T0 + 60).unwrap();
        assert_eq!(a.device.peer_id(), b.device.peer_id());
        assert_eq!(a.cert.not_after(), b.cert.not_after());
        assert_eq!(read_both(&dir), before, "no renewal, nothing rewritten");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn device_cert_renews_at_window_boundary_and_when_expired() {
        let dir = fresh_dir("dev-renew");
        let root = kp();
        let first = load_or_provision_device(&dir, PASS, &root, T0).unwrap();
        let na = first.cert.not_after();

        // One second outside the window: not renewed.
        let now = na - window() - 1;
        let c = load_or_provision_device(&dir, PASS, &root, now).unwrap();
        assert_eq!(c.cert.not_after(), na);

        // Exactly at the window: renewed for a full lifetime from `now`.
        let now = na - window();
        let c = load_or_provision_device(&dir, PASS, &root, now).unwrap();
        assert_eq!(c.cert.not_after(), now + lifetime());
        assert_eq!(c.device.peer_id(), first.device.peer_id(), "same device key");
        // The renewal is persisted.
        let again = load_or_provision_device(&dir, PASS, &root, now).unwrap();
        assert_eq!(again.cert.not_after(), now + lifetime());

        // Expired: renewed.
        let na2 = again.cert.not_after();
        let now = na2 + 1;
        let c = load_or_provision_device(&dir, PASS, &root, now).unwrap();
        assert_eq!(c.cert.not_after(), now + lifetime());
        assert!(c.cert.verify(root.public(), now));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn device_wrong_passphrase_fails_and_leaves_files() {
        let dir = fresh_dir("dev-wrongpass");
        let root = kp();
        load_or_provision_device(&dir, PASS, &root, T0).unwrap();
        let before = read_both(&dir);
        assert!(load_or_provision_device(&dir, "another passphrase", &root, T0).is_err());
        // Even when a renewal would be due.
        let far = T0 + lifetime() + 10;
        assert!(load_or_provision_device(&dir, "another passphrase", &root, far).is_err());
        assert_eq!(read_both(&dir), before);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn device_corrupt_key_fails_closed() {
        let dir = fresh_dir("dev-corrupt");
        let root = kp();
        load_or_provision_device(&dir, PASS, &root, T0).unwrap();
        std::fs::write(device_path(&dir), b"not an age file").unwrap();
        assert!(load_or_provision_device(&dir, PASS, &root, T0).is_err());
        assert_eq!(std::fs::read(device_path(&dir)).unwrap(), b"not an age file");

        // Valid age, but not a mnemonic.
        std::fs::write(device_path(&dir), encrypt(PASS, b"not a mnemonic").unwrap()).unwrap();
        let before = std::fs::read(device_path(&dir)).unwrap();
        assert!(load_or_provision_device(&dir, PASS, &root, T0).is_err());
        assert_eq!(std::fs::read(device_path(&dir)).unwrap(), before);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn device_orphan_cert_fails_closed() {
        let dir = fresh_dir("dev-orphan");
        let root = kp();
        load_or_provision_device(&dir, PASS, &root, T0).unwrap();
        std::fs::remove_file(device_path(&dir)).unwrap();
        let cert_before = std::fs::read(device_cert_path(&dir)).unwrap();
        assert!(load_or_provision_device(&dir, PASS, &root, T0).is_err());
        assert!(!device_path(&dir).exists(), "no new device key provisioned");
        assert_eq!(std::fs::read(device_cert_path(&dir)).unwrap(), cert_before);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn device_files_from_another_root_fail_closed() {
        let dir = fresh_dir("dev-otherroot");
        let (root, other) = (kp(), kp());
        load_or_provision_device(&dir, PASS, &root, T0).unwrap();
        let before = read_both(&dir);
        assert!(load_or_provision_device(&dir, PASS, &other, T0).is_err());
        assert_eq!(read_both(&dir), before);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn device_cert_for_another_device_fails_closed() {
        let dir = fresh_dir("dev-otherdev");
        let root = kp();
        load_or_provision_device(&dir, PASS, &root, T0).unwrap();
        let stranger = kp();
        let cert = root.authorize_device(stranger.public(), T0 + lifetime()).unwrap();
        std::fs::write(device_cert_path(&dir), encrypt(PASS, &cert.to_bytes()).unwrap()).unwrap();
        let before = read_both(&dir);
        assert!(load_or_provision_device(&dir, PASS, &root, T0).is_err());
        assert_eq!(read_both(&dir), before);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn device_missing_cert_is_reissued() {
        let dir = fresh_dir("dev-nocert");
        let root = kp();
        let a = load_or_provision_device(&dir, PASS, &root, T0).unwrap();
        std::fs::remove_file(device_cert_path(&dir)).unwrap();
        let b = load_or_provision_device(&dir, PASS, &root, T0 + 5).unwrap();
        assert_eq!(a.device.peer_id(), b.device.peer_id());
        assert_eq!(b.cert.not_after(), T0 + 5 + lifetime());
        assert!(device_cert_path(&dir).exists());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn node_load_migrates_identity_only_install() {
        let dir = fresh_dir("dev-migrate");
        let id = generate_identity().unwrap();
        store_identity(&dir, &id.mnemonic, PASS).unwrap();
        assert!(!device_path(&dir).exists());
        let node = LatticeNode::load(&dir, PASS).expect("migration succeeds");
        assert!(device_path(&dir).exists());
        assert!(device_cert_path(&dir).exists());
        assert_eq!(node.peer_id_hex(), id.peer_id_hex);
        assert_eq!(node.fingerprint(), id.fingerprint);
        assert_ne!(node.creds.device.peer_id().0, node.root.peer_id().0);
        // A second load reuses the same device key.
        let device = node.creds.device.peer_id();
        drop(node);
        let node = LatticeNode::load(&dir, PASS).unwrap();
        assert_eq!(node.creds.device.peer_id(), device);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn node_load_wrong_passphrase_creates_no_device_files() {
        let dir = fresh_dir("dev-nofiles");
        let id = generate_identity().unwrap();
        store_identity(&dir, &id.mnemonic, PASS).unwrap();
        assert!(LatticeNode::load(&dir, "wrong passphrase").is_err());
        assert!(!device_path(&dir).exists());
        assert!(!device_cert_path(&dir).exists());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn node_load_keeps_own_root_list_when_cache_is_full() {
        let dir = fresh_dir("own-root-list");
        let id = generate_identity().unwrap();
        store_identity(&dir, &id.mnemonic, PASS).unwrap();
        let node = LatticeNode::load(&dir, PASS).unwrap();

        let mut cache = lock(&node.cache);
        assert!(cache.observe(node.root.revoke_devices(1, 0, &[]).unwrap()));
        for _ in 0..wire::MAX_CACHED_ROOTS {
            let other = Keypair::generate(CryptoSuite::Classical).unwrap();
            assert!(cache.observe(other.revoke_devices(1, 0, &[]).unwrap()));
        }
        assert!(cache.get(&node.root.peer_id()).is_some());
        assert_eq!(cache.len(), wire::MAX_CACHED_ROOTS);
        drop(cache);
        let _ = std::fs::remove_dir_all(&dir);
    }

    // --- tickets -------------------------------------------------------------

    fn test_creds() -> DeviceCreds {
        let (root, device) = (kp(), kp());
        let cert = root.authorize_device(device.public(), T0).unwrap();
        DeviceCreds {
            device,
            root: root.public().clone(),
            cert,
            revocation: None,
        }
    }

    #[test]
    fn ticket_for_roundtrips_through_parse_ticket() {
        let ep = kp().public().ed25519_bytes();
        let addr = TicketAddr::from_parts(
            &ep,
            &["https://relay.example.org./"],
            &["192.0.2.1:4433".parse().unwrap()],
        )
        .unwrap();
        let c = test_creds();
        let t = parse_ticket(&ticket_for(&addr, &c).unwrap()).unwrap();
        assert_eq!(t.root_id, c.root.peer_id().0);
        assert_eq!(t.device_id, c.device.peer_id().0);
        assert_eq!(t.endpoint_id, ep);
    }

    /// A hex ticket whose first byte is the old version 2.
    fn v2_ticket() -> String {
        format!("02{}", "00".repeat(80))
    }

    #[test]
    fn parse_ticket_rejects_v2_with_version_message() {
        let e = parse_ticket(&v2_ticket()).unwrap_err();
        assert!(e.to_string().contains("version 2"), "{e}");
    }

    #[tokio::test]
    async fn connect_with_bad_tickets_emits_one_bad_ticket_and_stays_unbound() {
        let dir = fresh_dir("bad-ticket");
        let id = generate_identity().unwrap();
        store_identity(&dir, &id.mnemonic, PASS).unwrap();
        let node = LatticeNode::load(&dir, PASS).unwrap();

        for (ticket, needle) in [(v2_ticket(), "version 2"), ("not hex".to_string(), "hex")] {
            node.connect(ticket);
            let ev = tokio::time::timeout(std::time::Duration::from_secs(5), node.next_event())
                .await
                .expect("an event is emitted")
                .expect("stream open");
            match ev {
                NodeEvent::BadTicket { message } => {
                    assert!(message.contains(needle), "{message}")
                }
                other => panic!("expected BadTicket, got {other:?}"),
            }
            // Exactly one event, and nothing was dialed or bound.
            let more =
                tokio::time::timeout(std::time::Duration::from_millis(300), node.next_event()).await;
            assert!(more.is_err(), "unexpected extra event: {more:?}");
            assert!(node.transport.try_lock().unwrap().is_none(), "transport stays unbound");
            assert!(node.dial_task.try_lock().unwrap().is_none(), "no dial loop started");
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// Offline there is nothing to report to, and the report must not go online.
    #[tokio::test]
    async fn network_change_offline_binds_nothing() {
        let dir = fresh_dir("network-change-offline");
        let id = generate_identity().unwrap();
        store_identity(&dir, &id.mnemonic, PASS).unwrap();
        let node = LatticeNode::load(&dir, PASS).unwrap();

        node.network_change().await;
        assert!(node.transport.try_lock().unwrap().is_none());
        let _ = std::fs::remove_dir_all(&dir);
    }

    // --- two nodes over the real transport -----------------------------------

    /// The first event of `node` that `pick` takes; fails if the session ends.
    /// `step` names what is being waited for.
    async fn event_of<T>(
        node: &LatticeNode,
        step: &str,
        pick: impl Fn(NodeEvent) -> Option<T>,
    ) -> T {
        // Shown if the test fails, also by the overall timeout.
        eprintln!("step: {step}");
        loop {
            let event = node.next_event().await.expect("stream open");
            match &event {
                NodeEvent::PeerDisconnected { .. } | NodeEvent::AuthFailed { .. } => {
                    panic!("the session failed at step \"{step}\": {event:?}")
                }
                // Shown if the test fails.
                NodeEvent::Error { message } => eprintln!("node error: {message}"),
                _ => {}
            }
            if let Some(found) = pick(event) {
                return found;
            }
        }
    }

    async fn connected_peer(node: &LatticeNode, step: &str) -> String {
        event_of(node, step, |e| match e {
            NodeEvent::PeerConnected { peer_id_hex, .. } => Some(peer_id_hex),
            _ => None,
        })
        .await
    }

    async fn assert_delivers(
        step: &str,
        from: &LatticeNode,
        to: &LatticeNode,
        to_id: &str,
        body: String,
    ) {
        from.send(to_id.to_string(), body.clone())
            .await
            .unwrap_or_else(|e| panic!("send at step \"{step}\": {e}"));
        let got = event_of(to, step, |e| match e {
            NodeEvent::Message { body, .. } => Some(body),
            _ => None,
        })
        .await;
        assert_eq!(got.len(), body.len(), "{step}");
        assert!(got == body, "{step}: the message changed on the way");
    }

    #[test]
    fn two_nodes_exchange_messages() {
        let node = |tag: &str| {
            let dir = fresh_dir(tag);
            let id = generate_identity().unwrap();
            store_identity(&dir, &id.mnemonic, PASS).unwrap();
            (LatticeNode::load(&dir, PASS).unwrap(), dir)
        };
        let ((listener, listener_dir), (dialer, dialer_dir)) =
            (node("two-listener"), node("two-dialer"));

        runtime().block_on(async {
            let exchange = async {
                listener.start_listening();
                let ticket = event_of(&listener, "ticket", |e| match e {
                    NodeEvent::Listening { ticket } => Some(ticket),
                    _ => None,
                })
                .await;
                dialer.connect(ticket);
                let listener_id = connected_peer(&dialer, "dialer connects").await;
                let dialer_id = connected_peer(&listener, "listener accepts").await;

                // The listener reads what the dialer sends with the limited reader.
                assert_delivers(
                    "dialer to listener, short message",
                    &dialer,
                    &listener,
                    &listener_id,
                    "from the dialer".into(),
                )
                .await;
                assert_delivers(
                    "listener to dialer, short message",
                    &listener,
                    &dialer,
                    &dialer_id,
                    "from the listener".into(),
                )
                .await;
                assert_delivers(
                    "dialer to listener, largest message",
                    &dialer,
                    &listener,
                    &listener_id,
                    "x".repeat(MAX_MESSAGE_BYTES),
                )
                .await;
            };
            tokio::time::timeout(std::time::Duration::from_secs(60), exchange)
                .await
                .expect("the exchange finishes");

            if let Some(h) = dialer.dial_task.lock().await.take() {
                h.abort();
            }
            if let Some(h) = listener.listen_task.lock().await.take() {
                h.abort();
            }
        });
        let _ = std::fs::remove_dir_all(&listener_dir);
        let _ = std::fs::remove_dir_all(&dialer_dir);
    }

    // --- contacts in the node ------------------------------------------------

    mod node_contacts {
        use super::*;
        use std::time::{Duration, Instant};

        /// A device id that the test lists revoke.
        const OTHER_DEVICE: PeerId = PeerId([9; 32]);

        fn new_dir(tag: &str) -> String {
            let dir = fresh_dir(&format!("nc-{tag}"));
            let id = generate_identity().unwrap();
            store_identity(&dir, &id.mnemonic, PASS).unwrap();
            dir
        }

        fn load(dir: &str) -> Arc<LatticeNode> {
            LatticeNode::load(dir, PASS).unwrap()
        }

        fn contacts_file(dir: &str) -> PathBuf {
            Path::new(dir).join("contacts.age")
        }

        fn file_bytes(dir: &str) -> Vec<u8> {
            std::fs::read(contacts_file(dir)).unwrap()
        }

        fn classical() -> Keypair {
            Keypair::generate(CryptoSuite::Classical).unwrap()
        }

        fn list_of(root: &Keypair, seq: u64) -> RevocationList {
            root.revoke_devices(seq, 0, &[OTHER_DEVICE]).unwrap()
        }

        fn auth(root: &Keypair, device: &Keypair) -> PeerAuth {
            PeerAuth {
                root: root.public().clone(),
                device: device.public().clone(),
                cert_not_after: u64::MAX,
            }
        }

        /// Credentials of a peer node under `root`.
        fn creds_of(root: &Keypair) -> DeviceCreds {
            let device = kp();
            let cert = root
                .authorize_device(device.public(), now_secs() + 3600)
                .unwrap();
            DeviceCreds {
                device,
                root: root.public().clone(),
                cert,
                revocation: None,
            }
        }

        /// Authenticate `root` on `device`, then mark it.
        fn mark(node: &LatticeNode, root: &Keypair, device: &Keypair, name: &str) {
            node.authenticated(&auth(root, device));
            node.mark_verified(&peer_hex(root), name).unwrap();
        }

        fn snapshot(node: &LatticeNode) -> Arc<ContactList> {
            lock(&node.book).list.clone().expect("loaded")
        }

        fn on_disk(dir: &str) -> Arc<ContactList> {
            let mut store = ContactStore::new(dir, PASS).unwrap();
            store.load().unwrap();
            store.list().unwrap()
        }

        fn seq_in(list: &ContactList, root: &Keypair) -> Option<u64> {
            list.get(&root.peer_id())
                .and_then(|c| c.revocation.as_ref())
                .map(|l| l.seq())
        }

        /// Poll until `done`; the saver runs on `runtime()`.
        async fn wait_for(what: &str, mut done: impl FnMut() -> bool) {
            let end = Instant::now() + Duration::from_secs(60);
            while !done() {
                assert!(Instant::now() < end, "timed out waiting for {what}");
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
        }

        fn drain(node: &LatticeNode) -> Vec<NodeEvent> {
            let mut guard = node.events_rx.try_lock().expect("no other reader");
            let rx = guard.as_mut().unwrap();
            let events: Vec<NodeEvent> = std::iter::from_fn(|| rx.try_recv().ok()).collect();
            events
        }

        fn changes(node: &LatticeNode) -> Vec<(String, TrustState)> {
            drain(node)
                .into_iter()
                .filter_map(|e| match e {
                    NodeEvent::TrustChanged { peer_id_hex, trust } => Some((peer_id_hex, trust)),
                    _ => None,
                })
                .collect()
        }

        /// Fill the cache with lists of 256 strangers.
        fn fill(node: &LatticeNode) {
            let lists: Vec<RevocationList> = (0..wire::MAX_CACHED_ROOTS)
                .map(|_| list_of(&classical(), 1))
                .collect();
            let mut cache = lock(&node.cache);
            for l in lists {
                cache.observe(l);
            }
        }

        fn cached(node: &LatticeNode, root: &Keypair) -> bool {
            lock(&node.cache).get(&root.peer_id()).is_some()
        }

        fn verified(name: &str) -> TrustState {
            TrustState::Verified { name: name.into() }
        }

        fn key_changed(name: &str) -> TrustState {
            TrustState::KeyChanged { name: name.into() }
        }

        #[test]
        fn marking_needs_authentication_and_persists() {
            let dir = new_dir("mark");
            let node = load(&dir);
            let (root, first, second) = (kp(), kp(), kp());
            assert_eq!(node.contacts(), Ok(vec![]));
            assert_eq!(node.contacts_error(), None);
            assert!(!contacts_file(&dir).exists());
            assert_eq!(
                node.mark_verified(&peer_hex(&root), "Alice"),
                Err(ContactError::NotAuthenticated)
            );
            assert!(!contacts_file(&dir).exists());

            node.authenticated(&auth(&root, &first));
            node.authenticated(&auth(&root, &second));
            assert_eq!(node.contacts(), Ok(vec![]), "nothing is added on its own");
            assert!(!contacts_file(&dir).exists());

            let before = now_secs();
            node.mark_verified(&peer_hex(&root), "  Alice ").unwrap();
            let got = node.contacts().unwrap();
            assert_eq!(got.len(), 1);
            assert_eq!(got[0].root_id_hex, peer_hex(&root));
            assert_eq!(got[0].name, "Alice");
            assert_eq!(got[0].fingerprint, root.peer_id().fingerprint());
            assert!(got[0].verified_at >= before && got[0].verified_at <= now_secs());
            for device in [&first, &second] {
                assert!(on_disk(&dir).has_device(&root.peer_id(), &device.peer_id()));
            }

            let bytes = file_bytes(&dir);
            for id in [peer_hex(&root), "zz".to_string(), peer_hex(&node.root)] {
                assert!(matches!(
                    node.mark_verified(&id, "Carol"),
                    Err(ContactError::Other(_))
                ));
            }
            assert_eq!(file_bytes(&dir), bytes);

            drop(node);
            assert_eq!(load(&dir).contacts(), Ok(got));
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[test]
        fn only_the_most_recent_identities_can_be_marked() {
            assert_eq!(MAX_RECENT_IDENTITIES, 64);
            let dir = new_dir("recent");
            let node = load(&dir);
            let device = classical();
            let roots: Vec<Keypair> = (0..65).map(|_| classical()).collect();
            for root in &roots {
                node.authenticated(&auth(root, &device));
            }
            assert_eq!(
                node.mark_verified(&peer_hex(&roots[0]), "first"),
                Err(ContactError::NotAuthenticated)
            );
            assert!(lock(&node.book)
                .recent_of(&roots[1].peer_id().0)
                .is_some());

            // Authenticating again makes the second the newest.
            node.authenticated(&auth(&roots[1], &device));
            node.authenticated(&auth(&classical(), &device));
            assert_eq!(
                node.mark_verified(&peer_hex(&roots[2]), "third"),
                Err(ContactError::NotAuthenticated)
            );
            node.mark_verified(&peer_hex(&roots[1]), "second").unwrap();
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[test]
        fn trust_states_and_reserved_slots() {
            let dir = new_dir("trust");
            let node = load(&dir);
            let (alice, bob, stranger) = (kp(), kp(), kp());
            let (device, unknown) = (kp(), kp());
            mark(&node, &alice, &device, "Alice");
            mark(&node, &bob, &kp(), "Bob");

            let own = auth(&node.root, &unknown);
            let contact = auth(&alice, &device);
            let changed = auth(&stranger, &device);
            let nobody = auth(&stranger, &unknown);
            assert_eq!(node.trust_state(&own), TrustState::Own);
            assert_eq!(node.trust_state(&contact), verified("Alice"));
            assert_eq!(node.trust_state(&changed), key_changed("Alice"));
            assert_eq!(node.trust_state(&nobody), TrustState::Unverified);
            assert_eq!(node.trust_state(&auth(&bob, &device)), verified("Bob"));

            assert_eq!(node.verified_root(&own), Some(node.root.peer_id()));
            assert_eq!(node.verified_root(&contact), Some(alice.peer_id()));
            assert_eq!(node.verified_root(&changed), None);
            assert_eq!(node.verified_root(&nobody), None);

            let mut guard: ListenGuard =
                flood::FloodGuard::new(flood::MonotonicClock::new(), wire::listener_limits());
            guard.record_success(&SourceKey::Relayed, &[7; 32], node.verified_root(&contact));
            guard.record_success(&SourceKey::Relayed, &[8; 32], node.verified_root(&changed));
            assert!(guard.is_verified(&[7; 32]));
            assert!(!guard.is_verified(&[8; 32]));

            drop(node);
            let node = load(&dir);
            assert_eq!(node.trust_state(&changed), key_changed("Alice"));
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[tokio::test]
        async fn a_contacts_list_survives_eviction_and_restart() {
            let dir = new_dir("survives");
            let node = load(&dir);
            let (root, device, gone) = (kp(), kp(), kp());
            mark(&node, &root, &device, "Alice");
            let list = root.revoke_devices(1, 0, &[gone.peer_id()]).unwrap();
            assert!(lock(&node.cache).observe(list));
            wait_for("the list", || seq_in(&snapshot(&node), &root) == Some(1)).await;

            let shared = kp();
            let strangers: Vec<wire::AuthBundle> = (0..wire::MAX_CACHED_ROOTS)
                .map(|_| {
                    let other = kp();
                    wire::AuthBundle {
                        root: other.public().clone(),
                        cert: other
                            .authorize_device(shared.public(), now_secs() + 3600)
                            .unwrap(),
                        revocation: Some(other.revoke_devices(1, 0, &[]).unwrap()),
                    }
                })
                .collect();
            let admit = |node: &LatticeNode| {
                let mut cache = lock(&node.cache);
                for b in &strangers {
                    wire::verify_peer_chain(b, shared.public(), now_secs(), &mut cache).unwrap();
                }
            };
            let revoked = wire::AuthBundle {
                root: root.public().clone(),
                cert: root
                    .authorize_device(gone.public(), now_secs() + 3600)
                    .unwrap(),
                revocation: None,
            };
            let refused = |node: &LatticeNode| {
                wire::verify_peer_chain(&revoked, gone.public(), now_secs(), &mut lock(&node.cache))
                    .is_err()
            };

            admit(&node);
            assert!(refused(&node));
            drop(node);
            let node = load(&dir);
            assert!(refused(&node));
            admit(&node);
            assert!(refused(&node));
            let _ = std::fs::remove_dir_all(&dir);
        }

        async fn pipe() -> (MemoryConn, MemoryConn) {
            let net = MemoryNetwork::new();
            let (a, b) = (PeerId([1u8; 32]), PeerId([2u8; 32]));
            let ta = net.endpoint(a);
            let tb = net.endpoint(b.clone());
            let dial = ta.connect(&b).await.unwrap();
            let (_, listen) = tb.accept().await.unwrap();
            (dial, listen)
        }

        /// `peer` dials the node, which negotiates with `negotiate_in`.
        async fn dial_in(node: &LatticeNode, peer: &DeviceCreds) {
            let (dial, listen) = pipe().await;
            let binding = channel_binding(&[1; 32], &[2; 32]);
            let cache = std::sync::Mutex::new(RevocationCache::new());
            let (mut kept, mut claimed) = (None, None);
            let (mut dialer_resumed, mut resumed) = (false, false);
            let (root, device) = (
                node.creds.root.peer_id().0,
                node.creds.device.peer_id().0,
            );
            let (d, l) = tokio::join!(
                wire::negotiate_dial_tracked(
                    dial,
                    peer,
                    &root,
                    &device,
                    &mut kept,
                    &binding,
                    now_secs(),
                    &cache,
                    &mut dialer_resumed,
                ),
                node.negotiate_in(listen, &binding, &mut claimed, &mut resumed)
            );
            assert!(d.is_ok() && l.is_ok());
        }

        /// The node dials `peer` with `negotiate_out`.
        async fn dial_out(node: &LatticeNode, peer: &DeviceCreds) {
            let (dial, listen) = pipe().await;
            let binding = channel_binding(&[1; 32], &[2; 32]);
            let cache = std::sync::Mutex::new(RevocationCache::new());
            let sessions = std::sync::Mutex::new(KeptSessions::new());
            let (mut kept, mut claimed) = (None, None);
            let (mut resumed, mut listener_resumed) = (false, false);
            let (root, device) = (peer.root.peer_id().0, peer.device.peer_id().0);
            let (d, l) = tokio::join!(
                node.negotiate_out(dial, &root, &device, &mut kept, &binding, &mut resumed),
                wire::negotiate_accept_tracked(
                    listen,
                    peer,
                    &sessions,
                    &binding,
                    now_secs(),
                    &cache,
                    &mut claimed,
                    wire::NEGOTIATION_TIMEOUT,
                    &mut listener_resumed,
                )
            );
            assert!(d.is_ok() && l.is_ok());
        }

        #[tokio::test]
        async fn negotiated_lists_are_saved_and_reconnects_write_nothing() {
            let dir = new_dir("negotiated");
            let node = load(&dir);
            let root = kp();
            let mut peer = creds_of(&root);
            mark(&node, &root, &peer.device, "Alice");

            peer.revocation = Some(list_of(&root, 1));
            dial_in(&node, &peer).await;
            wait_for("list 1", || seq_in(&snapshot(&node), &root) == Some(1)).await;
            assert_eq!(seq_in(&on_disk(&dir), &root), Some(1));

            peer.revocation = Some(list_of(&root, 2));
            dial_out(&node, &peer).await;
            wait_for("list 2", || seq_in(&snapshot(&node), &root) == Some(2)).await;
            assert_eq!(seq_in(&on_disk(&dir), &root), Some(2));

            let bytes = file_bytes(&dir);
            dial_out(&node, &peer).await;
            peer.revocation = Some(list_of(&root, 1));
            dial_in(&node, &peer).await;
            node.save_learned(&root.peer_id(), Some(&peer.device.peer_id()));
            node.rename_contact(&peer_hex(&root), "Alice").unwrap();
            assert_eq!(file_bytes(&dir), bytes);
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[tokio::test]
        async fn a_list_is_saved_although_the_listener_then_says_busy() {
            let dir = new_dir("busy");
            let node = load(&dir);
            let root = kp();
            let mut peer = creds_of(&root);
            mark(&node, &root, &peer.device, "Alice");
            peer.revocation = Some(list_of(&root, 1));

            let (dial, mut listen) = pipe().await;
            let binding = channel_binding(&[1; 32], &[2; 32]);
            let hello = wire::encode_listener_hello(&peer);
            let listener = async {
                listen.recv().await.unwrap();
                listen.send(&hello).await.unwrap();
                listen.send(&[wire::DECISION_BUSY]).await.unwrap();
            };
            let (ticket_root, ticket_device) = (root.peer_id().0, peer.device.peer_id().0);
            let (mut kept, mut resumed) = (None, false);
            let (result, ()) = tokio::join!(
                node.negotiate_out(
                    dial,
                    &ticket_root,
                    &ticket_device,
                    &mut kept,
                    &binding,
                    &mut resumed
                ),
                listener
            );
            assert!(result.is_err());
            wait_for("the list", || seq_in(&snapshot(&node), &root) == Some(1)).await;
            assert_eq!(seq_in(&on_disk(&dir), &root), Some(1));
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[test]
        fn a_list_cached_before_marking_is_saved_with_the_contact() {
            let dir = new_dir("cached-first");
            let node = load(&dir);
            let root = kp();
            assert!(lock(&node.cache).observe(list_of(&root, 1)));
            mark(&node, &root, &kp(), "Alice");
            assert_eq!(seq_in(&on_disk(&dir), &root), Some(1));
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[tokio::test]
        async fn a_failed_save_is_reported_and_retried() {
            let dir = new_dir("failed-save");
            let node = load(&dir);
            let (root, device) = (kp(), kp());
            mark(&node, &root, &device, "Alice");
            let bytes = file_bytes(&dir);
            let blocker = Path::new(&dir).join("contacts.age.tmp");
            std::fs::create_dir(&blocker).unwrap();

            assert!(lock(&node.cache).observe(list_of(&root, 1)));
            wait_for("the error", || {
                drain(&node).iter().any(|e| {
                    matches!(e, NodeEvent::Error { message }
                        if message.contains("revocation list") && message.contains("not saved"))
                })
            })
            .await;
            assert_eq!(file_bytes(&dir), bytes);
            assert_eq!(seq_in(&snapshot(&node), &root), None);
            assert!(lock(&node.cache).revokes(&root.peer_id(), &OTHER_DEVICE));

            std::fs::remove_dir(&blocker).unwrap();
            node.authenticated(&auth(&root, &device));
            wait_for("the retry", || seq_in(&snapshot(&node), &root) == Some(1)).await;
            assert_eq!(seq_in(&on_disk(&dir), &root), Some(1));
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[test]
        fn unreadable_contacts_trust_nothing_until_a_new_list_is_started() {
            let dir = new_dir("unreadable");
            std::fs::write(contacts_file(&dir), b"damaged").unwrap();
            let node = load(&dir);
            let (root, device) = (kp(), kp());
            let id = peer_hex(&root);
            assert!(node.contacts_error().is_some_and(|why| !why.is_empty()));
            node.authenticated(&auth(&root, &device));
            assert_eq!(node.contacts(), Err(ContactError::NotLoaded));
            assert_eq!(node.mark_verified(&id, "a"), Err(ContactError::NotLoaded));
            assert_eq!(node.rename_contact(&id, "a"), Err(ContactError::NotLoaded));
            assert_eq!(node.remove_contact(&id), Err(ContactError::NotLoaded));
            assert_eq!(
                node.trust_state(&auth(&root, &device)),
                TrustState::Unverified
            );
            assert_eq!(
                node.trust_state(&auth(&node.root, &device)),
                TrustState::Own
            );
            assert_eq!(file_bytes(&dir), b"damaged");

            let first = classical();
            assert!(lock(&node.cache).observe(list_of(&first, 1)));
            fill(&node);
            let extra = classical();
            assert!(!lock(&node.cache).observe(list_of(&extra, 1)));
            assert!(cached(&node, &first));

            node.start_new_contacts().unwrap();
            assert_eq!(node.contacts_error(), None);
            assert_eq!(node.contacts(), Ok(vec![]));
            let aside = std::fs::read_dir(&dir)
                .unwrap()
                .map(|e| e.unwrap().path())
                .find(|p| p.to_string_lossy().contains("contacts.age.unreadable-"))
                .expect("set aside");
            assert_eq!(std::fs::read(aside).unwrap(), b"damaged");
            node.mark_verified(&id, "Alice").unwrap();
            assert!(lock(&node.cache).observe(list_of(&extra, 1)));
            assert!(!cached(&node, &first));
            assert!(matches!(
                node.start_new_contacts(),
                Err(ContactError::Other(_))
            ));
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[test]
        fn a_failed_start_new_keeps_the_earlier_reason() {
            let dir = new_dir("start-fails");
            std::fs::create_dir(contacts_file(&dir)).unwrap();
            let node = load(&dir);
            let why = node.contacts_error();
            assert!(why.is_some());
            assert!(node.start_new_contacts().is_err());
            assert_eq!(node.contacts_error(), why);
            assert_eq!(node.contacts(), Err(ContactError::NotLoaded));
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[test]
        fn a_ticket_names_its_owner_without_going_online() {
            let dir = new_dir("ticket-owner");
            let node = load(&dir);
            let addr = TicketAddr::from_parts(
                &kp().public().ed25519_bytes(),
                &[],
                &["192.0.2.1:4433".parse().unwrap()],
            )
            .unwrap();
            let root = classical();
            let theirs = ticket_for(&addr, &creds_of(&root)).unwrap();
            let fingerprint = root.peer_id().fingerprint();

            assert_eq!(
                node.ticket_owner(&theirs),
                Ok(TicketOwner::Other {
                    fingerprint: fingerprint.clone()
                })
            );
            mark(&node, &root, &kp(), "Alice");
            assert_eq!(
                node.ticket_owner(&theirs),
                Ok(TicketOwner::Contact {
                    name: "Alice".into(),
                    fingerprint
                })
            );
            let ours = ticket_for(&addr, &node.creds).unwrap();
            assert_eq!(node.ticket_owner(&ours), Ok(TicketOwner::Own));

            for bad in [v2_ticket(), "not hex".to_string()] {
                let said = node.ticket_owner(&bad).unwrap_err();
                drain(&node);
                node.connect(bad);
                assert!(
                    matches!(&drain(&node)[..], [NodeEvent::BadTicket { message }] if *message == said)
                );
            }
            assert!(node.transport.try_lock().unwrap().is_none());
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[test]
        fn a_taken_name_reports_both_fingerprints() {
            let dir = new_dir("taken");
            let node = load(&dir);
            let (alice, bob) = (kp(), kp());
            mark(&node, &alice, &kp(), "Alice");
            node.authenticated(&auth(&bob, &kp()));
            let taken: std::result::Result<(), ContactError> = Err(ContactError::NameTaken {
                existing_fingerprint: alice.peer_id().fingerprint(),
                new_fingerprint: bob.peer_id().fingerprint(),
            });

            let bytes = file_bytes(&dir);
            assert_eq!(node.mark_verified(&peer_hex(&bob), "alice"), taken);
            assert_eq!(file_bytes(&dir), bytes);

            node.mark_verified(&peer_hex(&bob), "Bob").unwrap();
            let bytes = file_bytes(&dir);
            drain(&node);
            assert_eq!(node.rename_contact(&peer_hex(&bob), "ALICE"), taken);
            node.rename_contact(&peer_hex(&bob), " Bob ").unwrap();
            let unknown = peer_hex(&kp());
            assert!(matches!(
                node.rename_contact(&unknown, "Carol"),
                Err(ContactError::Other(_))
            ));
            assert!(matches!(
                node.remove_contact(&unknown),
                Err(ContactError::Other(_))
            ));
            assert_eq!(file_bytes(&dir), bytes);
            assert!(changes(&node).is_empty());
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[test]
        fn live_sessions_report_trust_changes() {
            let dir = new_dir("live");
            let node = load(&dir);
            let (root, device) = (kp(), kp());
            let id = peer_hex(&root);
            let device_hex = peer_hex(&device);
            let peer = auth(&root, &device);
            node.authenticated(&peer);

            let first = node.session_up(&peer);
            let second = node.session_up(&peer);
            let connected = drain(&node);
            assert_eq!(connected.len(), 2);
            match &connected[0] {
                NodeEvent::PeerConnected {
                    peer_id_hex,
                    root_id_hex,
                    trust,
                    ..
                } => {
                    assert_eq!(peer_id_hex, &device_hex);
                    assert_eq!(root_id_hex, &id);
                    assert_eq!(trust, &TrustState::Unverified);
                }
                other => panic!("expected PeerConnected, got {other:?}"),
            }

            node.mark_verified(&id, "Alice").unwrap();
            assert_eq!(changes(&node), [(device_hex.clone(), verified("Alice"))]);
            drop(first);
            node.rename_contact(&id, "Al").unwrap();
            assert_eq!(changes(&node), [(device_hex.clone(), verified("Al"))]);
            node.remove_contact(&id).unwrap();
            assert_eq!(
                changes(&node),
                [(device_hex.clone(), TrustState::Unverified)]
            );
            drop(second);
            node.mark_verified(&id, "Alice").unwrap();
            assert!(changes(&node).is_empty());

            // The same device under another root.
            let session = node.session_up(&auth(&kp(), &device));
            drain(&node);
            node.rename_contact(&id, "Al").unwrap();
            assert_eq!(changes(&node), [(device_hex.clone(), key_changed("Al"))]);
            node.remove_contact(&id).unwrap();
            assert_eq!(changes(&node), [(device_hex, TrustState::Unverified)]);
            drop(session);
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[test]
        fn removal_ends_protection_but_never_for_our_own_root() {
            let dir = new_dir("removal");
            let node = load(&dir);
            let (bob, carol) = (kp(), kp());
            // A file that lists our own root as a contact.
            let mut store = ContactStore::new(&dir, PASS).unwrap();
            store.load().unwrap();
            store
                .update(|list| {
                    list.add(node.root.public().clone(), "Me", 1)?;
                    list.add(bob.public().clone(), "Bob", 2)
                })
                .unwrap();
            drop(node);

            let node = load(&dir);
            let own = node.root.revoke_devices(1, 0, &[]).unwrap();
            assert!(lock(&node.cache).observe(own));
            assert!(lock(&node.cache).observe(list_of(&bob, 1)));
            // A refused marking must not leave the root protected.
            node.authenticated(&auth(&carol, &kp()));
            assert!(node.mark_verified(&peer_hex(&carol), "Me").is_err());
            assert!(lock(&node.cache).observe(list_of(&carol, 1)));

            node.remove_contact(&peer_hex(&node.root)).unwrap();
            node.remove_contact(&peer_hex(&bob)).unwrap();
            fill(&node);
            assert!(!cached(&node, &bob));
            assert!(!cached(&node, &carol));
            assert!(cached(&node, &node.root));
            let _ = std::fs::remove_dir_all(&dir);
        }
    }

    // --- failed dials --------------------------------------------------------

    mod dial_failures {
        use super::*;
        use crate::limits::test_log::{capture, lines};

        const DEVICE: &str = "abababab";
        const TIMEOUTS: [&str; 2] = [
            "connect timed out after 15s",
            "negotiation timed out after 15s",
        ];

        /// Report `e` to a freshly loaded node: the result and all its events.
        fn report(tag: &str, e: Error, backoff: u64, next_attempt: u32) -> (bool, Vec<NodeEvent>) {
            let dir = fresh_dir(&format!("df-{tag}"));
            let id = generate_identity().unwrap();
            store_identity(&dir, &id.mnemonic, PASS).unwrap();
            let node = LatticeNode::load(&dir, PASS).unwrap();
            capture();
            let again = node.dial_failed(&e, DEVICE, backoff, next_attempt);
            let mut guard = node.events_rx.try_lock().expect("no other reader");
            let rx = guard.as_mut().unwrap();
            let events = std::iter::from_fn(|| rx.try_recv().ok()).collect();
            let _ = std::fs::remove_dir_all(&dir);
            (again, events)
        }

        #[test]
        fn a_timeout_emits_only_retrying_and_dials_again() {
            for m in TIMEOUTS {
                let (again, events) = report("timeout", Error::Transport(m.into()), 1, 2);
                assert!(again, "{m}");
                assert!(
                    matches!(
                        &events[..],
                        [NodeEvent::Retrying { peer_id_hex, attempt: 2 }] if peer_id_hex == DEVICE
                    ),
                    "{m}: {events:?}"
                );
            }
        }

        #[test]
        fn a_timeout_is_logged_once_at_info_with_its_text_and_the_backoff() {
            for m in TIMEOUTS {
                report("log", Error::Transport(m.into()), 8, 5);
                let got = lines();
                assert_eq!(got.len(), 1, "{got:?}");
                assert!(got[0].starts_with("INFO "), "{got:?}");
                assert!(got[0].contains(m), "{got:?}");
                assert!(got[0].contains("retrying in 8s"), "{got:?}");
            }
        }

        #[test]
        fn another_failure_stays_an_error_with_the_backoff() {
            let e = Error::Transport("connection refused".into());
            let (again, events) = report("other", e, 4, 2);
            assert!(again);
            assert!(
                matches!(
                    &events[..],
                    [NodeEvent::Error { message }]
                        if message.starts_with("connect: ") && message.ends_with("retrying in 4s")
                ),
                "{events:?}"
            );
        }

        #[test]
        fn a_busy_listener_emits_peer_busy_and_dials_again() {
            let e = Error::Transport(wire::BUSY_ERR.into());
            let (again, events) = report("busy", e, 1, 2);
            assert!(again);
            assert!(
                matches!(
                    &events[..],
                    [NodeEvent::PeerBusy { peer_id_hex }] if peer_id_hex == DEVICE
                ),
                "{events:?}"
            );
        }

        #[test]
        fn an_authentication_failure_emits_auth_failed_and_dials_again() {
            let (again, events) = report("auth", Error::Verify("bad proof".into()), 1, 2);
            assert!(again);
            assert!(
                matches!(
                    &events[..],
                    [NodeEvent::AuthFailed { peer_id_hex, message }]
                        if peer_id_hex == DEVICE && message == "bad proof"
                ),
                "{events:?}"
            );
        }

        #[test]
        fn a_wire_version_error_emits_version_mismatch_and_stops() {
            let text = format!("listener speaks lattice-net {} 9", wire::VERSION_ERR_MARK);
            let (again, events) = report("version", Error::Verify(text.clone()), 1, 2);
            assert!(!again);
            assert!(
                matches!(
                    &events[..],
                    [NodeEvent::VersionMismatch { peer_id_hex, message }]
                        if peer_id_hex == DEVICE && *message == text
                ),
                "{events:?}"
            );
        }
    }

    // --- failed handshakes ---------------------------------------------------

    mod failed_handshakes {
        use super::*;
        use crate::limits::test_log::{capture, lines};

        const RELAY: &str = "192.0.2.10";
        const OTHER: &str = "198.51.100.7";

        struct Setup {
            dir: String,
            node: Arc<LatticeNode>,
            guard: std::sync::Mutex<ListenGuard>,
            relays: relays::RelayServers,
        }

        impl Setup {
            /// A loaded node with one relay; log lines are captured from here.
            fn new(tag: &str) -> Self {
                let dir = fresh_dir(&format!("hf-{tag}"));
                let id = generate_identity().unwrap();
                store_identity(&dir, &id.mnemonic, PASS).unwrap();
                let node = LatticeNode::load(&dir, PASS).unwrap();
                let guard = std::sync::Mutex::new(flood::FloodGuard::new(
                    flood::MonotonicClock::new(),
                    wire::listener_limits(),
                ));
                let relays = relays::RelayServers::new(vec![RELAY.into()]);
                capture();
                Self {
                    dir,
                    node,
                    guard,
                    relays,
                }
            }

            /// Report `e` for an attempt from `from`, or a relayed one.
            async fn fail(&self, from: Option<&str>, e: &Error) {
                let from: Option<IpAddr> = from.map(|s| s.parse().unwrap());
                let src = source_of(from);
                self.node
                    .handshake_failed(&self.guard, &src, from, &self.relays, e)
                    .await;
            }

            /// The messages of the events so far, which must all be errors.
            fn warnings(&self) -> Vec<String> {
                let mut rx = self.node.events_rx.try_lock().expect("no other reader");
                let rx = rx.as_mut().unwrap();
                let got = std::iter::from_fn(|| rx.try_recv().ok())
                    .map(|e| match e {
                        NodeEvent::Error { message } => message,
                        other => panic!("expected Error, got {other:?}"),
                    })
                    .collect();
                got
            }

            /// Exactly one warning, counting one failed handshake.
            fn assert_one_warning(&self) {
                let got = self.warnings();
                assert_eq!(got.len(), 1, "{got:?}");
                assert!(got[0].contains("dropped 1 incoming connection(s)"), "{got:?}");
                assert!(got[0].contains("handshake_failed=1"), "{got:?}");
            }
        }

        impl Drop for Setup {
            fn drop(&mut self) {
                let _ = std::fs::remove_dir_all(&self.dir);
            }
        }

        fn source_of(from: Option<IpAddr>) -> SourceKey {
            match from {
                Some(IpAddr::V4(ip)) => SourceKey::V4(ip),
                Some(IpAddr::V6(_)) => panic!("not used here"),
                None => SourceKey::Relayed,
            }
        }

        fn failure() -> Error {
            Error::Transport("handshake failed".into())
        }

        fn debug_lines() -> Vec<String> {
            let mut got = lines();
            got.retain(|l| l.starts_with("DEBUG"));
            got
        }

        async fn timeout() -> Error {
            let pending = std::future::pending::<Result<()>>();
            wire::accept_within(std::time::Duration::from_millis(1), pending)
                .await
                .unwrap_err()
        }

        #[tokio::test]
        async fn a_relay_failure_is_one_debug_line_and_no_event() {
            let s = Setup::new("relay");
            s.fail(Some(RELAY), &failure()).await;
            assert!(s.warnings().is_empty());
            assert_eq!(
                lines(),
                ["DEBUG late address-check packet from relay server 192.0.2.10 ignored"]
            );
        }

        #[tokio::test]
        async fn a_failure_from_another_address_is_a_warning() {
            let s = Setup::new("other");
            s.fail(Some(OTHER), &failure()).await;
            s.assert_one_warning();
            assert!(debug_lines().is_empty());
        }

        #[tokio::test]
        async fn a_relayed_failure_is_a_warning() {
            let s = Setup::new("relayed");
            s.fail(None, &failure()).await;
            s.assert_one_warning();
            assert!(debug_lines().is_empty());
        }

        #[tokio::test]
        async fn a_relay_failure_is_not_counted_in_a_later_warning() {
            let s = Setup::new("uncounted");
            s.fail(Some(RELAY), &failure()).await;
            s.fail(Some(OTHER), &failure()).await;
            s.assert_one_warning();
        }

        #[tokio::test]
        async fn a_timed_out_relay_failure_logs_no_info_line() {
            let s = Setup::new("relay-timeout");
            s.fail(Some(RELAY), &timeout().await).await;
            assert!(lines().iter().all(|l| !l.starts_with("INFO")), "{:?}", lines());
        }

        #[tokio::test]
        async fn a_timed_out_other_failure_keeps_its_info_line() {
            let s = Setup::new("other-timeout");
            s.fail(Some(OTHER), &timeout().await).await;
            assert_eq!(
                lines(),
                ["INFO incoming connection closed: accept timed out after 1ms"]
            );
            s.assert_one_warning();
        }

        #[tokio::test]
        async fn relay_failures_still_count_towards_a_ban() {
            let s = Setup::new("ban");
            for _ in 0..wire::MAX_FAILURES_BEFORE_BAN {
                s.fail(Some(RELAY), &failure()).await;
            }
            let src = source_of(Some(RELAY.parse().unwrap()));
            assert_eq!(
                lock(&s.guard).admit_source(&src),
                Err(flood::DropReason::SourceBanned)
            );
        }
    }
}
