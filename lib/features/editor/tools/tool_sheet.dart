import 'package:material_ui/material_ui.dart';

import '../../../design/colors.dart';
import '../editor_controller.dart';

/// Settings that need more room than the bar. The label stays visible above;
/// everything changed until the sheet closes is one step to undo.
Future<void> showToolSheet(
  BuildContext context,
  EditorController controller, {
  required String title,
  required WidgetBuilder builder,
}) async {
  controller.beginGesture();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    barrierColor: Colors.transparent,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          Gap.screen,
          Gap.s,
          Gap.screen,
          context.bottomRoom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Gap.m,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: context.text.titleLarge),
            ),
            builder(context),
          ],
        ),
      ),
    ),
  );
  if (context.mounted) controller.endGesture();
}
