import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../models/user_model.dart';
import '../../providers/app_provider.dart';
import '../../providers/post_store.dart';
import '../../theme/app_theme.dart';
import '../../utils/location_helper.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/profile_widgets.dart';
import '../../widgets/rating_widgets.dart';
import '../admin/admin_widgets.dart'
    show roleIcon, formatDate, timeAgo, confirmDialog;
import 'route_map_page.dart';

/// A list card for a collector / junk shop with its star rating.
/// Only public details are shown: username, photo, role and ratings.
class ProviderCard extends StatelessWidget {
  const ProviderCard({super.key, required this.user});
  final AppUser user;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => PublicProfilePage(user: user)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              UserAvatar(user: user),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UsernameWithBadge(user: user),
                    Text(
                      user.hasDropOff
                          ? '${user.role.label} • Drop-off point on map'
                          : user.role.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.muted(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    RatingLine(
                      average: app.averageRating(user),
                      count: app.ratingCount(user),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the public profile of the account [uid]. Uses the loaded public
/// profile when there is one, otherwise a minimal one from the username.
void openPublicProfile(
  BuildContext context, {
  required String? uid,
  required String username,
  required UserRole role,
}) {
  final user =
      context.read<AppProvider>().userByUid(uid) ??
      AppUser(
        firebaseUid: uid,
        fullName: username,
        username: username,
        password: '',
        role: role,
      );
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => PublicProfilePage(user: user)),
  );
}

/// Kept so older code that opens a provider profile still works.
class ProviderProfilePage extends StatelessWidget {
  const ProviderProfilePage({super.key, required this.provider});
  final AppUser provider;

  @override
  Widget build(BuildContext context) => PublicProfilePage(user: provider);
}

/// Public profile of any household, collector or junk shop, like a social
/// media profile: photo, username, verified check, role, member since and
/// ratings. Personal details (full name, phone, address, email) are never
/// shown here.
///
/// Rating is possible only after a finished pickup between the two accounts.
/// The admin can open it too (no rate/report buttons, can remove reviews).
class PublicProfilePage extends StatelessWidget {
  const PublicProfilePage({super.key, required this.user});
  final AppUser user;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final store = context.watch<PostStore>();
    final me = app.currentUser;
    final isAdmin = me?.role == UserRole.admin;
    final isMe = me != null && me.firebaseUid == user.firebaseUid;
    final canInteract = me != null && !isAdmin && !isMe;
    final reviews = app.ratingsFor(user);
    final avg = app.averageRating(user);
    final mine = me == null ? null : app.ratingBy(me, user);
    final finished = canInteract ? store.completedWith(user.firebaseUid) : null;
    final isProvider =
        user.role == UserRole.collector || user.role == UserRole.junkShop;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text('@${user.username}'),
        backgroundColor: Theme.of(context).cardTheme.color,
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          // Cover + avatar, Facebook style.
          SizedBox(
            height: 190,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  height: 130,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF0F5132), Color(0xFF066839)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 24),
                      child: Icon(
                        Icons.recycling_rounded,
                        size: 90,
                        color: Colors.white.withValues(alpha: 0.18),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 20,
                  top: 70,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      shape: BoxShape.circle,
                    ),
                    child: UserAvatar(user: user, radius: 54),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UsernameWithBadge(
                  user: user,
                  badgeSize: 22,
                  suffix: isMe ? ' (You)' : '',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(roleIcon(user.role), size: 16,
                        color: AppTheme.muted(context)),
                    const SizedBox(width: 6),
                    Text(
                      user.role.label,
                      style: TextStyle(color: AppTheme.muted(context)),
                    ),
                    const SizedBox(width: 12),
                    Icon(Icons.event_outlined, size: 16,
                        color: AppTheme.muted(context)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Joined ${formatDate(user.createdAt)}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppTheme.muted(context)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    StarDisplay(value: avg, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      reviews.isEmpty
                          ? 'No ratings yet'
                          : '${avg.toStringAsFixed(1)} • ${reviews.length} '
                                'review${reviews.length == 1 ? '' : 's'}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                if (user.isVerified) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const VerifiedBadge(size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Verified account: ID checked by the administrator.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.muted(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                if (canInteract) ...[
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: finished == null
                              ? null
                              : () => showRateSheet(
                                  context,
                                  user,
                                  postId: finished.id,
                                ),
                          icon: Icon(
                            finished == null
                                ? Icons.lock_outline
                                : Icons.star_rounded,
                          ),
                          label: Text(
                            mine == null ? 'Rate' : 'Edit my rating',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => showReportSheet(context, user),
                          icon: const Icon(Icons.flag_outlined),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red,
                            side: const BorderSide(color: Colors.red),
                          ),
                          label: const Text('Report'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    finished == null
                        ? 'You can rate @${user.username} after a finished '
                              'pickup with them. Reports are private and '
                              'only the administrator can see them.'
                        : 'Ratings are public. Reports are private and only '
                              'the administrator can see them.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.muted(context),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                if (isProvider && user.hasDropOff) ...[
                  _DropOffCard(user: user),
                  const SizedBox(height: 14),
                ],
                const Divider(),
                const SizedBox(height: 8),
                const Text(
                  'Rating summary',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                for (var s = 5; s >= 1; s--)
                  _bar(
                    context,
                    s,
                    reviews.where((r) => r.stars == s).length,
                    reviews.length,
                  ),
                const SizedBox(height: 22),
                Text(
                  'Reviews (${reviews.length})',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                if (reviews.isEmpty)
                  SizedBox(
                    width: double.infinity,
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'No reviews yet.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppTheme.muted(context)),
                        ),
                      ),
                    ),
                  ),
                for (final r in reviews)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 16,
                                backgroundColor: AppTheme.softGreen(context),
                                child: Text(
                                  r.from.username.isEmpty
                                      ? '?'
                                      : r.from.username[0].toUpperCase(),
                                  style: TextStyle(
                                    color: AppTheme.brand(context),
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      me != null &&
                                              r.from.firebaseUid ==
                                                  me.firebaseUid
                                          ? '@${r.from.username} (You)'
                                          : '@${r.from.username}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      '${r.from.role.label} • ${timeAgo(r.createdAt)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.muted(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              StarDisplay(value: r.stars.toDouble(), size: 15),
                              if (isAdmin)
                                IconButton(
                                  tooltip: 'Remove review',
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.red,
                                  ),
                                  onPressed: () async {
                                    final ok = await confirmDialog(
                                      context,
                                      title: 'Remove this review?',
                                      message:
                                          'This permanently deletes the rating and comment.',
                                      confirmLabel: 'Remove',
                                      danger: true,
                                    );
                                    if (ok) {
                                      final error = await app.deleteRating(r);
                                      if (error != null && context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(content: Text(error)),
                                        );
                                      }
                                    }
                                  },
                                ),
                            ],
                          ),
                          if (r.comment.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(r.comment),
                          ],
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bar(BuildContext context, int star, int count, int total) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(width: 30, child: Text('$star ★')),
          Expanded(
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : count / total,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
              color: const Color(0xFFF5A623),
              backgroundColor: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: 0.10),
            ),
          ),
          SizedBox(width: 30, child: Text('$count', textAlign: TextAlign.end)),
        ],
      ),
    );
  }
}

/// Map of a junk shop's or collector's public drop-off point, so a
/// household can bring the materials there themselves.
class _DropOffCard extends StatelessWidget {
  const _DropOffCard({required this.user});
  final AppUser user;

  Future<void> _directions(BuildContext context, LatLng to) async {
    final r = await getCurrentLocation();
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RouteMapPage(
          from: r.point,
          to: to,
          fromIsReal: r.isReal,
          title: 'Route to @${user.username}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final point = LatLng(user.dropOffLatitude!, user.dropOffLongitude!);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 160,
            child: FlutterMap(
              options: MapOptions(
                initialCenter: point,
                initialZoom: 16,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                ),
              ),
              children: [
                osmTileLayer(),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: point,
                      width: 44,
                      height: 44,
                      alignment: Alignment.topCenter,
                      child: pinIcon(color: AppTheme.green),
                    ),
                  ],
                ),
                osmAttribution(),
              ],
            ),
          ),
          ListTile(
            leading: Icon(
              Icons.storefront_outlined,
              color: AppTheme.brand(context),
            ),
            title: const Text('Drop-off point'),
            subtitle: const Text(
              'You can bring your recyclables here yourself.',
            ),
            trailing: FilledButton.tonalIcon(
              onPressed: () => _directions(context, point),
              icon: const Icon(Icons.directions),
              label: const Text('Go'),
            ),
          ),
        ],
      ),
    );
  }
}
