import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../peer_text.dart';
import '../rust/api/node.dart';
import '../state/contacts_controller.dart';
import '../state/dashboard_controller.dart';
import '../theme.dart';
import 'ui.dart';

/// Save [peer]'s root as a contact, after comparing the safety number. The
/// root and number are the ones shown when the dialog was opened.
Future<void> showMarkVerifiedDialog(BuildContext context, {required PeerTrust peer}) =>
    showDialog<void>(
      context: context,
      builder: (_) =>
          _VerifyDialog(rootIdHex: peer.rootIdHex, safetyNumber: peer.safetyNumber),
    );

Future<void> showRenameContactDialog(BuildContext context, ContactInfo contact) =>
    showDialog<void>(context: context, builder: (_) => _RenameDialog(contact: contact));

Future<void> showRemoveContactDialog(BuildContext context, ContactInfo contact) =>
    showDialog<void>(context: context, builder: (_) => _RemoveDialog(contact: contact));

Future<void> showStartNewContactsDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _StartNewDialog());

/// The state of a dialog that makes one node call: while it runs, the dialog
/// cannot be dismissed; success closes it and an error stays in it.
mixin _NodeCall<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool _busy = false;
  Object? _error;

  Future<void> _run(Future<void> Function(ContactsController contacts) call) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await call(ref.read(contactsProvider.notifier));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e;
        });
      }
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _clearError() => setState(() => _error = null);

  Widget _frame({
    required String title,
    required List<Widget> children,
    required String actionLabel,
    required VoidCallback? onAction,
  }) =>
      PopScope(
        canPop: !_busy,
        child: LxDialog(
          title: title,
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: _busy ? null : onAction,
              child: Text(actionLabel),
            ),
          ],
          children: [
            ...children,
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              _ErrorText(error),
            ],
          ],
        ),
      );
}

/// A refused or failed operation; a taken name shows both fingerprints.
class _ErrorText extends StatelessWidget {
  const _ErrorText(this.error);
  final Object error;

  @override
  Widget build(BuildContext context) {
    final error = this.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(contactErrorText(error), style: const TextStyle(color: Lx.danger)),
        if (error is ContactError_NameTaken) ...[
          const SizedBox(height: 8),
          const Text('The contact with this name', style: TextStyle(color: Lx.muted)),
          Text(error.existingFingerprint, style: mono(color: Lx.violet)),
          const SizedBox(height: 8),
          const Text('The one you are naming', style: TextStyle(color: Lx.muted)),
          Text(error.newFingerprint, style: mono(color: Lx.violet)),
        ],
      ],
    );
  }
}

/// A captioned field for a contact's name: one logical line that wraps.
class _NameField extends StatelessWidget {
  const _NameField({
    required this.controller,
    required this.readOnly,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool readOnly;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Name for this contact', style: TextStyle(color: Lx.muted)),
          const SizedBox(height: 6),
          TextField(
            controller: controller,
            readOnly: readOnly,
            maxLines: null,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.done,
            inputFormatters: [
              FilteringTextInputFormatter.deny(RegExp('[\r\n\u0085\u2028\u2029]')),
            ],
            onChanged: onChanged,
            decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
          ),
        ],
      ),
    );
  }
}

class _VerifyDialog extends ConsumerStatefulWidget {
  const _VerifyDialog({required this.rootIdHex, required this.safetyNumber});
  final String rootIdHex;
  final String safetyNumber;

  @override
  ConsumerState<_VerifyDialog> createState() => _VerifyDialogState();
}

class _VerifyDialogState extends ConsumerState<_VerifyDialog> with _NodeCall {
  final _name = TextEditingController();
  bool _match = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim();
    return _frame(
      title: 'Verify this peer',
      children: [
        Text(widget.safetyNumber, style: mono(size: 14)),
        const SizedBox(height: 12),
        const Text('Compare this number with the other person, in person or by phone. '
            'Every digit must be the same.'),
        const SizedBox(height: 14),
        _NameField(controller: _name, readOnly: _busy, onChanged: (_) => _clearError()),
        const SizedBox(height: 8),
        CheckboxListTile(
          value: _match,
          enabled: !_busy,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          title: const Text('The numbers match'),
          onChanged: (v) => setState(() => _match = v ?? false),
        ),
      ],
      actionLabel: 'Save as verified',
      onAction: _match && name.isNotEmpty
          ? () => _run((contacts) => contacts.markVerified(widget.rootIdHex, name))
          : null,
    );
  }
}

class _RenameDialog extends ConsumerStatefulWidget {
  const _RenameDialog({required this.contact});
  final ContactInfo contact;

  @override
  ConsumerState<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends ConsumerState<_RenameDialog> with _NodeCall {
  late final _name = TextEditingController(text: widget.contact.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim();
    return _frame(
      title: 'Rename contact',
      children: [
        _NameField(controller: _name, readOnly: _busy, onChanged: (_) => _clearError()),
      ],
      actionLabel: 'Rename',
      onAction: name.isNotEmpty
          ? () => _run((contacts) => contacts.rename(widget.contact.rootIdHex, name))
          : null,
    );
  }
}

class _RemoveDialog extends ConsumerStatefulWidget {
  const _RemoveDialog({required this.contact});
  final ContactInfo contact;

  @override
  ConsumerState<_RemoveDialog> createState() => _RemoveDialogState();
}

class _RemoveDialogState extends ConsumerState<_RemoveDialog> with _NodeCall {
  @override
  Widget build(BuildContext context) {
    return _frame(
      title: 'Remove contact?',
      children: [
        Text('${widget.contact.name} will show as unverified until you compare the '
            'safety number and verify them again.'),
      ],
      actionLabel: 'Remove',
      onAction: () => _run((contacts) => contacts.remove(widget.contact.rootIdHex)),
    );
  }
}

class _StartNewDialog extends ConsumerStatefulWidget {
  const _StartNewDialog();

  @override
  ConsumerState<_StartNewDialog> createState() => _StartNewDialogState();
}

class _StartNewDialogState extends ConsumerState<_StartNewDialog> with _NodeCall {
  @override
  Widget build(BuildContext context) {
    return _frame(
      title: 'Start a new list?',
      children: const [
        Text('The old file is kept, but the app will no longer use it. '
            'The new list starts empty.'),
      ],
      actionLabel: 'Start new list',
      onAction: () => _run((contacts) => contacts.startNew()),
    );
  }
}
