import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../printer/practice_printer.dart';

/// Connects the practice printer and keeps it like a chosen one.
Future<void> startPractice(WidgetRef ref) async {
  final service = ref.read(printerServiceProvider);
  final settings = ref.read(settingsProvider.notifier);
  await service.connect(practicePrinter);
  await settings.change(
    (s) => s.copyWith(printer: () => practicePrinter, introDone: true),
  );
}
