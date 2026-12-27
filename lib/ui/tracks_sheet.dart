import 'package:aura_core/aura_core.dart' show decodeText;
import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/video.dart';
import '../providers.dart';

Future<void> showTracks(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => const _Tracks(),
);

/// Soundtracks and subtitles, and by how much they are out of step.
final class _Tracks extends ConsumerStatefulWidget {
  const _Tracks();

  @override
  ConsumerState<_Tracks> createState() => _TracksState();
}

/// Remembered while the sheet is closed.
final _delays = <TrackType, Duration>{};

/// To be called when a video is left.
void forgetTracks(VideoPlayback video) {
  _delays.clear();
  video.resetTracks();
}

final class _TracksState extends ConsumerState<_Tracks> {
  List<MediaTrack> _tracks = const [];

  VideoPlayback? get _video => switch (ref.read(engineProvider)) {
    final VideoPlayback video => video,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final tracks = await _video?.tracks() ?? const [];
    if (mounted) setState(() => _tracks = tracks);
  }

  Future<void> _select(TrackType type, String? id) async {
    await _video?.selectTrack(type, id);
    await _refresh();
  }

  Future<void> _open() async {
    final file = await openFile();
    if (file == null) return;
    // Longer than any subtitles; whatever this is, it need not be read.
    if (await file.length() > 5 * 1024 * 1024) return;
    await _video?.addSubtitles(decodeText(await file.readAsBytes()), title: file.name);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    Widget header(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
      child: Semantics(header: true, child: Text(title, style: text.titleMedium)),
    );
    Widget choice(String label, {required bool selected, required VoidCallback onTap}) => ListTile(
      leading: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked),
      selected: selected,
      title: Text(label),
      onTap: onTap,
    );
    List<Widget> choices(TrackType type) => [
      for (final track in _tracks.where((track) => track.type == type))
        choice(
          track.title == null && track.language == null
              ? l10n.track(track.id)
              : [?track.title, ?track.language].join(' · '),
          selected: track.selected,
          onTap: () => _select(type, track.id),
        ),
    ];
    Widget delay(TrackType type, String label) {
      final current = _delays[type] ?? Duration.zero;
      void change(int milliseconds) {
        final delay = current + Duration(milliseconds: milliseconds);
        setState(() => _delays[type] = delay);
        _video?.setDelay(type, delay);
      }

      return ListTile(
        title: Text(label),
        subtitle: Text(l10n.secondsPrecise((current.inMilliseconds / 1000).toStringAsFixed(1))),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(icon: const Icon(Icons.remove), tooltip: l10n.earlier, onPressed: () => change(-100)),
            IconButton(icon: const Icon(Icons.add), tooltip: l10n.later, onPressed: () => change(100)),
          ],
        ),
      );
    }

    final subtitles = choices(TrackType.subtitles);
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header(l10n.audioTracks),
            ...choices(TrackType.audio),
            delay(TrackType.audio, l10n.audioDelay),
            header(l10n.subtitles),
            choice(
              l10n.none,
              selected: !_tracks.any((track) => track.type == TrackType.subtitles && track.selected),
              onTap: () => _select(TrackType.subtitles, null),
            ),
            ...subtitles,
            ListTile(leading: const Icon(Icons.folder_open), title: Text(l10n.subtitlesFile), onTap: _open),
            delay(TrackType.subtitles, l10n.subtitleDelay),
          ],
        ),
      ),
    );
  }
}
