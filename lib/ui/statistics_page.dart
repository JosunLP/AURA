import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'artwork.dart';
import 'cover_card.dart';
import 'format.dart';
import 'groups.dart';

final _summaryProvider = Provider.autoDispose<ListeningSummary>(
  (ref) => ListeningSummary.of(
    ref.watch(libraryProvider),
    artists: ref.watch(groupsProvider(GroupKind.artist)),
    albums: ref.watch(groupsProvider(GroupKind.album)),
  ),
);

/// What has been played most, from the counters the library keeps anyway.
final class StatisticsPage extends ConsumerWidget {
  const StatisticsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final summary = ref.watch(_summaryProvider);
    final songs = [for (final (:entry, plays: _) in summary.songs) entry];
    final numbers = NumberFormat.decimalPattern(l10n.localeName);
    final time = summary.time;

    List<Widget> section<T>(
      String title,
      List<Ranked<T>> ranked,
      Widget Function(int rank, T entry, String plays) row,
    ) => [
      if (ranked.isNotEmpty) SectionTitle(title),
      for (final (i, (:entry, :plays)) in ranked.indexed)
        _Share(plays / ranked.first.plays, child: row(i, entry, l10n.playedTimes(plays))),
    ];

    Widget group(int _, MediaGroup group, String plays) => _Row(
      item: group.items.first,
      round: group.kind == GroupKind.artist,
      title: group.name!,
      subtitle: [?group.subtitle, plays].join(' · '),
      onTap: () => openGroup(context, group),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.statistics)),
      body: summary.plays == 0
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(l10n.statisticsEmpty, textAlign: TextAlign.center),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Wrap(
                    spacing: 32,
                    runSpacing: 16,
                    children: [
                      _Figure(numbers.format(summary.plays), l10n.statisticsPlays),
                      _Figure(l10n.hoursMinutes(time.inHours, time.inMinutes.remainder(60)), l10n.statisticsTime),
                    ],
                  ),
                ),
                ...section(l10n.artists, summary.artists, group),
                ...section(l10n.albums, summary.albums, group),
                ...section(
                  l10n.songs,
                  summary.songs,
                  (rank, song, plays) => _Row(
                    item: song,
                    title: song.title,
                    subtitle: [artistOf(song, l10n), plays].join(' · '),
                    onTap: () => ref.read(playbackProvider.notifier).playItems(songs, startIndex: rank),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
                  child: Text(l10n.statisticsHint, style: Theme.of(context).textTheme.bodySmall),
                ),
              ],
            ),
    );
  }
}

final class _Figure extends StatelessWidget {
  const _Figure(this.value, this.label);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: theme.textTheme.headlineMedium?.copyWith(color: theme.colorScheme.primary)),
          Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

final class _Row extends StatelessWidget {
  const _Row({
    required this.item,
    this.round = false,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final MediaItem item;
  final bool round;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Artwork(item, size: 48, radius: round ? 24 : 8),
    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
    onTap: onTap,
  );
}

/// Shows below a row how it compares with the first one. The numbers are in the row itself.
final class _Share extends StatelessWidget {
  const _Share(this.share, {required this.child});

  final double share;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      child,
      Padding(
        padding: const EdgeInsets.only(left: 80, right: 24),
        child: ExcludeSemantics(
          child: LinearProgressIndicator(
            value: share,
            minHeight: 4,
            borderRadius: BorderRadius.circular(2),
            backgroundColor: Colors.transparent,
          ),
        ),
      ),
    ],
  );
}
