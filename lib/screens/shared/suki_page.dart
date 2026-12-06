import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/recyclable_post.dart';
import '../../models/user_model.dart';
import '../../providers/app_provider.dart';
import '../../providers/post_store.dart';
import '../../theme/app_theme.dart';
import '../../utils/launch_helper.dart';
import '../../widgets/header_background.dart';
import 'direct_chat_page.dart';
import 'user_menu.dart';

/// Regular ("suki") contacts. Works for households, collectors and junk shops.
class SukiPage extends StatelessWidget {
  const SukiPage({super.key});

  Future<void> _notify(BuildContext context, SukiContact c) async {
    final user = context.read<AppProvider>().currentUser;
    if (user == null) return;
    final isProvider =
        user.role == UserRole.collector || user.role == UserRole.junkShop;
    final msg = isProvider
        ? '${user.fullName} will be collecting recyclables in your area soon. '
              'Post yours on RecyConnect!'
        : '${user.fullName} has recyclables ready for pickup.';
    if (c.linkedUsername == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${c.name} has no linked RecyConnect account. Call or text them instead.',
          ),
        ),
      );
      return;
    }
    try {
      await context.read<PostStore>().notifySuki(c, msg);
    } catch (error) {
      debugPrint('Suki notification failed: $error');
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not notify this contact.')),
      );
      return;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Notification sent to ${c.name}.')));
  }

  void _openAdd(BuildContext context, String owner) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddSukiSheet(owner: owner),
    );
  }

  /// Saves someone from your pickup history as a suki, linked to their
  /// account so they can get in-app notifications.
  void _saveFromHistory(BuildContext context, String owner, AppUser other) {
    final store = context.read<PostStore>();
    final already = store
        .sukiFor(owner)
        .any((c) => c.linkedUsername == other.username);
    if (already) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('@${other.username} is already your suki.')),
      );
      return;
    }
    store.addSuki(
      owner: owner,
      name: '@${other.username}',
      phone: '',
      linkedUsername: other.username,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('@${other.username} was added to your suki.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<PostStore>();
    final app = context.watch<AppProvider>();
    final owner = app.currentUser?.username ?? '';
    final list = store.sukiFor(owner);
    final partners = store.pickupPartners();
    final savedUsernames = {
      for (final c in list)
        if (c.linkedUsername != null) c.linkedUsername!,
    };
    final isProvider =
        app.currentUser?.role == UserRole.collector ||
        app.currentUser?.role == UserRole.junkShop;

    return Scaffold(
      appBar: const HeaderAppBar(title: Text('Regular Contacts (Suki)')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _openAdd(context, owner),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
        children: [
          // People you already finished a pickup with, added automatically.
          Text(
            isProvider
                ? 'Households you collected from'
                : 'Who collected from you',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'Added automatically after a finished pickup.',
            style: TextStyle(color: AppTheme.muted(context), fontSize: 12),
          ),
          const SizedBox(height: 8),
          if (partners.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No finished pickups yet. After a collection is marked '
                  'Collected or Sold, the other person appears here.',
                  style: TextStyle(color: AppTheme.muted(context)),
                ),
              ),
            )
          else
            for (final partner in partners)
              Builder(
                builder: (context) {
                  final other = app.userByUid(partner.uid);
                  final saved =
                      other != null && savedUsernames.contains(other.username);
                  final date = partner.last;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      leading: TappableUserAvatar(user: other),
                      title: Text(
                        other == null
                            ? 'RecyConnect user'
                            : '@${other.username}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${partner.pickups} finished pickup'
                        '${partner.pickups == 1 ? '' : 's'} • last '
                        '${date.month}/${date.day}/${date.year}',
                        style: TextStyle(color: AppTheme.muted(context)),
                      ),
                      trailing: other == null
                          ? null
                          : saved
                          ? const Tooltip(
                              message: 'Saved as suki',
                              child: Icon(Icons.favorite, color: Colors.pink),
                            )
                          : IconButton(
                              tooltip: 'Save as suki',
                              icon: const Icon(Icons.favorite_border),
                              onPressed: () =>
                                  _saveFromHistory(context, owner, other),
                            ),
                      onTap: other == null
                          ? null
                          : () => showUserMenu(context, other),
                    ),
                  );
                },
              ),
          const SizedBox(height: 16),
          const Text(
            'Saved contacts',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (list.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(
                      Icons.favorite_border_rounded,
                      color: AppTheme.brand(context),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Save your suki so you can notify them when materials '
                        'or pickups are available.',
                        style: TextStyle(color: AppTheme.muted(context)),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final c in list)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading:
                      c.linkedUsername != null &&
                          app.userByUsername(c.linkedUsername!) != null
                      ? TappableUserAvatar(
                          user: app.userByUsername(c.linkedUsername!),
                        )
                      : CircleAvatar(
                          backgroundColor: AppTheme.softGreen(context),
                          child: Text(
                            c.name.isEmpty ? '?' : c.name[0].toUpperCase(),
                            style: TextStyle(color: AppTheme.brand(context)),
                          ),
                        ),
                  title: Text(
                    c.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    [
                      if (c.phone.isNotEmpty) c.phone,
                      if (c.address.isNotEmpty) c.address,
                      if (c.phone.isEmpty && c.address.isEmpty)
                        'RecyConnect account',
                    ].join('  •  '),
                    style: TextStyle(color: AppTheme.muted(context)),
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'notify') _notify(context, c);
                      if (v == 'call') callPhone(context, c.phone);
                      if (v == 'message' && c.linkedUsername != null) {
                        final linked = app.userByUsername(c.linkedUsername!);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => DirectChatPage(
                              otherUsername: c.linkedUsername!,
                              otherName: linked == null
                                  ? c.name
                                  : '@${linked.username}',
                            ),
                          ),
                        );
                      }
                      if (v == 'remove') {
                        store.removeSuki(c);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('${c.name} was removed.')),
                        );
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'notify',
                        child: Text('Send notification'),
                      ),
                      if (c.phone.isNotEmpty)
                        const PopupMenuItem(value: 'call', child: Text('Call')),
                      if (c.linkedUsername != null)
                        const PopupMenuItem(
                          value: 'message',
                          child: Text('Message'),
                        ),
                      const PopupMenuItem(
                        value: 'remove',
                        child: Text('Remove'),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _AddSukiSheet extends StatefulWidget {
  const _AddSukiSheet({required this.owner});
  final String owner;

  @override
  State<_AddSukiSheet> createState() => _AddSukiSheetState();
}

class _AddSukiSheetState extends State<_AddSukiSheet> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _linked = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _linked.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    context.read<PostStore>().addSuki(
      owner: widget.owner,
      name: _name.text.trim(),
      phone: _phone.text.trim(),
      address: _address.text.trim(),
      linkedUsername: _linked.text,
    );
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(
      SnackBar(content: Text('${_name.text.trim()} was added to your suki.')),
    );
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Add regular contact',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(
                  hintText: 'Name',
                  prefixIcon: Icon(Icons.person_outline),
                ),
                validator: _required,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  hintText: 'Phone number',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
                validator: _required,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _address,
                decoration: const InputDecoration(
                  hintText: 'Address / barangay (optional)',
                  prefixIcon: Icon(Icons.location_on_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _linked,
                decoration: const InputDecoration(
                  hintText: 'RecyConnect username (optional)',
                  helperText: 'Lets them receive in-app notifications.',
                  prefixIcon: Icon(Icons.alternate_email),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _save,
                  child: const Text('Save contact'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
