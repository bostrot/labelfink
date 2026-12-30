import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/catalog/font_catalog.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/render/label_renderer.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/core/storage/label_store.dart';

import '../support/harness.dart';

const _android = TargetPlatformVariant({TargetPlatform.android});
const _ios = TargetPlatformVariant({TargetPlatform.iOS});

/// Drawing without a window ends the whole app on some Android phones, and a
/// running print job with it.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  Future<bool> draws(
    WidgetTester tester,
    Future<Object?> work, [
    int rounds = 200,
  ]) async {
    var done = false;
    work.then((_) => done = true).ignore();
    for (var i = 0; i < rounds && !done; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump();
    }
    return done;
  }

  void become(WidgetTester tester, AppLifecycleState state) =>
      tester.binding.handleAppLifecycleStateChanged(state);

  for (final (what, make) in <(String, Future<Object?> Function())>[
    ('dots', () => MonoBitmap(8, 8).toImage()),
    (
      'a label',
      // New fonts each time, see Harness.pump.
      () => InkLabelRenderer(
        fonts: FontCatalog(rootBundle, harness.fonts.everything),
        motifs: harness.motifs,
        readImage: MemoryLabelStore().readImage,
      ).render(LabelDocument.text('a', 'Box')),
    ),
  ]) {
    testWidgets('$what: only in front', variant: _android, (tester) async {
      become(tester, AppLifecycleState.resumed);
      expect(await draws(tester, make()), isTrue);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        become(tester, state);
        expect(await draws(tester, make(), 20), isFalse, reason: state.name);
      }
      final waiting = make();
      become(tester, AppLifecycleState.hidden);
      become(tester, AppLifecycleState.inactive);
      become(tester, AppLifecycleState.resumed);
      expect(await draws(tester, waiting), isTrue);
    });

    testWidgets('$what: an iPhone does not wait', variant: _ios, (
      tester,
    ) async {
      become(tester, AppLifecycleState.inactive);
      expect(await draws(tester, make()), isTrue);
      become(tester, AppLifecycleState.resumed);
    });
  }

  test('no picture is made without asking', () {
    final found = <String>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final picture = RegExp(r'await (picture|record)\.toImage\((?!\);)');
        if (!picture.hasMatch(line) &&
            !line.contains('descriptor.instantiateCodec(')) {
          continue;
        }
        found.add(file.path);
        final before = lines.sublist(i < 6 ? 0 : i - 6, i).join('\n');
        expect(before, contains('await inSight();'), reason: '$file:${i + 1}');
      }
    }
    expect(found, hasLength(greaterThan(5)));
  });
}
