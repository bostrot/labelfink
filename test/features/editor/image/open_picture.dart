import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/features/editor/tools/image/crop_screen.dart';
import 'package:labelfink/features/editor/tools/image/picture_source.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/harness.dart';

/// A grey wedge of 200 by 120 pixels on light paper of 320 by 200.
Future<Uint8List> wedgePhoto() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawColor(const Color(0xffe8e4dc), BlendMode.src);
  for (var i = 0; i < 20; i++) {
    canvas.drawRect(
      Rect.fromLTWH(60.0 + i * 10, 40, 10, 120),
      Paint()..color = Color.fromARGB(255, i * 10, i * 10, i * 10),
    );
  }
  final image = await recorder.endRecording().toImage(320, 200);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return Uint8List.sublistView(data!);
}

Future<TestApp> openEditor(
  Harness harness,
  WidgetTester tester,
  PicturePicker pick, {
  String language = 'en',
  ThemeMode theme = ThemeMode.light,
  Size size = const Size(412, 892),
  Widget Function(Widget app)? wrap,
}) {
  final usual = pickPicture;
  pickPicture = pick;
  addTearDown(() => pickPicture = usual);
  return harness.pump(
    tester,
    at: Routes.editor,
    language: language,
    theme: theme,
    size: size,
    wrap: wrap,
  );
}

Future<void> tapOn(WidgetTester tester, TestApp app, Finder what) async {
  await tester.ensureVisible(what);
  await tester.tap(what);
  await app.settle(tester);
}

Future<void> choosePicture(
  WidgetTester tester,
  TestApp app, [
  IconData source = Icons.photo_library_outlined,
]) async {
  await tapOn(tester, app, find.byIcon(Icons.image_rounded));
  await tapOn(tester, app, find.byIcon(source));
}

/// Every screen of this tool on small phones with large letters. Split over
/// two files, because files run at the same time.
void testPictureScreens(List<String> languages) {
  late final Harness harness;
  late final Uint8List photo;
  setUpAll(() async {
    harness = await Harness.load();
    photo = await wedgePhoto();
  });

  for (final language in languages) {
    testWidgets('fits a small phone with large letters: $language', (
      tester,
    ) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final (scale, size) in [
        (1.3, const Size(360, 640)),
        (2.0, const Size(360, 640)),
        (1.3, const Size(640, 360)),
      ]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        final app = await openEditor(
          harness,
          tester,
          (_) async => photo,
          language: language,
          size: size,
          theme: scale == 2 ? ThemeMode.dark : ThemeMode.light,
        );
        await choosePicture(tester, app);
        expect(find.byType(CropScreen), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$scale $size');
        await tapOn(tester, app, find.byIcon(Icons.check_rounded));
        expect(find.byType(CropScreen), findsNothing);
        expect(tester.takeException(), isNull, reason: '$scale $size');
        await app.close(tester);
      }
    });
  }
}
