import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../library/analysis.dart';
import '../playback/playback_controller.dart';
import '../playback/player_engine.dart';
import '../providers.dart';

Future<void> showAudioInfo(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => const _AudioInfo(),
);

final audioPathProvider = FutureProvider.autoDispose<AudioPath>((ref) {
  ref.watch(playbackProvider.select((state) => (state.currentId, state.playing)));
  return ref.watch(engineProvider).describe();
});

/// States what is known about the signal and claims nothing beyond that.
final class _AudioInfo extends ConsumerWidget {
  const _AudioInfo();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final path = ref.watch(audioPathProvider).value ?? const AudioPath();
    final sound = ref.watch(soundProvider);
    final replayGain = ref.watch(currentSettingsProvider.select((s) => s.replayGain)) != ReplayGainMode.off;
    final speed = ref.watch(playbackProvider.select((state) => state.speed));
    final equalizer = sound.equalizer.isActive;
    final channels = sound.mono || sound.balance != 0;
    final processed = equalizer || channels || replayGain || speed != 1 || path.isResampled;
    final id = ref.watch(playbackProvider.select((state) => state.currentId));
    final bpm = ref.watch(soundFactsProvider).value?[id]?.bpm;
    String state(bool on) => on ? l10n.on : l10n.off;
    String? khz(int? rate) => rate == null ? null : '${(rate / 1000).toStringAsFixed(rate % 1000 == 0 ? 0 : 1)} kHz';

    Widget section(String title, List<(String, String?)> rows) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(title, style: text.titleSmall)),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  if (label.isNotEmpty) Expanded(child: Text(label)),
                  Flexible(child: Text(value ?? '–')),
                ],
              ),
            ),
        ],
      ),
    );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.audioInfo, style: text.titleLarge),
            const SizedBox(height: 16),
            section(l10n.source, [
              (
                '',
                [
                  ?path.codec?.toUpperCase(),
                  ?path.sourceFormat,
                  ?khz(path.sourceRate),
                  if (path.sourceChannels != null) '${path.sourceChannels} ch',
                  if (path.bitrate != null) '${path.bitrate! ~/ 1000} kbit/s',
                ].join(' · '),
              ),
            ]),
            if (bpm != null) section(l10n.tempo, [('', l10n.bpm(bpm.round()))]),
            section(l10n.processing, [
              (l10n.equalizer, state(equalizer)),
              ('${l10n.balance} / ${l10n.mono}', state(channels)),
              ('ReplayGain', state(replayGain)),
              (l10n.speed, '$speed×'),
              (l10n.resampling, state(path.isResampled)),
            ]),
            section(l10n.output, [
              ('', [?khz(path.outputRate), ?path.outputFormat, ?path.outputDriver].join(' · ')),
            ]),
            section(l10n.bitPerfect, [('', processed ? l10n.bitPerfectNo : l10n.bitPerfectUnconfirmed)]),
          ],
        ),
      ),
    );
  }
}
