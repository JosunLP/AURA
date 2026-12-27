import 'dart:async';

import 'package:aura_core/aura_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'cover_theme.dart';

void openLyrics(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => const CoverTheme(child: LyricsPage())));

/// Read only while someone looks at them.
final _lyricsProvider = FutureProvider.autoDispose<Lyrics?>((ref) async {
  final file = ref.watch(currentItemProvider.select((item) => item?.file));
  // Those of a whole album would not fit to one track.
  return file == null || file.isPassage ? null : ref.watch(mediaSourceProvider).lyrics(file);
}, retry: (_, _) => null);

/// Lyrics of whatever is playing.
final class LyricsPage extends ConsumerWidget {
  const LyricsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final item = ref.watch(currentItemProvider);
    final player = ref.read(playbackProvider.notifier);
    final playing = ref.watch(playbackProvider.select((state) => state.playing));
    final none = Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(l10n.lyricsNone, textAlign: TextAlign.center),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(item?.title ?? l10n.lyrics),
        actions: [
          IconButton(
            icon: Icon(playing ? Icons.pause : Icons.play_arrow),
            tooltip: playing ? l10n.pause : l10n.play,
            onPressed: player.toggle,
          ),
        ],
      ),
      body: SafeArea(
        child: ref
            .watch(_lyricsProvider)
            .when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => none,
              data: (lyrics) => lyrics == null ? none : _Lines(lyrics, key: ObjectKey(lyrics)),
            ),
      ),
    );
  }
}

final class _Lines extends ConsumerStatefulWidget {
  const _Lines(this.lyrics, {super.key});

  final Lyrics lyrics;

  @override
  ConsumerState<_Lines> createState() => _LinesState();
}

final class _LinesState extends ConsumerState<_Lines> {
  final _current = GlobalKey();

  /// Someone who scrolls wants to read elsewhere, so following waits a while.
  Timer? _reading;

  @override
  void initState() {
    super.initState();
    _follow(jump: true);
  }

  @override
  void dispose() {
    _reading?.cancel();
    super.dispose();
  }

  void _follow({bool jump = false}) => WidgetsBinding.instance.addPostFrameCallback((_) {
    final line = _current.currentContext;
    if (line == null || !line.mounted || (_reading?.isActive ?? false)) return;
    Scrollable.ensureVisible(
      line,
      alignment: 0.4,
      duration: jump || MediaQuery.disableAnimationsOf(line) ? Duration.zero : const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  });

  bool _onScroll(UserScrollNotification notification) {
    if (notification.direction != ScrollDirection.idle) {
      _reading?.cancel();
      _reading = Timer(const Duration(seconds: 5), _follow);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    final theme = Theme.of(context);
    final active = ref.watch(positionProvider.select(lyrics.lineAt));
    ref.listen(positionProvider.select(lyrics.lineAt), (_, _) => _follow());
    final style = theme.textTheme.titleLarge!;
    return NotificationListener<UserScrollNotification>(
      onNotification: _onScroll,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, line) in lyrics.lines.indexed)
              if (!lyrics.synced)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                  child: Text(line.text, style: theme.textTheme.bodyLarge),
                )
              else if (line.text.isEmpty)
                SizedBox(key: i == active ? _current : null, height: 24)
              else
                Semantics(
                  key: i == active ? _current : null,
                  selected: i == active,
                  button: true,
                  child: InkWell(
                    onTap: () {
                      _reading?.cancel();
                      ref.read(playbackProvider.notifier).seek(line.start!);
                    },
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      alignment: AlignmentDirectional.centerStart,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                      child: Text(
                        line.text,
                        // Weight as well as colour, so that colour is not the only sign.
                        style: i == active
                            ? style.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.bold)
                            : style.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
