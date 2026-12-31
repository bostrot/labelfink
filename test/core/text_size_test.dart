import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/cable_fold.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/model/label_series.dart';
import 'package:labelfink/core/render/label_pages.dart';
import 'package:labelfink/core/render/painters/text_painter.dart';
import 'package:labelfink/core/render/label_renderer.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/core/render/quiet.dart';
import 'package:labelfink/core/storage/label_check.dart';
import 'package:labelfink/core/storage/label_file.dart';
import 'package:labelfink/core/storage/label_store.dart';
import 'package:labelfink/features/cables/cable_design.dart';
import 'package:labelfink/features/editor/tools/text/text_size.dart';
import 'package:labelfink/features/print/print_action.dart';

import '../support/harness.dart';
import '../support/slow_renderer.dart';

/// All begin with H, so that its height can be measured on every label.
const _words = [
  'Ha', 'Hut', 'Hefe', 'Honig', 'Hirse', 'Hummus', 'Hibiskus', 'Haselnuss', //
  'Haferflocken', 'Himbeersirup', 'Holunderblüten', 'Hagebuttenpulver',
  'Hartweizengrieß', 'Hühnerbrühe', 'Hot dogs', 'Hard cheese', 'Herbs',
  'Himalayan salt', 'Hoisin sauce', 'Honey and lemon',
];

void main() {
  late final Harness harness;
  late final InkLabelRenderer renderer;
  setUpAll(() async {
    harness = await Harness.load();
    renderer = harness.renderer();
  });

  LabelDocument list(
    List<String> words, {
    bool sameSize = true,
    LabelMedia media = LabelMedia.standard,
    InkTextStyle style = const InkTextStyle(size: 88),
  }) =>
      LabelDocument.text('a', words.first, media: media, style: style).copyWith(
        series: LabelSeries(
          on: 'text',
          others: words.skip(1).toList(),
          sameSize: sameSize,
        ),
      );

  Future<List<MonoBitmap>> printed(LabelDocument label) async => [
    for (final page in await settle(renderer, label))
      await renderer.render(page.label),
  ];

  /// Height of the first letter: from the first column with ink to the first
  /// one without.
  int letterHeight(MonoBitmap dots) {
    var top = dots.height;
    var bottom = -1;
    for (var x = 0; x < dots.width; x++) {
      var ink = false;
      for (var y = 0; y < dots.height; y++) {
        if (!dots.isInk(x, y)) continue;
        ink = true;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
      if (!ink && bottom >= 0) break;
    }
    return bottom - top + 1;
  }

  double sizeOf(LabelPage page) =>
      page.label.elements.whereType<TextElement>().last.style.size;

  test('twenty words get letters of the same height', () async {
    final each = await printed(list(_words, sameSize: false));
    expect(each.map(letterHeight).toSet().length, greaterThan(5));
    final same = await printed(list(_words));
    expect(same, hasLength(20));
    expect(same.map(letterHeight).toSet(), hasLength(1));
  });

  test('a fixed height is measured in print, in every font', () async {
    for (final font in harness.fonts.all) {
      final plain = InkTextStyle(size: 88, fontId: font.id);
      final capital = await renderer.capital(plain);
      final label = LabelDocument.text(
        'a',
        'H H',
        style: plain.fixedAt(sizeForMm(5, capital)),
      );
      final height = letterHeight(await renderer.render(label));
      expect(height, closeTo(40, 2), reason: font.id);
    }
  });

  test('the longest text sets the size and looks as it does alone', () async {
    const longest = 'Hagebuttenpulver';
    for (final media in LabelMedia.presets) {
      final label = list(const ['Ha', longest, 'Honig'], media: media);
      final pages = await settle(renderer, label);
      expect(pages.every((page) => page.fits), isTrue);
      final alone = LabelDocument.text('a', longest, media: media);
      expect(
        (await renderer.render(pages[1].label)).cropToInk().$1.dots,
        (await renderer.render(alone)).cropToInk().$1.dots,
        reason: '${media.lengthMm}',
      );
      // One size more would stick out.
      final text = pages[1].label.elements.single as TextElement;
      final larger = text.copyWith(
        style: text.style.fixedAt(sizeOf(pages[1]) + 2),
      );
      final fit = (await renderer.fit(larger))!;
      expect(fit.whole && !fit.broken, isFalse, reason: '${media.lengthMm}');
    }
  });

  test('a longer word makes all smaller, without it they grow back', () async {
    final before = await settle(renderer, list(const ['Salt', 'Pepper']));
    final longer = await settle(
      renderer,
      list(const ['Salt', 'Pepper', 'Worcestershire sauce']),
    );
    expect(sizeOf(longer.first), lessThan(sizeOf(before.first)));
    final after = await settle(renderer, list(const ['Salt', 'Pepper']));
    expect(sizeOf(after.first), sizeOf(before.first));
  });

  test('works in every script, turned and on black', () async {
    const words = [
      'Salt',
      'ملح البحر الأحمر',
      '盐和糖以及香料',
      'नमक और चीनी',
      '🍎 Apples',
      'g',
    ];
    for (final style in [
      const InkTextStyle(size: 88),
      const InkTextStyle(size: 88, invert: true, bold: true),
      const InkTextStyle(size: 88, fontId: 'pacifico'),
    ]) {
      for (final turned in [false, true]) {
        final flat = list(words, style: style);
        final label = turned
            ? flat.copyWith(
                elements: [
                  flat.elements.single.withBox(
                    const ElementBox(116, 4, 88, 88, turns: 90),
                  ),
                ],
              )
            : flat;
        final pages = await settle(renderer, label);
        expect(pages.map(sizeOf).toSet(), hasLength(1));
        expect(pages.every((page) => page.fits), isTrue);
      }
    }
  });

  test('a single label is drawn at the size of its list', () async {
    final label = list(const ['Ha', 'Hagebuttenpulver']);
    final page = (await settle(renderer, label)).first;
    expect(
      (await renderer.render(label)).dots,
      (await renderer.render(page.label)).dots,
    );
  });

  test('numbers from one to three digits get the same size', () async {
    final label = LabelDocument.text(
      'a',
      'Storage box 9',
    ).copyWith(series: const LabelSeries(sameSize: true));
    final pages = await settle(
      renderer,
      label,
      pages: [
        for (final (page, _) in jobParts(label, copies: 120, firstNumber: 1))
          page,
      ],
    );
    expect(pages, hasLength(120));
    expect(pages.map(sizeOf).toSet(), hasLength(1));
  });

  group('one base line', () {
    /// All begin with H, which stands on it.
    const words = ['Hut', 'Hygge', 'Hafer', 'HÄÉ', 'Hof (g)'];

    /// Making dots of a letter may move its foot by one.
    final even = isA<Set<int>>().having(
      (feet) => feet.reduce(math.max) - feet.reduce(math.min),
      'from highest to lowest',
      lessThanOrEqualTo(1),
    );

    /// The last row of the first letter.
    int foot(MonoBitmap dots) {
      var bottom = -1;
      for (var x = 0; x < dots.width; x++) {
        var ink = false;
        for (var y = 0; y < dots.height; y++) {
          if (!dots.isInk(x, y)) continue;
          ink = true;
          if (y > bottom) bottom = y;
        }
        if (!ink && bottom >= 0) break;
      }
      return bottom;
    }

    test('for the same and for a fixed size, on every label size', () async {
      for (final media in LabelMedia.presets) {
        for (final fontId in ['rubik', 'oswald']) {
          final style = InkTextStyle(size: 88, fontId: fontId);
          for (final label in [
            list(words, media: media, style: style),
            list(
              words,
              media: media,
              style: style.fixedAt(26),
              sameSize: false,
            ),
          ]) {
            final reason = '${media.lengthMm} $fontId ${label.series.sameSize}';
            final pages = await settle(renderer, label);
            expect(pages.every((page) => page.fits), isTrue, reason: reason);
            final feet = <int>{};
            for (final page in pages) {
              feet.add(foot(await renderer.render(page.label)));
            }
            expect(feet, even, reason: reason);
          }
        }
      }
    });

    test('tall letters and deep ones together still fit', () async {
      // Each alone would fill the height.
      final label = list(const ['HÅ', 'Hg', 'H']);
      final pages = await settle(renderer, label);
      final feet = <int>{};
      for (final page in pages) {
        expect(page.fits, isTrue);
        final fit = (await renderer.fit(page.label.elements.single))!;
        final base = (page.label.elements.single as TextElement).base!;
        expect(base - fit.up, greaterThanOrEqualTo(0));
        expect(base + fit.down, lessThanOrEqualTo(fit.space));
        feet.add(foot(await renderer.render(page.label)));
      }
      expect(feet, even);
    });

    test('a size that is too high stays inside', () async {
      final label = list(
        const ['HÅ', 'Hg', 'H'],
        sameSize: false,
        style: const InkTextStyle(size: 88).fixedAt(90),
      );
      for (final page in await settle(renderer, label)) {
        expect(page.fits, isTrue);
        final box = page.label.elements.single.box;
        final dots = await renderer.render(page.label);
        for (var x = 0; x < dots.width; x++) {
          for (var y = 0; y < dots.height; y++) {
            if (!dots.isInk(x, y)) continue;
            expect(y, inInclusiveRange(box.y, box.y + box.height - 1));
          }
        }
      }
    });

    test(
      'Automatic, two lines and a single label stay in the middle',
      () async {
        Future<void> expectAlone(LabelPage page) async {
          final alone = LabelDocument(
            id: 'a',
            media: page.label.media,
            elements: [
              LabelElement.fromJson(
                page.label.elements.single.toJson()..remove('base'),
              )!,
            ],
          );
          expect(
            (await renderer.render(page.label)).dots,
            (await renderer.render(alone)).dots,
            reason: page.name,
          );
        }

        for (final page in await settle(
          renderer,
          list(words, sameSize: false),
        )) {
          await expectAlone(page);
        }
        final lines = await settle(
          renderer,
          list(const ['Hygge', 'Worcestershire sauce']),
        );
        await expectAlone(lines.last);
        final one = LabelDocument.text(
          'a',
          'Hygge',
          style: const InkTextStyle(size: 88).fixedAt(40),
        );
        final page = (await settle(renderer, one)).single;
        expect((page.label.elements.single as TextElement).base, isNull);
      },
    );

    test('small pictures show the same, and nothing of it is saved', () async {
      for (final label in [
        list(words),
        list(
          words,
          sameSize: false,
          style: const InkTextStyle(size: 88).fixedAt(40),
        ),
      ]) {
        final page = (await settle(renderer, label)).first;
        expect(
          (await renderer.render(label)).dots,
          (await renderer.render(page.label)).dots,
        );
        expect(jsonEncode(label.toJson()), isNot(contains('"base"')));
      }
    });
  });

  group('a long list', () {
    final many = [for (var i = 0; i < 25; i++) 'Word $i'];

    test('ends at once when it is no longer wanted', () async {
      final slow = SlowRenderer()..over(renderer);
      final work = settle(slow, list(many), look: () => throw const OldWork());
      slow.go();
      await expectLater(work, throwsA(isA<OldWork>()));
      expect(slow.asked, lessThan(2));
    });

    test('waits while somebody uses the screen', () async {
      for (final (words, waits) in [
        (many, true),
        (many.take(5).toList(), false),
      ]) {
        final slow = SlowRenderer()
          ..over(renderer)
          ..go();
        var done = false;
        final work = settle(slow, list(words)).then((_) => done = true);
        for (var i = 0; i < 20; i++) {
          Quiet.touched();
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(done, !waits);
        if (waits) expect(slow.asked, lessThan(5));
        await work;
      }
    });

    test('needs few pictures, and no text is set twice', () async {
      // Words no other test uses: what is known already costs nothing.
      final label = list([for (var i = 0; i < 60; i++) 'Quince ${7000 + i}']);
      picturesMade = 0;
      final pages = await settle(renderer, label);
      // Two sizes of every text, and all words together in a few.
      expect(picturesMade, lessThan(2 * 60 + 15));
      picturesMade = 0;
      for (final page in pages) {
        await renderer.render(page.label);
      }
      expect(picturesMade, 0);
    });

    test('a page of text in one line takes no time', () async {
      final page = ('many words ' * 2000).substring(0, 20000);
      final fixed = const InkTextStyle(size: 88).fixedAt(41);
      final watch = Stopwatch()..start();
      for (final label in [
        list(['Salt', page]),
        list(['Salt', page], sameSize: false, style: fixed),
      ]) {
        final pages = await settle(renderer, label);
        expect(pages.map((page) => page.fits), [true, false]);
        final dots = await renderer.render(pages.last.label);
        expect(dots.dots, contains(1), reason: 'cut off, but there');
      }
      // It took 13 seconds for each.
      expect(watch.elapsed, lessThan(const Duration(seconds: 6)));
    });
  });

  group('one very long text', () {
    String many(int letters) => ('many words ' * 2000).substring(0, letters);

    test('does not make the others unreadable', () async {
      final short = await settle(renderer, list(const ['Salt', 'Pepper']));
      for (final letters in [300, 500, 5000]) {
        final label = list(['Salt', many(letters), 'Pepper']);
        final pages = await settle(renderer, label);
        expect(pages.map((page) => page.fits), [true, false, true]);
        expect(sizeOf(pages.first), sizeOf(short.first));
        expect(sizeOf(pages.last), sizeOf(short.last));
      }
    });

    test('gets small letters when somebody wants it, and is named', () async {
      final label = list(['Salt', many(400), 'Pepper']);
      final pages = await settle(renderer, label);
      expect(pages[1].canFit, isTrue);
      final after = await settle(
        renderer,
        await madeToFit(renderer, label, pages),
      );
      expect(after.every((page) => page.fits), isTrue);
      expect(after.map((page) => page.tiny), [false, true, false]);
      expect(sizeOf(after.first), sizeOf(pages.first));
    });

    test('no key where only fewer words help', () async {
      for (final label in [
        list(['Salt', many(5000)]),
        list(
          ['Salt', many(5000)],
          sameSize: false,
          style: const InkTextStyle(size: 88).fixedAt(40),
        ),
        LabelDocument.text(
          'a',
          many(5000),
          style: const InkTextStyle(size: 88).fixedAt(40),
        ),
      ]) {
        final page = (await settle(renderer, label)).last;
        expect(page.fits, isFalse);
        expect(page.canFit, isFalse);
      }
    });

    test('wherever there is a key, it helps', () async {
      final word = 'Donaudampfschiff' * 5;
      for (final size in [20.0, 40.0, 84.0]) {
        for (final label in [
          list(['Salt', word]),
          list(
            ['Salt', word],
            sameSize: false,
            style: const InkTextStyle(size: 88).fixedAt(size),
          ),
          LabelDocument.text(
            'a',
            word,
            style: const InkTextStyle(size: 88).fixedAt(size),
          ),
        ]) {
          final pages = await settle(renderer, label);
          expect(pages.last.canFit, isTrue, reason: '$size');
          final after = await settle(
            renderer,
            await madeToFit(renderer, label, pages),
          );
          expect(after.every((page) => page.fits), isTrue, reason: '$size');
        }
      }
    });

    test('only long texts are all as large as they fit, and named', () async {
      final pages = await settle(renderer, list([many(400), many(450)]));
      expect(pages.every((page) => page.fits && page.tiny), isTrue);
      expect(pages.map(sizeOf).toSet(), hasLength(1));
      // Each on its own is no better.
      final each = await settle(
        renderer,
        list(['Salt', many(400)], sameSize: false),
      );
      expect(each.map((page) => page.tiny), [false, true]);
    });

    test('the limit is 1.4 mm in every font', () async {
      for (final font in harness.fonts.all) {
        final style = InkTextStyle(size: 88, fontId: font.id);
        final size = await leastSize(renderer, style);
        final mm = letterMm(size, await renderer.capital(style));
        expect(mm, inInclusiveRange(1.4, 1.6), reason: font.id);
      }
    });
  });

  group('a fixed size', () {
    test('does not split a word without saying so', () async {
      final label = list(
        ['Salt', 'Donaudampfschifffahrt'],
        sameSize: false,
        style: const InkTextStyle(size: 88).fixedAt(36),
      );
      final pages = await settle(renderer, label);
      final fit = (await renderer.fit(pages.last.label.elements.single))!;
      expect((fit.whole, fit.broken), (true, true), reason: 'on two lines');
      expect(pages.map((page) => page.fits), [true, false]);
    });

    final large = const InkTextStyle(size: 88).fixedAt(60);

    test('breaks between words, and says when that does not help', () async {
      final label = list(
        const [
          'Salt',
          'Sea salt',
          'Fine',
          'Worcestershire',
          'a b c d e f g h i j k l m n',
        ],
        sameSize: false,
        style: const InkTextStyle(size: 88).fixedAt(38),
      );
      final pages = await settle(renderer, label);
      expect(pages.map((page) => page.fits), [true, true, true, true, true]);
      final tall = await settle(
        renderer,
        list(
          const ['Salt', 'Sea salt from France', 'Worcestershire'],
          sameSize: false,
          style: large,
        ),
      );
      expect(tall.map((page) => page.fits), [true, false, false]);
      expect(tall.where((page) => !page.fits).map((page) => page.name), [
        'Sea salt from France',
        'Worcestershire',
      ]);
      expect(tall.map(sizeOf).toSet(), {60}, reason: 'nothing by itself');
    });

    test('one tap makes one label fit and leaves the others', () async {
      final label = list(
        const ['Salt', 'Worcestershire', 'Sea salt from France'],
        sameSize: false,
        style: large,
      );
      final pages = await settle(renderer, label);
      final fixed = await madeToFit(renderer, label, [pages[1]]);
      final after = await settle(renderer, fixed);
      expect(after.map((page) => page.fits), [true, true, false]);
      expect(after.map((page) => page.smaller), [false, true, false]);
      expect(sizeOf(after.first), 60);
      final again = await settle(
        renderer,
        await madeToFit(renderer, fixed, after),
      );
      expect(again.every((page) => page.fits), isTrue);
    });

    test('of a single text or date gets smaller itself', () async {
      final text = LabelDocument.text('a', 'Worcestershire', style: large);
      final date = LabelDocument(
        id: 'd',
        elements: [
          DateElement(
            id: 'd',
            box: const ElementBox(8, 4, 100, 88),
            pattern: 'yMMMMd',
            style: large,
          ),
        ],
      );
      for (final label in [text, date]) {
        final pages = await settle(renderer, label);
        expect(pages.single.canFit, isTrue);
        final fixed = await madeToFit(renderer, label, pages);
        expect(fixed.series.isPlain, isTrue);
        final style = styleOf(fixed.elements.single)!;
        expect(style.autoFit, isFalse);
        expect(style.size, lessThan(60));
        expect((await settle(renderer, fixed)).single.fits, isTrue);
      }
    });

    test('and back to automatic gives the same picture', () async {
      for (final size in [88.0, 400.0]) {
        final auto = InkTextStyle(size: size);
        final back = auto.fixedAt(30).fixedAt(50).fitted();
        expect(back.toJson(), auto.toJson());
      }
    });
  });

  test('too much text is said, also when nothing helps', () async {
    final page = (await settle(
      renderer,
      LabelDocument.text('a', List.filled(80, 'many words').join(' ')),
    )).single;
    expect(page.fits, isFalse);
    expect(page.canFit, isFalse);
  });

  group('on a cable', () {
    test('both ends get the same size', () async {
      final label = const CableDesign(
        text: 'TV',
        fold: CableFold(otherEnd: 'Living room socket'),
      ).draw('a').copyWith(series: const LabelSeries(sameSize: true));
      expect(label.count, 2);
      final pages = await settle(renderer, label);
      expect(pages.map(sizeOf).toSet(), hasLength(1));
      expect(CableDesign.of(label), isNotNull, reason: 'its own screen');
    });

    test('a list of cables, each with its two ends', () async {
      final label =
          const CableDesign(
                text: 'TV',
                motif: 'cables-plug',
                fold: CableFold(otherEnd: ''),
              )
              .draw('a')
              .copyWith(
                series: const LabelSeries(
                  others: ['Router', 'Printer'],
                  sameSize: true,
                ),
              );
      final pages = await settle(renderer, label);
      expect(pages.map((page) => page.name), [
        'TV', 'TV', 'Router', 'Router', 'Printer', 'Printer', //
      ]);
      expect(pages.map(sizeOf).toSet(), hasLength(1));
      expect(pages.every((page) => page.fits), isTrue);
    });

    test('a fixed size is read again as the same design', () {
      const design = CableDesign(text: 'TV', size: 40);
      final label = design.draw('a');
      expect(CableDesign.of(label)?.size, 40);
    });
  });

  group('is saved', () {
    final label = list(const ['Salt', 'Pepper']).copyWith(
      series: const LabelSeries(
        on: 'text',
        others: ['Pepper'],
        sameSize: true,
        smaller: ['Pepper'],
      ),
    );

    LabelDocument again(LabelDocument label) =>
        readLabel(jsonDecode(jsonEncode(label.toJson())));

    test('with the label, and in a file', () async {
      expect(labelContent(again(label)), labelContent(label));
      final fixed = LabelDocument.text(
        'b',
        'x',
        style: const InkTextStyle(size: 88).fixedAt(40),
      );
      expect(labelContent(again(fixed)), labelContent(fixed));
      final store = MemoryLabelStore();
      await LabelFile.read(
        store,
        LabelFile.write(store, [label, fixed]),
        newId: () => 'new',
      );
      expect(store.labels.value.map(labelContent).toSet(), {
        labelContent(label),
        labelContent(fixed),
      });
    });

    test('and changes nothing in labels without it', () {
      final json = LabelDocument.text('a', 'Salt').toJson();
      expect(json.keys, isNot(contains('series')));
      expect(
        (json['elements']! as List).single as Map,
        isNot(contains('largest')),
      );
      expect(again(LabelDocument.text('a', 'Salt')).series.isPlain, isTrue);
    });

    test('damaged words do not take the label with them', () {
      final json = LabelDocument.text('a', 'Salt').toJson()
        ..['series'] = {
          'on': 3,
          'others': ['Pepper', 4, null],
          'sameSize': 'yes',
          'smaller': 'x',
        };
      final read = readLabel(jsonDecode(jsonEncode(json)));
      expect(read.series.others, ['Pepper']);
      expect(read.series.sameSize, isFalse);
    });
  });
}
