import 'package:flutter/foundation.dart';

import '../core/model/label_media.dart';
import '../core/render/mono_bitmap.dart';
import 'p21_protocol.dart';
import 'printer_transport.dart';

export 'p21_protocol.dart'
    show AutoOff, BatteryLevel, PrinterConfig, PrinterStatus;
export 'printer_transport.dart' show FoundPrinter, TransportReadiness;

enum PrinterConnection { none, connecting, connected, lost }

/// How far a job is.
@immutable
class PrintProgress {
  const PrintProgress(this.done, this.total, {this.stopping = false});

  /// Labels that came out for sure.
  final int done;
  final int total;

  /// Someone asked to stop; the label at work still comes out.
  final bool stopping;

  /// The label at work, counted from 1.
  int get current => done < total ? done + 1 : total;
}

/// Everything the screens know about the printer.
@immutable
class PrinterState {
  const PrinterState({
    this.connection = PrinterConnection.none,
    this.printer,
    this.status = PrinterStatus.unknown,
    this.battery,
    this.media,
    this.config,
    this.printing = false,
    this.progress,
    this.seeking = false,
  });

  final PrinterConnection connection;

  /// The chosen printer, also while it is away.
  final FoundPrinter? printer;
  final PrinterStatus status;
  final BatteryLevel? battery;

  /// The roll inside, when its tag could be read.
  final LabelMedia? media;
  final PrinterConfig? config;
  final bool printing;

  /// Only while [printing].
  final PrintProgress? progress;

  /// The printer is away and the app keeps trying to reach it.
  final bool seeking;

  bool get isConnected => connection == PrinterConnection.connected;
  bool get canPrint =>
      isConnected && !printing && status == PrinterStatus.ready;

  PrinterState copyWith({
    PrinterConnection? connection,
    FoundPrinter? printer,
    PrinterStatus? status,
    BatteryLevel? battery,
    LabelMedia? Function()? media,
    PrinterConfig? config,
    bool? printing,
    PrintProgress? Function()? progress,
    bool? seeking,
  }) => PrinterState(
    connection: connection ?? this.connection,
    printer: printer ?? this.printer,
    status: status ?? this.status,
    battery: battery ?? this.battery,
    media: media == null ? this.media : media(),
    config: config ?? this.config,
    printing: printing ?? this.printing,
    progress: progress == null ? this.progress : progress(),
    seeking: seeking ?? this.seeking,
  );
}

/// What to print: finished dots, nothing left to interpret.
@immutable
class PrintJob {
  const PrintJob({
    required this.bitmap,
    required this.media,
    this.copies = 1,
    this.density = 12,
    this.anyRoll = false,
  }) : pages = null;

  /// Labels that differ, such as numbered ones; each comes out once.
  PrintJob.series(
    List<MonoBitmap> this.pages, {
    required this.media,
    this.density = 12,
    this.anyRoll = false,
  }) : bitmap = pages.first,
       copies = pages.length;

  final MonoBitmap bitmap;
  final List<MonoBitmap>? pages;
  final LabelMedia media;
  final int copies;

  /// 1 (light) to 15 (dark).
  final int density;

  /// Print even though the roll in the printer has another size.
  final bool anyRoll;

  MonoBitmap page(int index) => pages?[index] ?? bitmap;
}

/// Whether [label] can go on [roll]. The tag tells the size of the paper but
/// not whether it is a cable flag.
bool rollFits(LabelMedia roll, LabelMedia label) {
  bool endless(LabelMedia media) => media.kind == MediaKind.continuous;
  return roll.widthMm == label.widthMm &&
      endless(roll) == endless(label) &&
      (endless(roll) || roll.lengthMm == label.lengthMm);
}

enum PrintFailure {
  /// Nothing was sent.
  notConnected,

  /// Another size is in the printer; nothing was sent. See
  /// [PrintJob.anyRoll].
  wrongRoll,

  /// The printer said why; see [PrintException.status].
  printer,

  /// The connection broke or no answer came. Labels may have come out, so
  /// the app never sends the job again by itself.
  uncertain,
}

class PrintException implements Exception {
  const PrintException(
    this.failure, [
    this.status = PrinterStatus.unknown,
    this.done = 0,
    this.total = 1,
  ]);

  final PrintFailure failure;
  final PrinterStatus status;

  /// Labels that came out for sure; the one after them may have as well.
  final int done;
  final int total;

  @override
  String toString() =>
      'PrintException: ${failure.name}, ${status.name}, $done of $total';
}

/// The printer as the screens see it.
abstract interface class PrinterService {
  ValueListenable<PrinterState> get state;

  Future<TransportReadiness> readiness({bool ask = false});

  Stream<List<FoundPrinter>> scan();

  /// Connects and reads status, roll, battery and settings.
  Future<void> connect(FoundPrinter printer);

  /// Remembers [printer] as the known one and keeps trying to reach it
  /// until it is there. Also starts asking again after [rest].
  void keep(FoundPrinter printer);

  /// The app is out of sight: no more questions and no more searching. A
  /// running job goes on.
  void rest();

  /// Also forgets the known printer.
  Future<void> disconnect();

  /// Asks for everything again.
  Future<void> refresh();

  /// Prints the copies one by one. Completes with the number of labels once
  /// the printer is ready again; fewer than asked for after [stopPrinting].
  /// Throws [PrintException]. Nothing is ever sent a second time.
  Future<int> print(PrintJob job);

  /// Lets the label at work come out, then ends the job.
  void stopPrinting();

  /// Throws when the printer did not take the setting.
  Future<void> setBeep({required bool on});

  /// Throws when the printer did not take the setting.
  Future<void> setAutoOff(AutoOff value);

  void dispose();
}
