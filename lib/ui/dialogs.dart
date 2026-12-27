import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

Future<String?> askForName(
  BuildContext context, {
  required String title,
  String initial = '',
  required String action,
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(title: title, initial: initial, action: action),
);

final class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.initial, required this.action});

  final String title;
  final String initial;
  final String action;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

final class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 100,
        decoration: InputDecoration(labelText: l10n.playlistName),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.cancel)),
        ListenableBuilder(
          listenable: _controller,
          builder: (_, _) =>
              FilledButton(onPressed: _controller.text.trim().isEmpty ? null : _submit, child: Text(widget.action)),
        ),
      ],
    );
  }
}

Future<bool> confirmDeletion(BuildContext context, {required String title, String? text}) async {
  final l10n = AppLocalizations.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: text == null ? null : Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.delete)),
      ],
    ),
  );
  return confirmed ?? false;
}

/// With [undo], offers to take back what the message is about.
void showMessage(BuildContext context, String message, {VoidCallback? undo}) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: Text(message),
      persist: false,
      action: undo == null ? null : SnackBarAction(label: AppLocalizations.of(context).undo, onPressed: undo),
    ),
  );
