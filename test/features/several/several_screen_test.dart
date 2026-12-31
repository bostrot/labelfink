import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_series.dart';
import 'package:labelfink/core/render/label_pages.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/design/pieces.dart';
import 'package:labelfink/features/editor/label_canvas.dart';
import 'package:labelfink/features/several/several_screen.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import '../../support/slow_renderer.dart';
import '../print/open_print.dart';

const _field = ValueKey('several-words');

LabelDocument _list({bool sameSize = false, InkTextStyle? style}) =>
    LabelDocument.text(
      'list',
      'Salt',
      style: style ?? const InkTextStyle(size: 88),
    ).copyWith(
      series: LabelSeries(
        on: 'text',
        others: const ['Peppercorns', 'Worcestershire sauce'],
        sameSize: sameSize,
      ),
    );

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  Future<TestApp> fromHome(
    WidgetTester tester, {
    FakeTransport? transport,
  }) async {
    final app = await harness.pump(
      tester,
      at: Routes.home,
      transport: transport,
    );
    await tap(tester, app, find.text('Several labels'), 12);
    return app;
  }

  Future<void> type(WidgetTester tester, TestApp app, String words) async {
    await tester.enterText(find.byKey(_field), words);
    await app.settle(tester);
  }

  /// The size of the words on every label that was printed.
  Future<void> expectPrinted(
    WidgetTester tester,
    TestApp app,
    LabelDocument label,
  ) async {
    final expected = await tester.runAsync(() async {
      final renderer = harness.renderer();
      return [
        for (final page in await settle(renderer, label))
          (await renderer.render(page.label)).dots,
      ];
    });
    expect([for (final p in app.printer.prints) p.bitmap.dots], expected);
  }

  LabelDocument saved(TestApp app) => app.store.labels.value.first;

  testWidgets('type, print, all in the same size', (tester) async {
    final app = await fromHome(tester);
    await type(tester, app, 'Salt\n\n  Pepper \nWorcestershire sauce\n');
    expect(find.text('3 labels'), findsOneWidget);
    expect(find.text('As large as the longest text allows'), findsOneWidget);
    await tap(tester, app, find.text('Print 3 labels'), 12);
    expect(saved(app).series.others, ['Pepper', 'Worcestershire sauce']);
    expect(saved(app).series.sameSize, isTrue);
    await tap(tester, app, find.text('Print 3 labels'));
    await app.settle(tester, 150);
    expect(app.printer.prints, hasLength(3));
    await expectPrinted(tester, app, saved(app));
    await app.close(tester);
  });

  testWidgets('shows that it works, and the last change wins', (tester) async {
    final slow = SlowRenderer();
    final app = await harness.pump(
      tester,
      at: Routes.several,
      size: const Size(412, 1600),
      renderer: slow.over,
    );
    await type(tester, app, 'Salt\nPepper');
    expect(find.byType(WaitBar), findsOneWidget);
    // Nothing is drawn between its steps: that would slow the labels down.
    expect(tester.binding.hasScheduledFrame, isFalse);
    await type(tester, app, 'Rice\nBeans\nWorcestershire sauce');
    slow.go();
    await app.settle(tester, 20);
    expect(find.byType(WaitBar), findsNothing);
    List<String?> shown() => [
      for (final view in tester.widgetList<LabelView>(find.byType(LabelView)))
        view.semanticLabel,
    ];
    expect(shown(), ['Rice', 'Beans', 'Worcestershire sauce']);
    // Not only the first time.
    slow.stop();
    await tap(tester, app, find.text('Automatic'), 5);
    expect(find.byType(WaitBar), findsOneWidget);
    expect(shown(), hasLength(3), reason: 'the ones before stay');
    slow.go();
    await app.settle(tester);
    expect(find.byType(WaitBar), findsNothing);
    await app.close(tester);
  });

  testWidgets('a small picture does not wait for the whole list', (
    tester,
  ) async {
    final slow = SlowRenderer();
    final app = await harness.pump(
      tester,
      at: Routes.saved,
      labels: [_list(sameSize: true)],
      renderer: slow.over,
    );
    Future<List<int>> alone() async => (await tester.runAsync(
      () async =>
          (await harness.renderer().render(LabelDocument.text('a', 'Salt')))
              .dots,
    ))!;
    expect(slow.drawn, isNotEmpty);
    expect(slow.drawn.last.dots, await alone());
    slow.go();
    await app.settle(tester);
    expect(slow.drawn.last.dots, isNot(await alone()));
    await app.close(tester);
  });

  testWidgets('in the editor a text follows the finger at once', (
    tester,
  ) async {
    final slow = SlowRenderer()..go();
    final app = await harness.pump(
      tester,
      at: Routes.saved,
      labels: [_list(sameSize: true)],
      renderer: slow.over,
    );
    await tap(tester, app, find.text('Salt').last, 12);
    await tap(tester, app, find.byTooltip('Design'), 12);
    // The size of a list is not there yet for the new box.
    slow
      ..stop()
      ..drawn.clear();
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(LabelCanvas)),
    );
    await finger.moveBy(const Offset(40, 0));
    await app.settle(tester, 2);
    expect(slow.drawn, isNotEmpty, reason: 'before it says that it is slow');
    await finger.up();
    slow.go();
    await app.settle(tester);
    await app.close(tester);
  });

  testWidgets('a list keeps what was chosen, a new one is even', (
    tester,
  ) async {
    const same = 'As large as the longest text allows';
    final app = await harness.pump(
      tester,
      at: Routes.saved,
      labels: [_list(), LabelDocument.text('one', 'Rice')],
    );
    await tap(tester, app, find.text('Salt').last, 12);
    expect(find.text(same), findsNothing);
    await tester.binding.handlePopRoute();
    await app.settle(tester);
    // From a single label: new, and only kept with a second word.
    await tap(tester, app, find.text('Rice').last, 12);
    await tap(tester, app, find.text('Several labels'), 12);
    await tester.binding.handlePopRoute();
    await app.settle(tester);
    LabelDocument rice() =>
        app.store.labels.value.firstWhere((label) => label.id == 'one');
    expect(rice().series.isPlain, isTrue);
    await tap(tester, app, find.text('Rice').last, 12);
    await tap(tester, app, find.text('Several labels'), 12);
    await type(tester, app, 'Rice\nBeans');
    expect(find.text(same), findsOneWidget);
    await tap(tester, app, find.text('Automatic'));
    await tester.binding.handlePopRoute();
    await app.settle(tester);
    expect(rice().series.others, ['Beans']);
    expect(rice().series.sameSize, isFalse);
    await app.close(tester);
  });

  testWidgets('another word changes the size at once', (tester) async {
    final app = await fromHome(tester);
    double size() {
      final view = tester.widget<LabelView>(find.byType(LabelView).first);
      return (view.label.elements.single as TextElement).style.size;
    }

    await type(tester, app, 'Salt\nPepper');
    final before = size();
    await type(tester, app, 'Salt\nPepper\nWorcestershire sauce');
    expect(size(), lessThan(before));
    await type(tester, app, 'Salt\nPepper');
    expect(size(), before);
    await tester.binding.handlePopRoute();
    await app.settle(tester);
    expect(find.byType(SeveralScreen), findsNothing);
    expect(saved(app).series.others, ['Pepper']);
    await app.close(tester);
  });

  testWidgets('names what does not fit, one tap for one or all', (
    tester,
  ) async {
    final app = await harness.pump(
      tester,
      at: Routes.saved,
      size: const Size(412, 1600),
      labels: [_list(style: const InkTextStyle(size: 88).fixedAt(84))],
    );
    expect(find.text('3 labels'), findsOneWidget);
    await tap(tester, app, find.text('Salt').last, 12);
    expect(find.text('The text does not fit on 2 labels'), findsOneWidget);
    expect(find.text('Peppercorns · Worcestershire sauce'), findsOneWidget);
    expect(find.text('Make it fit'), findsNWidgets(2));
    await tap(tester, app, find.text('Make it fit').first, 12);
    expect(find.text('The text does not fit on 1 label'), findsOneWidget);
    expect(
      find.text('Smaller than the others, so that it fits'),
      findsOneWidget,
    );
    await tap(tester, app, find.text('Make them fit'), 12);
    expect(find.textContaining('does not fit'), findsNothing);
    await app.close(tester);
  });

  testWidgets('one very long line is named, the others stay large', (
    tester,
  ) async {
    final app = await harness.pump(
      tester,
      at: Routes.saved,
      size: const Size(412, 1600),
      labels: [_list(sameSize: true)],
    );
    await tap(tester, app, find.text('Salt').last, 12);
    final long = 'many words ' * 40;
    await type(tester, app, 'Salt\n$long\nPepper');
    await app.until(tester, find.text('The text does not fit on 1 label'));
    expect(
      find.text('many words many words many words many wo…'),
      findsOneWidget,
    );
    await tap(tester, app, find.text('Make them fit'), 20);
    expect(find.textContaining('does not fit'), findsNothing);
    const tiny = 'The letters get very small. Use fewer words.';
    expect(find.text(tiny), findsNWidgets(2), reason: 'in the list and above');
    await tap(tester, app, find.text('Print 3 labels'), 20);
    expect(find.text(tiny), findsOneWidget);
    await tester.binding.handlePopRoute();
    await app.settle(tester);
    // Too much for any letters.
    await type(tester, app, 'Salt\n${long * 10}');
    await app.until(tester, find.text('The text does not fit on 1 label'));
    expect(find.text('Make them fit'), findsNothing);
    expect(find.text('Make it fit'), findsNothing);
    expect(
      find.text('Too much text for this label. Use fewer words.'),
      findsNWidgets(2),
    );
    await app.close(tester);
  });

  testWidgets('the print screen names them too, and remembers', (tester) async {
    final app = await harness.pump(
      tester,
      at: Routes.saved,
      labels: [_list(style: const InkTextStyle(size: 88).fixedAt(84))],
    );
    await tap(tester, app, find.byTooltip('More').first);
    await tap(tester, app, find.text('Print'), 12);
    expect(find.text('The text does not fit on 2 labels'), findsOneWidget);
    await tap(tester, app, find.text('Make them fit'), 12);
    expect(find.textContaining('does not fit'), findsNothing);
    expect(saved(app).series.smaller, hasLength(2));
    await tap(tester, app, find.text('Print 3 labels'));
    await app.settle(tester, 150);
    expect(app.printer.prints, hasLength(3));
    await expectPrinted(tester, app, saved(app));
    await app.close(tester);
  });

  testWidgets('the size chosen before printing comes back to the list', (
    tester,
  ) async {
    final app = await harness.pump(tester, at: Routes.saved, labels: [_list()]);
    await tap(tester, app, find.text('Salt').last, 12);
    await tap(tester, app, find.text('Print 3 labels'), 12);
    await tap(tester, app, find.byType(Switch));
    expect(saved(app).series.sameSize, isTrue);
    await tester.binding.handlePopRoute();
    await app.settle(tester);
    expect(find.text('As large as the longest text allows'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a design from the editor, and back with its words', (
    tester,
  ) async {
    const words = ElementBox(8, 40, 304, 50);
    final app = await harness.pump(
      tester,
      at: Routes.saved,
      labels: const [
        LabelDocument(
          id: 'two',
          elements: [
            TextElement(
              id: 'top',
              box: ElementBox(8, 4, 304, 30),
              text: 'Kitchen',
            ),
            TextElement(id: 'words', box: words, text: 'Sea\nsalt'),
          ],
        ),
      ],
    );
    await tap(tester, app, find.text('Kitchen').last, 12);
    await tap(tester, app, find.text('Several labels'), 12);
    expect(find.text('Which text changes?'), findsOneWidget);
    await type(tester, app, 'Sea salt\nPepper');
    await tap(tester, app, find.byTooltip('Design'), 12);
    final label = saved(app);
    expect(label.series.on, 'words');
    expect(label.series.others, ['Pepper']);
    expect(label.seriesText!.text, 'Sea\nsalt', reason: 'its line break');
    expect(label.pages.last.elements.map((e) => (e as TextElement).text), [
      'Kitchen',
      'Pepper',
    ]);
    await app.close(tester);
  });

  testWidgets('too many lines are said, not left out', (tester) async {
    final app = await fromHome(tester);
    await type(
      tester,
      app,
      [for (var i = 0; i <= LabelSeries.most; i++) 'A$i'].join('\n'),
    );
    expect(find.text('At most 200 labels in one go'), findsOneWidget);
    expect(find.text('Print'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('no names twice in the questions after a stop', (tester) async {
    final app = await harness.openPrint(tester, label: _list());
    await tap(tester, app, find.text('Print 3 labels'));
    await tap(tester, app, find.text('Stop after this label'));
    await app.settle(tester, 60);
    expect(find.textContaining('Next: “Peppercorns”'), findsOneWidget);
    app.printer.prints.clear();
    await tap(tester, app, find.text('Print the remaining 2'));
    await app.settle(tester, 120);
    expect(app.printer.prints, hasLength(2));
    await app.close(tester);
  });

  for (final (language, theme, scale) in [
    ('en', ThemeMode.light, 2.0),
    ('de', ThemeMode.dark, 1.6),
    ('ar', ThemeMode.dark, 1.6),
    ('hi', ThemeMode.light, 1.6),
    ('fr', ThemeMode.light, 2.0),
    ('es', ThemeMode.dark, 1.6),
    ('pt', ThemeMode.light, 1.6),
    ('zh', ThemeMode.dark, 1.6),
  ]) {
    testWidgets('fits in large letters: $language', (tester) async {
      final handle = tester.ensureSemantics();
      final app = await harness.openPrint(
        tester,
        label: _list(style: const InkTextStyle(size: 88).fixedAt(84)),
        language: language,
        theme: theme,
        size: const Size(360, 640),
      );
      // The home screen is not part of this test.
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await app.settle(tester);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
      await app.close(tester);
    });

    testWidgets('the list fits in large letters: $language', (tester) async {
      final handle = tester.ensureSemantics();
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await harness.pump(
        tester,
        at: Routes.several,
        language: language,
        theme: theme,
        size: const Size(360, 1400),
      );
      await type(tester, app, 'Salt\nPepper\nWorcestershire sauce');
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
      await app.close(tester);
    });
  }
}
