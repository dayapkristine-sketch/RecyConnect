import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/user_model.dart';
import '../../providers/app_provider.dart';
import '../../services/session_loader.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_info.dart';
import '../../widgets/profile_widgets.dart';
import '../../widgets/rating_widgets.dart';
import '../auth/logout_loading_page.dart';
import 'communication_page.dart';
import 'edit_profile_page.dart';
import 'my_feedback_page.dart';
import 'notifications_page.dart';
import 'privacy_security_page.dart';
import 'provider_profile_page.dart';
import 'suki_page.dart';

/// Facebook-style "Menu" tab shared by households, collectors and junk
/// shops: a profile card on top, shortcut tiles, then Settings & privacy,
/// Help & support, Report a problem, and Log out.
class AccountMenuTab extends StatelessWidget {
  const AccountMenuTab({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final me = app.currentUser;
    // The profile can still be loading (slow connection on phones).
    // Never show a blank page: offer reload and log out.
    if (me == null) return const _MenuLoading();
    final isProvider =
        me.role == UserRole.collector || me.role == UserRole.junkShop;

    void open(Widget page) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              'Menu',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
        ),
        // ----- profile card
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                InkWell(
                  onTap: () => open(PublicProfilePage(user: me)),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        UserAvatar(user: me, radius: 26),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      me.fullName,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (me.isVerified) ...[
                                    const SizedBox(width: 4),
                                    const VerifiedBadge(size: 18),
                                  ],
                                ],
                              ),
                              Text(
                                '@${me.username} • ${me.role.label}',
                                style: TextStyle(
                                  color: AppTheme.muted(context),
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'See your profile',
                                style: TextStyle(
                                  color: AppTheme.brand(context),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: RatingLine(
                          average: app.averageRating(me),
                          count: app.ratingCount(me),
                        ),
                      ),
                      Text(
                        me.isVerified ? 'Verified account' : 'Not verified',
                        style: TextStyle(
                          fontSize: 12,
                          color: me.isVerified
                              ? AppTheme.verifiedBlue
                              : AppTheme.muted(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // ----- shortcut tiles
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: _ShortcutGrid(
            children: [
              _Shortcut(
                icon: Icons.manage_accounts_outlined,
                color: const Color(0xFF235347),
                label: 'Edit profile',
                onTap: () => open(const EditProfilePage()),
              ),
              _Shortcut(
                icon: Icons.star_rounded,
                color: const Color(0xFFF5A623),
                label: 'Reviews & reports',
                onTap: () => open(const MyFeedbackPage()),
              ),
              _Shortcut(
                icon: Icons.chat_bubble_outline_rounded,
                color: const Color(0xFF2563EB),
                label: 'Messages',
                onTap: () => open(const CommunicationPage()),
              ),
              _Shortcut(
                icon: Icons.notifications_none_rounded,
                color: const Color(0xFFE11D48),
                label: 'Notifications',
                onTap: () => open(const NotificationsPage()),
              ),
              if (isProvider)
                _Shortcut(
                  icon: Icons.favorite_outline_rounded,
                  color: const Color(0xFF7C3AED),
                  label: 'Suki list',
                  onTap: () => open(const SukiPage()),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Divider(),
        _MenuRow(
          icon: Icons.settings_outlined,
          title: 'Settings & privacy',
          subtitle: 'Personal details, password, privacy, display',
          onTap: () => open(const SettingsPrivacyPage()),
        ),
        _MenuRow(
          icon: Icons.help_outline_rounded,
          title: 'Help & support',
          subtitle: 'How RecyConnect works, common questions',
          onTap: () => open(const HelpSupportPage()),
        ),
        _MenuRow(
          icon: Icons.report_gmailerrorred_outlined,
          title: 'Report a problem',
          subtitle: 'Something is not working, a scam, or a hacked account',
          onTap: () => showReportProblemDialog(context),
        ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: () => confirmLogout(context),
              icon: const Icon(Icons.logout),
              label: const Text('Log out'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 100),
            child: Text(
              'RecyConnect • $kAppBuildLabel',
              style: TextStyle(fontSize: 11, color: AppTheme.muted(context)),
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> confirmLogout(BuildContext context) async {
  final shouldLogout = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Log out?'),
      content: const Text(
        'You can sign back in to continue coordinating collections.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Log out'),
        ),
      ],
    ),
  );
  if (shouldLogout != true || !context.mounted) return;
  Navigator.pushAndRemoveUntil(
    context,
    MaterialPageRoute(builder: (_) => const LogoutLoadingPage()),
    (route) => false,
  );
}

class _MenuLoading extends StatefulWidget {
  const _MenuLoading();

  @override
  State<_MenuLoading> createState() => _MenuLoadingState();
}

class _MenuLoadingState extends State<_MenuLoading> {
  bool _busy = false;

  Future<void> _reload() async {
    setState(() => _busy = true);
    await SessionLoader.refresh(context);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 80, 24, 120),
      children: [
        const Icon(Icons.person_search_outlined, size: 56),
        const SizedBox(height: 12),
        const Text(
          'Loading your profile…',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          'If this takes long, check your internet connection and tap Reload.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.muted(context)),
        ),
        const SizedBox(height: 20),
        if (_busy)
          const Center(child: CircularProgressIndicator())
        else
          FilledButton.icon(
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
            label: const Text('Reload'),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => confirmLogout(context),
          icon: const Icon(Icons.logout),
          label: const Text('Log out'),
        ),
      ],
    );
  }
}

/// Two shortcut tiles per row. Plain rows instead of a GridView inside the
/// ListView, so the layout can never fail on small phones.
class _ShortcutGrid extends StatelessWidget {
  const _ShortcutGrid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 10));
      rows.add(
        Row(
          children: [
            Expanded(child: children[i]),
            const SizedBox(width: 10),
            Expanded(
              child: i + 1 < children.length
                  ? children[i + 1]
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }
    return Column(children: rows);
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: Row(
            children: [
              Icon(icon, color: color, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Icon(icon, color: Theme.of(context).colorScheme.onSurface),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

/// Settings & privacy: private personal details, password, privacy notice,
/// security reports and display mode.
class SettingsPrivacyPage extends StatelessWidget {
  const SettingsPrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final me = app.currentUser;
    String orDash(String? v) => (v == null || v.trim().isEmpty) ? '—' : v;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings & privacy')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const _SectionTitle('Personal details'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Only you and the administrator see these'),
                  subtitle: const Text(
                    'Other users see only your username, photo, role and '
                    'ratings.',
                  ),
                  trailing: TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const EditProfilePage(),
                      ),
                    ),
                    child: const Text('Edit'),
                  ),
                ),
                const Divider(height: 1),
                _detail(
                  Icons.person_outline,
                  'Full name',
                  orDash(me?.fullName),
                ),
                _detail(
                  Icons.alternate_email,
                  'Username',
                  orDash(me?.username),
                ),
                _detail(Icons.email_outlined, 'Email', orDash(me?.email)),
                _detail(Icons.phone_outlined, 'Phone', orDash(me?.phone)),
                _detail(
                  Icons.location_on_outlined,
                  'Address',
                  orDash(me?.address),
                ),
              ],
            ),
          ),
          const _SectionTitle('Security'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.password_rounded),
                  title: const Text('Change password'),
                  subtitle: const Text('Requires your current password'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showChangePasswordDialog(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.shield_outlined),
                  title: const Text('Privacy & security center'),
                  subtitle: const Text(
                    'Your security reports and the full privacy notice',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const PrivacySecurityPage(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('Privacy notice'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showPrivacyNotice(context),
                ),
              ],
            ),
          ),
          const _SectionTitle('Display'),
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.dark_mode_outlined),
              title: const Text('Dark mode'),
              value: app.isDarkMode,
              onChanged: (_) => app.toggleTheme(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detail(IconData icon, String label, String value) => ListTile(
    dense: true,
    leading: Icon(icon),
    title: Text(label),
    subtitle: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
    ),
  );
}

/// Help & support: short answers to common questions.
class HelpSupportPage extends StatelessWidget {
  const HelpSupportPage({super.key});

  static const _faq = [
    (
      'How does a pickup work?',
      'The household posts recyclables. Collectors and junk shops send price '
          'offers. The household accepts one offer, then they chat, and the '
          'collector marks it Collected or Sold when done.',
    ),
    (
      'Who can see my house location?',
      'Before an offer is accepted, others only see your barangay (for '
          'example "Villaflor, Oroquieta City"). Your exact pin and phone '
          'number are shown only to the collector or junk shop whose offer '
          'you accepted.',
    ),
    (
      'Can I bring my recyclables to a junk shop myself?',
      'Yes. Open the Collectors tab. Shops that pinned a drop-off point '
          'appear on the map. Tap a pin, then tap Go for directions.',
    ),
    (
      'When can I rate someone?',
      'Only after a finished pickup (Collected or Sold) between you. '
          'Households rate collectors and junk shops, and they can rate the '
          'household back.',
    ),
    (
      'What does the blue check mean?',
      'The account was verified by the administrator: the ID (and business '
          'permit for junk shops) was checked.',
    ),
    (
      'There is no internet where I collect. What can I do?',
      'Open the route to the pickup while you still have internet and tap '
          'the download button on the map. The map and route are kept on '
          'your phone.',
    ),
    (
      'Why do I need to turn on location?',
      'Location is used to pin pickups, show routes and find nearby shops. '
          'It is never shown to other users unless you accept their offer.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Help & support')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final (q, a) in _faq)
            Card(
              child: ExpansionTile(
                shape: const Border(),
                title: Text(
                  q,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [Text(a)],
              ),
            ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.report_gmailerrorred_outlined),
              title: const Text('Still need help?'),
              subtitle: const Text('Send a report to the administrator'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showReportProblemDialog(context),
            ),
          ),
        ],
      ),
    );
  }
}
