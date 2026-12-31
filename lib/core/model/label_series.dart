import 'package:flutter/foundation.dart';

/// Makes one label many: the same design with other words, and how large the
/// words are on them.
@immutable
class LabelSeries {
  const LabelSeries({
    this.on,
    this.others = const [],
    this.sameSize = false,
    this.smaller = const [],
  });

  /// More than this is no job for a label printer: 200 take 17 minutes.
  static const int most = 200;

  /// Id of the text that changes from label to label.
  final String? on;

  /// Its words on the second label and all after it. Those of the first are
  /// on the label itself.
  final List<String> others;

  /// Text that fits itself into its box gets the same size on all labels, the
  /// largest at which each of them fits.
  final bool sameSize;

  /// Words that may be smaller than the fixed size, because they do not fit
  /// otherwise.
  final List<String> smaller;

  /// Whether it changes nothing.
  bool get isPlain => others.isEmpty && !sameSize && smaller.isEmpty;

  LabelSeries copyWith({
    String? on,
    List<String>? others,
    bool? sameSize,
    List<String>? smaller,
  }) => LabelSeries(
    on: on ?? this.on,
    others: others ?? this.others,
    sameSize: sameSize ?? this.sameSize,
    smaller: smaller ?? this.smaller,
  );

  Map<String, Object?> toJson() => {
    'on': ?on,
    if (others.isNotEmpty) 'others': others,
    if (sameSize) 'sameSize': true,
    if (smaller.isNotEmpty) 'smaller': smaller,
  };

  factory LabelSeries.fromJson(Map<String, Object?> json) {
    List<String> words(String key) => switch (json[key]) {
      final List<Object?> list => [...list.whereType<String>()],
      _ => const [],
    };
    return LabelSeries(
      on: switch (json['on']) {
        final String id => id,
        _ => null,
      },
      others: words('others'),
      sameSize: json['sameSize'] == true,
      smaller: words('smaller'),
    );
  }
}
