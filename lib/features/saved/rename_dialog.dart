import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// Asks for a name. Null when nothing should change; empty means the text on
/// the label is the name again.
Future<String?> askForName(BuildContext context, String name) =>
    showDialog<String>(
      context: context,
      builder: (context) => _RenameDialog(name),
    );

class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.name);

  final String name;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _field = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _field.text.trim());

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(l10n.savedRename),
      content: TextField(
        controller: _field,
        autofocus: true,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _done(),
        decoration: InputDecoration(
          labelText: l10n.savedName,
          helperText: l10n.savedNameHint,
          helperMaxLines: 4,
          counterText: '',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.savedCancel),
        ),
        TextButton(onPressed: _done, child: Text(l10n.savedKeep)),
      ],
    );
  }
}
