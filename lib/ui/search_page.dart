import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'media_tile.dart';

final class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.focus});

  final FocusNode? focus;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

final class _SearchPageState extends ConsumerState<SearchPage> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final library = ref.watch(libraryProvider);
    final index = ref.watch(searchIndexProvider).value;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: ListenableBuilder(
          listenable: _query,
          builder: (_, _) => SearchBar(
            controller: _query,
            focusNode: widget.focus,
            hintText: l10n.searchHint,
            leading: const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.search)),
            trailing: [
              if (_query.text.isNotEmpty)
                IconButton(icon: const Icon(Icons.clear), tooltip: l10n.delete, onPressed: _query.clear),
            ],
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: _query,
        builder: (context, _) {
          final hits = [for (final id in index?.search(_query.text) ?? const <int>[]) ?library[id]];
          if (hits.isEmpty) {
            return Center(child: Text(_query.text.trim().isEmpty || index == null ? l10n.searchHint : l10n.noResults));
          }
          return ListView.builder(
            itemExtent: tileExtent(context),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            itemCount: hits.length,
            itemBuilder: (_, i) => MediaTile(
              item: hits[i],
              onTap: () => ref.read(playbackProvider.notifier).playItems(hits, startIndex: i),
            ),
          );
        },
      ),
    );
  }
}
