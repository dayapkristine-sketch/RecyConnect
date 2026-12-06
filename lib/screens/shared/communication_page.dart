import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/recyclable_post.dart';

import '../../providers/app_provider.dart';
import '../../providers/post_store.dart';
import '../../widgets/header_background.dart';
import '../../widgets/refresh_widgets.dart';
import 'direct_chat_page.dart';
import 'post_chat_page.dart';
import 'user_menu.dart';

class CommunicationPage extends StatelessWidget {
  const CommunicationPage({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AppProvider>().currentUser;
    final store = context.watch<PostStore>();
    final username = user?.username ?? '';
    // Every active collection gets a conversation as soon as an offer is
    // accepted, plus any older post that already has messages.
    // Finished collections stay here too (read-only), so the messages
    // never disappear after the pickup.
    final active = store.conversationPosts(username);
    final past = store.pastConversationPosts(username);
    final posts = [
      ...active,
      ...past,
      ...store
          .postsForUser(username)
          .where(
            (p) =>
                !active.contains(p) &&
                !past.contains(p) &&
                store.messagesFor(p.id, username).isNotEmpty,
          ),
    ];
    final contacts = store.directContactsFor(username).toList();

    return Scaffold(
      appBar: const HeaderAppBar(
        title: Text('Communication'),
        actions: [RefreshButton()],
      ),
      body: AppRefresh(
        child: posts.isEmpty && contacts.isEmpty
            ? ListView(
                children: const [
                  SizedBox(height: 200),
                  Center(
                    child: Text(
                      'Your messages and conversations will appear here.',
                    ),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (posts.isNotEmpty) ...[
                    const Text(
                      'Post conversations',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...posts.map(
                      (post) => Card(
                        child: ListTile(
                          // Profile circle of the other person; tap it for
                          // "View profile" and "Send a message".
                          leading: TappableUserAvatar(
                            user: context.read<AppProvider>().userByUid(
                              post.householdUid == user?.firebaseUid
                                  ? post.acceptedProviderUid
                                  : post.householdUid,
                            ),
                          ),
                          title: Text(
                            '${post.material} • ${post.quantityLabel}',
                          ),
                          subtitle: Text(
                            '${post.householdUsername == username ? (post.acceptedOffer?.collectorName ?? post.collectorUsername ?? 'Collector') : post.displayHouseholdName}'
                            ' • ${store.messagesFor(post.id, username).length} messages'
                            '${post.status == PostStatus.accepted ? '' : ' • ${post.status.label}'}',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => PostChatPage(post: post),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (contacts.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'Direct conversations',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...contacts.map((contact) {
                      final other = context.read<AppProvider>().userByUsername(
                        contact,
                      );
                      return Card(
                        child: ListTile(
                          leading: TappableUserAvatar(user: other),
                          title: Text(
                            other == null ? contact : '@${other.username}',
                          ),
                          subtitle: const Text('Private conversation'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => DirectChatPage(
                                otherUsername: contact,
                                otherName: other?.fullName ?? contact,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ],
              ),
      ),
    );
  }
}
