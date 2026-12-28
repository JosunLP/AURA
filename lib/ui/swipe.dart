import 'package:material_ui/material_ui.dart';

/// Follows a finger that swipes across [child] and tells where to. Every gesture needs a button as well: screen readers
/// cannot make it, and nobody is told about it.
final class Swipeable extends StatefulWidget {
  const Swipeable({super.key, this.onLeft, this.onRight, this.onUp, this.onDown, required this.child});

  final VoidCallback? onLeft;
  final VoidCallback? onRight;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final Widget child;

  @override
  State<Swipeable> createState() => _SwipeableState();
}

final class _SwipeableState extends State<Swipeable> {
  static const _far = 80.0;
  static const _fast = 500.0;

  double _moved = 0;
  bool _holding = false;

  void _endSideways(DragEndDetails details) {
    final action = _direction(_moved, details.primaryVelocity ?? 0, widget.onLeft, widget.onRight);
    _release();
    action?.call();
  }

  double _climbed = 0;

  void _endUpright(DragEndDetails details) {
    final action = _direction(_climbed, details.primaryVelocity ?? 0, widget.onUp, widget.onDown);
    _climbed = 0;
    action?.call();
  }

  /// A fast finger decides by its direction, a slow one by how far it got.
  static VoidCallback? _direction(double moved, double velocity, VoidCallback? back, VoidCallback? forth) {
    if (velocity.abs() >= _fast) return velocity < 0 ? back : forth;
    if (moved.abs() < _far) return null;
    return moved < 0 ? back : forth;
  }

  void _release() => setState(() {
    _moved = 0;
    _holding = false;
  });

  @override
  Widget build(BuildContext context) {
    final sideways = widget.onLeft != null || widget.onRight != null;
    final upright = widget.onUp != null || widget.onDown != null;
    final still = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      excludeFromSemantics: true,
      onHorizontalDragStart: sideways ? (_) => setState(() => _holding = true) : null,
      onHorizontalDragUpdate: sideways ? (details) => setState(() => _moved += details.delta.dx) : null,
      onHorizontalDragEnd: sideways ? _endSideways : null,
      onHorizontalDragCancel: sideways ? _release : null,
      onVerticalDragStart: upright ? (_) => _climbed = 0 : null,
      onVerticalDragUpdate: upright ? (details) => _climbed += details.delta.dy : null,
      onVerticalDragEnd: upright ? _endUpright : null,
      child: AnimatedContainer(
        duration: _holding || still ? Duration.zero : const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        // Lags behind the finger, as there is nothing beside it to be pulled in.
        transform: Matrix4.translationValues(still ? 0 : _moved * 0.4, 0, 0),
        child: widget.child,
      ),
    );
  }
}
