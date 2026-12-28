import 'package:flutter/foundation.dart';

import '../../core/model/label_document.dart';
import '../../core/model/label_media.dart';
import '../../l10n/l10n.dart';

/// Sections of the template screen, in this order.
enum TemplateGroup {
  kitchen,
  around,
  cables,
  moving,
  office,
  children,
  garden,
  medicine;

  String name(AppL10n l10n) => switch (this) {
    kitchen => l10n.templatesGroupKitchen,
    around => l10n.templatesGroupAround,
    cables => l10n.templatesGroupCables,
    moving => l10n.templatesGroupMoving,
    office => l10n.templatesGroupOffice,
    children => l10n.templatesGroupChildren,
    garden => l10n.templatesGroupGarden,
    medicine => l10n.templatesGroupMedicine,
  };
}

/// A ready-made label. What people change first is the last element, because
/// the editor starts with that one selected.
@immutable
class LabelTemplate {
  const LabelTemplate({
    required this.id,
    required this.group,
    required this.name,
    required this.draw,
    this.long = false,
  });

  /// The same in every language.
  final String id;
  final TemplateGroup group;

  /// In the language of the app, like the words on the label.
  final String name;

  /// Laid out for this size of label.
  final LabelDocument Function(LabelMedia media) draw;

  /// Too much for labels shorter than 40 mm.
  final bool long;
}
