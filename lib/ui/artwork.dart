import 'dart:typed_data';

import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../network/remote_covers.dart';
import '../network/remote_details.dart';
import '../network/remote_folder.dart';
import '../providers.dart';

/// Loads covers on demand and keeps a bounded number of them in memory.
final class ArtworkCache {
  ArtworkCache(this._load);

  static const _maxBytes = 24 * 1024 * 1024;

  final Future<Uint8List?> Function(ScannedFile file) _load;

  /// Least recently used first: Dart maps keep insertion order.
  final _entries = <String, ({Future<Uint8List?> image, int bytes})>{};
  int _bytes = 0;

  Future<Uint8List?> of(ScannedFile file) {
    final key = '${file.audioPath}\u0000${file.modifiedAtMs}';
    final cached = _entries.remove(key);
    if (cached != null) {
      _entries[key] = cached; // most recently used
      return cached.image;
    }
    final image = _load(file).catchError((Object error) {
      // The server may be there again when it is asked the next time.
      if (error is RemoteException) _entries.remove(key);
      return null;
    });
    _entries[key] = (image: image, bytes: 0);
    image.then((data) {
      final bytes = data?.length ?? 0;
      if (!_entries.containsKey(key)) return;
      _entries[key] = (image: image, bytes: bytes);
      _bytes += bytes;
      while (_bytes > _maxBytes && _entries.length > 1) {
        _bytes -= _entries.remove(_entries.keys.first)!.bytes;
      }
    });
    return image;
  }
}

final artworkCacheProvider = Provider((ref) {
  final source = ref.watch(mediaSourceProvider);
  return ArtworkCache((file) async {
    if (!file.isRemote) return source.artwork(file);
    if (file.isUnread) return null;
    // Nothing is kept of what was only played by the way.
    final isGuest = file.modifiedAtMs == 0;
    return isGuest
        ? (await ref.read(remoteDetailsProvider).load(file))?.cover
        : ref.read(remoteCoversProvider).of(file);
  });
});

/// Cover of [item], or a placeholder. Purely decorative: the text next to it carries the information.
final class Artwork extends ConsumerWidget {
  const Artwork(this.item, {super.key, this.size, this.radius = 8});

  final MediaItem? item;

  /// Edge length, or `null` to fill the available space.
  final double? size;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = this.item;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: item == null
              ? _Placeholder(seed: 0)
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final pixels = (constraints.biggest.longestSide * MediaQuery.devicePixelRatioOf(context)).ceil();
                    final placeholder = _Placeholder(
                      seed: (item.album ?? item.title).hashCode,
                      icon: item.file.kind == MediaKind.video ? Icons.movie_outlined : Icons.music_note,
                    );
                    return FutureBuilder(
                      key: ValueKey(item.id),
                      future: ref.watch(artworkCacheProvider).of(item.file),
                      builder: (context, snapshot) => switch (snapshot.data) {
                        null => placeholder,
                        // Decoding only as many pixels as are shown keeps huge covers harmless.
                        final data => Image(
                          image: ResizeImage(
                            MemoryImage(data),
                            width: pixels,
                            height: pixels,
                            policy: ResizeImagePolicy.fit,
                          ),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          errorBuilder: (_, _, _) => placeholder,
                        ),
                      },
                    );
                  },
                ),
        ),
      ),
    );
  }
}

/// Up to four different covers of [items] in one picture, for lists that have no cover of their own.
final class CoverCollage extends StatelessWidget {
  const CoverCollage(this.items, {super.key, this.size, this.radius = 8});

  final List<MediaItem> items;

  /// Like those of [Artwork].
  final double? size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final covers = <Object, MediaItem>{};
    // Far enough for a mix; a playlist can be much longer.
    for (final item in items.take(200)) {
      covers.putIfAbsent((item.album ?? item.title, item.groupingArtist), () => item);
      if (covers.length == 4) break;
    }
    if (covers.length < 4) return Artwork(covers.values.firstOrNull, size: size, radius: radius);
    final [a, b, c, d] = covers.values.toList();
    Widget row(MediaItem left, MediaItem right) => Expanded(
      child: Row(
        children: [
          for (final item in [left, right]) Expanded(child: Artwork(item, radius: 0)),
        ],
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Column(children: [row(a, b), row(c, d)]),
      ),
    );
  }
}

final class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.seed, this.icon = Icons.music_note});

  final IconData icon;
  final int seed;

  @override
  Widget build(BuildContext context) {
    final hue = 170.0 + seed.abs() % 130;
    final dark = Theme.of(context).brightness == Brightness.dark;
    Color tone(double hue, double lightness) => HSLColor.fromAHSL(1, hue % 360, 0.45, lightness).toColor();
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tone(hue, dark ? 0.36 : 0.78), tone(hue + 50, dark ? 0.2 : 0.62)],
        ),
      ),
      child: FractionallySizedBox(
        widthFactor: 0.45,
        heightFactor: 0.45,
        child: FittedBox(child: Icon(icon, color: Colors.white.withValues(alpha: 0.75))),
      ),
    );
  }
}
