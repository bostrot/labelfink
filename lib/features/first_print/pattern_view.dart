import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/model/label_media.dart';
import '../../design/colors.dart';
import '../../l10n/l10n.dart';
import 'test_pattern.dart';

/// The test pattern on its label, dot for dot as it is sent.
class PatternView extends StatefulWidget {
  const PatternView({super.key});

  @override
  State<PatternView> createState() => _PatternViewState();
}

class _PatternViewState extends State<PatternView> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    unawaited(_draw());
  }

  Future<void> _draw() async {
    final image = await TestPattern.draw().toImage(ink: FinkColors.print);
    if (!mounted) {
      image.dispose();
      return;
    }
    setState(() => _image = image);
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const media = TestPattern.media;
    return Semantics(
      image: true,
      label: context.l10n.firstprintPatternName,
      child: AspectRatio(
        aspectRatio: media.lengthMm / media.widthMm,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.colors.paper,
            borderRadius: BorderRadius.circular(Gap.s),
          ),
          child: Center(
            child: AspectRatio(
              aspectRatio: media.lengthMm / LabelMedia.headMm,
              child: RawImage(
                image: _image,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
