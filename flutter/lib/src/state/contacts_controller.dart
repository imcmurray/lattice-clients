import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../peer_text.dart';
import '../rust/api/node.dart';
import 'app_controller.dart';

/// The verified contacts, or why they could not be loaded.
class ContactsState {
  const ContactsState({this.contacts = const <ContactInfo>[], this.error});
  final List<ContactInfo> contacts;

  /// Why the contacts could not be loaded; null when they are loaded.
  final String? error;
}

final contactsProvider =
    NotifierProvider<ContactsController, ContactsState>(ContactsController.new);

/// Reads and changes the node's contacts. The changing methods re-read the
/// list afterwards and let the node's exception reach the caller.
class ContactsController extends Notifier<ContactsState> {
  Node? _node;

  @override
  ContactsState build() {
    final stage = ref.watch(appControllerProvider);
    if (stage is! StageUnlocked) {
      _node = null;
      return const ContactsState();
    }
    _node = stage.node;
    return _read(stage.node);
  }

  Future<void> markVerified(String rootIdHex, String name) =>
      _change((node) => node.markVerified(rootIdHex: rootIdHex, name: name));

  Future<void> rename(String rootIdHex, String name) =>
      _change((node) => node.renameContact(rootIdHex: rootIdHex, name: name));

  Future<void> remove(String rootIdHex) =>
      _change((node) => node.removeContact(rootIdHex: rootIdHex));

  Future<void> startNew() => _change((node) => node.startNewContacts());

  Future<void> _change(Future<void> Function(Node node) change) async {
    final node = _node;
    if (node == null) throw const ContactError.notLoaded();
    await change(node);
    if (!ref.mounted || !identical(node, _node)) return;
    state = _read(node);
  }

  static ContactsState _read(Node node) {
    try {
      final error = node.contactsError();
      if (error != null) return ContactsState(error: error);
      return ContactsState(contacts: node.contacts());
    } catch (e) {
      return ContactsState(error: contactErrorText(e));
    }
  }
}
