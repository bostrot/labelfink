import 'dart:async';

import 'package:labelfink/app/routes.dart';
import 'package:go_router/go_router.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/render/label_renderer.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';

/// The print screen on top of the home screen, as in real life.
extension OpenPrint on Harness {
  Future<TestApp> openPrint(
    WidgetTester tester, {
    LabelDocument? label,
    FakeTransport? transport,
    FoundPrinter? printer = const FoundPrinter(id: 'fake-p21', name: 'P21'),
    String language = 'en',
    Size size = const Size(412, 892),
    ThemeMode theme = ThemeMode.light,
    DateTime Function()? now,
    RestStore? rests,
    LabelRenderer Function(LabelRenderer real)? renderer,
  }) async {
    final app = await pump(
      tester,
      at: Routes.home,
      transport: transport,
      printer: printer,
      language: language,
      size: size,
      theme: theme,
      now: now,
      rests: rests,
      renderer: renderer,
    );
    unawaited(
      tester
          .element(find.byType(Scaffold).last)
          .push(Routes.print, extra: label ?? LabelDocument.text('a', 'Box')),
    );
    await app.settle(tester);
    return app;
  }
}

/// Taps [what], even when it has to be scrolled to first.
Future<void> tap(
  WidgetTester tester,
  TestApp app,
  Finder what, [
  int rounds = 3,
]) async {
  await tester.ensureVisible(what);
  await tester.pump();
  await tester.tap(what);
  await app.settle(tester, rounds);
}
