import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/app_provider.dart';
import '../../services/security_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/header_background.dart';

/// Privacy notice shown at registration and on the Privacy & Security page
/// (PIT security item 19).
class PrivacyNoticeText extends StatelessWidget {
  const PrivacyNoticeText({super.key});

  static const sections = <(String, String)>[
    (
      'What we collect',
      'Your name, username, email, phone number, address, pickup location, '
          'valid ID (front and back) and, for junk shops, a business permit. '
          'We also keep your posts, offers, messages, ratings and reports.',
    ),
    (
      'Why we collect it',
      'To verify that every account belongs to a real person or business, to '
          'match households with collectors and junk shops, and to keep the '
          'community safe.',
    ),
    (
      'Who can see it',
      'Your ID documents are seen only by the administrator. Your exact '
          'address and phone number are shown only to the collector or junk '
          'shop whose offer you accepted. Other users see only an approximate '
          'area.',
    ),
    (
      'How it is protected',
      'Data is stored in Google Firebase and sent over encrypted connections '
          '(HTTPS). Access is limited by account role. Sign-ins and important '
          'changes are recorded in an activity log that only the administrator '
          'can read.',
    ),
    (
      'Your rights',
      'Under the Data Privacy Act of 2012 (RA 10173) you may view and update '
          'your information in Edit profile, and ask the administrator to '
          'correct or delete your account.',
    ),
    (
      'Your responsibilities',
      'Keep your password private and do not share your account. Use a '
          'password you do not use elsewhere. Log out on shared devices. Do '
          'not share other users\' personal information outside the app. '
          'Report anything suspicious using "Report a security problem".',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (title, body) in sections) ...[
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 2),
          Text(body),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// Opens the privacy notice in a dialog (used by the registration form).
Future<void> showPrivacyNotice(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Privacy Notice'),
      content: const SingleChildScrollView(child: PrivacyNoticeText()),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

Future<void> showChangePasswordDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (_) => const _ChangePasswordDialog(),
    );

/// "Report a problem" (scam, hacked account, exposed information, bug).
Future<void> showReportProblemDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (_) => const _IncidentDialog(),
    );

/// Card for the profile tabs that opens the Privacy & Security page.
class PrivacySecurityTile extends StatelessWidget {
  const PrivacySecurityTile({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(Icons.shield_outlined, color: AppTheme.brand(context)),
        title: const Text('Privacy & security'),
        subtitle: Text(
          'Change password, privacy notice, report a security problem',
          style: TextStyle(color: AppTheme.muted(context)),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const PrivacySecurityPage()),
        ),
      ),
    );
  }
}

class PrivacySecurityPage extends StatelessWidget {
  const PrivacySecurityPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const HeaderAppBar(title: Text('Privacy & security')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: Icon(Icons.lock_reset, color: AppTheme.brand(context)),
              title: const Text('Change password'),
              subtitle: const Text('Requires your current password'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => const _ChangePasswordDialog(),
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: Icon(
                Icons.report_gmailerrorred,
                color: Colors.red.shade400,
              ),
              title: const Text('Report a problem'),
              subtitle: const Text(
                'Someone used your account, a scam, or exposed information',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => const _IncidentDialog(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const _MyIncidents(),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Privacy Notice',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const PrivacyNoticeText(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MyIncidents extends StatelessWidget {
  const _MyIncidents();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<SecurityIncident>>(
      stream: SecurityService.watchIncidents(admin: false),
      builder: (context, snap) {
        final list = snap.data ?? const <SecurityIncident>[];
        if (list.isEmpty) return const SizedBox.shrink();
        return Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  'My security reports',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              for (final r in list)
                ListTile(
                  dense: true,
                  leading: Icon(
                    r.isOpen ? Icons.hourglass_top : Icons.check_circle,
                    color: r.isOpen ? Colors.orange : Colors.green,
                  ),
                  title: Text(r.category),
                  subtitle: Text(
                    r.isOpen
                        ? 'Waiting for the administrator'
                        : 'Resolved${r.adminNote.isEmpty ? '' : ': ${r.adminNote}'}',
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_new.text != _confirm.text) {
      setState(() => _error = 'The new passwords do not match.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await SecurityService.changePassword(
      currentPassword: _current.text,
      newPassword: _new.text,
    );
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    context.read<AppProvider>().recordSecurityEvent('changed their password');
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Password changed successfully.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label) => InputDecoration(
      labelText: label,
      suffixIcon: IconButton(
        icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
        onPressed: () => setState(() => _show = !_show),
      ),
    );
    return AlertDialog(
      title: const Text('Change password'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _current,
              obscureText: !_show,
              decoration: deco('Current password'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _new,
              obscureText: !_show,
              decoration: deco('New password'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _confirm,
              obscureText: !_show,
              decoration: deco('Confirm new password'),
            ),
            const SizedBox(height: 8),
            const Text(
              'At least 8 characters with letters and numbers.',
              style: TextStyle(fontSize: 12),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}

class _IncidentDialog extends StatefulWidget {
  const _IncidentDialog();

  @override
  State<_IncidentDialog> createState() => _IncidentDialogState();
}

class _IncidentDialogState extends State<_IncidentDialog> {
  final _details = TextEditingController();
  String _category = SecurityService.incidentCategories.first;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final me = context.read<AppProvider>().currentUser;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await SecurityService.submitIncident(
      reporterName: me?.fullName ?? '',
      reporterUsername: me?.username ?? '',
      category: _category,
      details: _details.text,
    );
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Report sent to the administrator. If someone used your account, '
          'change your password now.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Report a security problem'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'What happened?'),
              items: [
                for (final c in SecurityService.incidentCategories)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => _category = v ?? _category),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _details,
              maxLines: 4,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'Details',
                hintText: 'When did it happen? What did you notice?',
              ),
            ),
            const Text(
              'Do not include your password.',
              style: TextStyle(fontSize: 12),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _send,
          child: const Text('Send report'),
        ),
      ],
    );
  }
}
