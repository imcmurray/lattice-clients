# The slow first LAN connection (issue 25)

Read against Lattice `6c9451f` (the commit the release workflows pin) and iroh
1.5.0. Reproduced with two isolated nodes and with the app on an Android 14
emulator. The original phone log had rolled over, so what happened that day is
partly inferred.

## What was observed

A Linux desktop dialed the ticket of an Android phone on the same LAN. The relays
in use were far away. One dial ended in `negotiation timed out after 15s`, the
next three in `connect timed out after 15s`. A later retry connected.

## Short answer

- The three connect timeouts mean that the phone answered on **no** path, neither
  LAN nor relay. A slow relay or a blocked LAN path does not give this pattern.
- Two faults in the app produce it. Both were seen on an emulator:
  1. **A ticket shared while offline cannot be dialed.** "Go online to share a
     ticket" makes a valid ticket but does not start accepting connections.
  2. **Android can freeze the app while it is online.** The foreground service
     stopped each time the app left the screen, because of the plugin's
     `stopWithTask` option (`flutter_foreground_task` 9.2.2). It also started
     only after the user answered the battery question. On the emulator Android
     froze the app about 25 s after it was left, also with the question answered.
     An earlier version of this note named only the battery question.
- **Not determined:** which of the two happened that day, and what stopped the
  first negotiation. Fault 1 alone cannot explain the first error, because the
  phone did accept that connection. Fault 2 gives the whole pattern, but the
  phone's keyboard was in use in the app shortly after the first dial, which
  speaks against a freeze at that moment.

## The three questions

### 1. Does a dial wait for the relay before trying the direct addresses?

**No.** `IrohTransport::bind` does not wait for a relay. `connect_ticket` hands
all addresses to iroh, which sends the first QUIC packets to every known address
at once, relay and LAN (`handle_msg_send_datagram` in `remote_state.rs`).

Only making a ticket waits for a relay (`ticket_addr` awaits `online()`). A ticket
does carry the LAN addresses; this was checked on Android too, where the system
denies some of the interface queries.

### 2. Does the 15 s connect bound cut off a path that is still being found?

**Not in these conditions.** With a relay 250 ms away and the LAN blocked, the
first dial connected in 1.3 s and finished negotiating in about 3 s. Hole punching
starts after the connection exists, so the connect bound does not cover it.

### 3. Does a retry reuse a stale connection or path?

**No.** iroh keeps the known addresses, but clears the selected path when the last
connection to that peer closes. The next dial tries every address again.

## Why a connection can be up and negotiation still time out

Once the LAN path is selected, the relay path is only a backup. iroh gives up a
silent path after 15 s (`PATH_MAX_IDLE_TIMEOUT`). `NEGOTIATION_TIMEOUT` is also
15 s, so negotiation ends just before iroh would switch to the relay. The next
dial then succeeds over the relay.

## Reproduction

Two nodes with the dial and accept steps of Lattice, in separate network
namespaces, with a private relay 250 ms away and a dialer firewall that lets only
replies in. One run each.

| Case | Result |
|---|---|
| Everything works | negotiated in 0.1 s, direct |
| LAN blocked from the start | negotiated in 3.3 s, relay |
| LAN path dies after the connect | negotiation timeout, then the second dial works over the relay |
| Listener has a ticket but does not accept | connect timeouts until it accepts, then connects |
| Listener process frozen for 85 s after the connect | negotiation timeout, three connect timeouts, then connects |

The last case is the reported pattern.

## Also found

- iroh cannot see network changes on Android by itself. The app has to report them
  with `Endpoint::network_change`, and neither Lattice nor this app does. A phone
  that changes networks while online can keep old addresses. Not tested, and not
  shown to be part of this issue.

## What to do next

- Done: go online when a ticket is shared.
- Done: start the foreground service before asking the battery question, and keep
  it running when the app leaves the screen.
- A ticket stops working when the app that made it restarts, because the network
  key is new at each start. Not shown to be part of this issue.
- Consider reporting Android network changes to iroh; this needs a small addition
  in Lattice.
- If the pattern returns, save the phone's log, including the events buffer
  (`am_freeze`), before it rolls over.
