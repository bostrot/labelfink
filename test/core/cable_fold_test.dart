import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/cable_fold.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/core/storage/label_check.dart';
import 'package:labelfink/features/cables/cable_design.dart';
import 'package:labelfink/features/editor/editor_controller.dart';
import 'package:labelfink/features/editor/geometry.dart';
import 'package:labelfink/features/templates/starter_templates.dart';
import 'package:labelfink/l10n/l10n.dart';

import '../support/harness.dart';

const _roll = LabelMedia(
  widthMm: 14,
  lengthMm: 75,
  kind: MediaKind.cable,
  tailMm: 47,
);

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  const media = LabelMedia.standard;

  group('the empty middle', () {
    for (final (mm, empty, panel) in [
      // Circumference and 2 mm; both halves share the rest of 320 dots.
      (4.0, 14.57, 101),
      (6.0, 20.85, 76),
      (7.0, 23.99, 64),
      (8.0, 27.13, 51),
    ]) {
      test('of a cable of $mm mm', () {
        final fold = CableFold(thicknessMm: mm);
        expect(fold.emptyMm(media), closeTo(empty, 0.01));
        expect(fold.panelDots(media), panel);
        expect(fold.hasRoom(media), isTrue);
        final dots = media.dotsX - 2 * panel;
        expect(dots / LabelMedia.dotsPerMm, greaterThanOrEqualTo(empty - 0.01));
        expect(dots / LabelMedia.dotsPerMm, lessThan(empty + 0.3));
      });
    }

    test('says when nothing is left', () {
      expect(const CableFold(thicknessMm: 9).hasRoom(media), isFalse);
      expect(const CableFold(thicknessMm: 30).panelDots(media), 0);
      const long = LabelMedia(widthMm: 14, lengthMm: 75);
      expect(const CableFold(thicknessMm: 9).hasRoom(long), isTrue);
    });

    test('is only a fold on a label with a tail', () {
      for (final mm in [4.0, 20.0]) {
        final fold = CableFold(thicknessMm: mm, style: CableStyle.wrap);
        expect(fold.styleOn(_roll), CableStyle.flag);
        // 75 mm to print on, 37.5 each, without the fold.
        expect(_roll.dotsX, 599);
        expect(fold.panelDots(_roll), 291);
      }
    });
  });

  test('wrapped, the words come back at least every third of the way', () {
    for (final mm in [4.0, 6.0, 8.0, 12.0]) {
      final fold = CableFold(style: CableStyle.wrap, thicknessMm: mm);
      final step = fold.panelDots(media) / LabelMedia.dotsPerMm;
      expect(step, greaterThanOrEqualTo(5), reason: '$mm');
      expect(fold.times(media) * fold.panelDots(media), lessThanOrEqualTo(320));
      if (mm >= 6) expect(step, lessThan(fold.aroundMm / 2), reason: '$mm');
    }
    const thick = CableFold(style: CableStyle.wrap, thicknessMm: 14);
    expect(thick.reachesRound(media), isFalse);
    expect(
      thick.reachesRound(const LabelMedia(widthMm: 14, lengthMm: 50)),
      isTrue,
    );
  });

  group('the picture', () {
    /// The first part, the last part and whether the middle is empty.
    Future<(MonoBitmap, MonoBitmap, bool)> halves(
      CableDesign design, {
      LabelMedia media = media,
    }) async {
      final dots = await harness.renderer().render(design.draw('a'));
      expect(dots.width, media.dotsX);
      final panel = design.fold.panelDots(media);
      final left = MonoBitmap(panel, 96);
      final right = MonoBitmap(panel, 96);
      var empty = true;
      for (var y = 0; y < 96; y++) {
        for (var x = 0; x < dots.width; x++) {
          if (!dots.isInk(x, y)) continue;
          if (x < panel) {
            left.set(x, y);
          } else if (x >= dots.width - panel) {
            right.set(x - (dots.width - panel), y);
          } else {
            empty = false;
          }
        }
      }
      return (left, right, empty);
    }

    for (final (name, text) in [
      ('one word', 'Router'),
      ('two lines', 'Router\nPort 1'),
      ('Arabic', 'راوتر\nمنفذ 1'),
      ('Chinese', '路由器\n端口 1'),
    ]) {
      for (final turn in [false, true]) {
        test('both halves are the same, turned: $turn, $name', () async {
          final (left, right, empty) = await halves(
            CableDesign(
              text: text,
              motif: 'cables-network',
              fold: CableFold(turnBack: turn),
            ),
          );
          expect(empty, isTrue);
          expect(left.inkCount, greaterThan(200));
          expect(right.dots, turn ? left.dots.reversed.toList() : left.dots);
        });
      }
    }

    test('on a label with a tail the fold stays free', () async {
      final (left, right, empty) = await halves(
        const CableDesign(text: 'Router', media: _roll),
        media: _roll,
      );
      expect(empty, isTrue);
      expect(right.dots, left.dots);
    });

    test('wrapped, the words read from the bottom up', () async {
      const fold = CableFold(style: CableStyle.wrap, thicknessMm: 12);
      final dots = await harness.renderer().render(
        const CableDesign(text: 'L', fold: fold).draw('a'),
      );
      var (top, bottom, left, right) = (96, -1, 320, -1);
      final ink = [
        for (var y = 0; y < 96; y++)
          for (var x = 0; x < fold.panelDots(media); x++)
            if (dots.isInk(x, y)) (x, y),
      ];
      for (final (x, y) in ink) {
        if (y < top) top = y;
        if (y > bottom) bottom = y;
        if (x < left) left = x;
        if (x > right) right = x;
      }
      // An L that fell over to its left: the stem lies below, the foot
      // stands up on the right.
      int near(bool Function(int x, int y) edge) =>
          ink.where((dot) => edge(dot.$1, dot.$2)).length;
      expect(
        near((x, y) => y > bottom - 3),
        greaterThan(2 * near((x, y) => y < top + 3)),
      );
      expect(
        near((x, y) => x > right - 3),
        greaterThan(1.3 * near((x, y) => x < left + 3)),
      );
    });

    test('wrapped, every part is the same', () async {
      const fold = CableFold(style: CableStyle.wrap);
      final dots = await harness.renderer().render(
        const CableDesign(text: 'Router', fold: fold).draw('a'),
      );
      final step = fold.panelDots(media);
      expect(fold.times(media), 6);
      for (var y = 0; y < 96; y++) {
        for (var x = step; x < step * 6; x++) {
          expect(dots.isInk(x, y), dots.isInk(x - step, y));
        }
      }
      expect(dots.inkCount, greaterThan(600));
    });
  });

  test('words never break, they get smaller or are cut', () async {
    final renderer = harness.renderer();
    // How many rows of the first part have ink, in blocks: the lines.
    Future<int> lines(String text, double mm) async {
      final fold = CableFold(thicknessMm: mm);
      final dots = await renderer.render(
        CableDesign(text: text, fold: fold).draw('a'),
      );
      final panel = fold.panelDots(media);
      var count = 0;
      var before = false;
      for (var y = 0; y < 96; y++) {
        var ink = false;
        for (var x = 0; x < panel; x++) {
          ink = ink || dots.isInk(x, y);
        }
        if (ink && !before) count++;
        before = ink;
      }
      return count;
    }

    for (final mm in [4.0, 6.0, 8.0, 9.0, 10.0, 11.0]) {
      expect(await lines('ROUTER', mm), 1, reason: '$mm');
      expect(await lines('ROUTER\nPORT', mm), 2, reason: '$mm');
    }
  });

  test('long text gets too small, short text does not', () async {
    final renderer = harness.renderer();
    Future<double> size(String text) async => (await renderer.fit(
      CableDesign(text: text).draw('a').elements.last,
      onCable: true,
    ))!.size;
    expect(await size('Port 1'), greaterThan(CableDesign.leastLetters));
    expect(
      await size('Living room television and the old video recorder below'),
      lessThan(CableDesign.leastLetters),
    );
  });

  test('is saved, and read again as the same design', () {
    for (final mirrored in [false, true]) {
      for (final paper in [...LabelMedia.presets]) {
        final design = CableDesign(
          text: 'TV',
          motif: 'cables-plug',
          fold: const CableFold(
            thicknessMm: 7,
            turnBack: true,
            otherEnd: 'Wall',
          ),
          media: paper,
          mirrored: mirrored,
        );
        final label = readLabel(design.draw('a').toJson());
        expect(label.cable, design.fold);
        final again = CableDesign.of(label.copyWith(name: 'x'))!;
        expect(again.text, 'TV');
        expect(again.motif, 'cables-plug');
      }
    }
    // Changed by hand, it belongs to the editor.
    final label = const CableDesign(text: 'TV').draw('a');
    final moved = label.elements.single;
    expect(
      CableDesign.of(
        label.copyWith(elements: [moved.withBox(moved.box.copyWith(x: 20))]),
      ),
      isNull,
    );
    expect(CableDesign.of(LabelDocument.text('a', 'Salt')), isNull);
  });

  test('a new cable label has room on every roll', () {
    final l10n = lookupAppL10n(const Locale('en'));
    for (final paper in LabelMedia.presets) {
      final label = newCableLabel(l10n, paper);
      expect(label.hasRoom, isTrue, reason: '${paper.lengthMm} mm');
      expect(
        label.cable!.style,
        paper.lengthMm < 40 ? CableStyle.wrap : CableStyle.flag,
        reason: '${paper.lengthMm} mm',
      );
      for (final template in labelTemplates(l10n)) {
        final drawn = template.draw(paper);
        expect(drawn.hasRoom, isTrue, reason: '${template.id} $paper');
      }
    }
  });

  test('can be drawn and read again on every roll, for every cable', () {
    const short = LabelMedia(widthMm: 14, lengthMm: 15);
    for (final paper in [...LabelMedia.presets, short, _roll]) {
      for (var mm = 1.0; mm <= CableFold.thickestMm; mm++) {
        for (final style in CableStyle.values) {
          for (final motif in [null, 'cables-network']) {
            final fold = CableFold(style: style, thicknessMm: mm);
            final label = CableDesign(
              text: 'TV',
              motif: motif,
              fold: fold,
              media: paper,
            ).draw('a');
            final why = '${paper.lengthMm} mm, $style, $mm mm, $motif';
            final again = CableDesign.of(readLabel(label.toJson()));
            expect(again?.fold, fold, reason: why);
            expect(again?.motif, motif, reason: why);
          }
        }
      }
    }
  });

  test('impossible numbers from a file do no harm', () {
    final json = const CableDesign(text: 'TV').draw('a').toJson();
    json['cable'] = {'style': 'knot', 'thickness': -5};
    final fold = readLabel(json).cable!;
    expect(fold.style, CableStyle.flag);
    expect(fold.thicknessMm, CableFold.thinnestMm);
  });

  test('the label for the other end has the other words', () {
    CableDesign design(String? other) => CableDesign(
      text: 'Router',
      motif: 'cables-network',
      fold: CableFold(otherEnd: other),
    );
    List<String> words(String? other) => [
      for (final end in design(other).draw('a').ends)
        end.elements.whereType<TextElement>().single.text,
    ];
    expect(words(null), ['Router']);
    expect(words(''), ['Router', 'Router']);
    expect(words('Desk'), ['Router', 'Desk']);
  });

  test('another roll in the editor: still a cable label', () {
    for (final paper in LabelMedia.presets) {
      final editor = EditorController(
        const CableDesign(
          text: 'TV',
          motif: 'cables-plug',
          fold: CableFold(thicknessMm: 9),
          media: LabelMedia(widthMm: 14, lengthMm: 50),
        ).draw('a').copyWith(name: 'Mine', pinned: true),
      )..setMedia(paper);
      final design = CableDesign.of(editor.label);
      expect(design?.media, paper, reason: '${paper.lengthMm} mm');
      expect(design?.fold.thicknessMm, 9);
      expect(editor.label.name, 'Mine');
      expect(editor.label.pinned, isTrue);
      editor.dispose();
    }
  });

  test('the editor keeps things in the first half', () {
    final editor = EditorController(const CableDesign(text: 'TV').draw('a'));
    expect(editor.area.width, 76);
    final box = editor.centeredBox(500, 40);
    expect(box.x + box.width, lessThanOrEqualTo(76));
    editor.add(TextElement(id: 'b', box: box.copyWith(x: 60), text: 'x'));
    expect(editor.firstOutside?.id, 'b');
    editor.bringInside('b');
    expect(editor.fit(editor.selected!), isNot(Fit.outside));
    editor.dispose();
  });
}
