import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/providers.dart';
import '../../../../core/model/label_element.dart';
import '../../../../design/colors.dart';
import '../../../../design/keys.dart';
import '../../../../l10n/l10n.dart';
import '../../editor_controller.dart';
import '../../geometry.dart';
import '../editor_tool.dart';
import 'crop_screen.dart';
import 'picture_edit.dart';
import 'picture_source.dart';

class ImageTool extends EditorTool {
  const ImageTool();

  @override
  IconData get icon => Icons.image_rounded;

  @override
  String name(AppL10n l10n) => l10n.editorPicture;

  @override
  bool handles(LabelElement element) => element is ImageElement;

  @override
  Future<void> add(BuildContext context, EditorController controller) async {
    final picked = await _choose(context, controller);
    if (picked != null) _place(controller, picked);
  }

  /// Goes on with a picture that is there already: crop, then on the label.
  static Future<void> addBytes(
    BuildContext context,
    EditorController controller,
    Uint8List bytes,
  ) async {
    final result = await _crop(context, controller, bytes);
    if (!context.mounted) return;
    final picked = await switch (result) {
      CropAgain() => _choose(context, controller),
      CropDone() => _keep(context, result),
      null => Future<_Picked?>.value(),
    };
    if (picked != null) _place(controller, picked);
  }

  static void _place(EditorController controller, _Picked picked) {
    final area = safeArea(controller.label.media, controller.label.cable);
    final (width, height) = printedSize(picked.size, area.size);
    controller.add(
      ImageElement(
        id: controller.newId(),
        box: controller.centeredBox(width, height),
        imageId: picked.id,
        dither: picked.dither,
      ),
    );
  }

  /// Source, crop screen, store. Null when the user backs out.
  static Future<_Picked?> _choose(
    BuildContext context,
    EditorController controller,
  ) async {
    while (context.mounted) {
      final source = await askForSource(context);
      if (source == null || !context.mounted) return null;
      final Uint8List? bytes;
      try {
        bytes = await pickPicture(source);
      } on Object catch (error) {
        if (!context.mounted) return null;
        // Tapped twice: the first one is still open.
        if (error is PlatformException && error.code == 'already_active') {
          return null;
        }
        final l10n = context.l10n;
        final code = error is PlatformException ? error.code : '';
        _say(context, switch (code) {
          'no_available_camera' => l10n.imageNoCamera,
          // Only iOS asks for the camera.
          'camera_access_denied' ||
          'camera_access_restricted' => l10n.iosCameraRefused,
          _ => pictureTrouble(context, error),
        });
        return null;
      }
      if (bytes == null || !context.mounted) return null;
      final result = await _crop(context, controller, bytes);
      if (!context.mounted) return null;
      switch (result) {
        case CropAgain():
          continue;
        case CropDone():
          return _keep(context, result);
        case null:
          return null;
      }
    }
    return null;
  }

  static Future<CropResult?> _crop(
    BuildContext context,
    EditorController controller,
    Uint8List bytes, {
    ImageElement? look,
  }) => Navigator.of(context).push(
    MaterialPageRoute<CropResult>(
      builder: (_) => CropScreen(
        bytes: bytes,
        labelSize: safeArea(
          controller.label.media,
          controller.label.cable,
        ).size,
        look: look,
      ),
    ),
  );

  static Future<_Picked?> _keep(BuildContext context, CropDone done) async {
    final store = ProviderScope.containerOf(context).read(labelStoreProvider);
    try {
      return (
        id: await store.putImage(await done.picture.toPng()),
        size: done.picture.size,
        dither: done.dither,
      );
    } on Object {
      if (context.mounted) _say(context, context.l10n.editorSaveFailed);
      return null;
    }
  }

  static void _say(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Puts another picture in the place of the old one, equally high.
  static void _replace(
    EditorController controller,
    ImageElement image,
    _Picked picked, {
    required bool fresh,
  }) {
    final box = image.box;
    final wide = math.max(
      1.0,
      box.height * picked.size.width / picked.size.height,
    );
    controller.update(
      ImageElement(
        id: image.id,
        box: onWholeDots(
          fittedInto(resized(box, wide, box.height), controller.area),
        ),
        imageId: picked.id,
        dither: fresh ? picked.dither : image.dither,
        brightness: fresh ? 0 : image.brightness,
        contrast: fresh ? 0 : image.contrast,
        invert: !fresh && image.invert,
      ),
    );
  }

  static Future<void> _cropAgain(
    BuildContext context,
    EditorController controller,
    ImageElement image,
  ) async {
    final store = ProviderScope.containerOf(context).read(labelStoreProvider);
    Uint8List? bytes;
    try {
      bytes = await store.readImage(image.imageId);
    } on Object {
      // The next screen says that it cannot be opened.
    }
    if (!context.mounted) return;
    final result = await _crop(
      context,
      controller,
      bytes ?? Uint8List(0),
      look: image,
    );
    if (!context.mounted) return;
    switch (result) {
      case CropAgain():
        await _other(context, controller, image);
      case CropDone():
        final picked = await _keep(context, result);
        if (picked != null) _replace(controller, image, picked, fresh: false);
      case null:
        return;
    }
  }

  static Future<void> _other(
    BuildContext context,
    EditorController controller,
    ImageElement image,
  ) async {
    final picked = await _choose(context, controller);
    if (picked != null) _replace(controller, image, picked, fresh: true);
  }

  @override
  Widget panel(
    BuildContext context,
    EditorController controller,
    LabelElement element,
  ) {
    final image = element as ImageElement;
    final l10n = context.l10n;
    final drawing = image.dither == DitherMode.threshold;
    return Column(
      key: ValueKey(image.id),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
          child: Row(
            spacing: Gap.s,
            children: [
              ChoiceKey(
                label: l10n.editorPhoto,
                selected: !drawing,
                onTap: () {
                  if (!drawing) return;
                  controller.update(
                    image.copyWith(dither: DitherMode.floydSteinberg),
                  );
                },
              ),
              ChoiceKey(
                label: l10n.editorDrawing,
                selected: drawing,
                onTap: () => controller.update(
                  image.copyWith(dither: DitherMode.threshold),
                ),
              ),
              ChoiceKey(
                icon: Icons.crop_rotate_rounded,
                label: l10n.imageCrop,
                selected: false,
                onTap: () => _cropAgain(context, controller, image),
              ),
              ChoiceKey(
                label: l10n.editorInvert,
                selected: image.invert,
                onTap: () =>
                    controller.update(image.copyWith(invert: !image.invert)),
              ),
              ChoiceKey(
                icon: Icons.image_search_rounded,
                label: l10n.imageOther,
                selected: false,
                onTap: () => _other(context, controller, image),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.s),
        _LevelSlider(
          name: l10n.imageBrightness,
          value: image.brightness,
          controller: controller,
          onChanged: (value) =>
              controller.update(image.copyWith(brightness: value)),
        ),
        // Black and white only: there is no contrast to change.
        if (!drawing)
          _LevelSlider(
            name: l10n.imageContrast,
            value: image.contrast,
            controller: controller,
            onChanged: (value) =>
                controller.update(image.copyWith(contrast: value)),
          ),
      ],
    );
  }
}

typedef _Picked = ({String id, Size size, DitherMode dither});

/// From -100 to 100 in steps of ten, so that 0 is easy to find again.
class _LevelSlider extends StatelessWidget {
  const _LevelSlider({
    required this.name,
    required this.value,
    required this.controller,
    required this.onChanged,
  });

  final String name;
  final double value;
  final EditorController controller;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final format = NumberFormat('+0;-0', context.l10n.localeName);
    final zero = NumberFormat('0', context.l10n.localeName);
    String words(double value) {
      final percent = (value * 100).round();
      return (percent == 0 ? zero : format).format(percent);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
          child: ExcludeSemantics(
            child: Row(
              children: [
                Expanded(child: Text(name, style: context.text.bodyMedium)),
                const SizedBox(width: Gap.s),
                Text(words(value), style: context.text.titleSmall),
              ],
            ),
          ),
        ),
        Slider(
          value: value.clamp(-1, 1),
          min: -1,
          divisions: 20,
          semanticFormatterCallback: (value) => '$name ${words(value)}',
          onChangeStart: (_) => controller.beginGesture(),
          onChanged: onChanged,
          onChangeEnd: (_) => controller.endGesture(),
        ),
      ],
    );
  }
}
