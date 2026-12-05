import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../providers/app_provider.dart';
import '../../providers/post_store.dart';
import '../../widgets/header_background.dart';
import '../../services/media_service.dart';

class DirectChatPage extends StatefulWidget {
  const DirectChatPage({
    super.key,
    required this.otherUsername,
    required this.otherName,
  });

  final String otherUsername;
  final String otherName;

  @override
  State<DirectChatPage> createState() => _DirectChatPageState();
}

class _DirectChatPageState extends State<DirectChatPage> {
  final _controller = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    final user = context.read<AppProvider>().currentUser;
    if (user == null) return;
    setState(() => _sending = true);
    try {
      final error = await context.read<PostStore>().sendDirectMessage(
        fromUsername: user.username,
        fromName: user.fullName,
        toUsername: widget.otherUsername,
        text: _controller.text,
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
      final error = await context.read<PostStore>().sendDirectPhotoMessage(
        fromUsername: user.username,
        fromName: user.fullName,
        toUsername: widget.otherUsername,
        bytes: await file.readAsBytes(),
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
    final me = user?.username ?? '';
    final messages = context.watch<PostStore>().directMessagesFor(
      me,
      widget.otherUsername,
    );
    return Scaffold(
      appBar: HeaderAppBar(title: Text(widget.otherName)),
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty
                ? const Center(child: Text('Start a private conversation.'))
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: messages.length,
                    itemBuilder: (_, i) {
                      final message = messages[i];
                      final mine = message.fromUsername == me;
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
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (message.text.isNotEmpty) Text(message.text),
                                if (message.photoUrl != null) ...[
                                  if (message.text.isNotEmpty)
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
                    onPressed: _sending ? null : _sendPhoto,
                    tooltip: 'Send photo',
                    icon: const Icon(Icons.photo_library_outlined),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      enabled: !_sending,
                      decoration: const InputDecoration(
                        hintText: 'Write a message...',
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _sending ? null : _send,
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
