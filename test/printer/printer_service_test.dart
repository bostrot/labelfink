import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/p21_printer_service.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:labelfink/printer/printer_transport.dart';

/// Runs in the test clock: real waiting times, no real waiting.
class _Play {
  _Play(this.tester) : printer = FakeTransport() {
    service = P21PrinterService(printer);
    service.state.addListener(() => states.add(service.state.value));
  }

  final WidgetTester tester;
  final FakeTransport printer;
  late final P21PrinterService service;
  final List<PrinterState> states = [];

  PrinterState get state => service.state.value;

  Future<void> wait(Duration time) async {
    const step = Duration(milliseconds: 50);
    for (var gone = Duration.zero; gone < time; gone += step) {
      await tester.pump(step);
    }
  }

  /// Lets time pass until [work] is over, five minutes at most.
  Future<T> done<T>(Future<T> work) async {
    var over = false;
    final watched = work.whenComplete(() => over = true)..ignore();
    for (var i = 0; !over && i < 6000; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(over, isTrue, reason: 'still not finished after five minutes');
    return watched;
  }

  Future<void> connect() => done(service.connect(printer.printers.first));

  /// What [work] throws.
  Future<E> error<E extends Object>(Future<Object?> work) async {
    try {
      await done(work);
    } on E catch (error) {
      return error;
    }
    fail('it should have failed');
  }

  Future<PrintException> failure(PrintJob job) => error(service.print(job));
}

void _play(String name, Future<void> Function(_Play play) body) =>
    testWidgets(name, (tester) async {
      final play = _Play(tester);
      await body(play);
      play.service.dispose();
      await tester.pump(const Duration(minutes: 5));
    });

void main() {
  final bitmap = MonoBitmap(320, 96)
    ..set(0, 0)
    ..set(200, 50);
  PrintJob job({
    int copies = 1,
    LabelMedia media = LabelMedia.standard,
    bool anyRoll = false,
  }) => PrintJob(
    bitmap: bitmap,
    media: media,
    copies: copies,
    density: 7,
    anyRoll: anyRoll,
  );
  const small = LabelMedia(widthMm: 14, lengthMm: 30);

  group('connecting', () {
    _play('reads everything', (play) async {
      await play.connect();
      expect(play.state.isConnected, isTrue);
      expect(play.state.canPrint, isTrue);
      expect(play.state.media, LabelMedia.standard);
      expect(play.state.battery!.percent, 75);
      expect(play.state.config!.firmware, '4.2.14');
    });

    _play('a printer that is away', (play) async {
      play.printer.away = true;
      await play.error<TransportException>(
        play.service.connect(play.printer.printers.first),
      );
      expect(play.state.connection, PrinterConnection.lost);
      expect(play.state.printer, play.printer.printers.first);
      expect(play.state.seeking, isFalse, reason: 'it was never the known one');
    });

    for (final question in ['\x1b!?', '\x1b!o', 'BATTERY?', 'CONFIG?']) {
      _play('lost at "${question.trim()}"', (play) async {
        play.printer.dropAt = question;
        await play.error<TransportException>(
          play.service.connect(play.printer.printers.first),
        );
        expect(play.state.connection, PrinterConnection.lost);
        expect(play.states.any((state) => state.isConnected), isFalse);
      });
    }

    _play('a printer without a status is none', (play) async {
      play.printer.deaf.add('\x1b!?');
      await play.error<TransportException>(
        play.service.connect(play.printer.printers.first),
      );
      expect(play.state.connection, PrinterConnection.lost);
    });

    _play('the other questions may stay open', (play) async {
      play.printer.deaf.addAll(['\x1b!o', 'BATTERY?', 'CONFIG?']);
      await play.connect();
      expect(play.state.canPrint, isTrue);
      expect(play.state.media, isNull);
      expect(play.state.battery, isNull);
      expect(play.state.config, isNull);
    });

    _play('a roll without a tag', (play) async {
      play.printer.tag = null;
      await play.connect();
      expect(play.state.media, isNull);
      expect(await play.done(play.service.print(job())), 1);
    });

    _play('the newest choice wins', (play) async {
      final [first, second] = play.printer.printers;
      final one = play.service.connect(first);
      one.ignore();
      await play.done(play.service.connect(second));
      await play.error<TransportException>(one);
      expect(play.state.isConnected, isTrue);
      expect(play.state.printer, second);
    });
  });

  group('connects again by itself', () {
    _play('after the connection broke', (play) async {
      await play.connect();
      await play.printer.link!.close();
      await play.wait(const Duration(milliseconds: 100));
      expect(play.state.connection, PrinterConnection.lost);
      expect(play.state.seeking, isTrue);
      await play.wait(const Duration(seconds: 4));
      expect(play.state.isConnected, isTrue);
      expect(play.state.seeking, isFalse);
      expect(play.printer.prints, isEmpty);
    });

    _play('when the printer is switched on later', (play) async {
      play.printer.away = true;
      play.service.keep(play.printer.printers.first);
      await play.wait(const Duration(seconds: 60));
      expect(play.printer.opened, inInclusiveRange(3, 6));
      expect(
        play.states.any((s) => s.connection == PrinterConnection.connecting),
        isFalse,
        reason: 'quiet attempts do not flicker',
      );
      play.printer.away = false;
      await play.wait(const Duration(seconds: 32));
      expect(play.state.isConnected, isTrue);
    });

    _play('gives up some day, and starts anew when asked', (play) async {
      play.printer.away = true;
      play.service.keep(play.printer.printers.first);
      await play.wait(const Duration(minutes: 15));
      expect(play.state.seeking, isFalse);
      final tried = play.printer.opened;
      expect(tried, 20);
      await play.wait(const Duration(minutes: 5));
      expect(play.printer.opened, tried);
      play.printer.away = false;
      play.service.keep(play.printer.printers.first);
      await play.wait(const Duration(seconds: 4));
      expect(play.state.isConnected, isTrue);
    });

    _play('waits for Bluetooth', (play) async {
      play.printer.ready = TransportReadiness.bluetoothOff;
      play.service.keep(play.printer.printers.first);
      await play.wait(const Duration(seconds: 20));
      expect(play.printer.opened, 0);
      play.printer.ready = TransportReadiness.ready;
      await play.wait(const Duration(seconds: 30));
      expect(play.state.isConnected, isTrue);
    });

    _play('not while the app is out of sight', (play) async {
      play.printer.away = true;
      play.service.keep(play.printer.printers.first);
      play.service.rest();
      await play.wait(const Duration(minutes: 2));
      expect(play.printer.opened, 0);
    });

    _play('not after the printer was forgotten', (play) async {
      await play.connect();
      await play.done(play.service.disconnect());
      await play.wait(const Duration(minutes: 2));
      expect(play.printer.opened, 1);
      expect(play.state.connection, PrinterConnection.none);
      expect(play.state.printer, isNull);
    });

    _play('notices a printer that went away silently', (play) async {
      await play.connect();
      play.printer
        ..away = true
        ..deaf.add('');
      await play.wait(const Duration(seconds: 90));
      expect(play.state.connection, PrinterConnection.lost);
    });
  });

  group('printing', () {
    _play('the printer gets exactly the dots of the renderer', (play) async {
      await play.connect();
      expect(await play.done(play.service.print(job())), 1);
      final print = play.printer.prints.single;
      expect(print.bitmap.dots, bitmap.dots);
      expect(print.copies, 1);
      expect(print.density, 7);
      expect(print.size, '14.0 mm,40.0 mm');
      expect(print.gap, '5.0 mm,0 mm');
      expect(play.state.canPrint, isTrue);
      expect(play.state.progress, isNull);
    });

    _play('copies come out one by one, with progress', (play) async {
      await play.connect();
      expect(await play.done(play.service.print(job(copies: 3))), 3);
      expect(play.printer.prints.map((print) => print.copies), [1, 1, 1]);
      final seen = [
        for (final state in play.states)
          if (state.progress case final progress?) progress.current,
      ];
      expect({...seen}, {1, 2, 3});
      expect(seen, [...seen]..sort());
    });

    _play('numbered labels keep their order', (play) async {
      await play.connect();
      final pages = [
        for (var i = 0; i < 3; i++) MonoBitmap(320, 96)..set(i * 10, 5),
      ];
      await play.done(
        play.service.print(PrintJob.series(pages, media: LabelMedia.standard)),
      );
      expect(
        [for (final print in play.printer.prints) print.bitmap.dots],
        [for (final page in pages) page.dots],
      );
    });

    _play('stops between two copies', (play) async {
      await play.connect();
      final printing = play.service.print(job(copies: 5));
      while (play.printer.prints.length < 2) {
        await play.wait(const Duration(milliseconds: 50));
      }
      play.service.stopPrinting();
      expect(play.state.progress!.stopping, isTrue);
      expect(await play.done(printing), 2);
      expect(play.printer.prints, hasLength(2));
      expect(play.state.canPrint, isTrue);
      // The next job knows nothing of it.
      expect(await play.done(play.service.print(job(copies: 2))), 2);
    });

    _play('the rest of a job goes on where it ended', (play) async {
      await play.connect();
      final pages = [
        for (var i = 0; i < 5; i++) MonoBitmap(320, 96)..set(100 + i, 40),
      ];
      final whole = PrintJob.series(pages, media: LabelMedia.standard);
      final printing = play.service.print(whole);
      while (play.printer.prints.length < 2) {
        await play.wait(const Duration(milliseconds: 50));
      }
      play.service.stopPrinting();
      await play.done(printing);
      final last = play.state.rests.single;
      expect((last.done, last.left, last.doubt), (2, 3, false));
      expect(last.hasRest, isTrue);
      play.states.clear();
      expect(await play.done(play.service.print(last.job.from(last.done))), 5);
      expect(
        play.states.map((state) => state.progress?.current).nonNulls.first,
        3,
      );
      expect(
        [for (final print in play.printer.prints) print.bitmap.dots],
        [for (final page in pages) page.dots],
      );
      expect(play.state.last!.left, 0);
      play.service.forgetLast();
      expect(play.state.last, isNull);
    });

    _play('the end of a job outlives the connection', (play) async {
      await play.connect();
      final printing = play.service.print(job(copies: 3))..ignore();
      while (play.printer.prints.length < 2) {
        await play.wait(const Duration(milliseconds: 50));
      }
      await play.printer.link!.close();
      await play.error<PrintException>(printing);
      await play.done(play.service.disconnect());
      await play.connect();
      final last = play.state.rests.single;
      expect((last.done, last.left, last.doubt), (1, 2, true));
    });

    _play('a lid opened between two labels leaves a doubt', (play) async {
      await play.connect();
      play.service.state.addListener(() {
        if (play.state.progress?.done == 2) {
          play.printer.status = PrinterStatus.lidOpen;
        }
      });
      final problem = await play.failure(job(copies: 4));
      expect((problem.done, problem.maybe), (1, 1));
      expect(play.printer.prints, hasLength(2));
    });

    _play('an empty roll noticed late leaves a doubt', (play) async {
      await play.connect();
      play.service.state.addListener(() {
        if (play.state.progress?.done == 2) {
          play.printer.status = PrinterStatus.noPaper;
        }
      });
      final problem = await play.failure(job(copies: 4));
      expect((problem.done, problem.doubt), (1, true));
      expect(play.printer.prints, hasLength(2));
    });

    for (final late in [500, 1500, 3000]) {
      final delay = Duration(milliseconds: late);
      _play('empty after two, noticed $late ms later', (play) async {
        await play.connect();
        play.printer
          ..labelsLeft = 2
          ..emptyDelay = delay;
        final problem = await play.failure(job(copies: 5));
        expect(problem.status, PrinterStatus.noPaper);
        // The second one too, not only the one sent into the empty printer.
        expect((problem.done, problem.maybe), (1, 2));
        final rest = play.state.rests.single;
        expect((rest.done, rest.maybe), (1, 2));
      });

      _play('stopped, then empty $late ms later', (play) async {
        await play.connect();
        play.printer
          ..labelsLeft = 2
          ..emptyDelay = delay;
        final printing = play.service.print(job(copies: 5));
        while (play.printer.prints.length < 2) {
          await play.wait(const Duration(milliseconds: 50));
        }
        play.service.stopPrinting();
        expect(await play.done(printing), 2);
        await play.wait(const Duration(seconds: 8));
        final rest = play.state.rests.single;
        expect((rest.done, rest.maybe), (1, 1));
      });

      _play('all printed, then empty $late ms later', (play) async {
        await play.connect();
        play.printer
          ..labelsLeft = 2
          ..emptyDelay = delay;
        expect(await play.done(play.service.print(job(copies: 2))), 2);
        expect(play.state.last!.left, 0);
        play.service.forgetLast();
        await play.wait(const Duration(seconds: 8));
        expect(play.state.last, isNull);
        final rest = play.state.rests.single;
        expect((rest.done, rest.maybe), (1, 1));
      });
    }

    for (final empty in [true, false]) {
      _play('out of sight after the last label, empty: $empty', (play) async {
        await play.connect();
        play.printer
          ..labelsLeft = empty ? 2 : 100
          ..emptyDelay = const Duration(seconds: 1);
        expect(await play.done(play.service.print(job(copies: 2))), 2);
        expect(play.state.settling, isTrue);
        play.service.rest();
        await play.wait(const Duration(seconds: 7));
        expect(play.state.settling, isFalse);
        expect(
          [for (final rest in play.state.rests) (rest.done, rest.maybe)],
          [if (empty) (1, 1)],
        );
        // Then it leaves the printer alone.
        play.states.clear();
        await play.wait(const Duration(minutes: 2));
        expect(play.states, isEmpty);
      });
    }

    _play('lost after the last label, back with a new roll', (play) async {
      await play.connect();
      expect(await play.done(play.service.print(job(copies: 2))), 2);
      play.printer.away = true;
      await play.printer.link!.close();
      await play.wait(const Duration(minutes: 1));
      play.printer.away = false;
      await play.wait(const Duration(minutes: 1));
      expect(play.state.status, PrinterStatus.ready);
      final rest = play.state.rests.single;
      expect((rest.done, rest.maybe), (1, 1));
      expect(rest.problem!.failure, PrintFailure.uncertain);
    });

    _play('lost for a moment only: no question', (play) async {
      await play.connect();
      expect(await play.done(play.service.print(job(copies: 2))), 2);
      await play.printer.link!.close();
      await play.wait(const Duration(minutes: 1));
      expect(play.state.isConnected, isTrue);
      expect(play.state.rests, isEmpty);
    });

    _play('another printer says nothing about the labels', (play) async {
      await play.connect();
      expect(await play.done(play.service.print(job(copies: 2))), 2);
      await play.done(play.service.connect(play.printer.printers.last));
      await play.wait(const Duration(seconds: 10));
      final rest = play.state.rests.single;
      expect((rest.done, rest.maybe), (1, 1));
    });

    _play('a roll changed right after the last label', (play) async {
      await play.connect();
      expect(await play.done(play.service.print(job(copies: 2))), 2);
      await play.wait(const Duration(milliseconds: 700));
      play.printer.status = PrinterStatus.lidOpen;
      await play.wait(const Duration(seconds: 3));
      play.printer.status = PrinterStatus.ready;
      await play.wait(const Duration(seconds: 20));
      expect(play.state.status, PrinterStatus.ready);
      final rest = play.state.rests.single;
      expect((rest.done, rest.maybe), (1, 1));
    });

    _play('a roll taken out later puts nothing in doubt', (play) async {
      await play.connect();
      expect(await play.done(play.service.print(job(copies: 2))), 2);
      await play.wait(const Duration(seconds: 8));
      play.printer.status = PrinterStatus.noPaper;
      await play.wait(const Duration(seconds: 40));
      expect(play.state.status, PrinterStatus.noPaper);
      expect(play.state.rests, isEmpty);
      expect(play.state.last!.left, 0);
    });

    _play('a rest outlives other jobs, until it is dropped', (play) async {
      await play.connect();
      final printing = play.service.print(job(copies: 5));
      await play.wait(const Duration(seconds: 1));
      play.service.stopPrinting();
      expect(await play.done(printing), 1);
      await play.wait(const Duration(seconds: 8));
      play.printer.status = PrinterStatus.lidOpen;
      await play.failure(job());
      expect(play.state.rests.single.left, 4);
      play.printer.status = PrinterStatus.ready;
      expect(await play.done(play.service.print(job())), 1);
      final rest = play.state.rests.single;
      expect(rest.left, 4);
      // Answered with the very first label, and then nothing was sent.
      play.printer.status = PrinterStatus.lidOpen;
      await play.failure(rest.job.from(0));
      expect(play.state.rests.single.left, 5);
      play.service.dropRest(play.state.rests.single);
      expect(play.state.rests, isEmpty);
    });

    _play('a second tap is no second job', (play) async {
      await play.connect();
      final printing = play.service.print(job());
      final again = await play.failure(job());
      expect(again.failure, PrintFailure.printer);
      expect(again.status, PrinterStatus.busy);
      expect(await play.done(printing), 1);
      expect(play.printer.prints, hasLength(1));
    });

    _play('lost while a job and a setting wait their turn', (play) async {
      await play.connect();
      final asking = play.service.refresh()..ignore();
      final setting = play.service.setBeep(on: false)..ignore();
      final printing = play.service.print(job())..ignore();
      await play.printer.link!.close();
      await play.error<TransportException>(asking);
      await play.error<TransportException>(setting);
      final problem = await play.error<PrintException>(printing);
      expect(problem.failure, PrintFailure.notConnected);
      expect(play.printer.prints, isEmpty);
    });

    _play('without a connection nothing is sent', (play) async {
      final problem = await play.failure(job());
      expect(problem.failure, PrintFailure.notConnected);
    });
  });

  group('trouble', () {
    for (final status in PrinterStatus.values) {
      if (status == PrinterStatus.ready) continue;
      _play('${status.name} before: says so, sends nothing', (play) async {
        await play.connect();
        play.printer.status = status;
        final problem = await play.failure(job());
        expect(problem.failure, PrintFailure.printer);
        expect(problem.status, status);
        expect(problem.done, 0);
        expect(play.printer.prints, isEmpty);
        expect(play.state.printing, isFalse);
        expect(play.state.status, status);
      });

      if (status.isWorking) continue;
      _play('${status.name} after two of four labels', (play) async {
        await play.connect();
        // The third job is on its way when it happens.
        play.service.state.addListener(() {
          if (play.printer.prints.length == 3) play.printer.status = status;
        });
        final problem = await play.failure(job(copies: 4));
        expect(problem.failure, PrintFailure.printer);
        expect(problem.status, status);
        // The roll may have been empty one label earlier.
        expect((problem.done, problem.maybe), (1, 2));
        expect(problem.total, 4);
        expect(play.printer.prints, hasLength(3));
      });
    }

    _play('a closed lid is noticed soon', (play) async {
      await play.connect();
      play.printer.status = PrinterStatus.lidOpen;
      await play.wait(const Duration(seconds: 32));
      expect(play.state.status, PrinterStatus.lidOpen);
      play.printer
        ..status = PrinterStatus.ready
        ..tag = const [1, 0x12, 3, 0, 3, 1, 0x12, 0x12, 0x15, 30, 15, 14];
      await play.wait(const Duration(seconds: 3));
      expect(play.state.status, PrinterStatus.ready);
      expect(play.state.media!.lengthMm, 30, reason: 'a new roll went in');
    });

    _play('the last label on the roll counts as printed', (play) async {
      await play.connect();
      play.printer
        ..labelsLeft = 1
        ..emptyDelay = const Duration(seconds: 1);
      expect(await play.done(play.service.print(job())), 1);
      await play.wait(const Duration(seconds: 3));
      expect(play.state.status, PrinterStatus.noPaper);
    });

    _play('the roll ends in the middle', (play) async {
      await play.connect();
      play.printer.labelsLeft = 2;
      final problem = await play.failure(job(copies: 5));
      expect(problem.status, PrinterStatus.noPaper);
      expect((problem.done, problem.maybe), (0, 2));
      expect(play.printer.prints, hasLength(2));
    });

    _play('a motor that never stops', (play) async {
      await play.connect();
      play.service.state.addListener(() {
        if (play.printer.prints.isNotEmpty) {
          play.printer.status = PrinterStatus.busy;
        }
      });
      final problem = await play.failure(job(copies: 2));
      expect(problem.failure, PrintFailure.uncertain);
      expect(play.printer.prints, hasLength(1));
    });
  });

  group('connection lost, and never a second time sent:', () {
    for (final (line, after, prints, failure) in [
      ('\x1b!o', false, 0, PrintFailure.notConnected),
      ('\x1b!?', false, 0, PrintFailure.notConnected),
      ('SIZE', false, 0, PrintFailure.uncertain),
      ('DENSITY', false, 0, PrintFailure.uncertain),
      ('CLS', true, 0, PrintFailure.uncertain),
      ('BITMAP', false, 0, PrintFailure.uncertain),
      ('PRINT', false, 0, PrintFailure.uncertain),
      ('PRINT', true, 1, PrintFailure.uncertain),
    ]) {
      final name = line.replaceAll('\x1b', 'ESC ');
      _play('${after ? 'after' : 'at'} $name', (play) async {
        await play.connect();
        play.printer
          ..dropAt = line
          ..dropAfter = after;
        final problem = await play.failure(job(copies: 3));
        expect(problem.failure, failure);
        expect(problem.done, 0);
        expect(play.printer.prints, hasLength(prints));
        expect(play.state.printing, isFalse);
        // It connects again, and still prints nothing.
        await play.wait(const Duration(minutes: 1));
        expect(play.state.isConnected, isTrue);
        expect(play.printer.prints, hasLength(prints));
      });
    }

    _play('while the second of three is printed', (play) async {
      await play.connect();
      final printing = play.service.print(job(copies: 3))..ignore();
      while (play.printer.prints.length < 2) {
        await play.wait(const Duration(milliseconds: 50));
      }
      await play.printer.link!.close();
      final problem = await play.error<PrintException>(printing);
      expect(problem.failure, PrintFailure.uncertain);
      expect(problem.done, 1);
      expect(problem.total, 3);
      await play.wait(const Duration(minutes: 1));
      expect(play.printer.prints, hasLength(2));
    });
  });

  group('the roll', () {
    _play('another size: nothing is sent', (play) async {
      await play.connect();
      final problem = await play.failure(job(media: small));
      expect(problem.failure, PrintFailure.wrongRoll);
      expect(play.printer.prints, isEmpty);
    });

    _play('changed since the last look', (play) async {
      play.printer.tag = null;
      await play.connect();
      play.printer.tag = const [
        1, 0x12, 3, 0, 3, 1, 0x12, 0x12, 0x15, 50, 15, 14, //
      ];
      final problem = await play.failure(job());
      expect(problem.failure, PrintFailure.wrongRoll);
      expect(play.state.media!.lengthMm, 50);
    });

    _play('another size on purpose, with the gap of the roll', (play) async {
      await play.connect();
      const endless = LabelMedia(
        widthMm: 14,
        lengthMm: 40,
        gapMm: 0,
        kind: MediaKind.continuous,
      );
      await play.done(play.service.print(job(media: endless, anyRoll: true)));
      expect(play.printer.prints.single.gap, '5.0 mm,0 mm');
    });

    test('what fits', () {
      const cable = LabelMedia(
        widthMm: 14,
        lengthMm: 75,
        kind: MediaKind.cable,
        tailMm: 47,
      );
      const long = LabelMedia(widthMm: 14, lengthMm: 75);
      const tape = LabelMedia(
        widthMm: 12,
        lengthMm: 99,
        gapMm: 0,
        kind: MediaKind.continuous,
      );
      expect(rollFits(LabelMedia.standard, LabelMedia.standard), isTrue);
      expect(rollFits(LabelMedia.standard, small), isFalse);
      expect(rollFits(long, cable), isTrue);
      expect(rollFits(tape, tape.copyWith(lengthMm: 40)), isTrue);
      expect(
        rollFits(tape, const LabelMedia(widthMm: 12, lengthMm: 99)),
        isFalse,
      );
    });
  });

  group('settings', () {
    _play('are written and read back', (play) async {
      await play.connect();
      await play.done(play.service.setBeep(on: false));
      await play.done(play.service.setAutoOff(AutoOff.minutes60));
      expect(play.state.config!.beep, isFalse);
      expect(play.state.config!.autoOff, AutoOff.minutes60);
    });

    _play('a setting the printer ignores is no success', (play) async {
      await play.connect();
      play.printer.deaf.add('TIMER');
      await play.error<TransportException>(
        play.service.setAutoOff(AutoOff.never),
      );
      expect(play.state.config!.autoOff, AutoOff.minutes30);
    });
  });
}
