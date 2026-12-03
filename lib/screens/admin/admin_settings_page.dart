import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/app_provider.dart';
import 'admin_widgets.dart';
import '../../widgets/header_background.dart';

class AdminSettingsPage extends StatelessWidget {
  const AdminSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();

    return Scaffold(
      appBar: const HeaderAppBar(title: Text('System settings')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'These lists are saved in Firebase and shared across approved accounts.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SectionHeader('Material categories'),
          _EditableList(
            hint: 'New category (e.g. Rubber)',
            items: app.materialCategories,
            onAdd: app.addCategory,
            onRemove: app.removeCategory,
          ),
          const SectionHeader('Measurement units'),
          _EditableList(
            hint: 'New measurement unit (e.g. crates)',
            items: app.measurementUnits,
            onAdd: app.addMeasurementUnit,
            onRemove: app.removeMeasurementUnit,
          ),
          const SectionHeader('Collection status labels'),
          const Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Chip(label: Text('Posted')),
              Icon(Icons.arrow_forward, size: 16),
              Chip(label: Text('Accepted')),
              Icon(Icons.arrow_forward, size: 16),
              Chip(label: Text('Collected / Sold')),
              Chip(label: Text('Cancelled')),
            ],
          ),
          const SectionHeader('Cancellation reasons'),
          _EditableList(
            hint: 'New reason',
            items: app.cancellationReasons,
            onAdd: app.addReason,
            onRemove: app.removeReason,
          ),
        ],
      ),
    );
  }
}

class _EditableList extends StatefulWidget {
  const _EditableList({
    required this.hint,
    required this.items,
    required this.onAdd,
    required this.onRemove,
  });
  final String hint;
  final List<String> items;
  final Future<String?> Function(String) onAdd;
  final Future<String?> Function(String) onRemove;

  @override
  State<_EditableList> createState() => _EditableListState();
}

class _EditableListState extends State<_EditableList> {
  final _controller = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_saving) return;
    setState(() => _saving = true);
    final error = await widget.onAdd(_controller.text);
    if (!mounted) return;
    setState(() => _saving = false);
    if (error == null) {
      _controller.clear();
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _remove(String value) async {
    if (_saving) return;
    setState(() => _saving = true);
    final error = await widget.onRemove(value);
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final item in widget.items)
                  InputChip(
                    label: Text(item),
                    onDeleted: _saving ? null : () => _remove(item),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    onSubmitted: (_) => _add(),
                    decoration: InputDecoration(hintText: widget.hint),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: AdminColors.mid),
                  onPressed: _saving ? null : _add,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
