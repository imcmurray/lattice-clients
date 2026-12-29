# The slow first LAN connection (issue 25)

## What was observed

As reported in issue 25, for the first connection between a Linux desktop and an
Android phone on the same LAN:

- It failed four times before it worked: one
  `negotiation timed out after 15s`, then three `connect timed out after 15s`.
- The relays in use were far away.
- The phone sent to the desktop's LAN address only after the failures.

Which device dialed is not recorded. No logs or captures were examined for this
note.

## What was read

Only this repository. The Lattice checkout (the `lattice-transport` crate, with
`connect_ticket`, `bind` and `ticket_addr`) and the iroh 1.5.0 sources could not
be read, so **no Lattice commit was read**. The release workflows pin Lattice
`6c9451f86297a98ea45314577d21c0ec9101b237`; a local build uses whatever the
sibling checkout holds.

## How a dial works

File names below are under `flutter/rust/lattice-mobile/src/`.

1. `DashboardController._dial` (`flutter/lib/src/state/dashboard_controller.dart`)
   calls `startListening` if the node is not listening, then `connect`.
2. `LatticeNode::connect` (`lib.rs`) parses the ticket and starts `dial_loop`.
3. `dial_once` calls `ensure_online`, then `connect_ticket` in Lattice.
4. Once the transport has connected, `dial_once` negotiates through
   `negotiate_dial_within_tracked` (`wire.rs`), bounded by
   `NEGOTIATION_TIMEOUT` (15 s).
5. After a failure, `dial_loop` waits 1, 2, 4 … 30 s and dials again, without end.

So "connect timed out" and "negotiation timed out" are failures at different
stages. The negotiation bound starts only after a connection exists.

## Questions

### 1. Does a dial wait for the relay before trying the ticket's direct addresses?

**Not determined.** `dial_once` (`lib.rs`) first awaits `ensure_online`, which
holds the transport lock while `IrohTransport::bind()` runs. `start_listening`
and `dial_once` share that one bind. If `bind()` waits for a relay, the dial
waits too, outside any 15 s bound. Whether it does, and in what order
`connect_ticket` tries the relay and the direct addresses, is decided in Lattice
and iroh.

### 2. Does the 15 s connect bound cut off a path that is still being found?

**Not determined.** The connect bound is not set in this repository. The only
15 s bound on the dial here is `NEGOTIATION_TIMEOUT` (`wire.rs`), which does not
cover `connect_ticket`. What the connect bound covers, and what happens to a path
search when it expires, needs `connect_ticket` in Lattice and iroh.

### 3. Does a retry reuse a stale connection or path?

**Not determined** for paths; **no** for connections and sessions.

- Shown by the code: each retry calls `connect_ticket` again (`dial_once`), and a
  failed connection is dropped. `kept` is filled only after a session ended, so a
  first connection has nothing to resume.
- Also shown: `ensure_online` caches the transport, so all retries share one
  endpoint and one ticket string (`dial_loop`).
- Open: whether iroh keeps path state in that endpoint between attempts.

A ticket holds the addresses known when it was made (`my_ticket` and
`start_listening` in `lib.rs`), and retries do not fetch a new one. Whether those
addresses were complete here is not known.

## Conclusion

The cause is **not determined**.

One inference, with limited weight: the first attempt reached negotiation, so the
transport connected that time. That suggests the devices were not completely
unreachable from each other. It does not show which path was used, or why
negotiation or the later connects ran out of time.

## What was changed

**Dial behaviour was not changed.** A change needs one cause shown by the code, a
small fix in this repository and a test that fails without it. None of these is
met. No timeout, backoff, transport or ticket handling differs, and raising a
timeout on suspicion would not be a fix.

The console changed: dials that time out now show as one line,
`Still looking for a route, try N`, and `dial_failed` logs the error text and
backoff at info level. The connect timeout is recognised by the wording quoted in
the issue (`CONNECT_TIMEOUT_ERR` in `wire.rs`), which was not checked against
Lattice. If the wording or error type differs, those failures stay red errors.

## What to do next

- Read `connect_ticket`, `bind` and `ticket_addr` in Lattice, then iroh 1.5.0, to
  answer the three questions.
- Reproduce with debug logging for iroh on both devices. Collect the time `bind`
  returns, the addresses in the ticket, the paths tried and when each became
  usable, and the listener's console and log lines for the same attempts. Remove
  addresses, tickets and keys before sharing them.
- Compare a ticket shared right after going online with one shared a little
  later.
