import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/contacts_controller.dart';
import '../theme.dart';
import 'contact_dialogs.dart';
import 'ui.dart';

/// Says why the contacts could not be loaded and offers to start a new list.
/// Empty when they are loaded.
class ContactsNotice extends ConsumerWidget {
  const ContactsNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = ref.watch(contactsProvider.select((s) => s.error));
    if (error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Contacts could not be loaded',
              style: TextStyle(color: Lx.amber, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(error),
            const SizedBox(height: 6),
            const Text('Everyone shows as unverified until this is solved.'),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => showStartNewContactsDialog(context),
              child: const Text('Start a new list'),
            ),
          ],
        ),
      ),
    );
  }
}
