import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/design/colors.dart';
import 'package:labelfink/features/templates/starter_templates.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/support/harness.dart';

/// Pictures for both stores: real screens of the app with invented labels, a
/// line of text above each, and the wide picture for Play.
///
///     tool/assets/.cache/venv/bin/python tool/pictures/interface_fonts.py
///     flutter test tool/pictures/store_test.dart \
///       --dart-define=STORE_OUT=fastlane --dart-define=LANGUAGE=de
///
/// One language at a time; `docs/store.md` has a loop for all of them.
const _out = String.fromEnvironment('STORE_OUT');
const _language = String.fromEnvironment('LANGUAGE', defaultValue: 'en');

/// Folder of the language in each store.
const Map<String, (String, String)> _locales = {
  'en': ('en-US', 'en-US'),
  'de': ('de-DE', 'de-DE'),
  'es': ('es-ES', 'es-ES'),
  'fr': ('fr-FR', 'fr-FR'),
  'pt': ('pt-BR', 'pt-BR'),
  'zh': ('zh-CN', 'zh-Hans'),
  'hi': ('hi-IN', 'hi'),
  'ar': ('ar', 'ar-SA'),
};

/// A store's picture size in pixels, and how wide the app thinks its screen
/// is.
class _Format {
  const _Format(this.path, this.size, this.appWidth);

  final String Function(String play, String apple, String name) path;
  final Size size;
  final double appWidth;
}

String _playPhone(String play, String apple, String name) =>
    'metadata/android/$play/images/phoneScreenshots/$name.png';
String _playTablet(String play, String apple, String name) =>
    'metadata/android/$play/images/tenInchScreenshots/$name.png';
String _iPhone(String play, String apple, String name) =>
    'screenshots/$apple/iphone_69_$name.png';
String _iPhoneMedium(String play, String apple, String name) =>
    'screenshots/$apple/iphone_63_$name.png';
String _iPad(String play, String apple, String name) =>
    'screenshots/$apple/ipad_13_$name.png';

const _formats = [
  _Format(_playPhone, Size(1080, 1920), 400),
  _Format(_playTablet, Size(1440, 2560), 800),
  _Format(_iPhone, Size(1320, 2868), 402),
  // Apple asks for this one; the large one is extra.
  _Format(_iPhoneMedium, Size(1206, 2622), 402),
  _Format(_iPad, Size(2064, 2752), 960),
];

const _colors = FinkColors.light;

/// Serves Rubik with the letters of [_language] in place of plain Rubik.
Future<void> _useLetters() async {
  File font(int weight) => File('build/picture_fonts/$_language-$weight.ttf');
  if (!const {'zh', 'hi'}.contains(_language)) return;
  if (!font(400).existsSync()) {
    fail('Run tool/pictures/interface_fonts.py first.');
  }
  final assets = Directory('build/unit_test_assets').absolute.path;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMessageHandler('flutter/assets', (message) async {
        final name = Uri.decodeFull(
          utf8.decode(Uint8List.sublistView(message!)),
        );
        final file = switch (name) {
          'assets/brand/Rubik.ttf' => font(400),
          // On labels too: the font Flutter uses in tests has black boxes for
          // a few Chinese characters and would come before the fallback.
          'assets/fonts/files/rubik-500.ttf' => font(600),
          'assets/fonts/files/rubik-800.ttf' => font(800),
          _ => File('$assets/$name'),
        };
        return file.existsSync()
            ? ByteData.sublistView(file.readAsBytesSync())
            : null;
      });
  final loader = FontLoader('Rubik');
  for (final weight in const [600, 700, 800]) {
    loader.addFont(
      Future.value(ByteData.sublistView(font(weight).readAsBytesSync())),
    );
  }
  await loader.load();
}

void _save(String path, Uint8List bytes) => File('$_out/$path')
  ..createSync(recursive: true)
  ..writeAsBytesSync(bytes);

Future<Uint8List> _png(ui.Picture picture, Size size) async {
  final image = await picture.toImage(size.width.round(), size.height.round());
  final data = await image.toByteData();
  final rgba = data!.buffer.asUint8List();
  final width = image.width;
  final height = image.height;
  image.dispose();
  return _rgbPng(rgba, width, height);
}

/// A PNG without an alpha channel, which both stores insist on.
Uint8List _rgbPng(Uint8List rgba, int width, int height) {
  // Each line starts with the number of its filter: none.
  final lines = Uint8List(height * (1 + width * 3));
  var out = 0;
  var from = 0;
  for (var y = 0; y < height; y++) {
    out++;
    for (var x = 0; x < width; x++, from += 4) {
      lines.setRange(out, out += 3, rgba, from);
    }
  }
  final file = BytesBuilder()..add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  List<int> four(int value) => [
    for (var shift = 24; shift >= 0; shift -= 8) (value >> shift) & 255,
  ];
  void chunk(String type, List<int> content) {
    final body = [...type.codeUnits, ...content];
    var crc = 0xffffffff;
    for (final byte in body) {
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = crc.isOdd ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
      }
    }
    file
      ..add(four(content.length))
      ..add(body)
      ..add(four(crc ^ 0xffffffff));
  }

  // 8 bits, colour type 2: red, green, blue.
  chunk('IHDR', [...four(width), ...four(height), 8, 2, 0, 0, 0]);
  chunk('IDAT', zlib.encode(lines));
  chunk('IEND', const []);
  return file.takeBytes();
}

/// [text] as large as it fits into [box], in the middle.
void _write(Canvas canvas, String text, Rect box, double size) {
  TextPainter painter(double size) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'Rubik',
        fontWeight: FontWeight.w800,
        fontSize: size,
        height: 1.15,
        letterSpacing: _language == 'ar' || _language == 'hi'
            ? 0
            : -size * 0.02,
        color: FinkColors.print,
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: _language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
  )..layout(maxWidth: box.width);
  var fitting = painter(size);
  while (fitting.height > box.height || fitting.didExceedMaxLines) {
    fitting = painter(size *= 0.95);
  }
  fitting.paint(
    canvas,
    Offset(
      box.left + (box.width - fitting.width) / 2,
      box.top + (box.height - fitting.height) / 2,
    ),
  );
}

/// A label on the roll: white, with the slim shadow of a sticker.
void _paper(Canvas canvas, Rect box, double corner) {
  final shape = RRect.fromRectAndRadius(box, Radius.circular(corner));
  canvas
    ..drawRRect(
      shape.shift(Offset(0, corner * 0.22)),
      Paint()..color = _colors.line,
    )
    ..drawRRect(shape, Paint()..color = _colors.paper);
}

/// The frame: a strip of backing paper runs across the top, the line of text
/// is the label in its middle, and the app comes out below.
Future<Uint8List> _frame(ui.Image app, String caption, Size size) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(_colors.slot, BlendMode.src);
  final unit = size.width / 100;
  // The strip takes less than a fifth of the height.
  final strip = Rect.fromLTWH(0, unit * 6, size.width, size.height * 0.145);
  canvas.drawRect(strip, Paint()..color = _colors.liner);
  final label = Rect.fromLTRB(
    unit * 7,
    strip.top + unit * 2.6,
    size.width - unit * 7,
    strip.bottom - unit * 2.6,
  );
  final step = label.width + unit * 3;
  for (final offset in [-step, 0.0, step]) {
    _paper(canvas, label.shift(Offset(offset, 0)), unit * 3);
  }
  _write(canvas, caption, label.deflate(unit * 3), unit * 8.4);

  final target = Rect.fromLTRB(
    unit * 5,
    strip.bottom + unit * 5,
    size.width - unit * 5,
    size.height - unit * 5,
  );
  canvas
    ..save()
    ..clipRRect(RRect.fromRectAndRadius(target, Radius.circular(unit * 4)))
    ..drawImageRect(
      app,
      Offset.zero & Size(app.width.toDouble(), app.height.toDouble()),
      target,
      Paint()..filterQuality = FilterQuality.high,
    )
    ..restore();
  return _png(recorder.endRecording(), size);
}

/// The part of [size] that shows the app, see [_frame].
Size _appSize(Size size) {
  final unit = size.width / 100;
  return Size(
    size.width - unit * 10,
    size.height - unit * 16 - size.height * 0.145,
  );
}

void main() {
  late final Harness harness;
  late final Map<String, Object?> captions;
  final l10n = lookupAppL10n(
    appLocales.firstWhere((locale) => locale.languageCode == _language),
  );
  final (play, apple) = _locales[_language]!;

  setUpAll(() async {
    if (_out.isEmpty) return;
    TestWidgetsFlutterBinding.ensureInitialized();
    await _useLetters();
    harness = await Harness.load();
    final all = jsonDecode(
      File('tool/pictures/captions.json').readAsStringSync(),
    ) as Map;
    captions = (all[_language] as Map).cast();
  });

  LabelDocument template(String id) =>
      labelTemplates(l10n)
          .firstWhere((template) => template.id == 'template-$id')
          .draw(LabelMedia.standard)
          .copyWith(id: id);
  final labels = [
    for (final id in const ['spice', 'jar', 'cable', 'coffee', 'moving'])
      if (labelTemplates(l10n).any((t) => t.id == 'template-$id')) template(id),
  ];

  final key = GlobalKey();

  void picture(
    String name,
    String caption,
    String path, {
    Object? extra,
    Future<void> Function(WidgetTester tester, TestApp app)? then,
  }) {
    for (final format in _formats) {
      testWidgets('$name ${format.path('', '', '')}', (tester) async {
        final box = _appSize(format.size);
        final pixels = box.width / format.appWidth;
        final app = await harness.pump(
          tester,
          at: path,
          language: _language,
          labels: labels,
          size: box / pixels,
          pixels: pixels,
          printer: const FoundPrinter(id: 'fake-p21', name: 'P21'),
          wrap: (app) => RepaintBoundary(key: key, child: app),
        );
        await then?.call(tester, app);
        await app.settle(tester);
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: pixels);
          _save(
            format.path(play, apple, name),
            await _frame(image, captions[caption]! as String, format.size),
          );
          image.dispose();
        });
        await app.close(tester);
      }, skip: _out.isEmpty);
    }
  }

  Future<void> openLabel(WidgetTester tester, TestApp app) async {
    // On a small screen it hides behind the bottom bar.
    await tester.ensureVisible(find.text(labels.first.title).first);
    await app.settle(tester);
    await tester.tap(find.text(labels.first.title).first);
    await app.settle(tester);
  }

  picture(
    '1_home',
    'home',
    Routes.home,
    then: (tester, app) => tester.enterText(
      find.byKey(const ValueKey('quick-text')),
      l10n.startLabelSpice,
    ),
  );
  picture('2_editor', 'editor', Routes.home, then: openLabel);
  picture('3_motifs', 'motifs', Routes.motifs);
  picture(
    '4_templates',
    'templates',
    Routes.home,
    then: (tester, app) async {
      await tester.scrollUntilVisible(
        find.text(l10n.homeAll).last,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await app.settle(tester);
      await tester.tap(find.text(l10n.homeAll).last);
      await app.settle(tester);
    },
  );
  picture(
    '5_print',
    'print',
    Routes.home,
    then: (tester, app) async {
      await openLabel(tester, app);
      await tester.tap(find.text(l10n.printAction).last);
      await app.settle(tester);
    },
  );

  testWidgets('wide picture for Play', (tester) async {
    await tester.runAsync(() async {
      const size = Size(1024, 500);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..drawColor(_colors.slot, BlendMode.src);
      // Play may cut the edges, so the icon and the words stay in the middle.
      const strip = Rect.fromLTWH(0, 292, 1024, 156);
      canvas.drawRect(strip, Paint()..color = _colors.liner);
      const width = 374.0;
      // In Arabic the other way round, so the cut edges stay off the words.
      final three = labels.take(3).toList();
      for (final (index, label)
          in (_language == 'ar' ? three.reversed : three).indexed) {
        final box = Rect.fromLTWH(
          (index - 1) * (width + 18) + (size.width - width) / 2,
          strip.top + 14,
          width,
          strip.height - 30,
        );
        _paper(canvas, box, 16);
        final bitmap = await harness.renderer(locale: _language).render(label);
        final dots = await bitmap.toImage();
        canvas.drawImageRect(
          dots,
          Offset.zero & Size(dots.width.toDouble(), dots.height.toDouble()),
          Rect.fromCenter(
            center: box.center,
            width: width - 22,
            height: (width - 22) * dots.height / dots.width,
          ),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..blendMode = BlendMode.multiply,
        );
      }
      final icon = await decodeImageFromList(
        File('docs/images/icon.png').readAsBytesSync(),
      );
      canvas.drawImageRect(
        icon,
        const Rect.fromLTWH(0, 0, 512, 512),
        const Rect.fromLTWH(112, 52, 188, 188),
        Paint()..filterQuality = FilterQuality.high,
      );
      const words = Rect.fromLTWH(336, 60, 580, 172);
      _paper(canvas, words, 20);
      _write(canvas, captions['banner']! as String, words.deflate(22), 60);
      _save(
        'metadata/android/$play/images/featureGraphic.png',
        await _png(recorder.endRecording(), size),
      );
      _save(
        'metadata/android/$play/images/icon.png',
        File('docs/images/store-icon.png').readAsBytesSync(),
      );
    });
  }, skip: _out.isEmpty);
}
