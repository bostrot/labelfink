import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

import '../support/harness.dart';

/// The largest text size of a phone, on a small one.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  const small = Size(360, 640);
  const languages = ['en', 'de', 'zh', 'hi', 'es', 'ar', 'fr', 'pt'];

  void large(WidgetTester tester) {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  /// Fails when one of the words of [what] is spread over two lines.
  void expectWholeWords(WidgetTester tester, Finder what) {
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: what, matching: find.byType(RichText)).last,
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    final text = paragraph.text.toPlainText();
    for (final word in RegExp(r'\S+').allMatches(text)) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: word.start, extentOffset: word.end),
      );
      expect(
        boxes.map((box) => box.top.round() ~/ 8).toSet(),
        hasLength(1),
        reason: word[0],
      );
    }
  }

  testWidgets('the print key on the home screen stays readable', (
    tester,
  ) async {
    large(tester);
    for (final language in languages) {
      final app = await harness.pump(tester, language: language, size: small);
      expectWholeWords(tester, find.byKey(const ValueKey('quick-print')));
      await app.close(tester);
    }
  });

  testWidgets('the start title breaks no word', (tester) async {
    large(tester);
    // Chinese may break anywhere. The test font for Hindi is far wider than
    // a phone's, so it says little.
    for (final language in ['en', 'de', 'es', 'ar', 'fr', 'pt']) {
      final app = await harness.pump(
        tester,
        at: Routes.start,
        language: language,
        size: small,
      );
      final title = lookupAppL10n(Locale(language)).startTitle;
      expectWholeWords(
        tester,
        find.text(title.replaceAll(RegExp('(?<=[.।]) '), '\n')),
      );
      await app.close(tester);
    }
  });

  testWidgets('the practice printer row breaks no word', (tester) async {
    large(tester);
    for (final language in languages) {
      final app = await harness.pump(
        tester,
        at: Routes.settings,
        language: language,
        size: small,
      );
      expectWholeWords(
        tester,
        find.text(lookupAppL10n(Locale(language)).practiceName),
      );
      await app.close(tester);
    }
  });

  testWidgets('screen titles in the settings are not cut', (tester) async {
    large(tester);
    for (final language in languages) {
      final l10n = lookupAppL10n(Locale(language));
      for (final title in [l10n.firstprintTitle, l10n.aboutApp]) {
        final app = await harness.pump(
          tester,
          at: Routes.settings,
          language: language,
          size: small,
        );
        await tester.scrollUntilVisible(
          find.text(title),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text(title));
        await app.settle(tester, 2);
        await tester.tap(find.text(title));
        await app.settle(tester);
        final shown = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is RichText && widget.text.toPlainText() == title,
            ),
          ),
        );
        expect(shown.didExceedMaxLines, isFalse, reason: '$language $title');
        await app.close(tester);
      }
    }
  });

  testWidgets('screen readers stop at each thing by itself', (tester) async {
    final handle = tester.ensureSemantics();
    final l10n = lookupAppL10n(const Locale('en'));

    var app = await harness.pump(tester, at: Routes.print);
    expect(find.bySemanticsLabel('${l10n.printCopies}\n1'), findsOneWidget);
    expect(find.bySemanticsLabel(l10n.printDarkness), findsOneWidget);
    await app.close(tester);

    app = await harness.pump(tester, at: Routes.settings);
    expect(
      find.bySemanticsLabel(
        '${l10n.settingsDarkness}\n${l10n.settingsDarknessHint}',
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text(l10n.aboutPrivacyTitle),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text(l10n.aboutPrivacyTitle));
    await app.settle(tester, 2);
    await tester.tap(find.text(l10n.aboutPrivacyTitle));
    await app.settle(tester);
    expect(find.bySemanticsLabel(l10n.aboutOfflineTitle), findsOneWidget);
    await app.close(tester);
    handle.dispose();
  });
}
