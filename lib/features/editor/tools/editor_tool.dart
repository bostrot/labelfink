import 'package:material_ui/material_ui.dart';

import '../../../core/model/label_element.dart';
import '../../../l10n/l10n.dart';
import '../editor_controller.dart';
import 'code/code_tool.dart';
import 'date/date_tool.dart';
import 'frame/frame_tool.dart';
import 'image/image_tool.dart';
import 'motif/motif_tool.dart';
import 'text/text_tool.dart';

/// One entry in the bar at the bottom of the editor. Every tool lives in its
/// own folder next to this file.
abstract class EditorTool {
  const EditorTool();

  IconData get icon;

  String name(AppL10n l10n);

  /// Whether [panel] is the one for this element.
  bool handles(LabelElement element);

  /// Asks for what is needed and adds an element with
  /// [EditorController.add]; does nothing when the user backs out.
  Future<void> add(BuildContext context, EditorController controller);

  /// The settings of the selected [element]. Changes go through
  /// [EditorController.update]; it is rebuilt after each one.
  Widget panel(
    BuildContext context,
    EditorController controller,
    LabelElement element,
  );
}

const editorTools = <EditorTool>[
  TextTool(),
  MotifTool(),
  ImageTool(),
  CodeTool(),
  FrameTool(),
  DateTool(),
];
