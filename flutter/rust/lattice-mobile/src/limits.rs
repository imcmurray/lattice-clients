//! Limits on how long an incoming session may stay quiet or stall, and the
//! frame reader that applies them.

use std::sync::Mutex;
use std::time::Duration;

use tokio::io::{AsyncRead, AsyncReadExt};
use tokio::time::{timeout, timeout_at, Instant};

use crate::wire::lock;
use crate::MAX_FRAME_BYTES;

/// Longest quiet time on an incoming session. Messages are typed by people and
/// the app sends nothing in between, so long quiet spells are normal; an app
/// that is still there dials again and resumes by itself.
pub(crate) const IDLE_LIMIT: Duration = Duration::from_secs(30 * 60);
/// Longest gap between two pieces of one message. A message is at most 64 KiB
/// and is written in one go, so a gap inside it comes only from the network,
/// and 30 s leaves room for loss or a change of network.
pub(crate) const STALL_LIMIT: Duration = Duration::from_secs(30);

/// When a session last carried a message, in either direction.
pub(crate) struct Activity(Mutex<Instant>);

impl Activity {
    pub(crate) fn new() -> Self {
        Self(Mutex::new(Instant::now()))
    }

    pub(crate) fn touch(&self) {
        *lock(&self.0) = Instant::now();
    }

    fn idle_deadline(&self) -> Instant {
        *lock(&self.0) + IDLE_LIMIT
    }
}

/// Why no further frame was read.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Ended {
    Idle,
    Stalled,
    /// End of stream, read error, or a length over the frame cap.
    Closed,
}

/// Read one frame in the transport's format: a 4-byte big-endian length, then
/// the body.
/// Logs once at info level before returning `Idle` or `Stalled`.
pub(crate) async fn read_frame_within_limits<R>(
    r: &mut R,
    activity: &Activity,
) -> std::result::Result<Vec<u8>, Ended>
where
    R: AsyncRead + Unpin,
{
    let mut prefix = [0u8; 4];
    // Between frames only the idle limit applies.
    let started = loop {
        let deadline = activity.idle_deadline();
        match timeout_at(deadline, r.read(&mut prefix)).await {
            Ok(Ok(0)) | Ok(Err(_)) => return Err(Ended::Closed),
            Ok(Ok(n)) => break n,
            // An outgoing message may have moved the deadline meanwhile.
            Err(_) if activity.idle_deadline() > deadline => {}
            Err(_) => {
                log::info!(
                    "incoming connection closed: idle for {}s",
                    IDLE_LIMIT.as_secs()
                );
                return Err(Ended::Idle);
            }
        }
    };
    fill(r, &mut prefix[started..]).await?;
    let len = u32::from_be_bytes(prefix) as usize;
    if len > MAX_FRAME_BYTES {
        return Err(Ended::Closed);
    }
    let mut body = vec![0u8; len];
    fill(r, &mut body).await?;
    activity.touch();
    Ok(body)
}

/// Fill `buf` with the rest of a frame that has started to arrive. Every read
/// that yields bytes restarts the stall time.
async fn fill<R>(r: &mut R, buf: &mut [u8]) -> std::result::Result<(), Ended>
where
    R: AsyncRead + Unpin,
{
    let mut filled = 0;
    while filled < buf.len() {
        match timeout(STALL_LIMIT, r.read(&mut buf[filled..])).await {
            Ok(Ok(0)) | Ok(Err(_)) => return Err(Ended::Closed),
            Ok(Ok(n)) => filled += n,
            Err(_) => {
                log::info!(
                    "incoming connection closed: no progress within a message for {}s",
                    STALL_LIMIT.as_secs()
                );
                return Err(Ended::Stalled);
            }
        }
    }
    Ok(())
}

/// Captures this crate's log lines, per test thread.
#[cfg(test)]
pub(crate) mod test_log {
    use std::cell::RefCell;
    use std::sync::Once;

    thread_local! {
        static LINES: RefCell<Vec<String>> = const { RefCell::new(Vec::new()) };
    }

    struct Capture;

    impl log::Log for Capture {
        fn enabled(&self, _: &log::Metadata<'_>) -> bool {
            true
        }

        fn log(&self, record: &log::Record<'_>) {
            if record.target().starts_with("lattice_mobile") {
                let line = format!("{} {}", record.level(), record.args());
                LINES.with(|lines| lines.borrow_mut().push(line));
            }
        }

        fn flush(&self) {}
    }

    /// Install the logger if needed and forget this thread's earlier lines.
    pub(crate) fn capture() {
        static INSTALL: Once = Once::new();
        INSTALL.call_once(|| {
            log::set_logger(&Capture).expect("no other logger in tests");
            log::set_max_level(log::LevelFilter::Debug);
        });
        LINES.with(|lines| lines.borrow_mut().clear());
    }

    /// This thread's lines, each as `LEVEL text`.
    pub(crate) fn lines() -> Vec<String> {
        LINES.with(|lines| lines.borrow().clone())
    }
}

#[cfg(test)]
mod tests {
    use super::test_log::{capture, lines};
    use super::*;
    use std::pin::Pin;
    use std::task::{Context, Poll};
    use tokio::io::{duplex, AsyncWriteExt, ReadBuf};
    use tokio::time::sleep;

    const STEP: Duration = Duration::from_secs(1);
    const ROOM: usize = 2 * MAX_FRAME_BYTES;
    const IDLE_LINE: &str = "INFO incoming connection closed: idle for 1800s";
    const STALL_LINE: &str =
        "INFO incoming connection closed: no progress within a message for 30s";

    fn prefix(len: usize) -> [u8; 4] {
        (len as u32).to_be_bytes()
    }

    fn frame(body: &[u8]) -> Vec<u8> {
        [&prefix(body.len())[..], body].concat()
    }

    /// `waited` is `limit`, give or take the timer's rounding.
    fn assert_took(waited: Duration, limit: Duration) {
        assert!(waited >= limit && waited < limit + STEP, "{waited:?}");
    }

    #[tokio::test(start_paused = true)]
    async fn idle_connection_is_closed() {
        capture();
        let (_tx, mut rx) = duplex(ROOM);
        let activity = Activity::new();
        let start = Instant::now();
        let read = read_frame_within_limits(&mut rx, &activity);
        tokio::pin!(read);

        assert!(timeout(IDLE_LIMIT - STEP, &mut read).await.is_err());
        assert!(lines().is_empty());
        assert_eq!(read.await, Err(Ended::Idle));
        assert_took(start.elapsed(), IDLE_LIMIT);
        assert_eq!(lines(), [IDLE_LINE]);
    }

    /// Send `first`, then `last` just inside the stall time, then nothing.
    async fn assert_stalls(first: &[u8], last: &[u8]) {
        capture();
        let (mut tx, mut rx) = duplex(ROOM);
        let activity = Activity::new();
        let read = read_frame_within_limits(&mut rx, &activity);
        tokio::pin!(read);

        tx.write_all(first).await.unwrap();
        assert!(timeout(STALL_LIMIT - STEP, &mut read).await.is_err());
        tx.write_all(last).await.unwrap();
        let from = Instant::now();
        assert!(timeout(STALL_LIMIT - STEP, &mut read).await.is_err());
        assert!(lines().is_empty());
        assert_eq!(read.await, Err(Ended::Stalled));
        assert_took(from.elapsed(), STALL_LIMIT);
        assert_eq!(lines(), [STALL_LINE]);
    }

    #[tokio::test(start_paused = true)]
    async fn stalled_half_message_is_closed() {
        let sent = frame(&[7; 100]);
        assert_stalls(&sent[..29], &sent[29..54]).await;
    }

    #[tokio::test(start_paused = true)]
    async fn stalled_length_prefix_is_closed() {
        let sent = prefix(100);
        assert_stalls(&sent[..1], &sent[1..3]).await;
    }

    #[tokio::test(start_paused = true)]
    async fn slow_steady_transfer_survives() {
        capture();
        let (mut tx, mut rx) = duplex(ROOM);
        let activity = Activity::new();
        let body: Vec<u8> = (0..100).collect();
        let sent = frame(&body);
        let start = Instant::now();

        let send = async {
            for byte in sent {
                sleep(STALL_LIMIT - STEP).await;
                tx.write_all(&[byte]).await.unwrap();
            }
        };
        let (got, ()) = tokio::join!(read_frame_within_limits(&mut rx, &activity), send);

        assert_eq!(got, Ok(body));
        assert!(start.elapsed() > IDLE_LIMIT);
        assert!(lines().is_empty());
    }

    #[tokio::test(start_paused = true)]
    async fn normal_call_survives() {
        capture();
        let (mut tx, mut rx) = duplex(ROOM);
        let activity = Activity::new();
        let bodies: [&[u8]; 3] = [b"one", b"two", b"three"];
        let start = Instant::now();

        let send = async {
            for body in bodies {
                sleep(IDLE_LIMIT - STEP).await;
                tx.write_all(&frame(body)).await.unwrap();
            }
        };
        let receive = async {
            for body in bodies {
                let got = read_frame_within_limits(&mut rx, &activity).await;
                assert_eq!(got, Ok(body.to_vec()));
            }
        };
        tokio::join!(send, receive);

        assert!(start.elapsed() > IDLE_LIMIT);
        assert!(lines().is_empty());
    }

    #[tokio::test(start_paused = true)]
    async fn touch_moves_the_idle_deadline() {
        capture();
        let (_tx, mut rx) = duplex(ROOM);
        let activity = Activity::new();
        let read = read_frame_within_limits(&mut rx, &activity);
        tokio::pin!(read);

        assert!(timeout(IDLE_LIMIT / 2, &mut read).await.is_err());
        activity.touch();
        let from = Instant::now();
        // This runs past the original deadline.
        assert!(timeout(IDLE_LIMIT - STEP, &mut read).await.is_err());
        assert!(lines().is_empty());
        assert_eq!(read.await, Err(Ended::Idle));
        assert_took(from.elapsed(), IDLE_LIMIT);
        assert_eq!(lines(), [IDLE_LINE]);
    }

    #[tokio::test(start_paused = true)]
    async fn back_to_back_frames_stay_separate() {
        let (mut tx, mut rx) = duplex(ROOM);
        let activity = Activity::new();
        let sent = [frame(b"first"), frame(b"second")].concat();
        tx.write_all(&sent).await.unwrap();

        let first = read_frame_within_limits(&mut rx, &activity).await;
        assert_eq!(first, Ok(b"first".to_vec()));
        let second = read_frame_within_limits(&mut rx, &activity).await;
        assert_eq!(second, Ok(b"second".to_vec()));
    }

    /// What reading `sent` gives, with the stream then ended or left open.
    async fn read_of(sent: &[u8], end: bool) -> std::result::Result<Vec<u8>, Ended> {
        let (mut tx, mut rx) = duplex(ROOM);
        tx.write_all(sent).await.unwrap();
        let _open = (!end).then_some(tx);
        read_frame_within_limits(&mut rx, &Activity::new()).await
    }

    #[tokio::test(start_paused = true)]
    async fn end_of_stream_and_oversized_length_are_closed() {
        capture();
        let start = Instant::now();
        let whole = frame(b"body");
        for sent in [&whole[..0], &whole[..2], &whole[..6]] {
            assert_eq!(read_of(sent, true).await, Err(Ended::Closed));
        }
        let over = prefix(MAX_FRAME_BYTES + 1);
        assert_eq!(read_of(&over, false).await, Err(Ended::Closed));
        assert!(start.elapsed() < STEP, "closed without waiting");
        assert!(lines().is_empty());
    }

    /// A stream whose every read fails.
    struct Failing;

    impl AsyncRead for Failing {
        fn poll_read(
            self: Pin<&mut Self>,
            _: &mut Context<'_>,
            _: &mut ReadBuf<'_>,
        ) -> Poll<std::io::Result<()>> {
            Poll::Ready(Err(std::io::ErrorKind::ConnectionReset.into()))
        }
    }

    #[tokio::test(start_paused = true)]
    async fn read_error_is_closed_without_a_line() {
        capture();
        let got = read_frame_within_limits(&mut Failing, &Activity::new()).await;
        assert_eq!(got, Err(Ended::Closed));
        assert!(lines().is_empty());
    }

    #[tokio::test(start_paused = true)]
    async fn waiting_data_wins_over_an_expired_deadline() {
        capture();
        let (mut tx, mut rx) = duplex(ROOM);
        let activity = Activity::new();
        tx.write_all(&frame(b"")).await.unwrap();
        tokio::time::advance(IDLE_LIMIT * 2).await;
        let got = read_frame_within_limits(&mut rx, &activity).await;
        assert_eq!(got, Ok(Vec::new()));
        assert!(lines().is_empty());
    }

    #[tokio::test(start_paused = true)]
    async fn lengths_at_the_cap_and_zero_are_accepted() {
        let body = vec![3; MAX_FRAME_BYTES];
        assert_eq!(read_of(&frame(&body), false).await, Ok(body));
        assert_eq!(read_of(&frame(b""), false).await, Ok(Vec::new()));
    }
}
