import 'package:material_ui/material_ui.dart';

/// The colours of the app, named after the things they stand for.
///
/// A roll of labels is white paper on smooth backing paper: the screen is the
/// backing ([liner]), and only real labels are [paper] white. The finch gives
/// the rest: [wing] yellow for the one main action, [face] red for trouble.
@immutable
class FinkColors extends ThemeExtension<FinkColors> {
  const FinkColors({
    required this.liner,
    required this.sheet,
    required this.line,
    required this.ink,
    required this.inkSoft,
    required this.slot,
    required this.onSlot,
    required this.onSlotSoft,
    required this.wing,
    required this.wingEdge,
    required this.onWing,
    required this.teal,
    required this.face,
    required this.good,
    required this.paper,
  });

  static const light = FinkColors(
    liner: Color(0xffdfe8ea),
    sheet: Color(0xfff4f8f8),
    line: Color(0xffb9cace),
    ink: Color(0xff12262b),
    inkSoft: Color(0xff435b64),
    slot: Color(0xff17323a),
    onSlot: Color(0xfff1f7f7),
    onSlotSoft: Color(0xffa9c1c7),
    wing: Color(0xffffc629),
    wingEdge: Color(0xffc98f00),
    onWing: Color(0xff1f1700),
    teal: Color(0xff0a626a),
    face: Color(0xffb92b19),
    good: Color(0xff1c6b3c),
    paper: Color(0xffffffff),
  );

  static const dark = FinkColors(
    liner: Color(0xff0d1b1f),
    sheet: Color(0xff172b31),
    line: Color(0xff34505a),
    ink: Color(0xffe8f1f1),
    inkSoft: Color(0xffa9c0c5),
    slot: Color(0xff1f3b43),
    onSlot: Color(0xfff1f7f7),
    onSlotSoft: Color(0xffa9c1c7),
    wing: Color(0xffffc629),
    wingEdge: Color(0xff9c6f00),
    onWing: Color(0xff1f1700),
    teal: Color(0xff6fd0d6),
    face: Color(0xffff9482),
    good: Color(0xff7fd6a0),
    paper: Color(0xfff5f6f2),
  );

  final Color liner;
  final Color sheet;
  final Color line;
  final Color ink;
  final Color inkSoft;

  /// The printer's dark mouth, on the home screen.
  final Color slot;
  final Color onSlot;
  final Color onSlotSoft;
  final Color wing;
  final Color wingEdge;
  final Color onWing;
  final Color teal;
  final Color face;
  final Color good;
  final Color paper;

  /// What is printed: always near black, also in the dark theme.
  static const Color print = Color(0xff14181a);

  @override
  FinkColors copyWith() => this;

  @override
  FinkColors lerp(FinkColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return FinkColors(
      liner: mix(liner, other.liner),
      sheet: mix(sheet, other.sheet),
      line: mix(line, other.line),
      ink: mix(ink, other.ink),
      inkSoft: mix(inkSoft, other.inkSoft),
      slot: mix(slot, other.slot),
      onSlot: mix(onSlot, other.onSlot),
      onSlotSoft: mix(onSlotSoft, other.onSlotSoft),
      wing: mix(wing, other.wing),
      wingEdge: mix(wingEdge, other.wingEdge),
      onWing: mix(onWing, other.onWing),
      teal: mix(teal, other.teal),
      face: mix(face, other.face),
      good: mix(good, other.good),
      paper: mix(paper, other.paper),
    );
  }
}

extension FinkTheme on BuildContext {
  FinkColors get colors => Theme.of(this).extension<FinkColors>()!;
  TextTheme get text => Theme.of(this).textTheme;

  /// Free space below the last thing on a screen, above the phone's own keys.
  double get bottomRoom => Gap.xxl + MediaQuery.viewPaddingOf(this).bottom;
}

/// Distances and corners.
abstract final class Gap {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double xxl = 32;

  /// Left and right of every screen.
  static const double screen = 20;
}

abstract final class Corner {
  static const double key = 14;
  static const double card = 20;
}
