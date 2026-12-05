import 'package:flutter/material.dart';

import '../models/user_model.dart';
import '../screens/admin/admin_widgets.dart' show roleIcon;
import '../services/media_service.dart';
import '../theme/app_theme.dart';

/// Blue check shown next to the name of an approved (verified) account.
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Verified by RecyConnect',
      child: Icon(Icons.verified, size: size, color: AppTheme.verifiedBlue),
    );
  }
}

/// "@username" followed by the verified check when the account is approved.
class UsernameWithBadge extends StatelessWidget {
  const UsernameWithBadge({
    super.key,
    required this.user,
    this.style,
    this.badgeSize = 16,
    this.suffix = '',
  });

  final AppUser user;
  final TextStyle? style;
  final double badgeSize;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            '@${user.username}$suffix',
            overflow: TextOverflow.ellipsis,
            style: style ?? const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        if (user.isVerified) ...[
          const SizedBox(width: 4),
          VerifiedBadge(size: badgeSize),
        ],
      ],
    );
  }
}

/// Round profile photo with a role icon fallback.
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.user, this.radius = 24});
  final AppUser user;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = user.profilePhotoUrl;
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppTheme.softGreen(context),
      backgroundImage: url == null ? null : appImageProvider(url),
      child: url == null
          ? Icon(
              roleIcon(user.role),
              size: radius,
              color: AppTheme.brand(context),
            )
          : null,
    );
  }
}
