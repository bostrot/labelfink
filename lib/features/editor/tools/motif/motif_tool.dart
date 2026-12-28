import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/model/label_element.dart';
import '../../../../design/keys.dart';
import '../../../../l10n/l10n.dart';
import '../../../motifs/motif_browser.dart';
import '../../editor_controller.dart';
import '../editor_tool.dart';

class MotifTool extends EditorTool {
  const MotifTool();

  @override
  IconData get icon => Icons.interests_rounded;

  @override
  String name(AppL10n l10n) => l10n.editorMotif;

  @override
  bool handles(LabelElement element) => element is MotifElement;

  /// The id of the motif the user takes.
  static Future<String?> pick(BuildContext context) =>
      showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => FractionallySizedBox(
          heightFactor: 0.9,
          child: MotifBrowser(onPick: (id) => context.pop(id)),
        ),
      );

  @override
  Future<void> add(BuildContext context, EditorController controller) async {
    final motif = await pick(context);
    if (motif == null) return;
    controller.add(
      MotifElement(
        id: controller.newId(),
        box: controller.centeredBox(72, 72),
        motifId: motif,
      ),
    );
  }

  @override
  Widget panel(
    BuildContext context,
    EditorController controller,
    LabelElement element,
  ) => Center(
    child: KeyButton(
      icon: icon,
      label: context.l10n.editorOtherMotif,
      onPressed: () async {
        final motif = await pick(context);
        if (motif == null) return;
        controller.update(
          MotifElement(id: element.id, box: element.box, motifId: motif),
        );
      },
    ),
  );
}
