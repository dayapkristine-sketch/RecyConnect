import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../models/recyclable_post.dart';
import '../../providers/app_provider.dart';
import '../../providers/post_store.dart';
import '../../widgets/header_background.dart';
import '../../services/media_service.dart';
import 'user_menu.dart';

class PostChatPage extends StatefulWidget {
  const PostChatPage({super.key, required this.post, this.recipientUsername});

  final RecyclablePost post;
  final String? recipientUsername;

  @override
  State<PostChatPage> createState() => _PostChatPageState();
}

class _PostChatPageState extends State<PostChatPage> {
  final _controller = TextEditingController();
  bool _sending = false;

  /// The store replaces post objects when Firestore sends an update, so
  /// always use the newest copy (status, accepted provider, offers).
  RecyclablePost get _post =>
      context.read<PostStore>().postById(widget.post.id) ?? widget.post;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Load the saved chat, also for finished collections.
      context.read<PostStore>().loadPostMessages(widget.post.id).then((error) {
        if (!mounted || error == null) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error)));
      });
      context
          .read<PostStore>()
          .markPostMessagesRead(widget.post.id)
          .catchError(
            (Object error) => debugPrint('Mark messages read failed: $error'),
          );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    final user = context.read<AppProvider>().currentUser;
    if (user == null) return;
    final existing = context.read<PostStore>().messagesFor(
      widget.post.id,
      user.username,
    );
    final fallbackRecipient = existing.reversed
        .map((m) => m.fromUsername)
        .firstWhere((username) => username != user.username, orElse: () => '');
    setState(() => _sending = true);
    try {
      final error = await context.read<PostStore>().sendMessage(
        post: _post,
        fromUsername: user.username,
        fromName: user.fullName,
        text: _controller.text,
        recipientUsername:
            widget.recipientUsername ??
            (fallbackRecipient.isEmpty ? null : fallbackRecipient),
      );
      if (!mounted) return;
      if (error != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error)));
      }
      if (error == null || error.startsWith('Your message was sent')) {
        _controller.clear();
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendPhoto() async {
    if (_sending) return;
    final user = context.read<AppProvider>().currentUser;
    if (user == null) return;
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    setState(() => _sending = true);
    try {
      final error = await context.read<PostStore>().sendPostPhotoMessage(
        post: _post,
        fromUsername: user.username,
        fromName: user.fullName,
        bytes: await file.readAsBytes(),
        recipientUsername: widget.recipientUsername,
      );
      if (!mounted || error == null) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AppProvider>().currentUser;
    final username = user?.username ?? '';
    final store = context.watch<PostStore>();
    final post = store.postById(widget.post.id) ?? widget.post;
    final messages = store.messagesFor(widget.post.id, username);
    final isHousehold = post.householdUsername == username;
    final otherName = isHousehold
        ? (post.acceptedOffer?.collectorName ??
              post.collectorUsername ??
              'Collector')
        : post.displayHouseholdName;
    final chatOpen = post.status == PostStatus.accepted;

    return Scaffold(
      appBar: HeaderAppBar(title: Text('Chat • ${post.material}')),
      body: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: ListTile(
              dense: true,
              leading: TappableUserAvatar(
                radius: 18,
                user: context.read<AppProvider>().userByUid(
                  isHousehold ? post.acceptedProviderUid : post.householdUid,
                ),
              ),
              title: Text('With $otherName'),
              subtitle: Text(
                chatOpen
                    ? 'Arrange the pickup time and details here.'
                    : 'This collection is ${post.status.label.toLowerCase()}. '
                          'The chat is saved here, but new messages are closed.',
              ),
            ),
          ),
          Expanded(
            child: messages.isEmpty
                ? const Center(
                    child: Text('No messages yet. Start the conversation.'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: messages.length,
                    itemBuilder: (_, i) {
                      final message = messages[i];
                      final mine = message.fromUsername == username;
                      return Align(
                        alignment: mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Card(
                          color: mine
                              ? Theme.of(context).colorScheme.primaryContainer
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: mine
                                  ? CrossAxisAlignment.end
                                  : CrossAxisAlignment.start,
                              children: [
                                Text(
                                  message.fromName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(message.text),
                                if (message.photoUrl != null) ...[
                                  const SizedBox(height: 8),
                                  Image(
                                    image: appImageProvider(message.photoUrl!),
                                    width: 220,
                                    height: 160,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        const Text('Photo unavailable'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _sending || !chatOpen ? null : _sendPhoto,
                    tooltip: 'Send photo',
                    icon: const Icon(Icons.photo_library_outlined),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      enabled: !_sending && chatOpen,
                      decoration: const InputDecoration(
                        hintText: 'Write a message...',
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _sending || !chatOpen ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
