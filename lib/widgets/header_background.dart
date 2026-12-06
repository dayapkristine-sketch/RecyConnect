import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'refresh_widgets.dart';

/// Image background for the top (header) area of a dashboard.
/// Wrap your header content with it:
///   HeaderBackground(child: SafeArea(...))
class HeaderBackground extends StatelessWidget {
  const HeaderBackground({super.key, required this.child, this.radius = 32});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    // Light status-bar icons so the clock/battery stay visible on teal.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(radius)),
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/images/recyconnect_auth_bg_new.jpg',
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// App bar variant that uses the same branded image treatment as dashboard
/// headers, including the status-bar area.
class HeaderAppBar extends StatelessWidget implements PreferredSizeWidget {
  const HeaderAppBar({
    super.key,
    required this.title,
    this.leading,
    this.actions,
    this.bottom,
    this.automaticallyImplyLeading = true,
  });

  final Widget? title;
  final Widget? leading;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final bool automaticallyImplyLeading;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    // White tab labels and text buttons so they stay readable on the
    // colored header (they used to be teal on teal).
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        tabBarTheme: const TabBarThemeData(
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          dividerColor: Colors.transparent,
          labelStyle: TextStyle(fontWeight: FontWeight.bold),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white54,
          ),
        ),
      ),
      child: AppBar(
        title: title,
        leading: leading,
        actions: actions,
        bottom: bottom,
        automaticallyImplyLeading: automaticallyImplyLeading,
        foregroundColor: Colors.white,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        flexibleSpace: HeaderBackground(
          radius: 0,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// A simple page header (title + optional subtitle) with the background.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return HeaderBackground(
      radius: 28,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 24),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ],
                  ],
                ),
              ),
              ?trailing,
              // Shown on laptop/PC widths only; phones use swipe-to-refresh.
              const RefreshButton(),
            ],
          ),
        ),
      ),
    );
  }
}
