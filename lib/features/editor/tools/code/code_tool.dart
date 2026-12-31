import 'package:material_ui/material_ui.dart';

import '../../../../core/model/label_element.dart';
import '../../../../core/render/painters/code_painter.dart';
import '../../../../l10n/l10n.dart';
import '../../editor_controller.dart';
import '../../geometry.dart';
import '../editor_tool.dart';
import 'code_content.dart';
import 'code_panel.dart';

class CodeTool extends EditorTool {
  const CodeTool();

  @override
  IconData get icon => Icons.qr_code_2_rounded;

  @override
  String name(AppL10n l10n) => l10n.editorCode;

  @override
  bool handles(LabelElement element) => element is CodeElement;

  @override
  Future<void> add(BuildContext context, EditorController controller) async =>
      controller.add(
        CodeElement(
          id: controller.newId(),
          box: boxFor(controller, CodeKind.qr),
          data: '12345',
        ),
      );

  /// Bars as long as the label allows, everything else as high.
  static ElementBox boxFor(EditorController controller, CodeKind kind) {
    final area = controller.area;
    return CodePainter.isFlat(kind)
        ? controller.centeredBox(
            safeArea(controller.label.media, controller.label.cable).width,
            72,
          )
        : controller.centeredBox(area.height, area.height);
  }

  /// The same code as another kind, with what of its content still makes
  /// sense there.
  static CodeElement changed(
    EditorController controller,
    CodeElement code,
    CodeKind kind,
  ) {
    final content = CodeContent.read(code.data);
    final loose = content is TextContent || content is LinkContent;
    final data = switch (kind) {
      CodeKind.qr => code.data,
      CodeKind.ean13 =>
        RegExp(r'^\d{1,13}$').hasMatch(code.data) ? code.data : '',
      CodeKind.code128 || CodeKind.dataMatrix =>
        loose && CodePainter.isValid(kind, code.data) ? code.data : '',
    };
    final flat = CodePainter.isFlat(kind);
    final next = code.copyWith(kind: kind, data: data);
    return flat == CodePainter.isFlat(code.kind)
        ? next
        : next.copyWith(showText: flat).withBox(boxFor(controller, kind));
  }

  @override
  Widget panel(
    BuildContext context,
    EditorController controller,
    LabelElement element,
  ) => CodePanel(
    key: ValueKey(element.id),
    controller: controller,
    code: element as CodeElement,
  );
}
