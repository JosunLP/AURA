import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../providers.dart';
import 'artwork.dart';
import 'collection_page.dart';
import 'cover_card.dart';

/// Where [group] comes from, and where it is found again after the library has changed.
Provider<List<MediaGroup>> _sourceOf(MediaGroup group) =>
    group.kind == GroupKind.album && group.items.first.file.kind != MediaKind.music
    ? spokenProvider
    : groupsProvider(group.kind);

void openGroup(BuildContext context, MediaGroup group) => openCollection(
  context,
  CollectionPage(
    title: group.name ?? AppLocalizations.of(context).unknown,
    subtitle: group.subtitle,
    kind: group.kind,
    canEdit: group.kind == GroupKind.album && group.name != null,
    items: (ref) => ref.watch(_sourceOf(group)).where((other) => other.key == group.key).firstOrNull?.items ?? const [],
  ),
);

/// The album or artist [item] belongs to, if it is known. Files without tags can belong to an album as well.
MediaGroup? groupOf(WidgetRef ref, MediaItem item, GroupKind kind) {
  if (item.isGuest || item.file.kind == MediaKind.video) return null;
  if (kind == GroupKind.artist && (item.file.kind != MediaKind.music || item.groupingArtist == null)) return null;
  final groups = ref.read(
    kind == GroupKind.album && item.file.kind != MediaKind.music ? spokenProvider : groupsProvider(kind),
  );
  return groups.where((group) => group.name != null && group.items.any((other) => other.id == item.id)).firstOrNull;
}

/// Tells albums apart that share a title, such as the first ones of some artists.
int? _yearOf(MediaGroup group) =>
    group.kind == GroupKind.album ? group.items.map((item) => item.file.year).nonNulls.firstOrNull : null;

final class GroupTile extends StatelessWidget {
  const GroupTile(this.group, {super.key});

  final MediaGroup group;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListTile(
      leading: group.kind == GroupKind.folder
          ? const SizedBox.square(dimension: 48, child: Icon(Icons.folder_outlined))
          : Artwork(group.items.first, size: 48, radius: group.kind == GroupKind.artist ? 24 : 8),
      title: Text(group.name ?? l10n.unknown, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [?group.subtitle, ?_yearOf(group), l10n.songCount(group.items.length)].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => openGroup(context, group),
    );
  }
}

CoverCard groupCard(BuildContext context, MediaGroup group) {
  final l10n = AppLocalizations.of(context);
  return CoverCard(
    item: group.items.first,
    title: group.name ?? l10n.unknown,
    subtitle: group.subtitle == null
        ? l10n.songCount(group.items.length)
        : [group.subtitle, ?_yearOf(group)].join(' · '),
    onTap: () => openGroup(context, group),
  );
}

/// The covers of [groups], as many side by side as there is room for.
final class SliverGroupGrid extends StatelessWidget {
  const SliverGroupGrid(this.groups, {super.key});

  static const _widest = 180.0;
  static const _gap = 12.0;

  final List<MediaGroup> groups;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    sliver: SliverLayoutBuilder(
      builder: (context, constraints) {
        final columns = ((constraints.crossAxisExtent + _gap) / (_widest + _gap)).ceil().clamp(2, 12);
        final width = (constraints.crossAxisExtent - _gap * (columns - 1)) / columns;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: _gap,
            mainAxisSpacing: _gap,
            mainAxisExtent: coverCardHeight(context, width),
          ),
          itemCount: groups.length,
          itemBuilder: (context, i) => groupCard(context, groups[i]),
        );
      },
    ),
  );
}
