import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/render/painters/code_painter.dart';
import 'package:labelfink/core/render/painters/text_painter.dart';
import 'package:labelfink/features/editor/geometry.dart';
import 'package:labelfink/features/templates/label_template.dart';
import 'package:labelfink/features/templates/starter_templates.dart';
import 'package:labelfink/l10n/l10n.dart';

import '../support/harness.dart';

/// A day with long names and two digits everywhere.
final _today = DateTime(2026, 12, 23);

void main() {
  late final Harness harness;
  setUpAll(() async {
    harness = await Harness.load();
    await initializeDateFormatting();
  });

  final english = labelTemplates(lookupAppL10n(appLocales.first));

  test('there are enough, in every group, none twice', () {
    expect(english.length, greaterThanOrEqualTo(40));
    expect({for (final t in english) t.id}, hasLength(english.length));
    for (final group in TemplateGroup.values) {
      expect(
        english.where((t) => t.group == group).length,
        greaterThanOrEqualTo(5),
        reason: '$group',
      );
    }
  });

  test('every motif exists', () {
    for (final template in english) {
      for (final element in template.draw(LabelMedia.standard).elements) {
        if (element is MotifElement) {
          expect(
            harness.motifs[element.motifId],
            isNotNull,
            reason: element.motifId,
          );
        }
      }
    }
  });

  test('what to change first is on top: words, a date or a code', () {
    for (final template in english) {
      final last = template.draw(LabelMedia.standard).elements.last;
      expect(last, isNot(isA<MotifElement>()), reason: template.id);
      expect(last, isNot(isA<FrameElement>()), reason: template.id);
    }
  });

  test('home shows a few of them', () {
    final l10n = lookupAppL10n(appLocales.first);
    expect(starterTemplates(l10n), hasLength(8));
    expect(starterTemplates(l10n)[2].id, 'template-box');
  });

  for (final locale in appLocales) {
    final code = locale.languageCode;

    test('nothing is cut off or too small, on any roll: $code', () async {
      final templates = labelTemplates(lookupAppL10n(locale));
      await harness.fonts.ensureLoaded('rubik', text: 'aäا请अ');
      for (final media in LabelMedia.presets) {
        final short = printableArea(media).width < 300;
        for (final template in templates) {
          if (short && template.long) continue;
          final label = template.draw(media);
          final where = '$code ${template.id} ${media.lengthMm} ${media.kind}';
          expect(label.media, media);
          _expectInside(label, where);
          for (final element in label.elements) {
            final reason = '$where ${element.id}';
            if (element is CodeElement) {
              expect(
                CodePainter.moduleDots(element),
                greaterThan(1),
                reason: reason,
              );
            }
            final (text, style) = switch (element) {
              TextElement(:final text, :final style) => (text, style),
              DateElement(:final style) => (
                InkDatePainter.format(element, _today, code),
                style,
              ),
              _ => ('', const InkTextStyle()),
            };
            if (text.isEmpty) continue;
            await harness.fonts.ensureLoaded(style.fontId, text: text);
            // Whole words in letters of about 1.6 mm at least.
            _expectFits(
              harness,
              text,
              style,
              element.box,
              short ? 15 : 18,
              code,
              reason,
            );
          }
        }
      }
    });

    test('everything on them is printed: $code', () async {
      final renderer = harness.renderer(locale: code);
      for (final template in labelTemplates(lookupAppL10n(locale))) {
        final label = template.draw(LabelMedia.standard);
        final dots = await renderer.render(label, today: _today);
        expect(dots.width, 320);
        for (final element in label.elements) {
          if (element is FrameElement) continue;
          final box = boundsOf(element.box);
          var ink = 0;
          for (var y = box.top.ceil(); y < box.bottom; y++) {
            for (var x = box.left.ceil(); x < box.right; x++) {
              ink += dots.dots[y * dots.width + x];
            }
          }
          expect(ink, greaterThan(60), reason: '${template.id} ${element.id}');
        }
        // A left and a right end that may be cut off stay empty. Round a cable
        // there is little room, so it is less there.
        final end = label.cable == null ? 8 : 4;
        for (var y = 0; y < dots.height; y++) {
          for (var x = 0; x < end; x++) {
            expect(dots.dots[y * 320 + x], 0, reason: template.id);
            expect(dots.dots[y * 320 + 319 - x], 0, reason: template.id);
          }
        }
      }
    });
  }

  test('Arabic starts on the right', () {
    final jar = labelTemplates(lookupAppL10n(const Locale('ar'))).first;
    final elements = jar.draw(LabelMedia.standard).elements;
    expect(elements.first.box.x, greaterThan(elements.last.box.x));
  });
}

/// Inside the part that is always printed, and nothing on top of another.
void _expectInside(LabelDocument label, String where) {
  final solid = [
    for (final element in label.elements)
      if (element is! FrameElement) boundsOf(element.box),
  ];
  for (final element in label.elements) {
    expect(
      fitOf(element.box, label.media, label.cable),
      Fit.inside,
      reason: '$where ${element.id}',
    );
    if (element is FrameElement) {
      final inner = boundsOf(element.box).deflate(element.stroke);
      for (final box in solid) {
        expect(inner.expandToInclude(box), inner, reason: where);
      }
    }
  }
  for (var i = 0; i < solid.length; i++) {
    for (var j = i + 1; j < solid.length; j++) {
      expect(solid[i].overlaps(solid[j]), isFalse, reason: where);
    }
  }
}

void _expectFits(
  Harness harness,
  String text,
  InkTextStyle style,
  ElementBox box,
  double size,
  String language,
  String reason,
) {
  final inset = style.invert ? 6 : 0;
  final width = box.width - 2 * inset;
  TextPainter painter(String text, double maxWidth) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: harness.fonts[style.fontId]!.family,
        fontFamilyFallback: harness.fonts.fallbackFamilies,
        fontSize: size,
        height: style.lineHeight,
        fontWeight: style.bold ? FontWeight.w700 : FontWeight.w400,
      ),
    ),
    textDirection: ui.TextDirection.ltr,
    locale: ui.Locale(language),
  )..layout(maxWidth: maxWidth);
  // Chinese may start a new line after every character.
  if (language != 'zh') {
    for (final word in text.split(RegExp(r'\s+'))) {
      final alone = painter(word, double.infinity);
      expect(
        alone.width,
        lessThanOrEqualTo(width),
        reason: '$reason: "$word" is too wide',
      );
      alone.dispose();
    }
  }
  final whole = painter(text, width);
  expect(
    whole.height,
    lessThanOrEqualTo(box.height - 2 * inset),
    reason: '$reason: "$text" is too high',
  );
  whole.dispose();
}
