import '../../core/model/cable_fold.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_media.dart';
import '../../l10n/l10n.dart';
import '../home/new_label.dart';
import 'label_template.dart';
import 'template_sheet.dart';

/// All ready-made labels in the language of the app.
List<LabelTemplate> labelTemplates(AppL10n l10n) {
  final mirrored = l10n.localeName.startsWith('ar');
  LabelTemplate make(
    TemplateGroup group,
    String id,
    String name,
    LabelDocument Function(TemplateSheet sheet, String id) draw, {
    bool long = false,
  }) => LabelTemplate(
    id: 'template-$id',
    group: group,
    name: name,
    long: long,
    draw: (media) => draw(
      TemplateSheet(media, name: name, mirrored: mirrored),
      'template-$id',
    ),
  );

  const kitchen = TemplateGroup.kitchen;
  const around = TemplateGroup.around;
  const cables = TemplateGroup.cables;
  const moving = TemplateGroup.moving;
  const office = TemplateGroup.office;
  const children = TemplateGroup.children;
  const garden = TemplateGroup.garden;
  const medicine = TemplateGroup.medicine;
  final t = l10n;
  return [
    make(
      kitchen,
      'jar',
      t.templatesJar,
      (s, id) => s.pictureWithDate(
        id,
        'food-jam',
        t.templatesJarText,
        handwritten: true,
      ),
    ),
    make(
      kitchen,
      'leftovers',
      t.templatesLeftovers,
      (s, id) =>
          s.dateBelow(id, t.templatesLeftoversText, days: 3, pattern: 'MMMEd'),
    ),
    make(
      kitchen,
      'spice',
      t.templatesSpice,
      (s, id) => s.picture(id, 'spices-chilli', t.templatesSpiceText),
    ),
    make(
      kitchen,
      'frozen',
      t.templatesFrozen,
      (s, id) =>
          s.pictureWithDate(id, 'seasons-snowflake', t.templatesFrozenText),
    ),
    make(
      kitchen,
      'opened',
      t.templatesOpened,
      (s, id) => s.dateBelow(id, t.templatesOpened, motif: 'food-milk-carton'),
    ),
    make(
      kitchen,
      'pantry',
      t.templatesPantry,
      (s, id) => s.pictureWithDate(
        id,
        'food-flour',
        t.templatesPantryText,
        months: 6,
        pattern: 'yMMM',
      ),
    ),
    make(
      kitchen,
      'coffee',
      t.templatesCoffee,
      (s, id) => s.picture(
        id,
        'food-coffee-beans',
        t.templatesCoffee,
        handwritten: true,
      ),
    ),
    make(
      kitchen,
      'homemade',
      t.templatesHomemade,
      (s, id) =>
          s.framed(id, 'kitchen-pot', t.templatesHomemade, handwritten: true),
    ),
    make(
      kitchen,
      'lunch',
      t.templatesLunch,
      (s, id) => s.picture(id, 'kitchen-lunch-box', t.templatesLunchText),
    ),
    make(
      kitchen,
      'nuts',
      t.templatesNuts,
      (s, id) => s.loud(id, 'warnings-contains-nuts', t.templatesNuts),
    ),
    make(
      kitchen,
      'gluten-free',
      t.templatesGlutenFree,
      (s, id) => s.framed(id, 'warnings-gluten-free', t.templatesGlutenFree),
    ),
    make(
      around,
      'flag-network',
      t.templatesFlagNetwork,
      (s, id) => s.cable(
        id,
        'cables-network',
        t.templatesCableText,
        const CableFold(),
      ),
      long: true,
    ),
    make(
      around,
      'flag-power',
      t.templatesFlagPower,
      (s, id) => s.cable(
        id,
        'cables-plug',
        t.templatesFlagPowerText,
        const CableFold(thicknessMm: CableFold.powerMm),
      ),
      long: true,
    ),
    make(
      around,
      'flag-charger',
      t.templatesFlagCharger,
      (s, id) => s.cable(
        id,
        'cables-usb-charger',
        t.templatesFlagChargerText,
        const CableFold(thicknessMm: CableFold.thinMm),
      ),
      long: true,
    ),
    make(
      around,
      'flag-monitor',
      t.templatesFlagMonitor,
      (s, id) => s.cable(id, 'cables-monitor', 'HDMI 1', const CableFold()),
      long: true,
    ),
    make(
      around,
      'flag-ends',
      t.templatesFlagEnds,
      (s, id) => s.cable(
        id,
        'cables-network',
        t.templatesCableText,
        CableFold(otherEnd: t.templatesFlagEndsText),
      ),
      long: true,
    ),
    make(
      around,
      'wrap-network',
      t.templatesWrapNetwork,
      (s, id) => s.cable(
        id,
        null,
        t.templatesFlagEndsText,
        const CableFold(style: CableStyle.wrap),
      ),
    ),
    make(
      cables,
      'cable',
      t.templatesCable,
      (s, id) =>
          s.picture(id, 'cables-network', t.templatesCableText, narrow: true),
    ),
    make(
      cables,
      'charger',
      t.templatesCharger,
      (s, id) => s.pictureWithLine(
        id,
        'cables-usb-charger',
        t.templatesChargerText,
        t.templatesCharger,
        lineFirst: true,
      ),
    ),
    make(
      cables,
      'hdmi',
      t.templatesHdmi,
      (s, id) =>
          s.picture(id, 'cables-hdmi-cable', t.templatesHdmiText, narrow: true),
    ),
    make(
      cables,
      'unplug',
      t.templatesUnplug,
      (s, id) => s.loud(id, 'cables-plug', t.templatesUnplug),
    ),
    make(
      cables,
      'fuse',
      t.templatesFuse,
      (s, id) => s.badge(id, 'F3', t.templatesRoom),
    ),
    make(
      cables,
      'port',
      t.templatesPort,
      (s, id) => s.badge(id, '12', t.templatesStudy),
    ),
    make(
      cables,
      'wifi',
      t.templatesWifi,
      (s, id) => s.qr(id, 'WIFI:T:WPA;S:Guest;P:password;;', t.templatesWifi),
    ),
    make(
      cables,
      'charged',
      t.templatesCharged,
      (s, id) =>
          s.dateBelow(id, t.templatesCharged, motif: 'cables-battery-charging'),
    ),
    make(
      cables,
      'backup',
      t.templatesBackup,
      (s, id) => s.pictureWithDate(id, 'cables-hard-disk', t.templatesBackup),
    ),
    make(
      moving,
      'box',
      t.templatesBox,
      (s, id) => s.framed(id, 'moving-box', t.templatesBoxText),
    ),
    make(
      moving,
      'box-number',
      t.templatesBoxNumber,
      (s, id) => s.badge(id, '1', t.templatesRoom),
    ),
    make(
      moving,
      'fragile',
      t.templatesFragile,
      (s, id) => s.loud(id, 'moving-fragile', t.templatesFragile),
    ),
    make(
      moving,
      'this-way-up',
      t.templatesThisWayUp,
      (s, id) => s.between(id, 'moving-this-way-up', t.templatesThisWayUp),
    ),
    make(
      moving,
      'heavy',
      t.templatesHeavy,
      (s, id) => s.pictureWithLine(
        id,
        'moving-heavy',
        t.templatesBooks,
        t.templatesHeavy,
      ),
    ),
    make(
      moving,
      'open-first',
      t.templatesOpenFirst,
      (s, id) => s.framed(id, 'moving-open-first', t.templatesOpenFirst),
    ),
    make(
      moving,
      'bedroom',
      t.templatesBedroom,
      (s, id) => s.picture(id, 'moving-bed', t.templatesBedroom),
    ),
    make(
      moving,
      'give-away',
      t.templatesGiveAway,
      (s, id) => s.picture(id, 'moving-give-away', t.templatesGiveAway),
    ),
    make(
      office,
      'folder',
      t.templatesFolder,
      (s, id) => s.pictureWithDate(
        id,
        'office-folder',
        t.templatesFolderText,
        pattern: 'y',
      ),
    ),
    make(
      office,
      'qr',
      t.templatesQr,
      (s, id) => s.qr(id, 'https://example.org', t.templatesQrText),
    ),
    make(
      office,
      'address',
      t.templatesAddress,
      (s, id) => s.lines(id, t.templatesAddressText),
    ),
    make(
      office,
      'owner',
      t.templatesOwner,
      (s, id) => s.band(id, t.templatesOwner, t.templatesName),
    ),
    make(
      office,
      'inventory',
      t.templatesInventory,
      (s, id) => s.barcode(id, 'A-0012', t.templatesInventory),
      long: true,
    ),
    make(
      office,
      'taxes',
      t.templatesTaxes,
      (s, id) =>
          s.pictureWithDate(id, 'office-tax', t.templatesTaxes, pattern: 'y'),
    ),
    make(
      office,
      'paid',
      t.templatesPaid,
      (s, id) => s.pictureWithDate(id, 'office-paid', t.templatesPaid),
    ),
    make(
      office,
      'todo',
      t.templatesTodo,
      (s, id) => s.picture(id, 'office-todo', t.templatesTodo),
    ),
    make(
      office,
      'keep-until',
      t.templatesKeepUntil,
      (s, id) => s.dateBelow(
        id,
        t.templatesKeepUntil,
        motif: 'office-archive-box',
        months: 120,
        pattern: 'yMMM',
      ),
    ),
    make(
      office,
      'quiet',
      t.templatesQuiet,
      (s, id) => s.loud(id, 'warnings-quiet', t.templatesQuiet),
    ),
    make(
      children,
      'name-tag',
      t.templatesNameTag,
      (s, id) =>
          s.framed(id, 'animals-fox', t.templatesName, handwritten: true),
    ),
    make(
      children,
      'school',
      t.templatesSchool,
      (s, id) => s.pictureWithLine(
        id,
        'children-school',
        t.templatesSchoolText,
        t.templatesName,
      ),
    ),
    make(
      children,
      'bottle',
      t.templatesBottle,
      (s, id) => s.picture(
        id,
        'children-drink-bottle',
        t.templatesBottle,
        handwritten: true,
      ),
    ),
    make(
      children,
      'toys',
      t.templatesToys,
      (s, id) => s.picture(id, 'children-blocks', t.templatesToysText),
    ),
    make(
      children,
      'clothes',
      t.templatesClothes,
      (s, id) => s.picture(id, 'seasons-coat', t.templatesClothesText),
    ),
    make(
      children,
      'gift',
      t.templatesGift,
      (s, id) =>
          s.framed(id, 'seasons-gift', t.templatesGiftText, handwritten: true),
    ),
    make(
      children,
      'birthday',
      t.templatesBirthday,
      (s, id) => s.picture(
        id,
        'seasons-birthday-cake',
        t.templatesBirthday,
        handwritten: true,
      ),
    ),
    make(
      children,
      'well-done',
      t.templatesWellDone,
      (s, id) => s.between(id, 'children-star', t.templatesWellDone),
    ),
    make(
      garden,
      'seedling',
      t.templatesSeedling,
      (s, id) =>
          s.pictureWithDate(id, 'garden-seedling', t.templatesSeedlingText),
    ),
    make(
      garden,
      'herb',
      t.templatesHerb,
      (s, id) =>
          s.picture(id, 'spices-basil', t.templatesHerbText, handwritten: true),
    ),
    make(
      garden,
      'seeds',
      t.templatesSeeds,
      (s, id) => s.pictureWithDate(
        id,
        'garden-seed-packet',
        t.templatesSeedsText,
        pattern: 'y',
      ),
    ),
    make(
      garden,
      'bulbs',
      t.templatesBulbs,
      (s, id) => s.picture(id, 'garden-tulip', t.templatesBulbsText),
    ),
    make(
      garden,
      'little-water',
      t.templatesLittleWater,
      (s, id) => s.picture(id, 'garden-little-water', t.templatesLittleWater),
    ),
    make(
      garden,
      'fertilised',
      t.templatesFertilised,
      (s, id) =>
          s.dateBelow(id, t.templatesFertilised, motif: 'garden-fertilizer'),
    ),
    make(
      garden,
      'compost',
      t.templatesCompost,
      (s, id) => s.framed(id, 'garden-compost', t.templatesCompost),
    ),
    make(
      medicine,
      'first-aid',
      t.templatesFirstAid,
      (s, id) => s.loud(id, 'health-first-aid-kit', t.templatesFirstAid),
    ),
    make(
      medicine,
      'morning',
      t.templatesMorning,
      (s, id) => s.picture(id, 'health-morning', t.templatesMorning),
    ),
    make(
      medicine,
      'evening',
      t.templatesEvening,
      (s, id) => s.picture(id, 'health-evening', t.templatesEvening),
    ),
    make(
      medicine,
      'medicine-opened',
      t.templatesMedicineOpened,
      (s, id) => s.dateBelow(id, t.templatesOpened, motif: 'health-syrup'),
    ),
    make(
      medicine,
      'use-by',
      t.templatesUseBy,
      (s, id) => s.dateBelow(
        id,
        t.templatesUseBy,
        motif: 'health-ointment',
        months: 3,
      ),
    ),
    make(
      medicine,
      'with-food',
      t.templatesWithFood,
      (s, id) => s.picture(id, 'health-with-food', t.templatesWithFood),
    ),
    make(
      medicine,
      'allergy',
      t.templatesAllergy,
      (s, id) => s.loud(id, 'warnings-alert', t.templatesAllergy),
    ),
    make(
      medicine,
      'keep-away',
      t.templatesKeepAway,
      (s, id) => s.framed(id, 'warnings-children', t.templatesKeepAway),
    ),
  ];
}

/// A cable label to start with, for the button on the home screen.
LabelDocument newCableLabel(AppL10n l10n, LabelMedia media) =>
    labelTemplates(l10n)
        .firstWhere((template) => template.id == 'template-flag-network')
        .draw(media)
        .copyWith(id: newLabelId(), name: '');

/// The few shown on the home screen, one or two of each kind.
List<LabelDocument> starterTemplates(
  AppL10n l10n, {
  LabelMedia media = LabelMedia.standard,
}) {
  const chosen = [
    'jar',
    'flag-network',
    'box',
    'leftovers',
    'qr',
    'name-tag',
    'seedling',
    'folder',
  ];
  final all = {
    for (final template in labelTemplates(l10n)) template.id: template,
  };
  return [for (final id in chosen) all['template-$id']!.draw(media)];
}
