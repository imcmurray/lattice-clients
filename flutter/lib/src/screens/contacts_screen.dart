import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../peer_text.dart';
import '../rust/api/node.dart';
import '../state/contacts_controller.dart';
import '../theme.dart';
import '../widgets/contact_dialogs.dart';
import '../widgets/contacts_notice.dart';
import '../widgets/ui.dart';

/// Lists the verified contacts, with renaming and removal.
class ContactsScreen extends ConsumerWidget {
  const ContactsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contactsProvider);
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Not an AppBar: its title is cut off instead of wrapping.
                  Row(
                    children: [
                      const BackButton(),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('Contacts', style: Theme.of(context).textTheme.titleLarge),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(kContactsHelp, style: TextStyle(color: Lx.muted, height: 1.4)),
                  const SizedBox(height: 16),
                  if (state.error != null)
                    const ContactsNotice()
                  else if (state.contacts.isEmpty) ...const [
                    Text('No verified contacts yet'),
                    SizedBox(height: 8),
                    Text(
                      'To add someone, connect to them, compare the safety number on '
                      'their card in person or by phone, then choose "Mark as verified".',
                      style: TextStyle(color: Lx.muted, height: 1.4),
                    ),
                  ] else
                    for (final contact in state.contacts) ...[
                      _ContactPanel(contact: contact),
                      const SizedBox(height: 12),
                    ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ContactPanel extends StatelessWidget {
  const _ContactPanel({required this.contact});
  final ContactInfo contact;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(contact.name, style: Theme.of(context).textTheme.titleMedium),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.verified_rounded,
                  size: 18, color: Lx.teal, semanticLabel: 'Verified'),
            ],
          ),
          const SizedBox(height: 6),
          Text(contact.fingerprint, style: mono(color: Lx.violet)),
          const SizedBox(height: 6),
          Text(
            'Verified on ${verifiedDate(contact.verifiedAt.toInt())}',
            style: const TextStyle(color: Lx.muted),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => showRenameContactDialog(context, contact),
                child: Text('Rename', semanticsLabel: 'Rename ${contact.name}'),
              ),
              OutlinedButton(
                onPressed: () => showRemoveContactDialog(context, contact),
                child: Text('Remove', semanticsLabel: 'Remove ${contact.name}'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
