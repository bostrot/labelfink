import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/storage/settings_store.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/features/editor/editor_screen.dart';
import 'package:labelfink/features/saved/label_files.dart';
import 'package:labelfink/features/saved/label_thumb.dart';
import 'package:labelfink/features/saved/saved_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:labelfink/core/catalog/motif_shelf.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/harness.dart';

class FakeFiles implements LabelFiles {
  final List<(String, String, List<int>)> shared = [];
  List<int>? toPick;
  bool fails = false;

  @override
  Future<void> share(String name, String type, Stream<List<int>> file) async {
    if (fails) throw Exception('full');
    shared.add((name, type, [await for (final part in file) ...part]));
  }

  final List<(String, List<int>)> saved = [];
  bool backsOut = false;
  final List<List<int>> opened = [];
  bool unreadable = false;
  void Function()? arrived;

  @override
  Future<bool> save(String name, String type, Stream<List<int>> file) async {
    if (fails) throw Exception('full');
    if (backsOut) return false;
    saved.add((name, [await for (final part in file) ...part]));
    return true;
  }

  @override
  Future<Stream<List<int>>?> takeOpened() async {
    if (unreadable) {
      unreadable = false;
      throw PlatformException(code: 'unreadable');
    }
    return opened.isEmpty ? null : Stream.value(opened.removeAt(0));
  }

  @override
  void listen(void Function() arrived) => this.arrived = arrived;

  @override
  Future<Stream<List<int>>?> pick() async =>
      toPick == null ? null : Stream.value(toPick!);
}

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  late FakeFiles files;
  setUp(() => LabelFiles.instance = files = FakeFiles());
  tearDown(() => LabelFiles.instance = const SystemLabelFiles());

  final labels = [
    LabelDocument.text('a', 'Salt').copyWith(updatedAt: DateTime(2026, 1, 3)),
    LabelDocument.text('b', 'Pepper').copyWith(updatedAt: DateTime(2026, 1, 2)),
  ];

  Future<void> tap(WidgetTester tester, TestApp app, Finder what) async {
    await tester.tap(what);
    await app.settle(tester, 6);
  }

  /// The menu of the label at [index], or of the screen.
  Future<void> menu(
    WidgetTester tester,
    TestApp app,
    String choice, {
    int? index,
  }) async {
    final buttons = find.byTooltip('More');
    await tap(tester, app, index == null ? buttons.last : buttons.at(index));
    await tap(tester, app, find.text(choice));
  }

  testWidgets('delete and undo', (tester) async {
    final app = await harness.pump(tester, at: Routes.saved, labels: labels);
    await menu(tester, app, 'Delete', index: 0);
    expect(find.text('Salt'), findsNothing);
    expect(app.store.labels.value.single.id, 'b');
    await tap(tester, app, find.text('Undo'));
    expect(find.text('Salt'), findsOneWidget);
    expect(app.store.labels.value, hasLength(2));
    await app.close(tester);
  });

  testWidgets('the undo note goes away by itself', (tester) async {
    final app = await harness.pump(tester, at: Routes.saved, labels: labels);
    await menu(tester, app, 'Delete', index: 0);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Undo'), findsNothing);
    await app.close(tester);
  });

  testWidgets('rename, and back to the text on the label', (tester) async {
    final app = await harness.pump(tester, at: Routes.saved, labels: labels);
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await menu(tester, app, 'Rename', index: 0);
    await tester.enterText(field, ' Kitchen ');
    await tap(tester, app, find.text('Save'));
    expect(find.text('Kitchen'), findsOneWidget);
    expect(app.store.labels.value.first.name, 'Kitchen');
    await menu(tester, app, 'Rename', index: 0);
    await tester.enterText(field, 'Other');
    await tap(tester, app, find.text('Cancel'));
    expect(find.text('Kitchen'), findsOneWidget);
    await menu(tester, app, 'Rename', index: 0);
    await tester.enterText(field, '');
    await tap(tester, app, find.text('Save'));
    expect(find.text('Salt'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a copy can be opened right away', (tester) async {
    final app = await harness.pump(tester, at: Routes.saved, labels: labels);
    await menu(tester, app, 'Duplicate', index: 1);
    expect(find.text('Pepper'), findsNWidgets(2));
    expect(app.store.labels.value.map((l) => l.id).toSet(), hasLength(3));
    await tap(tester, app, find.text('Open'));
    expect(find.byType(EditorScreen), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('favorites come first and can be shown alone', (tester) async {
    final app = await harness.pump(tester, at: Routes.saved, labels: labels);
    await tap(tester, app, find.text('Favorites'));
    expect(find.text('No favorites yet'), findsOneWidget);
    await tap(tester, app, find.text('Favorites'));
    await menu(tester, app, 'Add to favorites', index: 1);
    expect(find.bySemanticsLabel(RegExp('Favorite\$')), findsWidgets);
    await tap(tester, app, find.text('Favorites'));
    expect(find.text('Pepper'), findsOneWidget);
    expect(find.text('Salt'), findsNothing);
    await menu(tester, app, 'Remove from favorites', index: 0);
    expect(find.text('No favorites yet'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('search and sort', (tester) async {
    final app = await harness.pump(tester, at: Routes.saved, labels: labels);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Salt'), lessThan(top('Pepper')));
    await tap(tester, app, find.text('Last changed'));
    await tap(tester, app, find.text('Name'));
    expect(top('Pepper'), lessThan(top('Salt')));
    expect(app.settings.read().labelSort, LabelSort.name);
    await tester.enterText(find.byType(TextField), 'sal');
    await app.settle(tester, 3);
    expect(find.text('Pepper'), findsNothing);
    await tester.enterText(find.byType(TextField), 'xyz');
    await app.settle(tester, 3);
    expect(find.text('No label found'), findsOneWidget);
    await tap(tester, app, find.byIcon(Icons.close_rounded));
    expect(find.text('Pepper'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('share as picture', (tester) async {
    final app = await harness.pump(tester, at: Routes.saved, labels: labels);
    await menu(tester, app, 'Share as picture', index: 0);
    await app.settle(tester);
    final (name, type, bytes) = files.shared.single;
    expect((name, type), ('Salt.png', 'image/png'));
    final (size, black, white) = (await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
      final image = (await codec.getNextFrame()).image;
      final data = (await image.toByteData())!;
      var black = 0;
      var white = 0;
      for (var i = 0; i < data.lengthInBytes; i += 4) {
        final pixel = data.getUint32(i);
        if (pixel == 0x000000ff) black++;
        if (pixel == 0xffffffff) white++;
      }
      return (Size(image.width * 1.0, image.height * 1.0), black, white);
    }))!;
    expect(size, const Size(1280, 448));
    expect(black, greaterThan(10000));
    expect(black + white, 1280 * 448);
    await app.close(tester);
  });

  testWidgets('share as file, delete, open the file again', (tester) async {
    final app = await harness.pump(tester, at: Routes.saved, labels: labels);
    await menu(tester, app, 'Share as file', index: 0);
    final (name, _, bytes) = files.shared.single;
    expect(name, 'Salt.labelfink');
    await menu(tester, app, 'Delete', index: 0);
    files.toPick = bytes;
    await menu(tester, app, 'Open file');
    expect(find.text('1 label added'), findsOneWidget);
    expect(find.text('Salt'), findsOneWidget);
    await tap(tester, app, find.text('Open'));
    expect(find.byType(EditorScreen), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('everything into one file and back on an empty phone', (
    tester,
  ) async {
    var app = await harness.pump(tester, at: Routes.saved, labels: labels);
    await menu(tester, app, 'Share all as a file');
    final (name, _, bytes) = files.shared.single;
    expect(name, matches(r'^labelfink-\d{4}-\d\d-\d\d\.labelfink$'));
    files.toPick = bytes;
    await menu(tester, app, 'Open file');
    expect(find.text('All of these labels are here already.'), findsOneWidget);
    await app.close(tester);

    app = await harness.pump(tester, at: Routes.saved);
    await menu(tester, app, 'Open file');
    expect(find.text('2 labels added'), findsOneWidget);
    expect(find.text('Pepper'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a backup saved on the phone brings motifs back too', (
    tester,
  ) async {
    MotifShelfController shelf() =>
        ProviderScope.containerOf(tester.element(find.byType(SavedScreen)))
            .read(motifShelfProvider.notifier);
    var app = await harness.pump(tester, at: Routes.saved, labels: labels);
    await shelf().toggleFavorite('food-jam');
    await shelf().used('tools-drill');
    files.backsOut = true;
    await menu(tester, app, 'Save all to a file');
    expect(find.byType(SnackBar), findsNothing);
    files.backsOut = false;
    await menu(tester, app, 'Save all to a file');
    expect(find.text('File saved'), findsOneWidget);
    await app.close(tester);

    app = await harness.pump(tester, at: Routes.saved);
    await shelf().toggleFavorite('animals-fox');
    files.toPick = files.saved.single.$2;
    await menu(tester, app, 'Open file');
    expect(app.store.labels.value, hasLength(2));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('motifsFavorites'), ['animals-fox', 'food-jam']);
    expect(prefs.getStringList('motifsRecent'), ['tools-drill']);
    await app.close(tester);
  });

  testWidgets('files opened in another app arrive', (tester) async {
    final file = utf8.encode(
      '{"labelfink":1,"labels":1}\n'
      '${jsonEncode({'label': labels.first.toJson()})}\n',
    );
    final app = await harness.pump(tester, at: Routes.home);
    files.opened.add(file);
    files.arrived!();
    await app.settle(tester);
    expect(find.text('1 label added'), findsOneWidget);
    expect(app.store.labels.value.single.title, 'Salt');
    // Again, with the screen open already, and something else before it.
    files.opened.addAll([utf8.encode('x' * 99), file]);
    files.arrived!();
    // One note after the other.
    await app.settle(tester, 60);
    expect(find.text('All of these labels are here already.'), findsOneWidget);
    expect(files.opened, isEmpty);
    await app.close(tester);
  });

  testWidgets('a file that may not be read is said', (tester) async {
    final app = await harness.pump(tester, at: Routes.home, labels: labels);
    files.unreadable = true;
    files.arrived!();
    await app.settle(tester);
    expect(find.text('The file could not be read.'), findsOneWidget);
    // It is in the way of no other.
    files
      ..unreadable = true
      ..opened.add(utf8.encode('x'));
    files.arrived!();
    await app.settle(tester, 60);
    expect(files.opened, isEmpty);
    expect(find.text('This is not a Labelfink file.'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('what goes wrong with files is said', (tester) async {
    final app = await harness.pump(tester, at: Routes.saved, labels: labels);
    await menu(tester, app, 'Open file'); // and nothing chosen
    expect(find.byType(SnackBar), findsNothing);
    files.toPick = utf8.encode('A letter');
    await menu(tester, app, 'Open file');
    expect(find.text('This is not a Labelfink file.'), findsOneWidget);
    files.toPick = utf8.encode('{"labelfink":1,"labels":2}\n{"label":');
    await menu(tester, app, 'Open file');
    expect(find.text('2 labels are damaged.'), findsOneWidget);
    files.fails = true;
    await menu(tester, app, 'Save all to a file');
    expect(find.textContaining('That did not work'), findsOneWidget);
    expect(app.store.labels.value, hasLength(2));
    await app.close(tester);
  });

  testWidgets('a label without words has a name to read', (tester) async {
    final handle = tester.ensureSemantics();
    for (final path in [Routes.saved, Routes.home]) {
      final app = await harness.pump(
        tester,
        at: path,
        labels: const [
          LabelDocument(
            id: 'm',
            elements: [
              MotifElement(
                id: 'm',
                box: ElementBox(12, 12, 72, 72),
                motifId: 'food-jam',
              ),
            ],
          ),
        ],
      );
      expect(find.bySemanticsLabel(RegExp('14 × 40')), findsWidgets);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await app.close(tester);
    }
    handle.dispose();
  });

  testWidgets('500 labels: a fast swipe draws nothing on the way', (
    tester,
  ) async {
    final app = await harness.pump(
      tester,
      at: Routes.saved,
      labels: [
        for (var i = 0; i < 500; i++)
          LabelDocument.text(
            'l$i',
            'Label $i',
          ).copyWith(updatedAt: DateTime(2026).subtract(Duration(minutes: i))),
      ],
    );
    final list = find.byType(ListView);
    expect(tester.widgetList(find.byType(LabelThumb)).length, lessThan(20));
    await tester.fling(list, const Offset(0, -600), 12000);
    var blank = 0;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final rows = tester.widgetList(find.byType(LabelThumb)).length;
      final drawn = tester
          .widgetList(
            find.descendant(of: list, matching: find.byType(LabelView)),
          )
          .length;
      expect(rows, lessThan(30));
      if (drawn < rows) blank++;
    }
    expect(blank, greaterThan(10));
    await tester.pump(const Duration(seconds: 10));
    await app.settle(tester, 4);
    expect(find.text('Label 0'), findsNothing);
    expect(
      tester
          .widgetList(
            find.descendant(of: list, matching: find.byType(LabelView)),
          )
          .length,
      tester.widgetList(find.byType(LabelThumb)).length,
    );
    await app.close(tester);
  });

  testWidgets('dialog and menus fit: small phone, large letters, Arabic', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await harness.pump(
      tester,
      at: Routes.saved,
      language: 'ar',
      theme: ThemeMode.dark,
      size: const Size(360, 640),
      labels: [labels.first.copyWith(pinned: true, name: 'ملصق طويل ' * 5)],
    );
    await tap(tester, app, find.byTooltip('المزيد').first);
    await tap(tester, app, find.text('إعادة التسمية'));
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.close(tester);
  });
}
