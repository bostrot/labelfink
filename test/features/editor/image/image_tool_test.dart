import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/render/painters/image_painter.dart';
import 'package:labelfink/features/editor/tools/image/crop_screen.dart';
import 'package:labelfink/features/editor/tools/image/picture_source.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/harness.dart';
import 'open_picture.dart';

void main() {
  late final Harness harness;
  late final Uint8List photo;
  setUpAll(() async {
    harness = await Harness.load();
    photo = await wedgePhoto();
  });

  Future<TestApp> open(WidgetTester tester, PicturePicker pick) =>
      openEditor(harness, tester, pick);
  const tap = tapOn;
  const choose = choosePicture;

  ImageElement stored(TestApp app) =>
      app.store.labels.value.first.elements.single as ImageElement;

  Future<ImageElement> saved(WidgetTester tester, TestApp app) async {
    await tester.pump(const Duration(seconds: 1));
    await app.settle(tester, 2);
    return stored(app);
  }

  testWidgets('every source leads to a picture on the label', (tester) async {
    final asked = <PictureSource>[];
    for (final (icon, source) in [
      (Icons.photo_library_outlined, PictureSource.gallery),
      (Icons.photo_camera_outlined, PictureSource.camera),
      (Icons.folder_open_rounded, PictureSource.file),
    ]) {
      final app = await open(tester, (source) async {
        asked.add(source);
        return photo;
      });
      await choose(tester, app, icon);
      expect(asked.last, source);
      expect(find.text('This is how it prints'), findsOneWidget);
      await tap(tester, app, find.text('Done'));
      final image = await saved(tester, app);
      // 320 × 200 pixels, as high as the label.
      expect((image.box.width, image.box.height), (154, 96));
      expect(image.dither, DitherMode.floydSteinberg);
      await app.close(tester);
    }
  });

  testWidgets('backing out anywhere changes nothing', (tester) async {
    Uint8List? answer;
    final app = await open(tester, (_) async => answer);
    await choose(tester, app);
    expect(find.byType(CropScreen), findsNothing);
    answer = photo;
    await choose(tester, app);
    expect(find.byType(CropScreen), findsOneWidget);
    await tester.pageBack();
    await app.settle(tester);
    expect(find.byType(CropScreen), findsNothing);
    expect(find.text('Pick something below to start.'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a damaged file says so and offers another', (tester) async {
    var answer = ascii.encode('no picture');
    final app = await open(tester, (_) async => answer);
    await choose(tester, app);
    expect(find.text('This picture does not open'), findsOneWidget);
    expect(find.text('Done'), findsNothing);
    answer = photo;
    await tap(tester, app, find.text('Other picture'));
    await tap(tester, app, find.byIcon(Icons.photo_library_outlined));
    await tap(tester, app, find.text('Done'));
    expect((await saved(tester, app)).box.height, 96);
    await app.close(tester);
  });

  testWidgets('trouble before there is a picture is said in words', (
    tester,
  ) async {
    Object trouble = PlatformException(code: 'no_available_camera');
    final app = await open(tester, (_) async => throw trouble);
    await choose(tester, app, Icons.photo_camera_outlined);
    expect(find.text('No camera app found.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await app.settle(tester);
    trouble = PlatformException(code: 'camera_access_denied');
    await choose(tester, app, Icons.photo_camera_outlined);
    expect(find.textContaining('The camera is not allowed.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await app.settle(tester);
    trouble = const PictureTooLarge();
    await choose(tester, app, Icons.folder_open_rounded);
    expect(find.textContaining('too large'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('crop, turn and shape end up on the label', (tester) async {
    final app = await open(tester, (_) async => photo);
    await choose(tester, app);
    await tap(tester, app, find.text('Square'));
    await tap(tester, app, find.byTooltip('Turn right'));
    await tap(tester, app, find.text('Done'));
    var image = await saved(tester, app);
    expect((image.box.width, image.box.height), (96, 96));

    // Cut again: the place stays, the shape follows.
    await tap(tester, app, find.text('Crop and turn'));
    await tap(tester, app, find.text('Whole label'));
    await tap(tester, app, find.text('Done'));
    final before = image.imageId;
    image = await saved(tester, app);
    expect(image.imageId, isNot(before));
    expect(image.box.width / image.box.height, closeTo(304 / 96, 0.1));

    await tap(tester, app, find.byTooltip('Undo'));
    expect((await saved(tester, app)).imageId, before);
    await app.close(tester);
  });

  testWidgets('a corner can be pulled, the inside moves the frame', (
    tester,
  ) async {
    final app = await open(tester, (_) async => photo);
    await choose(tester, app);
    final semantics = tester.ensureSemantics();
    Rect side(String name) => tester.getRect(find.bySemanticsLabel(name));
    final left = side('Cut off on the left').center.dx;
    final top = side('Cut off at the top').center.dy;
    await tester.dragFrom(Offset(left, top), const Offset(80, 50));
    await app.settle(tester);
    expect(side('Cut off on the left').center.dx, closeTo(left + 80, 1));
    expect(side('Cut off at the top').center.dy, closeTo(top + 50, 1));
    final right = side('Cut off on the right').center.dx;
    await tester.dragFrom(
      Offset((left + 80 + right) / 2, side('Cut off on the left').center.dy),
      const Offset(-40, 0),
    );
    await app.settle(tester);
    expect(side('Cut off on the left').center.dx, closeTo(left + 40, 1));
    expect(side('Cut off on the right').center.dx, closeTo(right - 40, 1));
    semantics.dispose();
    await app.close(tester);
  });

  testWidgets('a screen reader can crop, and everything has a name', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final app = await open(tester, (_) async => photo);
    await choose(tester, app);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    final left = find.semantics.byLabel('Cut off on the left');
    expect(left.evaluate().single.value, '0%');
    tester.semantics.increase(left);
    await app.settle(tester);
    tester.semantics.increase(left);
    await app.settle(tester);
    expect(left.evaluate().single.value, '10%');
    tester.semantics.decrease(left);
    await app.settle(tester);
    expect(left.evaluate().single.value, '5%');
    semantics.dispose();
    await app.close(tester);
  });

  testWidgets('removes the background, or says that there is none', (
    tester,
  ) async {
    Future<int> white(TestApp app) async {
      final bytes = await tester.runAsync(
        () => app.store.readImage(stored(app).imageId),
      );
      final picture = await tester.runAsync(() => readPicture(bytes!));
      return picture!.pixels.where((value) => value == 255).length;
    }

    final app = await open(tester, (_) async => photo);
    await choose(tester, app);
    await tap(tester, app, find.text('Remove background'));
    expect(find.textContaining('No light'), findsNothing);
    await tap(tester, app, find.text('Done'));
    await saved(tester, app);
    // Everything around the 200 × 120 pixels of the wedge.
    expect(await white(app), greaterThan(320 * 200 - 200 * 120 - 10));
    await app.close(tester);

    final dark = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xff202020), BlendMode.src);
      final image = await recorder.endRecording().toImage(60, 60);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return Uint8List.sublistView(data!);
    });
    final other = await open(tester, (_) async => dark);
    await choose(tester, other);
    await tap(tester, other, find.text('Remove background'));
    expect(find.textContaining('No light'), findsOneWidget);
    await other.close(tester);
  });

  testWidgets('sliders are one step to undo each', (tester) async {
    final app = await open(tester, (_) async => photo);
    await choose(tester, app);
    await tap(tester, app, find.text('Done'));
    expect(find.text('0'), findsNWidgets(2));
    final brightness = find.byType(Slider).first;
    await tester.ensureVisible(brightness);
    await tester.drag(brightness, const Offset(80, 0));
    await app.settle(tester);
    expect((await saved(tester, app)).brightness, greaterThan(0));
    await tap(tester, app, find.byTooltip('Undo'));
    expect((await saved(tester, app)).brightness, 0);

    // A drawing has no greys, so there is no contrast to change.
    expect(find.text('Contrast'), findsOneWidget);
    await tap(tester, app, find.text('Drawing'));
    expect(find.text('Contrast'), findsNothing);
    expect((await saved(tester, app)).dither, DitherMode.threshold);
    await app.close(tester);
  });
}
