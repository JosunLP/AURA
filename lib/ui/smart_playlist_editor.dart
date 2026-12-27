import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../providers.dart';

enum _Input { text, number, none }

/// The criteria offered, each a sentence completed by at most one value.
enum _Criterion {
  artist(_Input.text),
  genre(_Input.text),
  title(_Input.text),
  album(_Input.text),
  folder(_Input.text),
  yearFrom(_Input.number),
  yearTo(_Input.number),
  ratingFrom(_Input.number),
  addedWithin(_Input.number),
  notPlayedFor(_Input.number),
  favorite(_Input.none),
  lossless(_Input.none);

  const _Criterion(this.input);

  final _Input input;

  String label(AppLocalizations l10n) => switch (this) {
    artist => l10n.fieldArtist,
    genre => l10n.fieldGenre,
    title => l10n.fieldTitle,
    album => l10n.fieldAlbum,
    folder => l10n.fieldFolder,
    yearFrom => l10n.fieldYearFrom,
    yearTo => l10n.fieldYearTo,
    ratingFrom => l10n.fieldRatingFrom,
    addedWithin => l10n.fieldAddedWithin,
    notPlayedFor => l10n.fieldNotPlayedFor,
    favorite => l10n.fieldFavorite,
    lossless => l10n.fieldLossless,
  };

  /// `null` while the value is missing.
  Rule? toRule(String value) {
    final text = value.trim();
    final number = int.tryParse(text);
    if (input == _Input.text && text.isEmpty || input == _Input.number && number == null) return null;
    return switch (this) {
      artist => TextRule(TextTag.artist, text),
      genre => TextRule(TextTag.genre, text),
      title => TextRule(TextTag.title, text),
      album => TextRule(TextTag.album, text),
      folder => TextRule(TextTag.folder, text),
      yearFrom => NumberRule(NumberField.year, min: number),
      yearTo => NumberRule(NumberField.year, max: number),
      ratingFrom => NumberRule(NumberField.rating, min: number),
      addedWithin => DateRule(DateField.added, days: number!),
      notPlayedFor => DateRule(DateField.lastPlayed, days: number!, within: false),
      favorite => const FlagRule(FlagField.favorite),
      lossless => const FlagRule(FlagField.lossless),
    };
  }
}

final class _Row {
  _Criterion criterion = _Criterion.artist;
  final value = TextEditingController();
}

final class SmartPlaylistEditor extends ConsumerStatefulWidget {
  const SmartPlaylistEditor({super.key});

  @override
  ConsumerState<SmartPlaylistEditor> createState() => _SmartPlaylistEditorState();
}

final class _SmartPlaylistEditorState extends ConsumerState<SmartPlaylistEditor> {
  final _name = TextEditingController();
  final _limit = TextEditingController();
  final _rows = [_Row()];
  bool _matchAll = true;
  SmartSort _sort = SmartSort.title;

  @override
  void dispose() {
    for (final controller in [_name, _limit, for (final row in _rows) row.value]) {
      controller.dispose();
    }
    super.dispose();
  }

  SmartDefinition? get _definition {
    final rules = [for (final row in _rows) row.criterion.toRule(row.value.text)];
    if (rules.isEmpty || rules.contains(null)) return null;
    final limit = int.tryParse(_limit.text);
    return SmartDefinition(
      RuleGroup(rules.nonNulls.toList(), matchAll: _matchAll),
      sort: _sort,
      maxItems: limit != null && limit > 0 ? limit : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final definition = _definition;
    final matches = definition?.evaluate(
      ref.watch(libraryProvider),
      nowMs: ref.watch(clockProvider)().millisecondsSinceEpoch,
    );
    void changed([Object? _]) => setState(() {});
    final digits = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)];
    return Scaffold(
      appBar: AppBar(title: Text(l10n.newSmartPlaylist)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            maxLength: 100,
            decoration: InputDecoration(labelText: l10n.playlistName),
            onChanged: changed,
          ),
          const SizedBox(height: 8),
          SegmentedButton(
            segments: [
              ButtonSegment(value: true, label: Text(l10n.matchAll)),
              ButtonSegment(value: false, label: Text(l10n.matchAny)),
            ],
            selected: {_matchAll},
            onSelectionChanged: (selection) => setState(() => _matchAll = selection.single),
          ),
          const SizedBox(height: 16),
          for (final row in _rows)
            Card(
              key: ObjectKey(row),
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DropdownButton(
                            isExpanded: true,
                            value: row.criterion,
                            items: [
                              for (final criterion in _Criterion.values)
                                DropdownMenuItem(value: criterion, child: Text(criterion.label(l10n))),
                            ],
                            onChanged: (criterion) => setState(() {
                              if (criterion!.input != row.criterion.input) row.value.clear();
                              row.criterion = criterion;
                            }),
                          ),
                          if (row.criterion.input != _Input.none)
                            TextField(
                              controller: row.value,
                              decoration: InputDecoration(labelText: l10n.value),
                              keyboardType: row.criterion.input == _Input.number ? TextInputType.number : null,
                              inputFormatters: row.criterion.input == _Input.number ? digits : null,
                              onChanged: changed,
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      tooltip: l10n.removeRule,
                      onPressed: _rows.length == 1 ? null : () => setState(() => _rows.remove(row)),
                    ),
                  ],
                ),
              ),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: Text(l10n.addRule),
              onPressed: () => setState(() => _rows.add(_Row())),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField(
            initialValue: _sort,
            isExpanded: true,
            decoration: InputDecoration(labelText: l10n.sortBy),
            items: [
              for (final sort in SmartSort.values)
                DropdownMenuItem(
                  value: sort,
                  child: Text(switch (sort) {
                    SmartSort.title => l10n.sortTitle,
                    SmartSort.recentlyAdded => l10n.sortRecentlyAdded,
                    SmartSort.mostPlayed => l10n.sortMostPlayed,
                    SmartSort.leastRecentlyPlayed => l10n.sortLeastRecentlyPlayed,
                    SmartSort.rating => l10n.sortRating,
                    SmartSort.random => l10n.sortRandom,
                  }),
                ),
            ],
            onChanged: (sort) => _sort = sort!,
          ),
          TextField(
            controller: _limit,
            decoration: InputDecoration(labelText: l10n.limitItems),
            keyboardType: TextInputType.number,
            inputFormatters: digits,
            onChanged: changed,
          ),
          const SizedBox(height: 24),
          if (matches != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(l10n.songCount(matches.length), textAlign: TextAlign.center),
            ),
          FilledButton(
            onPressed: definition == null || _name.text.trim().isEmpty
                ? null
                : () async {
                    await ref.read(repositoryProvider).createSmartPlaylist(_name.text.trim(), definition);
                    if (context.mounted) Navigator.pop(context);
                  },
            child: Text(l10n.create),
          ),
        ],
      ),
    );
  }
}
