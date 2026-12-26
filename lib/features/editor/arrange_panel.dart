import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../design/colors.dart';
import '../../l10n/l10n.dart';
import 'editor_controller.dart';
import 'element_words.dart';

/// Moves, sizes and turns the selected element with buttons only.
class ArrangePanel extends StatelessWidget {
  const ArrangePanel({required this.controller, super.key});

  final EditorController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final element = controller.selected;
      if (element == null) return const SizedBox.shrink();
      final l10n = context.l10n;
      final id = element.id;
      _Key turn(IconData icon, String name, double degrees) =>
          _Key(icon, name, () => controller.turn(id, degrees));
      _Key nudge(IconData icon, String name, int x, int y) =>
          _Key(icon, name, () => controller.nudge(id, x, y), repeats: true);
      _Key grow(IconData icon, String name, double w, double h) =>
          _Key(icon, name, () => controller.grow(id, w, h), repeats: true);
      _Key align(IconData icon, String name, AlignTo to) =>
          _Key(icon, name, () => controller.align(id, to));
      return Column(
        children: [
          // Left and right on the label are the same in every language.
          Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
              children: [
                _keys([
                  nudge(Icons.arrow_back_rounded, l10n.editorNudgeLeft, -1, 0),
                  nudge(
                    Icons.arrow_forward_rounded,
                    l10n.editorNudgeRight,
                    1,
                    0,
                  ),
                  nudge(Icons.arrow_upward_rounded, l10n.editorNudgeUp, 0, -1),
                  nudge(
                    Icons.arrow_downward_rounded,
                    l10n.editorNudgeDown,
                    0,
                    1,
                  ),
                  turn(Icons.rotate_left_rounded, l10n.editorTurnLeft(15), -15),
                  turn(
                    Icons.rotate_right_rounded,
                    l10n.editorTurnRight(15),
                    15,
                  ),
                  turn(
                    Icons.rotate_90_degrees_cw_rounded,
                    l10n.editorTurnRight(90),
                    90,
                  ),
                ]),
                _keys([
                  if (EditorController.keepsRatio(element)) ...[
                    grow(Icons.remove_rounded, l10n.editorSmaller, -2, -2),
                    grow(Icons.add_rounded, l10n.editorLarger, 2, 2),
                  ] else ...[
                    grow(
                      Icons.unfold_less_rounded,
                      l10n.editorNarrower,
                      -2,
                      0,
                    ).sideways,
                    grow(
                      Icons.unfold_more_rounded,
                      l10n.editorWider,
                      2,
                      0,
                    ).sideways,
                    grow(Icons.unfold_less_rounded, l10n.editorLower, 0, -2),
                    grow(Icons.unfold_more_rounded, l10n.editorHigher, 0, 2),
                  ],
                  _Key(
                    Icons.flip_to_front_rounded,
                    l10n.editorToFront,
                    () => controller.restack(id, front: true),
                  ),
                  _Key(
                    Icons.flip_to_back_rounded,
                    l10n.editorToBack,
                    () => controller.restack(id, front: false),
                  ),
                  align(
                    Icons.fit_screen_rounded,
                    l10n.editorFill,
                    AlignTo.fill,
                  ),
                ]),
                _keys([
                  align(
                    Icons.align_horizontal_left_rounded,
                    l10n.editorAlignLeft,
                    AlignTo.left,
                  ),
                  align(
                    Icons.align_horizontal_center_rounded,
                    l10n.editorAlignMiddle,
                    AlignTo.centerX,
                  ),
                  align(
                    Icons.align_horizontal_right_rounded,
                    l10n.editorAlignRight,
                    AlignTo.right,
                  ),
                  align(
                    Icons.align_vertical_top_rounded,
                    l10n.editorAlignTop,
                    AlignTo.top,
                  ),
                  align(
                    Icons.align_vertical_center_rounded,
                    l10n.editorAlignCenter,
                    AlignTo.centerY,
                  ),
                  align(
                    Icons.align_vertical_bottom_rounded,
                    l10n.editorAlignBottom,
                    AlignTo.bottom,
                  ),
                ]),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
            child: Semantics(
              liveRegion: true,
              child: Text(
                elementPlace(l10n, element.box),
                textAlign: TextAlign.center,
                style: context.text.bodySmall,
              ),
            ),
          ),
        ],
      );
    },
  );

  static Widget _keys(List<Widget> keys) =>
      Wrap(alignment: WrapAlignment.center, children: keys);
}

/// An icon button that can go on while it is held down.
class _Key extends StatefulWidget {
  const _Key(
    this.icon,
    this.name,
    this.onPressed, {
    this.repeats = false,
    this.quarter = false,
  });

  final IconData icon;
  final String name;
  final VoidCallback onPressed;
  final bool repeats;

  /// Shows the icon lying on its side.
  final bool quarter;

  _Key get sideways =>
      _Key(icon, name, onPressed, repeats: repeats, quarter: true);

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  Timer? _timer;

  void _hold() => _timer = Timer.periodic(
    const Duration(milliseconds: 60),
    (_) => widget.onPressed(),
  );

  void _release() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = RotatedBox(
      quarterTurns: widget.quarter ? 1 : 0,
      child: Icon(
        widget.icon,
        semanticLabel: widget.repeats ? widget.name : null,
      ),
    );
    if (!widget.repeats) {
      return IconButton(
        tooltip: widget.name,
        onPressed: widget.onPressed,
        icon: icon,
      );
    }
    // No tooltip here: it would take the long press.
    return GestureDetector(
      excludeFromSemantics: true,
      onLongPressStart: (_) => _hold(),
      onLongPressEnd: (_) => _release(),
      onLongPressCancel: _release,
      child: IconButton(onPressed: widget.onPressed, icon: icon),
    );
  }
}
