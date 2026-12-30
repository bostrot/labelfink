import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/design/pieces.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../support/harness.dart';

/// Everything the settings open, on a small phone with very large letters.
/// Split over several files, because files run at the same time.
void testSettingsFit(List<String> languages) {
  late final Harness harness;
  setUpAll(() async {
    harness = await Harness.load();
    PackageInfo.setMockInitialValues(
      appName: 'Labelfink',
      packageName: 'com.bostrot.labelfink',
      version: '1.2.3',
      buildNumber: '45',
      buildSignature: '',
    );
  });

  for (final language in languages) {
    testWidgets('fits and can be used: $language', (tester) async {
      final handle = tester.ensureSemantics();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final l10n = lookupAppL10n(Locale(language));
      final app = await harness.pump(
        tester,
        at: Routes.settings,
        language: language,
        theme: language == 'de' ? ThemeMode.dark : ThemeMode.light,
        size: const Size(360, 640),
      );

      Future<void> visit(String row, List<String> texts) async {
        final target = find.widgetWithText(SheetRow, row);
        final list = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(target, 200, scrollable: list);
        await tester.ensureVisible(target);
        await tester.pump();
        await tester.tap(target);
        await app.settle(tester);
        for (final text in texts) {
          await tester.scrollUntilVisible(
            find.text(text),
            150,
            scrollable: find.byType(Scrollable).last,
          );
        }
        expect(tester.takeException(), isNull, reason: row);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await tester.binding.handlePopRoute();
        await app.settle(tester);
      }

      await visit(l10n.settingsSize, [l10n.settingsSizeHint]);
      await visit(l10n.aboutApp, [
        l10n.aboutVersion('1.2.3 (45)'),
        l10n.aboutUnaffiliated,
        l10n.aboutFree,
        l10n.aboutThanks,
      ]);
      await visit(l10n.aboutPrivacyTitle, [
        l10n.aboutStays,
        l10n.aboutOffline,
        l10n.aboutBluetooth,
        l10n.noticePrivacy,
        l10n.aboutPictures,
        l10n.aboutSharing,
        l10n.aboutGone,
      ]);
      await visit(l10n.settingsLicenses, [l10n.licensesWords]);
      expect(tester.takeException(), isNull);
      await app.close(tester);
      handle.dispose();
    });
  }
}
