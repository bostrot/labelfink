import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_media.dart';
import '../../core/storage/label_check.dart';
import '../settings/usual_media.dart';

/// The size of a new label: the roll in the printer, or the size chosen in the
/// settings.
final currentMediaProvider = Provider<LabelMedia>(
  (ref) =>
      ref.watch(printerProvider.select((state) => state.media)) ??
      ref.watch(usualMediaProvider).value ??
      LabelMedia.standard,
);

LabelMedia currentMedia(WidgetRef ref) => ref.read(currentMediaProvider);

final _random = Random();

String newLabelId() =>
    '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
    '${_random.nextInt(1 << 20).toRadixString(36)}';

/// The saved label that looks just like [label], or else [label]: printing
/// "Salt" once a week should not fill the list with it.
LabelDocument savedTwin(List<LabelDocument> saved, LabelDocument label) {
  final content = labelContent(label);
  for (final other in saved) {
    if (other.elements.length == label.elements.length &&
        labelContent(other.copyWith(name: label.name)) == content) {
      return other;
    }
  }
  return label;
}
