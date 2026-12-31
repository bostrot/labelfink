import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/model/label_document.dart';
import 'cable_design.dart';

/// Opens a label where it was made: the list of words, the simple screen for
/// cables, or the editor.
Future<void> openLabel(BuildContext context, LabelDocument label) =>
    context.push(
      label.series.others.isNotEmpty
          ? Routes.several
          : CableDesign.of(label) == null
          ? Routes.editor
          : Routes.cable,
      extra: label,
    );
