import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/features/editor/editor_screen.dart';
import 'package:labelfink/features/settings/about_screen.dart';
import 'package:labelfink/features/settings/program_parts_screen.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/ios_device.dart';
import 'package:labelfink/printer/printer_transport.dart';
import 'package:material_ui/material_ui.dart';

import '../features/print/open_print.dart';
import '../support/harness.dart';

const _ios = TargetPlatformVariant({TargetPlatform.iOS});
const _android = TargetPlatformVariant({TargetPlatform.android});

/// What is different on iPhone and iPad.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  final calls = <String>[];
  setUp(() {
    calls.clear();
    for (final channel in [
      IosDevice.channel,
      const MethodChannel('plugins.flutter.io/url_launcher_ios'),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return null;
          });
    }
  });

  FakeTransport refused() =>
      FakeTransport()..ready = TransportReadiness.noPermission;

  for (final locale in appLocales) {
    testWidgets('Bluetooth refused: $locale', variant: _ios, (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final l10n = lookupAppL10n(locale);
      final app = await harness.pump(
        tester,
        at: Routes.connect,
        language: locale.languageCode,
        transport: refused(),
        size: const Size(375, 667),
      );
      expect(find.text(l10n.iosPermission), findsOneWidget);
      expect(find.text(l10n.iosSettings), findsOneWidget);
      expect(find.text(l10n.connectRetry), findsNothing);
      expect(tester.takeException(), isNull);
      await app.close(tester);
    });

    testWidgets('no word of Android: $locale', variant: _ios, (tester) async {
      final app = await harness.pump(
        tester,
        at: Routes.settings,
        language: locale.languageCode,
        size: const Size(800, 3000),
      );
      final context = tester.element(find.byType(Scaffold).last);
      for (final open in [PrivacyScreen.open, ProgramPartsScreen.open]) {
        open(context).ignore();
        await app.settle(tester);
        expect(find.textContaining('Android'), findsNothing);
        expect(find.textContaining('أندرويد'), findsNothing);
        await tester.binding.handlePopRoute();
        await app.settle(tester);
      }
      await app.close(tester);
    });
  }

  testWidgets('Android can still ask again', variant: _android, (tester) async {
    final app = await harness.pump(
      tester,
      at: Routes.connect,
      transport: refused(),
    );
    expect(find.textContaining('Nearby devices'), findsOneWidget);
    expect(find.text('Search again'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a swipe from the edge goes back', variant: _ios, (tester) async {
    final app = await harness.openPrint(tester);
    expect(find.text('Print 1 label'), findsOneWidget);
    await tester.dragFrom(const Offset(5, 400), const Offset(350, 0));
    await app.settle(tester);
    expect(find.text('Print 1 label'), findsNothing);
    await app.close(tester);
  });

  testWidgets('the editor too, next to and on the label', variant: _ios, (
    tester,
  ) async {
    for (final y in [200.0, 380.0, 700.0]) {
      final app = await harness.pump(tester, at: Routes.home);
      await tap(tester, app, find.text('New label'), 12);
      expect(find.byType(EditorScreen), findsOneWidget);
      await tester.dragFrom(Offset(5, y), const Offset(350, 0));
      await app.settle(tester);
      expect(find.byType(EditorScreen), findsNothing, reason: 'from $y');
      await app.close(tester);
    }
  });

  testWidgets('an iPad on its side shows more than the label', variant: _ios, (
    tester,
  ) async {
    const size = Size(1180, 820);
    final app = await harness.pump(tester, at: Routes.home, size: size);
    expect(find.text('Templates').hitTestable(), findsOneWidget);
    await app.close(tester);
    final first = await harness.pump(tester, at: Routes.start, size: size);
    expect(tester.getSize(find.byType(LabelView).first).width, lessThan(640));
    expect(tester.takeException(), isNull);
    await first.close(tester);
  });

  Future<TestApp> printTen(WidgetTester tester) async {
    final app = await harness.openPrint(
      tester,
      transport: FakeTransport(printTime: const Duration(seconds: 5)),
    );
    for (var i = 1; i < 10; i++) {
      await tap(tester, app, find.byTooltip('More copies'), 1);
    }
    await tap(tester, app, find.text('Print 10 labels'));
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    return app;
  }

  void show(WidgetTester tester) => [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);

  testWidgets(
    'out of sight, printing ends after a whole label',
    variant: _ios,
    (tester) async {
      final app = await printTen(tester);
      expect(calls, ['beginPrinting']);
      await app.settle(tester, 290);
      // Before iOS stops the app, about 30 seconds after it was left.
      expect(calls, ['beginPrinting', 'endPrinting']);
      final printed = app.printer.prints.length;
      expect(printed, inInclusiveRange(2, 5));
      show(tester);
      await app.settle(tester, 100);
      expect(app.printer.prints, hasLength(printed));
      expect(find.text('$printed of 10 labels printed'), findsOneWidget);
      await app.close(tester);
    },
  );

  testWidgets('the time is kept for the last look', variant: _ios, (
    tester,
  ) async {
    final app = await harness.openPrint(
      tester,
      transport: FakeTransport()
        ..labelsLeft = 2
        ..emptyDelay = const Duration(seconds: 1),
    );
    await tap(tester, app, find.byTooltip('More copies'));
    await tap(tester, app, find.text('Print 2 labels'));
    await app.until(tester, find.text('Printed'));
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    expect(calls, ['beginPrinting']);
    await app.settle(tester, 60);
    expect(calls, ['beginPrinting', 'endPrinting']);
    show(tester);
    await app.settle(tester, 6);
    expect(find.text('1 of 2 labels printed'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('coming back in time prints them all', variant: _ios, (
    tester,
  ) async {
    final app = await printTen(tester);
    await app.settle(tester, 100);
    show(tester);
    await app.settle(tester, 900);
    expect(app.printer.prints, hasLength(10));
    await app.close(tester);
  });

  testWidgets('Android goes on out of sight', variant: _android, (
    tester,
  ) async {
    final app = await printTen(tester);
    await app.settle(tester, 900);
    expect(app.printer.prints, hasLength(10));
    expect(calls, isEmpty);
    await app.close(tester);
  });
}
