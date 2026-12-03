import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/post_store.dart';
import '../services/session_loader.dart';

/// Screens at least this wide (laptop / PC / tablet) get a refresh button.
const double kWideLayoutWidth = 700;

bool isWideLayout(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kWideLayoutWidth;

/// Swipe down to refresh on phones. Wrap a page body (or an IndexedStack of
/// tabs) with it; it reacts to the first vertical list it finds.
class AppRefresh extends StatelessWidget {
  const AppRefresh({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () => SessionLoader.refresh(context),
      child: child,
    );
  }
}

/// Refresh button for wide screens. On phones it hides itself because
/// swipe-to-refresh is used there. Pass [always] to show it everywhere.
class RefreshButton extends StatefulWidget {
  const RefreshButton({
    super.key,
    this.color = Colors.white,
    this.always = false,
  });

  final Color color;
  final bool always;

  @override
  State<RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends State<RefreshButton> {
  bool _busy = false;

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await SessionLoader.refresh(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.always && !isWideLayout(context)) {
      return const SizedBox.shrink();
    }
    return IconButton(
      tooltip: 'Refresh',
      color: widget.color,
      onPressed: _busy ? null : _refresh,
      icon: _busy
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: widget.color,
              ),
            )
          : const Icon(Icons.refresh_rounded),
    );
  }
}

/// Shows a thin warning bar when a live listener was refused or failed, so a
/// silent permission problem does not look like "no data".
class SyncErrorBanner extends StatelessWidget {
  const SyncErrorBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final error = context.watch<PostStore>().syncError;
    if (error == null) return const SizedBox.shrink();
    return Material(
      color: Colors.orange.shade800,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          child: Row(
            children: [
              const Icon(Icons.sync_problem, color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Live updates paused: $error',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
              TextButton(
                onPressed: () => SessionLoader.refresh(context),
                child: const Text(
                  'Retry',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
