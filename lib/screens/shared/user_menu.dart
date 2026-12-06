import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/user_model.dart';
import '../../providers/app_provider.dart';
import '../../widgets/profile_widgets.dart';
import 'direct_chat_page.dart';
import 'provider_profile_page.dart';

/// Round profile photo that opens a small menu when tapped, like Facebook:
/// see the profile or send a message.
///
/// When the account is not loaded yet, a plain person icon is shown and the
/// menu is not available.
class TappableUserAvatar extends StatelessWidget {
  const TappableUserAvatar({super.key, required this.user, this.radius = 22});

  final AppUser? user;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final account = user;
    if (account == null) {
      return CircleAvatar(
        radius: radius,
        child: Icon(Icons.person_outline, size: radius),
      );
    }
    return Tooltip(
      message: '@${account.username}',
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => showUserMenu(context, account),
        child: UserAvatar(user: account, radius: radius),
      ),
    );
  }
}

/// Bottom sheet with the person's photo, username and quick actions.
Future<void> showUserMenu(BuildContext context, AppUser user) {
  final me = context.read<AppProvider>().currentUser;
  final isMe = me?.firebaseUid != null && me?.firebaseUid == user.firebaseUid;
  final canMessage = me != null && !isMe && me.role != UserRole.admin;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          UserAvatar(user: user, radius: 36),
          const SizedBox(height: 8),
          UsernameWithBadge(
            user: user,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          Text(
            user.role.label,
            style: TextStyle(color: Theme.of(context).colorScheme.outline),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: const Text('View profile'),
            onTap: () {
              Navigator.pop(sheetContext);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PublicProfilePage(user: user),
                ),
              );
            },
          ),
          if (canMessage)
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline),
              title: const Text('Send a message'),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => DirectChatPage(
                      otherUsername: user.username,
                      otherName: '@${user.username}',
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}
