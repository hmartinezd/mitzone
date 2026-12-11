import 'package:flutter/material.dart';

import '../data/moments_repository.dart';

Future<MomentNotes?> promptForMomentNotes(
  BuildContext context, {
  MomentNotes initial = (title: null, description: null),
  bool editing = false,
}) => showDialog<MomentNotes>(
  context: context,
  builder: (_) => _MomentNotesDialog(initial: initial, editing: editing),
);

class _MomentNotesDialog extends StatefulWidget {
  const _MomentNotesDialog({required this.initial, required this.editing});
  final MomentNotes initial;
  final bool editing;

  @override
  State<_MomentNotesDialog> createState() => _MomentNotesDialogState();
}

class _MomentNotesDialogState extends State<_MomentNotesDialog> {
  late final title = TextEditingController(text: widget.initial.title);
  late final description = TextEditingController(
    text: widget.initial.description,
  );

  @override
  void dispose() {
    title.dispose();
    description.dispose();
    super.dispose();
  }

  String? _trim(String value) => value.trim().isEmpty ? null : value.trim();

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.editing ? 'Edit personal notes' : 'Save this Moment'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: title,
          maxLength: 100,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Your title (optional)'),
        ),
        TextField(
          controller: description,
          maxLength: 1000,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'Your description (optional)',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          title: _trim(title.text),
          description: _trim(description.text),
        )),
        child: Text(widget.editing ? 'Save notes' : 'Save Moment'),
      ),
    ],
  );
}
