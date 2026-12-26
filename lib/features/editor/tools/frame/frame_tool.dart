import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/model/label_element.dart';
import '../../../../core/render/painters/frame_painter.dart';
import '../../../../design/colors.dart';
import '../../../../design/keys.dart';
import '../../../../l10n/l10n.dart';
import '../../editor_controller.dart';
import '../../geometry.dart';
import '../editor_tool.dart';
import 'frame_key.dart';

class FrameTool extends EditorTool {
  const FrameTool();

  static const double _dividerHeight = 16;

  @override
  IconData get icon => Icons.crop_din_rounded;

  @override
  String name(AppL10n l10n) => l10n.editorFrame;

  @override
  bool handles(LabelElement element) => element is FrameElement;

  @override
  Future<void> add(BuildContext context, EditorController controller) async =>
      controller.add(
        FrameElement(
          id: controller.newId(),
          box: _around(controller),
          stroke: 4,
        ),
      );

  static ElementBox _around(EditorController controller) {
    final media = controller.label.media;
    return controller.centeredBox(
      media.dotsX - 2.0 * media.safeInset,
      media.dotsY - 4,
    );
  }

  static String shapeName(AppL10n l10n, FrameShape shape) => switch (shape) {
    FrameShape.rectangle => l10n.editorRectangle,
    FrameShape.rounded => l10n.editorRounded,
    FrameShape.ellipse => l10n.editorEllipse,
    FrameShape.line => l10n.editorLine,
    FrameShape.doubleFrame => l10n.frameDouble,
    FrameShape.dashedFrame => l10n.frameDashed,
    FrameShape.ticket => l10n.frameTicket,
    FrameShape.stamp => l10n.frameStamp,
    FrameShape.corners => l10n.frameCorners,
    FrameShape.tag => l10n.frameTag,
    FrameShape.dashedLine => l10n.frameDashedLine,
    FrameShape.dottedLine => l10n.frameDottedLine,
    FrameShape.doubleLine => l10n.frameDoubleLine,
    FrameShape.wave => l10n.frameWave,
    FrameShape.zigzag => l10n.frameZigzag,
  };

  /// A divider is flat and a frame is not: going from one to the other
  /// changes the box as well.
  static FrameElement _shaped(
    EditorController controller,
    FrameElement frame,
    FrameShape shape,
  ) {
    final next = frame.copyWith(shape: shape);
    final flat = FramePainter.isDivider(shape);
    if (flat == FramePainter.isDivider(frame.shape)) {
      return flat ? _roomy(controller, next) : next;
    }
    if (!flat) return next.withBox(_around(controller));
    return _roomy(
      controller,
      next.withBox(resized(frame.box, frame.box.width, _dividerHeight)),
    );
  }

  /// Thick waves need more height, or they become a bar.
  static FrameElement _roomy(EditorController controller, FrameElement frame) {
    final least = switch (frame.shape) {
      FrameShape.wave || FrameShape.zigzag => frame.stroke * 4,
      FrameShape.doubleLine => frame.stroke * 3 + 2,
      _ => frame.stroke + 2,
    };
    if (frame.box.height >= least) return frame;
    return frame.withBox(
      movedInto(
        onWholeDots(
          resized(frame.box, frame.box.width, math.max(_dividerHeight, least)),
        ),
        controller.area,
      ),
    );
  }

  @override
  Widget panel(
    BuildContext context,
    EditorController controller,
    LabelElement element,
  ) {
    final frame = element as FrameElement;
    final l10n = context.l10n;
    Widget row(List<Widget> children) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
      child: Row(spacing: Gap.s, children: children),
    );
    Widget shapes({required bool dividers}) => row([
      for (final shape in FrameShape.values)
        if (FramePainter.isDivider(shape) == dividers)
          FrameKey(
            shape: shape,
            name: shapeName(l10n, shape),
            selected: frame.shape == shape,
            onTap: () => controller.update(_shaped(controller, frame, shape)),
          ),
    ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.s,
      children: [
        shapes(dividers: false),
        shapes(dividers: true),
        row([
          for (final width in const [2.0, 4.0, 8.0])
            ChoiceKey(
              label: l10n.editorDots(width.round()),
              selected: frame.stroke == width,
              onTap: () {
                final next = frame.copyWith(stroke: width);
                controller.update(
                  FramePainter.isDivider(frame.shape)
                      ? _roomy(controller, next)
                      : next,
                );
              },
            ),
          if (FramePainter.canFill(frame.shape))
            ChoiceKey(
              label: l10n.frameFilled,
              selected: frame.filled,
              onTap: () =>
                  controller.update(frame.copyWith(filled: !frame.filled)),
            ),
        ]),
      ],
    );
  }
}
