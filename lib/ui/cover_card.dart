import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'artwork.dart';

/// Height of a [CoverCard] of this [width] with the current text size.
double coverCardHeight(BuildContext context, double width) => width + 12 + MediaQuery.textScalerOf(context).scale(42);

/// A cover with two lines below it, as wide as there is room.
final class CoverCard extends StatelessWidget {
  const CoverCard({
    super.key,
    required this.cover,
    required this.title,
    required this.subtitle,
    this.progress,
    required this.onTap,
    this.onLongPress,
  });

  static const radius = 12.0;

  /// Usually an [Artwork] with [radius].
  final Widget cover;
  final String title;
  final String subtitle;

  /// How much has been heard (0–1), if that matters.
  final double? progress;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heard = progress;
    return InkWell(
      borderRadius: BorderRadius.circular(radius),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                cover,
                if (heard != null)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: LinearProgressIndicator(
                        value: heard,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(3),
                        backgroundColor: theme.colorScheme.surface,
                        semanticsLabel: AppLocalizations.of(context).heard((heard * 100).round()),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

final class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
    child: Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
  );
}

/// A titled row of [CoverCard]s that scrolls sideways; nothing at all if it is empty.
final class CoverShelf extends StatelessWidget {
  const CoverShelf({super.key, required this.title, required this.itemCount, required this.itemBuilder});

  static const _width = 136.0;

  final String title;
  final int itemCount;
  final CoverCard Function(BuildContext context, int index) itemBuilder;

  @override
  Widget build(BuildContext context) => itemCount == 0
      ? const SizedBox.shrink()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle(title),
            SizedBox(
              height: coverCardHeight(context, _width),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: itemCount,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) => SizedBox(width: _width, child: itemBuilder(context, i)),
              ),
            ),
          ],
        );
}
