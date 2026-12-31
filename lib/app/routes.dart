/// Every address in the app. Go there with `context.go` or `context.push`.
abstract final class Routes {
  static const start = '/start';

  // In the bottom bar.
  static const home = '/home';
  static const saved = '/saved';
  static const motifs = '/motifs';
  static const settings = '/settings';

  /// Pass a [LabelDocument] as `extra`, or the bytes of a picture for a new
  /// label with it; without one a new label opens.
  static const editor = '/editor';

  /// Pass a [LabelDocument] made by `CableDesign`; without one a new cable
  /// label opens.
  static const cable = '/cable';

  /// Many labels with one design. Pass a [LabelDocument] as `extra`; without
  /// one an empty list opens.
  static const several = '/several';

  /// Pass a [LabelDocument] as `extra`, or a [PrintOutcome] to go on with it.
  static const print = '/print';

  static const templates = '/templates';
  static const printer = '/printer';
  static const connect = '/connect';
  static const licenses = '/settings/licenses';
}
