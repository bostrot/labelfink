import '../model/label_document.dart';
import 'label_store.dart';

/// A store that can take labels as they are, dates included.
/// [LabelStore.save] sets a new date, which is wrong for undoing a deletion,
/// marking a favourite and restoring a backup.
abstract interface class ExactLabelStore implements LabelStore {
  /// Adds or replaces by id. Notifies once for all of them.
  Future<void> putAll(List<LabelDocument> labels);
}

extension PutBack on LabelStore {
  /// Like [ExactLabelStore.putAll]; a simpler store sets new dates instead,
  /// in the same order.
  Future<void> putBack(List<LabelDocument> labels) async {
    final store = this;
    if (store is ExactLabelStore) return store.putAll(labels);
    for (final label in labels.reversed) {
      await store.save(label);
    }
  }
}
