import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/activity_log.dart';
import '../../models/user_model.dart';
import '../../providers/app_provider.dart';
import '../../services/security_service.dart';
import '../../widgets/header_background.dart';
import '../../widgets/refresh_widgets.dart';
import 'admin_user_detail_page.dart';
import 'admin_widgets.dart';
import '../../utils/friendly_error.dart';

/// Admin security center:
/// * security problem reports from users (PIT item 18)
/// * failed sign-in attempts and suspended accounts (items 11, 12, 20)
/// * data backup and restore (items 16, 17)
class AdminSecurityPage extends StatelessWidget {
  const AdminSecurityPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: const HeaderAppBar(
          title: Text('Security & backup'),
          actions: [RefreshButton()],
          bottom: TabBar(
            tabs: [
              Tab(text: 'Reports'),
              Tab(text: 'Activity'),
              Tab(text: 'Backup'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [_IncidentsTab(), _SuspiciousTab(), _BackupTab()],
        ),
      ),
    );
  }
}

class _IncidentsTab extends StatelessWidget {
  const _IncidentsTab();

  Future<void> _resolve(BuildContext context, SecurityIncident r) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Mark as resolved'),
        content: TextField(
          controller: note,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Action taken (shown to the user)',
            hintText: 'e.g. Account suspended and password reset advised.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Resolve'),
          ),
        ],
      ),
    );
    final text = note.text;
    note.dispose();
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final app = context.read<AppProvider>();
    final error = await SecurityService.resolveIncident(r.id, text);
    if (error == null) {
      app.recordSecurityEvent(
        'resolved a security report from @${r.reporterUsername}',
      );
    }
    messenger.showSnackBar(
      SnackBar(content: Text(error ?? 'Report marked as resolved.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<SecurityIncident>>(
      stream: SecurityService.watchIncidents(admin: true),
      builder: (context, snap) {
        if (snap.hasError) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Could not load security reports. Make sure the latest '
                'Firestore rules are deployed.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = snap.data!;
        if (list.isEmpty) {
          return const Center(child: Text('No security reports.'));
        }
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: list.length,
          itemBuilder: (context, i) {
            final r = list[i];
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          r.isOpen ? Icons.warning_amber : Icons.check_circle,
                          color: r.isOpen ? Colors.orange : Colors.green,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            r.category,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        Text(timeAgo(r.createdAt)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text('From ${r.reporterName} (@${r.reporterUsername})'),
                    const SizedBox(height: 4),
                    Text(r.details),
                    if (!r.isOpen && r.adminNote.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Action taken: ${r.adminNote}',
                        style: const TextStyle(fontStyle: FontStyle.italic),
                      ),
                    ],
                    if (r.isOpen)
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonal(
                          onPressed: () => _resolve(context, r),
                          child: const Text('Mark resolved'),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _SuspiciousTab extends StatelessWidget {
  const _SuspiciousTab();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final failed = app.logs
        .where((l) => l.type == LogType.failedLogin)
        .take(50)
        .toList();
    final suspended = app.memberUsers
        .where((u) => u.status == AccountStatus.suspended)
        .toList();
    return AppRefresh(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Failed sign-in attempts',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            'Accounts are locked on a device for '
            '${SecurityService.lockDuration.inMinutes} minutes after '
            '${SecurityService.maxFailedAttempts} wrong passwords. Many '
            'failed attempts on one account can mean someone is guessing '
            'the password. Consider suspending it.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          if (failed.isEmpty)
            const Card(
              child: ListTile(title: Text('No failed sign-ins recorded.')),
            ),
          for (final l in failed)
            Card(
              child: ListTile(
                leading: const Icon(Icons.gpp_maybe, color: Colors.orange),
                title: Text(l.message),
                subtitle: Text(timeAgo(l.time)),
              ),
            ),
          const SizedBox(height: 16),
          Text(
            'Suspended accounts (${suspended.length})',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          if (suspended.isEmpty)
            const Card(child: ListTile(title: Text('No suspended accounts.'))),
          for (final u in suspended)
            Card(
              child: ListTile(
                leading: const Icon(Icons.block, color: Colors.red),
                title: Text(u.fullName),
                subtitle: Text('@${u.username} • ${u.role.label}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AdminUserDetailPage(user: u),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BackupTab extends StatefulWidget {
  const _BackupTab();

  @override
  State<_BackupTab> createState() => _BackupTabState();
}

class _BackupTabState extends State<_BackupTab> {
  bool _busy = false;
  String? _status;

  Future<void> _backup() async {
    final app = context.read<AppProvider>();
    setState(() {
      _busy = true;
      _status = 'Creating backup…';
    });
    try {
      final (bytes, summary) = await SecurityService.createBackup();
      final now = DateTime.now();
      final name =
          'recyconnect-backup-${now.year}-${now.month.toString().padLeft(2, '0')}'
          '-${now.day.toString().padLeft(2, '0')}.json';
      final saved = await FilePicker.platform.saveFile(
        dialogTitle: 'Save backup',
        fileName: name,
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: bytes,
      );
      app.recordSecurityEvent('downloaded a data backup ($summary)');
      setState(
        () => _status = saved == null && !kIsWeb
            ? 'Backup cancelled.'
            : 'Backup saved: $name\n$summary\n'
                  'Keep this file private: it contains personal data and '
                  'ID documents.',
      );
    } catch (error) {
      debugPrint('Backup failed: $error');
      setState(() => _status = 'Backup failed: ${friendlyError(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final app = context.read<AppProvider>();
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
      withData: true,
    );
    final bytes = picked?.files.single.bytes;
    if (bytes == null || !mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore from backup?'),
        content: Text(
          'Records in "${picked!.files.single.name}" will be written back. '
          'Records that were deleted come back, and changed records return '
          'to their backed-up values. Activity logs are not changed.\n\n'
          'Login accounts (email and password) are not part of the backup. '
          'A restored user whose login was deleted must register again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() {
      _busy = true;
      _status = 'Restoring…';
    });
    try {
      final summary = await SecurityService.restoreBackup(bytes);
      app.recordSecurityEvent('restored data from a backup: $summary');
      setState(() => _status = summary);
    } catch (error) {
      debugPrint('Restore failed: $error');
      setState(() => _status = 'Restore failed: ${friendlyError(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Data backup',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Downloads users, posts, offers, collections, ratings, '
                  'reports, settings and activity logs as one file. '
                  'Make a backup at least once a week and keep it in a safe '
                  'place (it contains personal information).',
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _backup,
                  icon: const Icon(Icons.download),
                  label: const Text('Download backup'),
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Restore',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Use this if data was lost or damaged. Choose a backup file '
                  'made with "Download backup".',
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _restore,
                  icon: const Icon(Icons.restore),
                  label: const Text('Restore from file'),
                ),
              ],
            ),
          ),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_status != null)
          Padding(padding: const EdgeInsets.all(8), child: Text(_status!)),
      ],
    );
  }
}
