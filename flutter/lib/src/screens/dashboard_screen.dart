import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../peer_text.dart';
import '../state/contacts_controller.dart';
import '../state/dashboard_controller.dart';
import '../theme.dart';
import '../widgets/contact_dialogs.dart';
import '../widgets/contacts_notice.dart';
import '../widgets/lattice_mesh.dart';
import '../widgets/peer_trust_card.dart';
import '../widgets/ticket_question_sheet.dart';
import '../widgets/ui.dart';
import 'contacts_screen.dart';
import 'scan_screen.dart';

/// Opens the QR scanner; completes with the ticket, or null.
final scanTicketProvider = Provider<Future<String?> Function(BuildContext context)>(
    (_) => (context) => Navigator.of(context).push<String>(
          MaterialPageRoute(builder: (_) => const ScanScreen()),
        ));

/// Labels up to this long fit beside the message field.
const _shortLabelLength = 16;

/// Whether the send bar, [width] wide inside its panel, is too narrow to put the
/// recipient beside the message field.
bool _sendBarNarrow(double width, double textScale) => width < 300 * textScale;

/// How much the user has enlarged text.
double _textScale(BuildContext context) => MediaQuery.textScalerOf(context).scale(14) / 14;

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key, required this.identity});

  bool get _scanSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  final dynamic identity; // IdentitySummary

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(dashboardProvider);
    final ctrl = ref.read(dashboardProvider.notifier);
    final peerId = identity.peerIdHex as String;
    final fingerprint = identity.fingerprint as String;
    final contacts = ref.watch(contactsProvider);
    final labels = {
      for (final p in state.peers) p: peerLabel(p, state.trust[p]?.trust),
    };
    final textScale = _textScale(context);
    // A long name makes the send bar taller.
    final longLabel = labels.values.any((l) => l.length > _shortLabelLength);

    return Scaffold(
      body: LatticeMesh(
        active: state.listening,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Too low for the three parts: the page scrolls as a whole.
                    // Both cases build the same widget tree, so that fields keep
                    // their focus when the keyboard changes the height.
                    // A stacked send bar is taller, and leaves less for the console.
                    // 30: the padding and border of the send bar's panel.
                    final narrow = _sendBarNarrow(constraints.maxWidth - 30, textScale);
                    final minHeight =
                        longLabel ? (narrow ? 680 : 600) : (narrow ? 560 : 520);
                    final compact = constraints.maxHeight < minHeight * textScale;
                    return SingleChildScrollView(
                      child: SizedBox(
                        height: compact ? null : constraints.maxHeight,
                        child: Column(
                          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Identity, connect and per-peer trust: scrolls (with a
                            // visible scrollbar) when it doesn't fit, so the console
                            // and send bar always keep their space.
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                  maxHeight: compact
                                      ? double.infinity
                                      : constraints.maxHeight * 0.55),
                              child: _TopSection(
                                children: [
                                  const ContactsNotice(),
                                  _IdentityHeader(
                                    fingerprint: fingerprint,
                                    peerId: peerId,
                                    listening: state.listening,
                                    onToggle: ctrl.toggleListen,
                                    onShowTicket: () =>
                                        _showTicket(context, ctrl, state.listening ? state.ticket : null),
                                    onShowContacts: () => Navigator.of(context).push<void>(
                                      MaterialPageRoute(
                                          builder: (_) => const ContactsScreen()),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  _ConnectBar(
                                    onConnect: (t) => _connect(context, ctrl, t),
                                    onScan: _scanSupported
                                        ? () async {
                                            final t =
                                                await ref.read(scanTicketProvider)(context);
                                            if (t != null && context.mounted) {
                                              await _connect(context, ctrl, t);
                                            }
                                          }
                                        : null,
                                  ),
                                  if (state.peers.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    _LinksBar(labels: labels, links: state.links),
                                  ],
                                  for (final p in state.peers)
                                    if (state.trust[p] case final trust?) ...[
                                      const SizedBox(height: 12),
                                      PeerTrustCard(
                                        peerIdHex: p,
                                        rootFingerprint: trust.rootFingerprint,
                                        safetyNumber: trust.safetyNumber,
                                        trust: trust.trust,
                                        hasContacts: contacts.contacts.isNotEmpty,
                                        onMarkVerified: contacts.error == null
                                            ? () => showMarkVerifiedDialog(context,
                                                peer: trust)
                                            : null,
                                      ),
                                    ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Flexible(
                              fit: compact ? FlexFit.loose : FlexFit.tight,
                              child: SizedBox(
                                height: compact ? 200 * textScale : null,
                                child: _Console(log: state.log, onClear: ctrl.clearLog),
                              ),
                            ),
                            if (state.peers.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              _SendBar(labels: labels, onSend: ctrl.send),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Dials [ticket], after asking about it if the controller says so.
  Future<void> _connect(
      BuildContext context, DashboardController ctrl, String ticket) async {
    final question = ctrl.connect(ticket);
    if (question == null) return;
    if (await showTicketQuestionSheet(context, question)) ctrl.dial(question);
  }

  Future<void> _showTicket(
      BuildContext context, DashboardController ctrl, String? current) async {
    final ticket = current ?? await ctrl.ticketForShare();
    if (ticket == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _TicketDialog(ticket: ticket),
    );
  }
}

/// The upper dashboard section: a vertical scroll view with an always-visible
/// scrollbar thumb (shown only when the content overflows).
class _TopSection extends StatefulWidget {
  const _TopSection({required this.children});
  final List<Widget> children;

  @override
  State<_TopSection> createState() => _TopSectionState();
}

class _TopSectionState extends State<_TopSection> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _scroll,
      thumbVisibility: true,
      child: SingleChildScrollView(
        controller: _scroll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: widget.children,
        ),
      ),
    );
  }
}

class _IdentityHeader extends StatelessWidget {
  const _IdentityHeader({
    required this.fingerprint,
    required this.peerId,
    required this.listening,
    required this.onToggle,
    required this.onShowTicket,
    required this.onShowContacts,
  });

  final String fingerprint;
  final String peerId;
  final bool listening;
  final VoidCallback onToggle;
  final VoidCallback onShowTicket;
  final VoidCallback onShowContacts;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset('assets/icon/mark.png', width: 22, height: 22),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text('Lattice Node',
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                  ],
                ),
                PowerToggle(on: listening, busy: false, onChanged: onToggle),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SectionLabel('Fingerprint', color: Lx.violet),
          const SizedBox(height: 6),
          // The full ROOT fingerprint (10 groups of 4 hex); wraps on narrow screens.
          Text(
            fingerprint,
            softWrap: true,
            style: mono(size: 18, color: Lx.text, weight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          const SectionLabel('PeerId'),
          CopyableValue(
            value: peerId,
            display: groupHex(peerId),
            style: mono(size: 12, color: Lx.muted),
            toast: 'PeerId copied',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: onShowTicket,
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: Text(listening ? 'Share connect ticket' : 'Go online to share a ticket'),
              ),
              OutlinedButton.icon(
                onPressed: onShowContacts,
                icon: const Icon(Icons.people_alt_rounded, size: 18),
                label: const Text('Contacts'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConnectBar extends StatefulWidget {
  const _ConnectBar({required this.onConnect, this.onScan});
  final void Function(String ticket) onConnect;
  final VoidCallback? onScan;
  @override
  State<_ConnectBar> createState() => _ConnectBarState();
}

class _ConnectBarState extends State<_ConnectBar> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) _ctrl.text = data!.text!.trim();
  }

  void _submit() {
    widget.onConnect(_ctrl.text);
    _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: _ctrl,
      style: mono(size: 12),
      onSubmitted: (_) => _submit(),
      decoration: const InputDecoration(
        isDense: true,
        border: InputBorder.none,
        // A widget, not hintText, which is cut off at one line.
        hint: Text('Paste a peer ticket to connect…', style: TextStyle(color: Lx.muted)),
      ),
    );
    final actions = [
      IconButton(
        tooltip: 'Paste',
        onPressed: _paste,
        icon: const Icon(Icons.content_paste_rounded, color: Lx.muted, size: 18),
      ),
      if (widget.onScan != null)
        IconButton(
          tooltip: 'Scan QR',
          onPressed: widget.onScan,
          icon: const Icon(Icons.qr_code_scanner_rounded, color: Lx.teal, size: 20),
        ),
      FilledButton(onPressed: _submit, child: const Text('Connect')),
    ];
    return Panel(
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(
        builder: (context, constraints) =>
            constraints.maxWidth < 300 * _textScale(context)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      field,
                      Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: actions,
                      ),
                    ],
                  )
                : Row(children: [Expanded(child: field), ...actions]),
      ),
    );
  }
}

/// Per-peer link health: a chip per connected peer showing direct-vs-relay
/// (teal vs amber) and the live RTT.
class _LinksBar extends StatelessWidget {
  const _LinksBar({required this.labels, required this.links});

  /// The label of each connected peer, by DEVICE PeerId hex.
  final Map<String, String> labels;
  final Map<String, PeerLink> links;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final e in labels.entries) _chip(e.value, links[e.key])],
      ),
    );
  }

  Widget _chip(String label, PeerLink? link) {
    final direct = link?.direct ?? false;
    final color = link == null ? Lx.muted : (direct ? Lx.teal : Lx.amber);
    final kind = link == null ? 'connecting' : (direct ? 'direct' : 'relay');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Lx.raisedHi,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Lx.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Wrap(
              spacing: 8,
              children: [
                Text(label, style: mono(size: 11, color: Lx.text)),
                Text(kind, style: mono(size: 11, color: color)),
                if (link?.rttMs != null)
                  Text('· ${link!.rttMs}ms', style: mono(size: 11, color: Lx.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Console extends StatelessWidget {
  const _Console({required this.log, required this.onClear});
  final List<LogLine> log;
  final VoidCallback onClear;

  String _ts(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  Widget _line(LogLine line, bool stacked) {
    final time = Text(_ts(line.at), style: mono(size: 11, color: Lx.muted));
    // Every line keeps this place, apart from the text a peer can choose.
    final mark = SizedBox(
      width: 14,
      child: line.verified
          ? const Icon(Icons.verified_rounded,
              size: 14, color: Lx.teal, semanticLabel: 'Verified')
          : null,
    );
    final text = Text(line.text, style: mono(size: 12.5, color: line.color));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(spacing: 8, children: [time, mark]),
                // Indented, so that line breaks in a message cannot pass for a
                // new entry.
                Padding(padding: const EdgeInsets.only(left: 16), child: text),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                time,
                const SizedBox(width: 8),
                mark,
                const SizedBox(width: 8),
                Expanded(child: text),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              const SectionLabel('Event console'),
              if (log.isNotEmpty)
                Semantics(
                  container: true,
                  button: true,
                  child: InkWell(
                    onTap: onClear,
                    child: Text('clear', style: mono(size: 11, color: Lx.muted)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          const Divider(color: Lx.line, height: 1),
          Expanded(
            child: log.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      child: Text('No activity yet — go online to start.',
                          style: mono(size: 12, color: Lx.muted)),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      // Narrow or large text: the text goes under the time.
                      final stacked = constraints.maxWidth < 260 * _textScale(context);
                      return ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.only(top: 10),
                        itemCount: log.length,
                        itemBuilder: (_, i) => _line(log[log.length - 1 - i], stacked),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _SendBar extends StatefulWidget {
  const _SendBar({required this.labels, required this.onSend});

  /// The label of each connected peer, by DEVICE PeerId hex.
  final Map<String, String> labels;
  final Future<void> Function(String peer, String body) onSend;
  @override
  State<_SendBar> createState() => _SendBarState();
}

class _SendBarState extends State<_SendBar> {
  final _ctrl = TextEditingController();
  String? _peer;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final peers = widget.labels.keys.toList();
    _peer ??= peers.first;
    if (!peers.contains(_peer)) _peer = peers.first;

    final recipient = DropdownButton<String>(
      value: _peer,
      isExpanded: true,
      itemHeight: null,
      dropdownColor: Lx.raisedHi,
      underline: const SizedBox.shrink(),
      style: mono(size: 12),
      items: [
        for (final p in peers)
          DropdownMenuItem(
            value: p,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(widget.labels[p]!),
            ),
          ),
      ],
      onChanged: (v) => setState(() => _peer = v),
    );
    final message = Row(
      children: [
        Expanded(
          child: TextField(
            controller: _ctrl,
            style: mono(size: 12),
            onSubmitted: (_) => _send(),
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hint: Text('Encrypted message…', style: TextStyle(color: Lx.muted)),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Send',
          onPressed: _send,
          icon: const Icon(Icons.send_rounded, color: Lx.teal, size: 20),
        ),
      ],
    );
    final longLabel = widget.labels.values.any((l) => l.length > _shortLabelLength);

    return Panel(
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = _textScale(context);
          return longLabel || _sendBarNarrow(constraints.maxWidth, scale)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [recipient, message],
                )
              : Row(
                  children: [
                    SizedBox(width: 140 * scale, child: recipient),
                    const SizedBox(width: 8),
                    Expanded(child: message),
                  ],
                );
        },
      ),
    );
  }

  void _send() {
    final peer = _peer;
    if (peer == null || _ctrl.text.trim().isEmpty) return;
    widget.onSend(peer, _ctrl.text.trim());
    _ctrl.clear();
  }
}

/// The connect ticket (v3) is compact — the iroh address plus our root and
/// device PeerIds — so it is shown as a QR code, with share / copy of the text.
class _TicketDialog extends ConsumerWidget {
  const _TicketDialog({required this.ticket});
  final String ticket;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Auto-dismiss once a peer connects — the ticket has done its job.
    ref.listen<int>(dashboardProvider.select((s) => s.peers.length), (prev, next) {
      if ((prev ?? 0) < next) {
        Navigator.of(context).maybePop();
      }
    });
    return Dialog(
      backgroundColor: Lx.raised,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionLabel('Connect ticket', color: Lx.teal),
              const SizedBox(height: 14),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: QrImageView(
                    data: ticket,
                    version: QrVersions.auto,
                    size: 220,
                    backgroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Scan this from the other device — or share / copy the text below.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Lx.muted, height: 1.4),
              ),
              const SizedBox(height: 12),
              Container(
                constraints: const BoxConstraints(maxHeight: 120),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Lx.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Lx.line),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(ticket, style: mono(size: 10, color: Lx.muted)),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () => SharePlus.instance.share(
                      ShareParams(text: ticket, subject: 'Lattice connect ticket'),
                    ),
                    icon: const Icon(Icons.ios_share_rounded, size: 16, color: Lx.teal),
                    label: Text('Share', style: mono(size: 12, color: Lx.teal)),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: ticket));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Ticket copied'), duration: Duration(seconds: 1)),
                      );
                    },
                    icon: const Icon(Icons.content_copy_rounded, size: 16, color: Lx.teal),
                    label: Text('Copy', style: mono(size: 12, color: Lx.teal)),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
