import 'package:material_ui/material_ui.dart';

/// Makes a long list easy to get through: its scroll bar can be dragged, and shows meanwhile what is there.
///
/// [child] has to be a primary scroll view, all of whose entries have the same height.
final class FastScroll extends StatefulWidget {
  const FastScroll({super.key, required this.itemCount, this.labelOf, required this.child});

  final int itemCount;

  /// What to show for the entry at an index, usually its first letter; nothing if the order does not lend itself to it.
  final String? Function(int index)? labelOf;
  final Widget child;

  @override
  State<FastScroll> createState() => _FastScrollState();
}

final class _FastScrollState extends State<FastScroll> {
  static const _size = 64.0;

  final _controller = _LinkedController();

  /// How far down the list is (0–1).
  double _place = 0;

  /// Height of the finger, while there is one.
  double? _finger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.page = PrimaryScrollController.maybeOf(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? get _label {
    if (_finger == null || widget.itemCount == 0) return null;
    return widget.labelOf?.call((_place * widget.itemCount).floor().clamp(0, widget.itemCount - 1));
  }

  bool _onScroll(ScrollUpdateNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis == Axis.vertical && metrics.maxScrollExtent > 0) {
      _place = (metrics.pixels / metrics.maxScrollExtent).clamp(0, 1);
      if (_finger != null) setState(() {});
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        children: [
          NotificationListener<ScrollUpdateNotification>(
            onNotification: _onScroll,
            child: _Bar(
              controller: _controller,
              colors: theme.colorScheme,
              onDrag: (finger) => setState(() => _finger = finger),
              child: PrimaryScrollController(controller: _controller, child: widget.child),
            ),
          ),
          if (_label case final label?)
            Positioned(
              right: 56,
              top: (_finger! - _size / 2).clamp(0, (constraints.maxHeight - _size).clamp(0, double.infinity)),
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Container(
                    constraints: const BoxConstraints(minWidth: _size),
                    height: _size,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(_size / 2),
                    ),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        label,
                        textScaler: TextScaler.noScaling,
                        style: theme.textTheme.headlineMedium?.copyWith(color: theme.colorScheme.onPrimary),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Belongs to one list only: a scroll bar cannot be dragged if its controller has several, as that of the page does while
/// tabs change. The page still gets to know the list, so that a tap on the status bar of iOS leads back to the top.
final class _LinkedController extends ScrollController {
  ScrollController? page;
  final _linked = <ScrollPosition, ScrollController>{};

  @override
  void attach(ScrollPosition position) {
    super.attach(position);
    if (page case final page?) {
      page.attach(position);
      _linked[position] = page;
    }
  }

  @override
  void detach(ScrollPosition position) {
    _linked.remove(position)?.detach(position);
    super.detach(position);
  }
}

/// A scroll bar that tells where it is held, which the ones that come with Flutter keep to themselves.
final class _Bar extends RawScrollbar {
  const _Bar({required super.controller, required this.colors, required this.onDrag, required super.child})
    : super(
        interactive: true,
        thickness: 6,
        radius: const Radius.circular(3),
        minThumbLength: 48,
        crossAxisMargin: 2,
        timeToFade: const Duration(milliseconds: 1200),
      );

  final ColorScheme colors;
  final ValueChanged<double?> onDrag;

  @override
  RawScrollbarState<_Bar> createState() => _BarState();
}

final class _BarState extends RawScrollbarState<_Bar> {
  bool _held = false;

  void _hold(double? finger) {
    _held = finger != null;
    updateScrollbarPainter();
    widget.onDrag(finger);
  }

  @override
  void updateScrollbarPainter() {
    super.updateScrollbarPainter();
    scrollbarPainter
      ..color = _held ? widget.colors.primary : widget.colors.onSurfaceVariant.withValues(alpha: 0.6)
      ..thickness = _held ? 10 : 6;
  }

  @override
  void handleThumbPressStart(Offset localPosition) {
    super.handleThumbPressStart(localPosition);
    _hold(localPosition.dy);
  }

  @override
  void handleThumbPressUpdate(Offset localPosition) {
    super.handleThumbPressUpdate(localPosition);
    _hold(localPosition.dy);
  }

  @override
  void handleThumbPressEnd(Offset localPosition, Velocity velocity) {
    super.handleThumbPressEnd(localPosition, velocity);
    _hold(null);
  }
}
