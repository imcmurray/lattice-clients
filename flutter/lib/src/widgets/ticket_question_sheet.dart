import 'package:flutter/material.dart';

import '../peer_text.dart';
import '../rust/api/node.dart';
import '../state/dashboard_controller.dart';
import '../theme.dart';

/// Asks who gave the user the ticket. True only for "Someone new"; false for
/// every other way of closing the sheet.
Future<bool> showTicketQuestionSheet(BuildContext context, TicketQuestion question) async {
  final someoneNew = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // The handle still drags the sheet down when the content scrolls.
    showDragHandle: true,
    backgroundColor: Lx.raised,
    builder: (_) => _TicketQuestionSheet(question),
  );
  return someoneNew ?? false;
}

class _TicketQuestionSheet extends StatefulWidget {
  const _TicketQuestionSheet(this.question);
  final TicketQuestion question;

  @override
  State<_TicketQuestionSheet> createState() => _TicketQuestionSheetState();
}

class _TicketQuestionSheetState extends State<_TicketQuestionSheet> {
  /// The contact the user chose; null while the question is shown.
  ContactInfo? _chosen;

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    return SafeArea(
      top: false,
      // Keyed by step, so that the second one starts at the top.
      child: _Scrolling(
        key: ValueKey(chosen == null),
        children: chosen == null ? _ask(context) : _refuse(context, chosen),
      ),
    );
  }

  List<Widget> _ask(BuildContext context) => [
        const Text(kTicketQuestion),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text(kSomeoneNew, textAlign: TextAlign.center),
        ),
        const SizedBox(height: 16),
        const Text('Your verified contacts', style: TextStyle(color: Lx.muted)),
        for (final c in widget.question.contacts) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => setState(() => _chosen = c),
            child: Text(c.name, textAlign: TextAlign.center),
          ),
        ],
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
      ];

  List<Widget> _refuse(BuildContext context, ContactInfo contact) => [
        Text(otherKeyText(contact.name), style: const TextStyle(color: Lx.danger)),
        const SizedBox(height: 16),
        const Text('The key you verified', style: TextStyle(color: Lx.muted)),
        Text(contact.fingerprint, style: mono(color: Lx.violet)),
        const SizedBox(height: 12),
        const Text('The key in this ticket', style: TextStyle(color: Lx.muted)),
        Text(widget.question.fingerprint, style: mono(color: Lx.violet)),
        const SizedBox(height: 16),
        const Text(kOtherKeyHelp),
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Close'),
        ),
      ];
}

/// A scroll view as tall as its content, up to the height of the sheet, with a
/// scrollbar thumb that shows when there is more.
class _Scrolling extends StatefulWidget {
  const _Scrolling({super.key, required this.children});
  final List<Widget> children;

  @override
  State<_Scrolling> createState() => _ScrollingState();
}

class _ScrollingState extends State<_Scrolling> {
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
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: widget.children,
        ),
      ),
    );
  }
}
