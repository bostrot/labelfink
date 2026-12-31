import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/features/editor/editor_controller.dart';
import 'package:labelfink/features/editor/label_canvas.dart';
import 'package:labelfink/features/templates/starter_templates.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/support/harness.dart';

/// Takes pictures of the screens, in light and dark:
///
///     flutter test tool/pictures --dart-define=OUT=/some/folder
///
/// Chinese, Hindi and Arabic letters outside labels come from the phone's
/// own fonts, so take those pictures on an emulator.
const _out = String.fromEnvironment('OUT');

List<LabelDocument> _labels() {
  final l10n = lookupAppL10n(const Locale('en'));
  LabelDocument motif(String id, String motif, String text, {String? font}) =>
      LabelDocument(
        id: id,
        elements: [
          MotifElement(
            id: 'm',
            box: const ElementBox(12, 10, 76, 76),
            motifId: motif,
          ),
          TextElement(
            id: 't',
            box: const ElementBox(100, 8, 208, 80),
            text: text,
            style: InkTextStyle(
              fontId: font ?? InkTextStyle.defaultFontId,
              size: 72,
              bold: font == null,
              align: InkAlign.start,
            ),
          ),
        ],
      );
  return [
    motif('a', 'spices-chilli', 'Chilli\nflakes'),
    motif('b', 'cables-usb', 'Camera\ncharger', font: 'oswald'),
    motif('c', 'garden-seedling', 'Tomatoes', font: 'pacifico'),
    motif('d', 'tools-screw', 'M4 × 20').copyWith(pinned: true),
    starterTemplates(l10n)[2].copyWith(id: 'e', name: 'Kitchen box'),
  ];
}

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  final key = GlobalKey();

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  void picture(
    String name,
    String path, {
    Future<void> Function(WidgetTester tester, TestApp app)? then,
    FakeTransport Function()? printer,
    bool connected = true,
    bool labels = true,
  }) {
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('$name ${theme.name}', (tester) async {
        final app = await harness.pump(
          tester,
          at: path,
          theme: theme,
          labels: labels ? _labels() : const [],
          transport: printer?.call(),
          printer: connected
              ? const FoundPrinter(id: 'fake-p21', name: 'P21')
              : null,
          wrap: (app) => RepaintBoundary(key: key, child: app),
        );
        if (then != null) {
          await then(tester, app);
          await app.settle(tester);
        }
        await shoot(tester, '${name}_${theme.name}');
        await app.close(tester);
      }, skip: _out.isEmpty);
    }
  }

  Future<void> tap(WidgetTester tester, TestApp app, Finder what) async {
    await tester.tap(what);
    await app.settle(tester);
  }

  picture('01_start', Routes.start, connected: false);
  picture(
    '02_connect',
    Routes.connect,
    connected: false,
    then: (tester, app) async {},
  );
  picture(
    '03_connect_none',
    Routes.connect,
    connected: false,
    printer: () => FakeTransport(printers: const []),
  );
  picture(
    '04_connect_off',
    Routes.connect,
    connected: false,
    printer: () => FakeTransport()..ready = TransportReadiness.bluetoothOff,
  );
  picture(
    '05_home',
    Routes.home,
    then: (tester, app) =>
        tester.enterText(find.byKey(const ValueKey('quick-text')), 'Sea salt'),
  );
  picture('06_home_new', Routes.home, connected: false, labels: false);
  picture(
    '07_editor',
    Routes.home,
    then: (tester, app) => tap(tester, app, find.text('Chilli flakes')),
  );
  picture(
    '08_editor_code',
    Routes.editor,
    then: (tester, app) => tap(tester, app, find.text('Code')),
  );
  picture(
    '09_fonts',
    Routes.home,
    then: (tester, app) async {
      await tap(tester, app, find.text('Chilli flakes'));
      await tap(tester, app, find.text('Rubik'));
    },
  );
  picture('10_motifs', Routes.motifs);
  picture(
    '11_motifs_search',
    Routes.motifs,
    then: (tester, app) => tester.enterText(find.byType(TextField), 'snow'),
  );
  picture(
    '12_print',
    Routes.home,
    then: (tester, app) async {
      await tap(tester, app, find.text('Chilli flakes'));
      await tap(tester, app, find.text('Print'));
    },
  );
  picture(
    '13_print_lid_open',
    Routes.home,
    printer: () => FakeTransport()..status = PrinterStatus.lidOpen,
    then: (tester, app) async {
      await tap(tester, app, find.text('Chilli flakes'));
      await tap(tester, app, find.text('Print'));
    },
  );
  picture('14_printer', Routes.printer);
  picture('15_printer_away', Routes.printer, connected: false);
  picture('16_saved', Routes.saved);
  picture('17_saved_empty', Routes.saved, labels: false);
  picture('18_settings', Routes.settings);
  picture('19_licenses', Routes.licenses);
  picture('20_templates', Routes.templates);
  picture(
    '21_saved_menu',
    Routes.saved,
    then: (tester, app) => tap(tester, app, find.byTooltip('More').last),
  );

  EditorController editor(WidgetTester tester) =>
      tester.widget<LabelCanvas>(find.byType(LabelCanvas)).controller;
  Future<void> open(WidgetTester tester, TestApp app) =>
      tap(tester, app, find.text('Chilli flakes'));

  picture(
    '30_arrange',
    Routes.home,
    then: (tester, app) async {
      await open(tester, app);
      await tap(tester, app, find.text('Arrange'));
    },
  );
  picture(
    '31_guides',
    Routes.home,
    then: (tester, app) async {
      await open(tester, app);
      editor(tester).select('m');
      await app.settle(tester);
      final paper = tester.getRect(
        find.descendant(
          of: find.byType(LabelCanvas),
          matching: find.byType(LabelView),
        ),
      );
      // Until the picture is taken the finger stays down.
      final finger = await tester.startGesture(
        paper.topLeft + Offset(paper.width * 50 / 320, paper.height / 2),
      );
      for (var i = 0; i < 6; i++) {
        await finger.moveBy(const Offset(4, 0));
        await tester.pump(const Duration(milliseconds: 50));
      }
    },
  );
  picture(
    '32_zoom',
    Routes.home,
    then: (tester, app) async {
      await open(tester, app);
      await tap(tester, app, find.byTooltip('Zoom in'));
      await tap(tester, app, find.byTooltip('Zoom in'));
    },
  );
  picture(
    '33_warning',
    Routes.home,
    then: (tester, app) async {
      await open(tester, app);
      final control = editor(tester)..select('m');
      control.update(
        control.selected!.withBox(const ElementBox(-30, 10, 76, 76)),
      );
    },
  );
  picture(
    '34_wifi',
    Routes.editor,
    then: (tester, app) async {
      await tap(tester, app, find.text('Code'));
      await tap(tester, app, find.text('Wi-Fi'));
      await tester.enterText(find.byType(TextField).first, 'Guest');
    },
  );
  picture(
    '35_frame',
    Routes.editor,
    then: (tester, app) => tap(tester, app, find.text('Frame')),
  );
  picture(
    '36_date',
    Routes.editor,
    then: (tester, app) => tap(tester, app, find.text('Date')),
  );

  /// The print screen with two numbered labels.
  Future<void> numbered(WidgetTester tester, TestApp app) async {
    await open(tester, app);
    await tap(tester, app, find.text('Print'));
    await tap(tester, app, find.byTooltip('More copies'));
    await tester.ensureVisible(find.byType(Switch));
    await tap(tester, app, find.byType(Switch));
  }

  picture('40_print_numbered', Routes.home, then: numbered);
  picture(
    '41_print_progress',
    Routes.home,
    printer: () => FakeTransport(printTime: const Duration(minutes: 1)),
    then: (tester, app) async {
      await numbered(tester, app);
      await tester.tap(find.text('Print 2 labels'));
      await app.until(tester, find.text('Label 1 of 2'));
    },
  );
  picture(
    '42_print_broken',
    Routes.home,
    then: (tester, app) async {
      await numbered(tester, app);
      await tester.tap(find.text('Print 2 labels'));
      await app.until(tester, find.text('Label 1 of 2'));
      await app.printer.link!.close();
    },
  );
  picture(
    '43_print_wrong_roll',
    Routes.home,
    printer: () =>
        FakeTransport()
          ..tag = const [1, 0x12, 3, 0, 3, 1, 0x12, 0x12, 0x15, 30, 15, 14],
    then: (tester, app) async {
      await open(tester, app);
      await tap(tester, app, find.text('Print'));
    },
  );
  picture(
    '50_about',
    Routes.settings,
    then: (tester, app) async {
      await tester.scrollUntilVisible(find.text('About Labelfink'), 200);
      await tap(tester, app, find.text('About Labelfink'));
    },
  );
  picture(
    '51_privacy',
    Routes.settings,
    then: (tester, app) async {
      await tester.scrollUntilVisible(find.text('Privacy'), 200);
      await tester.ensureVisible(find.text('Privacy'));
      await tester.pump();
      await tap(tester, app, find.text('Privacy'));
    },
  );

  final type = find.byKey(const ValueKey('cable-text'));
  Future<void> down(WidgetTester tester, TestApp app, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text(text));
    await tester.pump();
  }

  Future<void> openCable(WidgetTester tester, TestApp app) =>
      tap(tester, app, find.text('Cable label'));

  picture(
    '60_cable',
    Routes.home,
    then: (tester, app) async {
      await openCable(tester, app);
      await tester.enterText(type, 'Router\nPort 1');
    },
  );
  picture(
    '61_cable_drawing',
    Routes.home,
    then: (tester, app) async {
      await openCable(tester, app);
      await down(tester, app, 'Turn the back');
    },
  );
  picture(
    '62_cable_both_ends',
    Routes.home,
    then: (tester, app) async {
      await openCable(tester, app);
      await down(tester, app, 'Turn the back');
      await tap(tester, app, find.text('Turn the back'));
      await tap(tester, app, find.text('One for each end'));
      await tester.enterText(
        find.byKey(const ValueKey('cable-other')),
        'Desk\nPort 1',
      );
      await app.settle(tester);
      await down(tester, app, 'Turn the back');
    },
  );
  picture(
    '63_cable_wrap',
    Routes.home,
    then: (tester, app) async {
      await openCable(tester, app);
      await tap(tester, app, find.text('No picture'));
      await down(tester, app, 'Turn the back');
      await tap(tester, app, find.text('Wrap round'));
      await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
    },
  );
  picture(
    '64_cable_no_room',
    Routes.home,
    then: (tester, app) async {
      await openCable(tester, app);
      for (var i = 0; i < 4; i++) {
        await tap(tester, app, find.byTooltip('Thicker'));
      }
    },
  );
  picture(
    '65_cable_print',
    Routes.home,
    then: (tester, app) async {
      await openCable(tester, app);
      await down(tester, app, 'One for each end');
      await tap(tester, app, find.text('One for each end'));
      final other = find.byKey(const ValueKey('cable-other'));
      await tester.ensureVisible(other);
      await tester.enterText(other, 'Panel 13');
      await app.settle(tester);
      await tap(tester, app, find.byKey(const ValueKey('cable-print')));
      await tap(tester, app, find.byTooltip('More copies'));
      await tap(tester, app, find.byType(Switch));
    },
  );
  picture(
    '66_cable_editor',
    Routes.home,
    then: (tester, app) async {
      await openCable(tester, app);
      await tap(tester, app, find.byTooltip('Design'));
    },
  );
  picture(
    '67_cable_templates',
    Routes.home,
    then: (tester, app) async {
      await tap(tester, app, find.text('Show all').last);
      await tap(tester, app, find.text('Cables').first);
    },
  );
  picture(
    '68_cable_tail',
    Routes.home,
    // The tag of the one roll of cable labels, see docs/protocol.md.
    printer: () =>
        FakeTransport()
          ..tag = [1, 0x22, 0x47, 0, 3, 1, 5, 0x12, 21, 75, 15, 14],
    then: (tester, app) => openCable(tester, app),
  );

  testWidgets('labels as printed', (tester) async {
    await tester.runAsync(() async {
      final labels = [
        ..._labels(),
        ...starterTemplates(lookupAppL10n(const Locale('en'))),
        for (final template in labelTemplates(
          lookupAppL10n(const Locale('en')),
        ))
          if (template.draw(LabelMedia.standard).cable != null)
            template.draw(LabelMedia.standard),
        LabelDocument.text('ar', 'ملح البحر', media: LabelMedia.standard),
        LabelDocument.text('hi', 'समुद्री नमक'),
        LabelDocument.text('zh', '海盐'),
      ];
      for (final (index, label) in labels.indexed) {
        final bitmap = await harness.renderer().render(label);
        final dots = await bitmap.toImage();
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder)
          ..drawColor(const Color(0xffffffff), BlendMode.src)
          ..scale(3)
          ..drawImage(
            dots,
            Offset.zero,
            Paint()..filterQuality = FilterQuality.none,
          );
        final image = await recorder.endRecording().toImage(960, 288);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_out/label_${'$index'.padLeft(2, '0')}.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      }
    });
  }, skip: _out.isEmpty);

  final words = find.byKey(const ValueKey('several-words'));
  const spices =
      'Salt\nPepper\nPaprika\nBay leaves\nCinnamon\nNutmeg\n'
      'Smoked paprika powder\nChilli';
  Future<void> list(WidgetTester tester, TestApp app, String text) async {
    await tester.enterText(words, text);
    FocusManager.instance.primaryFocus?.unfocus();
    await app.settle(tester, 30);
  }

  picture('70_several_empty', Routes.several);
  picture(
    '71_several_automatic',
    Routes.several,
    then: (tester, app) async {
      await list(tester, app, spices);
      await tap(tester, app, find.text('Automatic'));
    },
  );
  picture(
    '72_several_same_size',
    Routes.several,
    then: (tester, app) => list(tester, app, spices),
  );
  picture(
    '73_several_fixed',
    Routes.several,
    then: (tester, app) async {
      await list(tester, app, spices);
      await tap(tester, app, find.text('Fixed size'));
      for (var i = 0; i < 8; i++) {
        await tap(tester, app, find.byTooltip('Letter height: more'));
      }
    },
  );
  picture(
    '74_print_several',
    Routes.several,
    then: (tester, app) async {
      await list(tester, app, spices);
      await tap(tester, app, find.text('Print 8 labels'));
    },
  );
  picture(
    '75_editor_fixed',
    Routes.home,
    then: (tester, app) async {
      await tap(tester, app, find.text('Chilli flakes'));
      await tap(tester, app, find.text('Automatic'));
      await tap(tester, app, find.text('Fixed size'));
      for (var i = 0; i < 4; i++) {
        await tap(tester, app, find.byTooltip('Letter height: more'));
      }
    },
  );
}
