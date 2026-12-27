import 'dart:math' as math;

// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';

/// Persistent horizontal edge and vertical position for [BoyaFloatingBubble].
final class BoyaBubblePosition {
  /// Creates a bubble anchor snapped to either the left or right edge.
  const BoyaBubblePosition({
    this.snappedRight = true,
    this.verticalFraction = 0.78,
  });

  /// Whether the bubble rests against the right safe edge (`false` = left).
  final bool snappedRight;

  /// Relative vertical position (`0.0` = top safe edge, `1.0` = bottom).
  final double verticalFraction;
}

/// Draggable `48x48` floating bubble that opens the Boya inspector.
final class BoyaFloatingBubble extends StatefulWidget {
  /// Creates the floating bubble widget.
  const BoyaFloatingBubble({
    required this.hasUnreadErrors,
    required this.onTap,
    required this.initialPosition,
    required this.onPositionChanged,
    super.key,
  });

  /// Diameter of the bubble in logical pixels.
  static const double bubbleSize = 48.0;

  /// Minimum padding kept between the bubble and safe-area screen edges.
  static const double edgeMargin = 8.0;

  /// Whether to render the red unread error notification dot.
  final bool hasUnreadErrors;

  /// Callback invoked when the user taps the bubble.
  final VoidCallback onTap;

  /// Initial edge-snapped placement restored when the bubble reappears.
  final BoyaBubblePosition initialPosition;

  /// Called when a drag gesture finishes and snaps to a horizontal edge.
  final ValueChanged<BoyaBubblePosition> onPositionChanged;

  @override
  State<BoyaFloatingBubble> createState() => _BoyaFloatingBubbleState();
}

final class _BoyaFloatingBubbleState extends State<BoyaFloatingBubble> {
  bool _isDragging = false;
  double? _dragLeft;
  double? _dragTop;
  late BoyaBubblePosition _position = widget.initialPosition;

  @override
  void didUpdateWidget(covariant BoyaFloatingBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging && oldWidget.initialPosition != widget.initialPosition) {
      _position = widget.initialPosition;
    }
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        const size = BoyaFloatingBubble.bubbleSize;
        const margin = BoyaFloatingBubble.edgeMargin;

        final minX = padding.left + margin;
        final maxX = math.max(
          minX,
          constraints.maxWidth - padding.right - size - margin,
        );
        final minY = padding.top + margin;
        final maxY = math.max(
          minY,
          constraints.maxHeight - padding.bottom - size - margin,
        );

        final restLeft = _position.snappedRight ? maxX : minX;
        final restTop = minY + (maxY - minY) * _position.verticalFraction;

        final left = (_isDragging ? (_dragLeft ?? restLeft) : restLeft)
            .clamp(minX, maxX);
        final top =
            (_isDragging ? (_dragTop ?? restTop) : restTop).clamp(minY, maxY);

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            AnimatedPositioned(
              duration: _isDragging
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              left: left,
              top: top,
              width: size,
              height: size,
              child: Opacity(
                opacity: _isDragging ? 1.0 : 0.85,
                child: Semantics(
                  button: true,
                  label: 'Open Boya Inspector',
                  child: GestureDetector(
                    key: const Key('boya_floating_bubble'),
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onTap,
                    onPanStart: (_) {
                      setState(() {
                        _isDragging = true;
                        _dragLeft = left;
                        _dragTop = top;
                      });
                    },
                    onPanUpdate: (details) {
                      setState(() {
                        _dragLeft =
                            ((_dragLeft ?? left) + details.delta.dx).clamp(
                          minX,
                          maxX,
                        );
                        _dragTop = ((_dragTop ?? top) + details.delta.dy).clamp(
                          minY,
                          maxY,
                        );
                      });
                    },
                    onPanCancel: () {
                      if (!_isDragging) {
                        return;
                      }
                      setState(() {
                        _isDragging = false;
                        _dragLeft = null;
                        _dragTop = null;
                      });
                    },
                    onPanEnd: (_) {
                      final currentLeft = _dragLeft ?? left;
                      final currentTop = _dragTop ?? top;
                      final centerX = currentLeft + (size / 2);
                      final snappedRight = centerX >= constraints.maxWidth / 2;
                      final spanY = maxY - minY;
                      final fraction = spanY <= 0
                          ? 0.0
                          : ((currentTop - minY) / spanY).clamp(0.0, 1.0);
                      final updated = BoyaBubblePosition(
                        snappedRight: snappedRight,
                        verticalFraction: fraction,
                      );
                      setState(() {
                        _isDragging = false;
                        _dragLeft = null;
                        _dragTop = null;
                        _position = updated;
                      });
                      widget.onPositionChanged(updated);
                    },
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        Container(
                          width: size,
                          height: size,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colorScheme.inverseSurface,
                            boxShadow: const <BoxShadow>[
                              BoxShadow(
                                color: Color(0x40000000),
                                blurRadius: 8,
                                offset: Offset(0, 3),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.bug_report_outlined,
                            size: 22,
                            color: colorScheme.onInverseSurface,
                          ),
                        ),
                        if (widget.hasUnreadErrors)
                          Positioned(
                            right: -1,
                            top: -1,
                            child: Container(
                              key: const Key('boya_unread_error_badge'),
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colorScheme.surface,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
