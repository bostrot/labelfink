import 'package:flutter/foundation.dart';

import '../core/model/label_document.dart';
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
    this.job,
    this.last,
    this.outcome,
    this.rests = const [],
    this.settling = false,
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

  /// The one at work, only while [printing].
  final PrintJob? job;

  /// How the last job ended when nothing of it is left to print, until
  /// [PrinterService.forgetLast] or the next job. Stays when the printer goes
  /// away. Never from the practice printer.
  final PrintOutcome? last;

  /// How the last job ended, whether somebody saw it or not, until the next
  /// one. Never from the practice printer.
  final PrintOutcome? outcome;

  /// Jobs that ended among their labels, newest first. Each stays until its
  /// rest is printed or [PrinterService.dropRest], whatever else is printed.
  final List<PrintOutcome> rests;

  /// The job is over, but the last look at the roll is still to come.
  final bool settling;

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
    PrintJob? Function()? job,
    PrintOutcome? Function()? last,
    PrintOutcome? Function()? outcome,
    List<PrintOutcome>? rests,
    bool? settling,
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
    job: job == null ? this.job : job(),
    last: last == null ? this.last : last(),
    outcome: outcome == null ? this.outcome : outcome(),
    rests: rests ?? this.rests,
    settling: settling ?? this.settling,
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
    this.label,
  }) : pages = null,
       names = null,
       _origin = null,
       start = 0;

  /// Labels that differ, such as numbered ones; each comes out once.
  PrintJob.series(
    List<MonoBitmap> this.pages, {
    required this.media,
    this.density = 12,
    this.anyRoll = false,
    this.label,
    this.names,
  }) : bitmap = pages.first,
       copies = pages.length,
       _origin = null,
       start = 0;

  const PrintJob._({
    required this.bitmap,
    required this.pages,
    required this.media,
    required this.copies,
    required this.density,
    required this.anyRoll,
    required this.label,
    required this.names,
    required this.start,
    required this._origin,
  });

  /// The same job without its first [start] labels. Counting goes on where it
  /// was: "Label 4 of 12". The dots are the same ones, so no number is
  /// skipped and none comes twice.
  PrintJob from(int start, {int? density, bool? anyRoll}) => PrintJob._(
    bitmap: bitmap,
    pages: pages,
    media: media,
    copies: copies,
    density: density ?? this.density,
    anyRoll: anyRoll ?? this.anyRoll,
    label: label,
    names: names,
    start: start,
    origin: origin,
  );

  final MonoBitmap bitmap;
  final List<MonoBitmap>? pages;
  final LabelMedia media;
  final int copies;

  /// Labels of this job that came out earlier.
  final int start;
  final PrintJob? _origin;

  /// The job this one is the rest of, or itself.
  PrintJob get origin => _origin ?? this;
  bool get isRest => _origin != null;

  /// What the dots were made from, to find the way back to it.
  final LabelDocument? label;

  /// How the labels of a series differ, such as `Box 4`.
  final List<String>? names;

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

  /// The app was closed in the middle of the job, see [RestStore].
  closed,

  /// The app was left before the labels were drawn, and for too long to begin
  /// without a new tap. Nothing was sent.
  left,

  /// A flag for a cable too thick for it would be empty. Nothing was sent.
  noRoom,
}

class PrintException implements Exception {
  const PrintException(
    this.failure, [
    this.status = PrinterStatus.unknown,
    this.done = 0,
    this.total = 1,
    this.maybe = 0,
  ]);

  final PrintFailure failure;
  final PrinterStatus status;

  /// Labels that came out for sure.
  final int done;
  final int total;

  /// How many of the ones after them may have come out as well.
  final int maybe;

  bool get doubt => maybe > 0;

  @override
  String toString() =>
      'PrintException: ${failure.name}, ${status.name}, $done of $total';
}

/// How a job ended.
@immutable
class PrintOutcome {
  const PrintOutcome(this.job, this.done, [this.problem]);

  final PrintJob job;

  /// Labels that came out for sure, with those from before [PrintJob.start].
  final int done;

  /// Null when all came out or someone stopped it.
  final PrintException? problem;

  int get total => job.copies;
  int get left => total - done;

  /// How many labels after [done] may have come out as well.
  int get maybe => problem?.maybe ?? 0;
  bool get doubt => maybe > 0;

  /// It ended somewhere among several labels, so there is a rest to print.
  bool get hasRest =>
      total > 1 && left > 0 && (done > 0 || doubt || job.isRest);
}

/// Remembers rests for when the app is closed. Never fails: printing goes on
/// without it.
abstract interface class RestStore {
  /// From the times before, newest first.
  List<PrintOutcome> get rests;

  /// How [rest] would have to be offered if the app were closed right now.
  /// Replaces what was kept of the same job.
  void keep(PrintOutcome rest);

  /// Nothing of [job] is left to offer.
  void drop(PrintJob job);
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
  /// running job goes on, and so does the last look after it.
  void rest();

  /// Also forgets the known printer.
  Future<void> disconnect();

  /// Asks for everything again.
  Future<void> refresh();

  /// Prints the copies one by one. Completes with the number of labels, those
  /// before [PrintJob.start] included, once the printer is ready again; fewer
  /// than asked for after [stopPrinting]. Throws [PrintException]. Nothing is
  /// ever sent a second time. The end is kept in [PrinterState.last] or
  /// [PrinterState.rests] too. An empty roll shows late, so a job that seemed
  /// fine can still get a rest a few seconds after it.
  Future<int> print(PrintJob job);

  /// The end of the last job was seen.
  void forgetLast();

  /// Nobody wants this rest any more.
  void dropRest(PrintOutcome rest);

  /// Lets the label at work come out, then ends the job.
  void stopPrinting();

  /// Throws when the printer did not take the setting.
  Future<void> setBeep({required bool on});

  /// Throws when the printer did not take the setting.
  Future<void> setAutoOff(AutoOff value);

  void dispose();
}
