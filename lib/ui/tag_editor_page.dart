import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../library/tag_edit.dart';
import 'dialogs.dart';

/// Opens the editor. Completes with `true` if files were changed.
Future<bool> openTagEditor(BuildContext context, List<MediaItem> items) async {
  final changed = await Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<bool>(builder: (_) => TagEditorPage(items)));
  return changed ?? false;
}

/// Edits one file, or what several files have in common.
final class TagEditorPage extends ConsumerStatefulWidget {
  const TagEditorPage(this.items, {super.key});

  final List<MediaItem> items;

  @override
  ConsumerState<TagEditorPage> createState() => _TagEditorPageState();
}

final class _TagEditorPageState extends ConsumerState<TagEditorPage> {
  /// Formats that cannot be edited are left out from the start, and the page says so.
  late final _items = widget.items.where((item) => canEditTags(item.file.path)).toList();
  late final _keys = _items.length == 1
      ? TagKey.values
      : const [TagKey.album, TagKey.albumArtist, TagKey.artist, TagKey.genre, TagKey.year];
  late final _initial = {
    for (final key in _keys) key: {for (final item in _items) _valueOf(item.file, key)},
  };
  late final _fields = {for (final key in _keys) key: TextEditingController(text: _initialText(key))};
  bool _saving = false;

  static String _valueOf(ScannedFile file, TagKey key) => switch (key) {
    TagKey.title => file.title,
    TagKey.artist => file.artist ?? '',
    TagKey.album => file.album ?? '',
    TagKey.albumArtist => file.albumArtist ?? '',
    TagKey.genre => file.genre ?? '',
    TagKey.year => '${file.year ?? ''}',
    TagKey.trackNumber => '${file.trackNumber ?? ''}',
    TagKey.discNumber => '${file.discNumber ?? ''}',
  };

  String _initialText(TagKey key) => _initial[key]!.length == 1 ? _initial[key]!.single : '';

  /// Only what was really edited is written; everything else in the files stays as it is.
  Map<TagKey, String> get _changes => {
    for (final MapEntry(:key, value: field) in _fields.entries)
      if (field.text.trim() != _initialText(key).trim()) key: field.text.trim(),
  };

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final changes = _changes;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.tagConfirm(_items.length)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final MapEntry(:key, :value) in changes.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('${_label(key, l10n)}: ${value.isEmpty ? l10n.tagRemoved : value}'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.tagWrite)),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    final result = await ref.read(tagEditProvider)(_items, changes);
    if (!mounted) return;
    setState(() => _saving = false);
    showMessage(context, switch (result) {
      null => l10n.tagDenied,
      (changed: _, failed: 0) => l10n.done,
      (changed: _, :final failed) => l10n.tagFailed(failed),
    });
    if (result != null && result.changed > 0) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final skipped = widget.items.length - _items.length;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.tagEdit),
          actions: [
            if (_saving)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else
              ListenableBuilder(
                listenable: Listenable.merge(_fields.values),
                builder: (_, _) => TextButton(onPressed: _changes.isEmpty ? null : _save, child: Text(l10n.save)),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(_items.length == 1 ? l10n.tagHint : l10n.tagHintMany(_items.length)),
            if (skipped > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text(l10n.tagSkipped(skipped))),
            const SizedBox(height: 16),
            for (final MapEntry(:key, value: field) in _fields.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: TextField(
                  controller: field,
                  enabled: !_saving,
                  textInputAction: TextInputAction.next,
                  keyboardType: _isNumber(key) ? TextInputType.number : null,
                  inputFormatters: [
                    if (_isNumber(key)) ...[
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(key == TagKey.year ? 4 : 3),
                    ] else
                      LengthLimitingTextInputFormatter(1000),
                  ],
                  decoration: InputDecoration(
                    labelText: _label(key, l10n),
                    helperText: _initial[key]!.length > 1 ? l10n.tagDifferent : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static bool _isNumber(TagKey key) => const {TagKey.year, TagKey.trackNumber, TagKey.discNumber}.contains(key);

  static String _label(TagKey key, AppLocalizations l10n) => switch (key) {
    TagKey.title => l10n.tagTitle,
    TagKey.artist => l10n.tagArtist,
    TagKey.album => l10n.tagAlbum,
    TagKey.albumArtist => l10n.tagAlbumArtist,
    TagKey.genre => l10n.tagGenre,
    TagKey.year => l10n.tagYear,
    TagKey.trackNumber => l10n.tagTrack,
    TagKey.discNumber => l10n.tagDisc,
  };
}
