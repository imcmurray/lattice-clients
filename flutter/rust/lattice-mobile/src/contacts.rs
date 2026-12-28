//! The list of verified contacts, kept in `<dir>/contacts.age`: age (scrypt)
//! under the same passphrase as `identity.age`.
//!
//! Plaintext layout (integers little-endian):
//!
//! ```text
//! [1] ‖ count: u32 ‖ count × contact
//! contact = lp32(root identity) ‖ lp32(name, UTF-8) ‖ verified_at: u64 ‖ lp32(revocation list | empty)
//! ```
//!
//! Contacts are stored in the order they were added. A file that does not load
//! is never modified, except that [`ContactStore::start_new`] renames it.

// Nothing calls this module yet; the node uses it next.
#![allow(dead_code)]

use std::io::ErrorKind;
use std::path::{Path, PathBuf};

use lattice::prelude::*;
use zeroize::Zeroizing;

use crate::wire::{push_lp32, take_lp32};
use crate::{decrypt_file, encrypt, validate_passphrase, write_file_0600, WriteMode};

const CONTACTS_FILE: &str = "contacts.age";
const FORMAT_VERSION: u8 = 1;
/// Most contacts a list holds.
pub(crate) const MAX_CONTACTS: usize = 200;
/// Longest name, in `char`s, after trimming.
pub(crate) const MAX_NAME_CHARS: usize = 64;

/// One verified contact.
#[derive(Clone)]
pub(crate) struct Contact {
    pub root: PublicIdentity,
    pub name: String,
    /// Unix seconds.
    pub verified_at: u64,
    /// The newest revocation list seen for `root`, verified under it.
    pub revocation: Option<RevocationList>,
}

/// Why a contacts operation was refused or failed.
#[derive(Debug)]
pub(crate) enum ContactsError {
    /// No list is loaded (never loaded, or the last load failed).
    NotLoaded,
    /// The name is empty, too long or has a refused character; says which.
    InvalidName(&'static str),
    /// Another contact has this name; `existing` is that contact's root.
    NameTaken { existing: PeerId },
    /// The root is already a contact.
    AlreadyPresent,
    /// MAX_CONTACTS are stored.
    Full,
    /// No contact has this root.
    NotFound,
    /// `start_new` was called without a failed load.
    NothingToSetAside,
    /// Reading, decrypting, parsing or writing failed.
    Store(Error),
}

impl std::fmt::Display for ContactsError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NotLoaded => write!(f, "{CONTACTS_FILE} is not loaded"),
            Self::InvalidName(why) => write!(f, "invalid contact name: {why}"),
            Self::NameTaken { .. } => f.write_str("another contact has this name"),
            Self::AlreadyPresent => f.write_str("this identity is already a contact"),
            Self::Full => write!(f, "no more than {MAX_CONTACTS} contacts can be stored"),
            Self::NotFound => f.write_str("no such contact"),
            Self::NothingToSetAside => {
                write!(f, "{CONTACTS_FILE} has not failed to load; nothing to set aside")
            }
            Self::Store(e) => write!(f, "{CONTACTS_FILE}: {e}"),
        }
    }
}

impl std::error::Error for ContactsError {}

impl From<Error> for ContactsError {
    fn from(e: Error) -> Self {
        Self::Store(e)
    }
}

pub(crate) type ContactsResult<T> = std::result::Result<T, ContactsError>;

/// The trimmed name, or why it is refused.
fn validate_name(name: &str) -> ContactsResult<&str> {
    let name = name.trim();
    if name.is_empty() {
        return Err(ContactsError::InvalidName("it is empty"));
    }
    if name.chars().count() > MAX_NAME_CHARS {
        return Err(ContactsError::InvalidName("it is longer than 64 characters"));
    }
    if name.chars().any(char::is_control) {
        return Err(ContactsError::InvalidName("it has a control character"));
    }
    let bidi = |c: char| {
        matches!(
            c,
            '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}' | '\u{200E}' | '\u{200F}' | '\u{061C}'
        )
    };
    if name.chars().any(bidi) {
        return Err(ContactsError::InvalidName(
            "it has a text direction control character",
        ));
    }
    Ok(name)
}

/// The key two names are compared by, ignoring case. The round trip through
/// uppercase makes letters with several lowercase forms equal.
fn name_key(name: &str) -> String {
    name.to_lowercase().to_uppercase().to_lowercase()
}

/// A plaintext that does not follow the layout.
fn invalid(what: &str) -> Error {
    Error::Verify(format!("invalid contact list: {what}"))
}

/// Split `N` bytes off `rest`, bounds-checked.
fn take_array<'a, const N: usize>(rest: &mut &'a [u8]) -> Result<[u8; N]> {
    let all: &'a [u8] = rest;
    if all.len() < N {
        return Err(invalid("truncated"));
    }
    let (head, tail) = all.split_at(N);
    let mut out = [0u8; N];
    out.copy_from_slice(head);
    *rest = tail;
    Ok(out)
}

/// The in-memory list: no disk, no encryption.
#[derive(Clone, Default)]
pub(crate) struct ContactList {
    contacts: Vec<Contact>,
}

impl ContactList {
    /// The contacts, in the order they were added.
    pub(crate) fn contacts(&self) -> &[Contact] {
        &self.contacts
    }

    pub(crate) fn get(&self, root: &PeerId) -> Option<&Contact> {
        self.contacts.iter().find(|c| c.root.peer_id() == *root)
    }

    pub(crate) fn add(&mut self, root: PublicIdentity, name: &str, now: u64) -> ContactsResult<()> {
        let name = validate_name(name)?;
        let id = root.peer_id();
        if self.get(&id).is_some() {
            return Err(ContactsError::AlreadyPresent);
        }
        self.check_name_free(name, &id)?;
        if self.contacts.len() >= MAX_CONTACTS {
            return Err(ContactsError::Full);
        }
        self.contacts.push(Contact {
            root,
            name: name.to_owned(),
            verified_at: now,
            revocation: None,
        });
        Ok(())
    }

    pub(crate) fn rename(&mut self, root: &PeerId, name: &str) -> ContactsResult<()> {
        let name = validate_name(name)?;
        let i = self.position(root)?;
        self.check_name_free(name, root)?;
        self.contacts[i].name = name.to_owned();
        Ok(())
    }

    pub(crate) fn remove(&mut self, root: &PeerId) -> ContactsResult<()> {
        let i = self.position(root)?;
        self.contacts.remove(i);
        Ok(())
    }

    /// Keep `list` for the contact it names, if it verifies under that
    /// contact's root and supersedes any stored list. True iff it was stored.
    pub(crate) fn set_revocation(&mut self, list: RevocationList) -> bool {
        let Some(c) = self
            .contacts
            .iter_mut()
            .find(|c| c.root.peer_id() == *list.root())
        else {
            return false;
        };
        if !list.verify(&c.root) {
            return false;
        }
        if c.revocation.as_ref().is_some_and(|old| !list.supersedes(old)) {
            return false;
        }
        c.revocation = Some(list);
        true
    }

    /// The plaintext of `contacts.age`.
    pub(crate) fn to_bytes(&self) -> Zeroizing<Vec<u8>> {
        let mut v = Zeroizing::new(vec![FORMAT_VERSION]);
        v.extend_from_slice(&(self.contacts.len() as u32).to_le_bytes());
        for c in &self.contacts {
            push_lp32(&mut v, &c.root.to_bytes());
            push_lp32(&mut v, c.name.as_bytes());
            v.extend_from_slice(&c.verified_at.to_le_bytes());
            let revocation = c.revocation.as_ref().map(|l| l.to_bytes());
            push_lp32(&mut v, revocation.as_deref().unwrap_or_default());
        }
        v
    }

    /// Strict inverse of [`to_bytes`](Self::to_bytes): anything it would not
    /// have written is an error.
    pub(crate) fn from_bytes(b: &[u8]) -> Result<Self> {
        let mut rest = b;
        let [version] = take_array::<1>(&mut rest)?;
        if version != FORMAT_VERSION {
            return Err(invalid("unknown version"));
        }
        let count = u32::from_le_bytes(take_array(&mut rest)?) as usize;
        if count > MAX_CONTACTS {
            return Err(invalid("too many contacts"));
        }
        let mut list = Self::default();
        for _ in 0..count {
            list.decode_contact(&mut rest)?;
        }
        if !rest.is_empty() {
            return Err(invalid("trailing bytes"));
        }
        Ok(list)
    }

    /// Decode one contact off `rest` and append it.
    fn decode_contact(&mut self, rest: &mut &[u8]) -> Result<()> {
        let root_bytes = take_lp32(rest)?;
        let root = PublicIdentity::from_bytes(root_bytes)
            .map_err(|_| invalid("a root identity does not parse"))?;
        if root.to_bytes()[..] != *root_bytes {
            return Err(invalid("a root identity has extra bytes"));
        }

        let name = std::str::from_utf8(take_lp32(rest)?)
            .map_err(|_| invalid("a name is not valid UTF-8"))?;
        if !validate_name(name).is_ok_and(|valid| valid == name) {
            return Err(invalid("a name breaks the naming rules"));
        }

        let verified_at = u64::from_le_bytes(take_array(rest)?);

        let list_bytes = take_lp32(rest)?;
        let revocation = if list_bytes.is_empty() {
            None
        } else {
            let list = RevocationList::from_bytes(list_bytes)
                .map_err(|_| invalid("a revocation list does not parse"))?;
            if list.to_bytes()[..] != *list_bytes {
                return Err(invalid("a revocation list has extra bytes"));
            }
            if *list.root() != root.peer_id() {
                return Err(invalid("a revocation list belongs to another root"));
            }
            if !list.verify(&root) {
                return Err(invalid("a revocation list does not verify"));
            }
            Some(list)
        };

        let id = root.peer_id();
        if self.get(&id).is_some() {
            return Err(invalid("a root appears twice"));
        }
        if self.check_name_free(name, &id).is_err() {
            return Err(invalid("a name appears twice"));
        }
        self.contacts.push(Contact {
            root,
            name: name.to_owned(),
            verified_at,
            revocation,
        });
        Ok(())
    }

    fn position(&self, root: &PeerId) -> ContactsResult<usize> {
        self.contacts
            .iter()
            .position(|c| c.root.peer_id() == *root)
            .ok_or(ContactsError::NotFound)
    }

    /// Refuse `name` if a contact other than `root` has it.
    fn check_name_free(&self, name: &str, root: &PeerId) -> ContactsResult<()> {
        let key = name_key(name);
        match self
            .contacts
            .iter()
            .find(|c| c.root.peer_id() != *root && name_key(&c.name) == key)
        {
            Some(c) => Err(ContactsError::NameTaken {
                existing: c.root.peer_id(),
            }),
            None => Ok(()),
        }
    }
}

/// What a [`ContactStore`] holds.
enum State {
    NotLoaded,
    Loaded(ContactList),
    Failed,
}

/// The list plus its file. One store per directory is assumed.
pub(crate) struct ContactStore {
    path: PathBuf,
    passphrase: Zeroizing<String>,
    state: State,
}

impl ContactStore {
    /// No disk access. Errors on a blank passphrase.
    pub(crate) fn new(dir: &str, passphrase: &str) -> ContactsResult<Self> {
        validate_passphrase(passphrase)?;
        Ok(Self {
            path: Path::new(dir).join(CONTACTS_FILE),
            passphrase: Zeroizing::new(passphrase.to_owned()),
            state: State::NotLoaded,
        })
    }

    /// Read the list; a missing file is an empty list. Never writes. After a
    /// failure no list is loaded.
    pub(crate) fn load(&mut self) -> ContactsResult<()> {
        self.state = State::Failed;
        let list = self.read()?;
        self.state = State::Loaded(list);
        Ok(())
    }

    pub(crate) fn contacts(&self) -> ContactsResult<&[Contact]> {
        Ok(self.loaded()?.contacts())
    }

    pub(crate) fn add(&mut self, root: PublicIdentity, name: &str, now: u64) -> ContactsResult<()> {
        let mut next = self.loaded()?.clone();
        next.add(root, name, now)?;
        self.commit(next)
    }

    pub(crate) fn rename(&mut self, root: &PeerId, name: &str) -> ContactsResult<()> {
        let mut next = self.loaded()?.clone();
        next.rename(root, name)?;
        self.commit(next)
    }

    pub(crate) fn remove(&mut self, root: &PeerId) -> ContactsResult<()> {
        let mut next = self.loaded()?.clone();
        next.remove(root)?;
        self.commit(next)
    }

    /// See [`ContactList::set_revocation`]; `Ok(false)` writes nothing.
    pub(crate) fn set_revocation(&mut self, list: RevocationList) -> ContactsResult<bool> {
        let mut next = self.loaded()?.clone();
        if !next.set_revocation(list) {
            return Ok(false);
        }
        self.commit(next)?;
        Ok(true)
    }

    /// After a failed load, rename the file to `contacts.age.unreadable-<now>`
    /// and continue with an empty list. An existing file is never overwritten.
    pub(crate) fn start_new(&mut self, now: u64) -> ContactsResult<()> {
        if !matches!(self.state, State::Failed) {
            return Err(ContactsError::NothingToSetAside);
        }
        let name = format!("{CONTACTS_FILE}.unreadable-{now}");
        let target = self.path.with_file_name(&name);
        // Reserving the name first means the rename only ever replaces our own
        // empty file. Hard links, which would also do, may be denied.
        std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&target)
            .map_err(|e| Error::Other(format!("create {name}: {e}")))?;
        if let Err(e) = std::fs::rename(&self.path, &target) {
            let _ = std::fs::remove_file(&target);
            return Err(Error::Other(format!("rename to {name}: {e}")).into());
        }
        #[cfg(unix)]
        if let Some(parent) = self.path.parent() {
            if let Ok(dir) = std::fs::File::open(parent) {
                let _ = dir.sync_all(); // best effort: persist the rename
            }
        }
        self.state = State::Loaded(ContactList::default());
        Ok(())
    }

    fn read(&self) -> Result<ContactList> {
        // Not `Path::exists()`, which reports other errors as a missing file.
        match std::fs::symlink_metadata(&self.path) {
            Err(e) if e.kind() == ErrorKind::NotFound => Ok(ContactList::default()),
            Err(e) => Err(Error::Other(format!("stat contacts: {e}"))),
            Ok(_) => {
                let plaintext = decrypt_file(&self.path, &self.passphrase, "contacts")?;
                ContactList::from_bytes(&plaintext)
            }
        }
    }

    fn loaded(&self) -> ContactsResult<&ContactList> {
        match &self.state {
            State::Loaded(list) => Ok(list),
            State::NotLoaded | State::Failed => Err(ContactsError::NotLoaded),
        }
    }

    /// Write `next` to disk, then make it the list in memory.
    fn commit(&mut self, next: ContactList) -> ContactsResult<()> {
        if let Some(dir) = self.path.parent() {
            std::fs::create_dir_all(dir).map_err(|e| Error::Other(format!("create dir: {e}")))?;
        }
        let ciphertext = encrypt(&self.passphrase, &next.to_bytes())?;
        write_file_0600(&self.path, &ciphertext, WriteMode::Replace)?;
        self.state = State::Loaded(next);
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const PASS: &str = "contacts passphrase";
    const BIDI: [char; 12] = [
        '\u{202A}', '\u{202B}', '\u{202C}', '\u{202D}', '\u{202E}', '\u{2066}', '\u{2067}',
        '\u{2068}', '\u{2069}', '\u{200E}', '\u{200F}', '\u{061C}',
    ];

    /// A directory that does not exist yet, removed on drop.
    struct TempDir(PathBuf);

    impl TempDir {
        fn new(tag: &str) -> Self {
            let path = std::env::temp_dir()
                .join(format!("lattice-contacts-{tag}-{}", std::process::id()));
            let _ = std::fs::remove_dir_all(&path);
            Self(path)
        }

        fn file(&self, name: &str) -> PathBuf {
            self.0.join(name)
        }

        fn store(&self, passphrase: &str) -> ContactStore {
            ContactStore::new(&self.0.to_string_lossy(), passphrase).unwrap()
        }

        fn loaded(&self) -> ContactStore {
            let mut s = self.store(PASS);
            s.load().unwrap();
            s
        }
    }

    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    fn kp() -> Keypair {
        Keypair::generate(CryptoSuite::Classical).unwrap()
    }

    fn list_of(root: &Keypair, seq: u64) -> RevocationList {
        root.revoke_devices(seq, 0, &[]).unwrap()
    }

    fn public(k: &Keypair) -> PublicIdentity {
        k.public().clone()
    }

    /// One encoded contact, from raw fields.
    fn record(root: &[u8], name: &[u8], list: &[u8]) -> Vec<u8> {
        let mut v = Vec::new();
        push_lp32(&mut v, root);
        push_lp32(&mut v, name);
        v.extend_from_slice(&7u64.to_le_bytes());
        push_lp32(&mut v, list);
        v
    }

    fn plaintext(version: u8, count: u32, records: &[Vec<u8>]) -> Vec<u8> {
        let mut v = vec![version];
        v.extend_from_slice(&count.to_le_bytes());
        for r in records {
            v.extend_from_slice(r);
        }
        v
    }

    /// The error text of a plaintext that must not decode.
    fn refused(b: &[u8]) -> String {
        match ContactList::from_bytes(b) {
            Ok(_) => panic!("accepted an invalid plaintext"),
            Err(e) => e.to_string(),
        }
    }

    /// `list` with one bit changed such that it still parses, names the same
    /// root and no longer verifies.
    fn forged(list: &RevocationList, root: &PublicIdentity) -> RevocationList {
        let good = list.to_bytes().to_vec();
        for i in (0..good.len()).rev() {
            let mut bad = good.clone();
            bad[i] ^= 1;
            if let Ok(l) = RevocationList::from_bytes(&bad) {
                if l.to_bytes()[..] == bad[..] && l.root() == list.root() && !l.verify(root) {
                    return l;
                }
            }
        }
        panic!("no byte gives a list that parses but does not verify");
    }

    /// Two contacts; the second has a revocation list.
    fn two() -> (ContactList, Keypair, Keypair) {
        let (a, b) = (kp(), kp());
        let mut list = ContactList::default();
        list.add(public(&a), "Alice", 10).unwrap();
        list.add(public(&b), "Bob", 20).unwrap();
        assert!(list.set_revocation(list_of(&b, 1)));
        (list, a, b)
    }

    // --- format --------------------------------------------------------------

    #[test]
    fn every_truncation_is_refused() {
        let (list, _, _) = two();
        let bytes = list.to_bytes();
        assert!(ContactList::from_bytes(&bytes).is_ok());
        for n in 0..bytes.len() {
            assert!(ContactList::from_bytes(&bytes[..n]).is_err(), "length {n}");
        }
    }

    #[test]
    fn bad_header_count_and_lengths_are_refused() {
        let (a, b) = (kp(), kp());
        let records = [
            record(&a.public().to_bytes(), b"Alice", b""),
            record(&b.public().to_bytes(), b"Bob", b""),
        ];
        assert!(ContactList::from_bytes(&plaintext(1, 2, &records)).is_ok());
        for version in [0, 2] {
            assert!(refused(&plaintext(version, 2, &records)).contains("unknown version"));
        }
        let mut trailing = plaintext(1, 2, &records);
        trailing.push(0);
        assert!(refused(&trailing).contains("trailing bytes"));
        assert!(refused(&plaintext(1, 201, &[])).contains("too many contacts"));
        refused(&plaintext(1, 3, &records));
        assert!(refused(&plaintext(1, 1, &records)).contains("trailing bytes"));
        refused(&plaintext(1, 1, &[u32::MAX.to_le_bytes().to_vec()]));
    }

    #[test]
    fn duplicate_roots_and_names_are_refused() {
        let (a, b) = (kp(), kp());
        let (ra, rb) = (a.public().to_bytes(), b.public().to_bytes());
        let same_root = [record(&ra, b"Alice", b""), record(&ra, b"Bob", b"")];
        assert!(refused(&plaintext(1, 2, &same_root)).contains("a root appears twice"));
        let same_name = [record(&ra, b"Alice", b""), record(&rb, b"ALICE", b"")];
        assert!(refused(&plaintext(1, 2, &same_name)).contains("a name appears twice"));
    }

    #[test]
    fn stored_fields_must_be_canonical() {
        let a = kp();
        let root = a.public().to_bytes().to_vec();
        let long = "a".repeat(65);
        let names: [&[u8]; 7] = [
            b"",
            b" a",
            b"a ",
            long.as_bytes(),
            &[0xff],
            b"a\x07b",
            "a\u{202E}b".as_bytes(),
        ];
        for name in names {
            refused(&plaintext(1, 1, &[record(&root, name, b"")]));
        }

        let mut long_root = root.clone();
        long_root.push(0);
        refused(&plaintext(1, 1, &[record(&long_root, b"a", b"")]));

        let mut long_list = list_of(&a, 1).to_bytes().to_vec();
        long_list.push(0);
        refused(&plaintext(1, 1, &[record(&root, b"a", &long_list)]));
    }

    #[test]
    fn stored_list_must_belong_to_and_verify_under_the_root() {
        let (a, b) = (kp(), kp());
        let root = a.public().to_bytes();

        let foreign = list_of(&b, 1).to_bytes();
        let bytes = plaintext(1, 1, &[record(&root, b"a", &foreign)]);
        assert!(refused(&bytes).contains("belongs to another root"));

        let bad = forged(&list_of(&a, 1), a.public()).to_bytes();
        let bytes = plaintext(1, 1, &[record(&root, b"a", &bad)]);
        assert!(refused(&bytes).contains("does not verify"));
    }

    // --- rules ---------------------------------------------------------------

    #[test]
    fn names_are_trimmed_and_limited_by_chars() {
        let a = kp();
        let id = a.peer_id();
        let mut list = ContactList::default();
        list.add(public(&a), " \tAlice\n", 1).unwrap();
        assert_eq!(list.get(&id).unwrap().name, "Alice");
        for good in ["é".to_string(), "é".repeat(64)] {
            list.rename(&id, &good).unwrap();
            assert_eq!(list.get(&id).unwrap().name, good);
        }
        for bad in ["".to_string(), " \t\n".to_string(), "é".repeat(65)] {
            assert!(matches!(
                list.rename(&id, &bad),
                Err(ContactsError::InvalidName(_))
            ));
            assert!(matches!(
                list.add(public(&kp()), &bad, 1),
                Err(ContactsError::InvalidName(_))
            ));
        }
        assert_eq!(list.contacts().len(), 1);
    }

    #[test]
    fn control_and_direction_characters_are_refused() {
        let a = kp();
        let id = a.peer_id();
        let mut list = ContactList::default();
        list.add(public(&a), "Alice", 1).unwrap();
        for c in ['\0', '\u{7}', '\u{7f}', '\n'].into_iter().chain(BIDI) {
            let name = format!("a{c}b");
            assert!(
                matches!(list.rename(&id, &name), Err(ContactsError::InvalidName(_))),
                "rename {c:?}"
            );
            assert!(
                matches!(
                    list.add(public(&kp()), &name, 1),
                    Err(ContactsError::InvalidName(_))
                ),
                "add {c:?}"
            );
        }
        assert_eq!(list.contacts().len(), 1);
        assert_eq!(list.get(&id).unwrap().name, "Alice");
    }

    #[test]
    fn errors_are_reported_in_order() {
        let (mut list, a, b) = two();
        let unknown = kp().peer_id();

        assert!(matches!(
            list.add(public(&a), "", 1),
            Err(ContactsError::InvalidName(_))
        ));
        for name in ["New", "BOB"] {
            assert!(matches!(
                list.add(public(&a), name, 1),
                Err(ContactsError::AlreadyPresent)
            ));
        }
        for result in [
            list.add(public(&kp()), "bOB", 1),
            list.rename(&a.peer_id(), "bOB"),
        ] {
            match result {
                Err(ContactsError::NameTaken { existing }) => assert_eq!(existing, b.peer_id()),
                other => panic!("expected NameTaken, got {other:?}"),
            }
        }
        assert!(matches!(
            list.rename(&unknown, ""),
            Err(ContactsError::InvalidName(_))
        ));
        assert!(matches!(
            list.rename(&unknown, "Bob"),
            Err(ContactsError::NotFound)
        ));
        assert!(matches!(list.remove(&unknown), Err(ContactsError::NotFound)));

        list.rename(&a.peer_id(), "Straße").unwrap();
        assert!(matches!(
            list.add(public(&kp()), "STRASSE", 1),
            Err(ContactsError::NameTaken { .. })
        ));
    }

    #[test]
    fn rename_keeps_the_rest_of_the_contact() {
        let (mut list, _, b) = two();
        let id = b.peer_id();
        let before = list.get(&id).unwrap().revocation.as_ref().unwrap().to_bytes();
        list.rename(&id, "BOB").unwrap();
        let c = list.get(&id).unwrap();
        assert_eq!(c.name, "BOB");
        assert_eq!(c.verified_at, 20);
        assert_eq!(c.revocation.as_ref().unwrap().to_bytes(), before);
    }

    #[test]
    fn a_full_list_refuses_more_and_round_trips() {
        let roots: Vec<Keypair> = (0..MAX_CONTACTS).map(|_| kp()).collect();
        let mut list = ContactList::default();
        for (i, k) in roots.iter().enumerate() {
            list.add(public(k), &format!("contact {i}"), i as u64).unwrap();
        }
        let extra = kp();
        assert!(matches!(
            list.add(public(&extra), "extra", 1),
            Err(ContactsError::Full)
        ));
        assert!(matches!(
            list.add(public(&extra), "contact 0", 1),
            Err(ContactsError::NameTaken { .. })
        ));
        assert_eq!(list.contacts().len(), 200);

        let back = ContactList::from_bytes(&list.to_bytes()).unwrap();
        assert_eq!(back.to_bytes(), list.to_bytes());
        assert_eq!(back.contacts().len(), 200);

        list.remove(&roots[0].peer_id()).unwrap();
        list.add(public(&extra), "extra", 1).unwrap();
    }

    // --- store ---------------------------------------------------------------

    #[test]
    fn contacts_round_trip_through_the_file() {
        let dir = TempDir::new("round-trip");
        let a = Keypair::generate(CryptoSuite::Hybrid).unwrap();
        let b = Keypair::generate(CryptoSuite::Hybrid).unwrap();
        let revoked = list_of(&b, 1);

        let mut s = dir.loaded();
        s.add(public(&a), "Alice", 10).unwrap();
        s.add(public(&b), "Bob", 20).unwrap();
        assert!(s.set_revocation(revoked.clone()).unwrap());

        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let meta = std::fs::metadata(dir.file(CONTACTS_FILE)).unwrap();
            assert_eq!(meta.permissions().mode() & 0o777, 0o600);
        }
        assert!(!dir.file("contacts.age.tmp").exists());

        let s = dir.loaded();
        let got = s.contacts().unwrap();
        assert_eq!(got.len(), 2);
        assert_eq!(got[0].root.peer_id(), a.peer_id());
        assert_eq!(got[0].name, "Alice");
        assert_eq!(got[0].verified_at, 10);
        assert!(got[0].revocation.is_none());
        assert_eq!(got[1].root.peer_id(), b.peer_id());
        assert_eq!(got[1].name, "Bob");
        assert_eq!(got[1].verified_at, 20);
        assert_eq!(
            got[1].revocation.as_ref().map(|l| l.to_bytes()),
            Some(revoked.to_bytes())
        );
    }

    #[test]
    fn a_missing_file_or_directory_is_an_empty_list() {
        let dir = TempDir::new("missing");
        let s = dir.loaded();
        assert!(s.contacts().unwrap().is_empty());
        assert!(!dir.0.exists());

        std::fs::create_dir_all(&dir.0).unwrap();
        let s = dir.loaded();
        assert!(s.contacts().unwrap().is_empty());
        assert_eq!(std::fs::read_dir(&dir.0).unwrap().count(), 0);
    }

    /// Every operation that needs a list is refused.
    fn assert_not_loaded(s: &mut ContactStore) {
        let k = kp();
        assert!(matches!(s.contacts(), Err(ContactsError::NotLoaded)));
        assert!(matches!(
            s.add(public(&k), "a", 1),
            Err(ContactsError::NotLoaded)
        ));
        assert!(matches!(
            s.rename(&k.peer_id(), "a"),
            Err(ContactsError::NotLoaded)
        ));
        assert!(matches!(
            s.remove(&k.peer_id()),
            Err(ContactsError::NotLoaded)
        ));
        assert!(matches!(
            s.set_revocation(list_of(&k, 1)),
            Err(ContactsError::NotLoaded)
        ));
    }

    #[test]
    fn a_failed_load_leaves_the_file_alone() {
        let dir = TempDir::new("failed-load");
        let path = dir.file(CONTACTS_FILE);
        dir.loaded().add(public(&kp()), "Alice", 1).unwrap();
        let good = std::fs::read(&path).unwrap();

        let cases = [
            ("another passphrase", good.clone()),
            (PASS, b"not an age file".to_vec()),
            (PASS, encrypt(PASS, b"not a contact list").unwrap()),
        ];
        for (passphrase, bytes) in cases {
            std::fs::write(&path, &bytes).unwrap();
            let mut s = dir.store(passphrase);
            assert!(matches!(s.load(), Err(ContactsError::Store(_))));
            assert_not_loaded(&mut s);
            assert_eq!(std::fs::read(&path).unwrap(), bytes);
        }

        std::fs::write(&path, &good).unwrap();
        assert_eq!(dir.loaded().contacts().unwrap().len(), 1);
    }

    #[test]
    fn a_store_that_never_loaded_refuses_and_touches_nothing() {
        let dir = TempDir::new("never-loaded");
        let mut s = dir.store(PASS);
        assert_not_loaded(&mut s);
        assert!(matches!(
            s.start_new(1),
            Err(ContactsError::NothingToSetAside)
        ));
        assert!(!dir.0.exists());
    }

    #[test]
    fn a_path_that_cannot_be_read_is_an_error() {
        // A directory where the file belongs.
        let dir = TempDir::new("file-is-dir");
        std::fs::create_dir_all(dir.file(CONTACTS_FILE)).unwrap();
        let mut s = dir.store(PASS);
        assert!(matches!(s.load(), Err(ContactsError::Store(_))));
        assert!(matches!(s.start_new(5), Err(ContactsError::Store(_))));
        assert!(!dir.file("contacts.age.unreadable-5").exists());
        assert!(dir.file(CONTACTS_FILE).is_dir());
        assert_not_loaded(&mut s);

        // A file where the directory belongs: not the same as "not found".
        let dir = TempDir::new("dir-is-file");
        std::fs::write(&dir.0, b"x").unwrap();
        assert!(matches!(
            dir.store(PASS).load(),
            Err(ContactsError::Store(_))
        ));
        std::fs::remove_file(&dir.0).unwrap();
    }

    #[test]
    fn a_failed_write_changes_nothing() {
        let dir = TempDir::new("failed-write");
        let (a, b) = (kp(), kp());
        let mut s = dir.loaded();
        s.add(public(&a), "Alice", 1).unwrap();
        let before = std::fs::read(dir.file(CONTACTS_FILE)).unwrap();
        std::fs::create_dir(dir.file("contacts.age.tmp")).unwrap();

        assert!(matches!(
            s.add(public(&b), "Bob", 2),
            Err(ContactsError::Store(_))
        ));
        assert!(matches!(
            s.rename(&a.peer_id(), "Carol"),
            Err(ContactsError::Store(_))
        ));
        assert!(matches!(
            s.remove(&a.peer_id()),
            Err(ContactsError::Store(_))
        ));
        assert!(matches!(
            s.set_revocation(list_of(&a, 1)),
            Err(ContactsError::Store(_))
        ));

        let got = s.contacts().unwrap();
        assert_eq!(got.len(), 1);
        assert_eq!(got[0].name, "Alice");
        assert!(got[0].revocation.is_none());
        assert_eq!(std::fs::read(dir.file(CONTACTS_FILE)).unwrap(), before);

        std::fs::remove_dir(dir.file("contacts.age.tmp")).unwrap();
        s.add(public(&b), "Bob", 2).unwrap();
        assert_eq!(dir.loaded().contacts().unwrap().len(), 2);
    }

    #[test]
    fn only_verified_newer_revocation_lists_are_stored() {
        let dir = TempDir::new("revocation");
        let a = kp();
        let mut s = dir.loaded();
        s.add(public(&a), "Alice", 1).unwrap();
        assert!(!s.set_revocation(forged(&list_of(&a, 9), a.public())).unwrap());
        assert!(s.set_revocation(list_of(&a, 2)).unwrap());
        assert!(s.set_revocation(list_of(&a, 3)).unwrap());

        let before = std::fs::read(dir.file(CONTACTS_FILE)).unwrap();
        for list in [
            list_of(&a, 3),
            list_of(&a, 2),
            list_of(&kp(), 9),
            forged(&list_of(&a, 9), a.public()),
        ] {
            assert!(!s.set_revocation(list).unwrap());
        }
        assert_eq!(std::fs::read(dir.file(CONTACTS_FILE)).unwrap(), before);
        let stored = s.contacts().unwrap()[0].revocation.as_ref().unwrap();
        assert_eq!(stored.to_bytes(), list_of(&a, 3).to_bytes());

        s.remove(&a.peer_id()).unwrap();
        assert!(dir.file(CONTACTS_FILE).exists());
        assert!(dir.loaded().contacts().unwrap().is_empty());
    }

    #[test]
    fn start_new_sets_the_file_aside() {
        let dir = TempDir::new("start-new");
        std::fs::create_dir_all(&dir.0).unwrap();
        let path = dir.file(CONTACTS_FILE);
        std::fs::write(&path, b"damaged").unwrap();
        let mut s = dir.store(PASS);
        assert!(s.load().is_err());

        s.start_new(42).unwrap();
        let aside = dir.file("contacts.age.unreadable-42");
        assert_eq!(std::fs::read(&aside).unwrap(), b"damaged");
        assert!(!path.exists());
        assert!(s.contacts().unwrap().is_empty());
        assert!(matches!(
            s.start_new(43),
            Err(ContactsError::NothingToSetAside)
        ));

        s.add(public(&kp()), "Alice", 1).unwrap();
        assert_eq!(dir.loaded().contacts().unwrap().len(), 1);
        assert_eq!(std::fs::read(&aside).unwrap(), b"damaged");
    }

    #[test]
    fn start_new_never_overwrites() {
        let dir = TempDir::new("start-new-taken");
        std::fs::create_dir_all(&dir.0).unwrap();
        let path = dir.file(CONTACTS_FILE);
        let taken = dir.file("contacts.age.unreadable-42");
        std::fs::write(&path, b"damaged").unwrap();
        std::fs::write(&taken, b"earlier").unwrap();
        let mut s = dir.store(PASS);
        assert!(s.load().is_err());

        assert!(matches!(s.start_new(42), Err(ContactsError::Store(_))));
        assert_eq!(std::fs::read(&path).unwrap(), b"damaged");
        assert_eq!(std::fs::read(&taken).unwrap(), b"earlier");
        assert_not_loaded(&mut s);

        s.start_new(43).unwrap();
        assert_eq!(
            std::fs::read(dir.file("contacts.age.unreadable-43")).unwrap(),
            b"damaged"
        );
    }

    #[test]
    fn start_new_with_the_file_gone_leaves_nothing_behind() {
        let dir = TempDir::new("start-new-gone");
        std::fs::create_dir_all(&dir.0).unwrap();
        std::fs::write(dir.file(CONTACTS_FILE), b"damaged").unwrap();
        let mut s = dir.store(PASS);
        assert!(s.load().is_err());
        std::fs::remove_file(dir.file(CONTACTS_FILE)).unwrap();

        assert!(matches!(s.start_new(42), Err(ContactsError::Store(_))));
        assert_eq!(std::fs::read_dir(&dir.0).unwrap().count(), 0);
        assert_not_loaded(&mut s);
    }

    #[test]
    fn a_blank_passphrase_is_refused() {
        for blank in ["", " \t\n"] {
            assert!(matches!(
                ContactStore::new("unused", blank),
                Err(ContactsError::Store(_))
            ));
        }
    }
}
