import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/recyclable_post.dart';
import '../../providers/app_provider.dart';
import '../../providers/post_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/header_background.dart';
import '../../widgets/post_widgets.dart';
import '../../widgets/refresh_widgets.dart';
import 'post_chat_page.dart';

/// Household page that lists every price offer on the household's open
/// posts, separate from the post history. Accepting one offer declines the
/// rest, hides the post from other collectors and opens the chat.
class OffersPage extends StatelessWidget {
  const OffersPage({super.key, this.postId});

  /// When set, only the offers for this post are shown.
  final String? postId;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<PostStore>();
    final username = context.watch<AppProvider>().currentUser?.username ?? '';
    final posts = store
        .forHousehold(username)
        .where(
          (p) =>
              p.status == PostStatus.posted &&
              (postId == null || p.id == postId),
        )
        .toList();
    final withOffers = posts.where((p) => p.offers.isNotEmpty).toList();
    final waiting = posts.where((p) => p.offers.isEmpty).toList();

    return Scaffold(
      appBar: const HeaderAppBar(
        title: Text('Offers'),
        actions: [RefreshButton()],
      ),
      body: AppRefresh(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (withOffers.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  children: [
                    Icon(
                      Icons.local_offer_outlined,
                      size: 60,
                      color: AppTheme.brand(context),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'No offers yet',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      waiting.isEmpty
                          ? 'Create a post and collectors will send offers here.'
                          : 'Collectors and junk shops can see your open posts. '
                                'You will be notified when an offer arrives.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.muted(context)),
                    ),
                  ],
                ),
              ),
            ...withOffers.map((p) => _PostOffersCard(post: p)),
            if (waiting.isNotEmpty && withOffers.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Still waiting for offers',
                style: TextStyle(color: AppTheme.muted(context)),
              ),
              ...waiting.map(
                (p) => ListTile(
                  leading: Icon(materialIconFor(p.material)),
                  title: Text('${p.material} • ${p.quantityLabel}'),
                  subtitle: Text('Posted ${fmtDate(p.createdAt)}'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PostOffersCard extends StatefulWidget {
  const _PostOffersCard({required this.post});
  final RecyclablePost post;

  @override
  State<_PostOffersCard> createState() => _PostOffersCardState();
}

class _PostOffersCardState extends State<_PostOffersCard> {
  bool _busy = false;

  Future<void> _respond(PriceOffer offer, {required bool accept}) async {
    if (_busy) return;
    final post = widget.post;
    if (accept) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Accept this offer?'),
          content: Text(
            'You are accepting ${offer.collectorName}\'s offer of '
            '${offer.label}.\n\nYou can only accept one offer per post. The '
            'other offers will be declined automatically and this post will '
            'be hidden from other collectors and junk shops.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Accept offer'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final store = context.read<PostStore>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    String? error;
    try {
      error = await store.respondOffer(post, offer, accept: accept);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (error != null) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    if (!accept) {
      messenger.showSnackBar(const SnackBar(content: Text('Offer declined.')));
      return;
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Offer accepted. Chat with ${offer.collectorName} to arrange the pickup.',
        ),
      ),
    );
    // Open the conversation right away.
    navigator.push(
      MaterialPageRoute(
        builder: (_) => PostChatPage(
          post: store.postById(post.id) ?? post,
          recipientUsername: offer.collectorUsername,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final muted = TextStyle(fontSize: 12, color: AppTheme.muted(context));
    final offers = [...post.offers]
      ..sort(
        (a, b) => (b.estimatedTotalFor(post) ?? -1).compareTo(
          a.estimatedTotalFor(post) ?? -1,
        ),
      );
    final best = offers.isEmpty || offers.first.estimatedTotalFor(post) == null
        ? null
        : offers.first;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppTheme.softGreen(context),
                  child: Icon(
                    materialIconFor(post.material),
                    color: AppTheme.brand(context),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${post.material} • ${post.quantityLabel}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text('Pickup: ${post.scheduleLabel}', style: muted),
                    ],
                  ),
                ),
                Chip(label: Text('${offers.length} offer(s)')),
              ],
            ),
            const Divider(height: 24),
            ...offers.map((o) {
              final isBest = identical(o, best);
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: isBest
                      ? Theme.of(context).colorScheme.primaryContainer
                      : Theme.of(context).colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.4),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${o.collectorName}${o.isJunkShop ? ' (Junk Shop)' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (isBest)
                          const Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: Icon(Icons.recommend_outlined, size: 16),
                            label: Text('Best price'),
                          ),
                      ],
                    ),
                    Text(
                      o.label,
                      style: TextStyle(
                        color: AppTheme.brand(context),
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    if (o.estimatedTotalFor(post) != null)
                      Text(
                        '≈ ₱${fmtMoney(o.estimatedTotalFor(post)!)} total for '
                        '${post.quantityLabel}',
                        style: muted,
                      ),
                    if (o.message.isNotEmpty) Text(o.message, style: muted),
                    Text('Sent ${fmtDateTime(o.sentAt)}', style: muted),
                    const SizedBox(height: 8),
                    if (o.status == OfferStatus.pending)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _respond(o, accept: false),
                            child: const Text('Decline'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _respond(o, accept: true),
                            icon: _busy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.check),
                            label: const Text('Accept'),
                          ),
                        ],
                      )
                    else
                      Text(
                        o.status == OfferStatus.declined
                            ? 'Declined'
                            : 'Accepted',
                        style: muted,
                      ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
