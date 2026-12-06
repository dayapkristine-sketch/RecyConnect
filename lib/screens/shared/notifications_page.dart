import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/recyclable_post.dart';
import '../../providers/app_provider.dart';
import '../../providers/post_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/header_background.dart';
import '../../widgets/refresh_widgets.dart';
import '../../utils/location_helper.dart';
import 'communication_page.dart';
import 'offers_page.dart';
import 'request_details_page.dart';
import 'post_chat_page.dart';

class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<PostStore>();
    final username = context.read<AppProvider>().currentUser?.username ?? '';
    final list = store.notificationsFor(username);

    return Scaffold(
      appBar: HeaderAppBar(
        title: const Text('Notifications'),
        actions: [
          const RefreshButton(),
          TextButton(
            onPressed: list.isEmpty ? null : () => store.markAllRead(username),
            child: const Text('Mark all read'),
          ),
        ],
      ),
      body: AppRefresh(
        child: list.isEmpty
            ? ListView(
                children: [
                  const SizedBox(height: 200),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.notifications_none_rounded,
                          size: 56,
                          color: AppTheme.brand(context),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'No notifications yet',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : ListView.separated(
                itemCount: list.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final n = list[i];
                  return ListTile(
                    leading: Icon(
                      n.read
                          ? Icons.notifications_none_rounded
                          : Icons.notifications_active_rounded,
                      color: AppTheme.brand(context),
                    ),
                    title: Text(
                      n.message,
                      style: TextStyle(
                        fontWeight: n.read
                            ? FontWeight.normal
                            : FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      fmtDateTime(n.sentAt),
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.muted(context),
                      ),
                    ),
                    onTap: () {
                      store.markRead(n);
                      final post = n.postId == null
                          ? null
                          : store.postById(n.postId!);
                      if (!context.mounted) return;
                      // Open the screen that matches the notification:
                      // active collection -> chat, open post -> offers (owner)
                      // or offer form (collector), otherwise messages.
                      final Widget page;
                      if (post == null) {
                        page = const CommunicationPage();
                      } else if (post.status == PostStatus.accepted ||
                          (post.status.isClosed &&
                              post.acceptedProviderUid != null)) {
                        // Finished pickups open the saved chat history.
                        page = PostChatPage(post: post);
                      } else if (post.status == PostStatus.posted &&
                          post.householdUsername == username) {
                        page = OffersPage(postId: post.id);
                      } else if (post.status == PostStatus.posted) {
                        page = RequestDetailsPage(
                          post: post,
                          loc: const LocationResult(oroquietaCenter, false),
                        );
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'This ${post.material} post is ${post.status.label.toLowerCase()}.',
                            ),
                          ),
                        );
                        return;
                      }
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => page),
                      );
                    },
                  );
                },
              ),
      ),
    );
  }
}
