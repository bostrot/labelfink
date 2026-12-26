import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/render/painters/code_painter.dart';
import 'package:labelfink/features/editor/tools/code/code_check.dart';

void main() {
  CodeProblem? check(
    CodeElement code, {
    List<LabelElement> below = const [],
    List<LabelElement> above = const [],
  }) => checkCode(
    code,
    LabelDocument(id: 'x', elements: [...below, code, ...above]),
  );

  const good = CodeElement(
    id: 'c',
    box: ElementBox(8, 0, 96, 96),
    data: 'https://example.org',
  );

  test('a normal code is fine', () {
    expect(check(good), isNull);
    expect(check(good.copyWith(data: '')), CodeProblem.empty);
  });

  test('says too small and too long, and knows the way out', () {
    final small = good.withBox(const ElementBox(60, 30, 40, 40));
    expect(CodePainter.moduleDots(small), 1);
    expect(check(small), CodeProblem.tooSmall);
    final label = LabelDocument(id: 'x', elements: [small]);
    final box = readableBox(small, label)!;
    expect(check(small.withBox(box)), isNull);

    final tiny = good.withBox(const ElementBox(60, 30, 20, 20));
    expect(check(tiny), CodeProblem.tooLong);
    // Too much for any size on this label: no false promise.
    final full = good.copyWith(data: 'x' * 300);
    expect(check(full), CodeProblem.tooSmall);
    expect(readableBox(full, label), isNull);
  });

  test('bars can also be too low', () {
    const low = CodeElement(
      id: 'c',
      box: ElementBox(8, 40, 304, 16),
      kind: CodeKind.ean13,
      data: '400638133393',
    );
    expect(check(low), CodeProblem.tooSmall);
    final label = LabelDocument(id: 'x', elements: const [low]);
    expect(check(low.withBox(readableBox(low, label)!)), isNull);
  });

  test('turned by a quarter is fine, by an angle is not', () {
    expect(check(good.withBox(good.box.copyWith(turns: 90))), isNull);
    final askew = good.withBox(good.box.copyWith(turns: 15));
    expect(check(askew), CodeProblem.askew);
    final label = LabelDocument(id: 'x', elements: [askew]);
    expect(readableBox(askew, label)!.turns, 0);
  });

  test('things on the code are a problem, things around it are not', () {
    TextElement text(double x) =>
        TextElement(id: 't', box: ElementBox(x, 20, 60, 40), text: 'Hi');
    expect(check(good, above: [text(80)]), CodeProblem.crowded);
    expect(check(good, above: [text(110)]), isNull);
    expect(check(good, below: [text(80)]), isNull);
    final inside = good.withBox(const ElementBox(20, 10, 76, 76));
    const frame = FrameElement(
      id: 'f',
      box: ElementBox(0, 0, 320, 96),
      stroke: 2,
    );
    expect(check(inside, above: [frame]), isNull);
    expect(
      check(inside, above: [frame.copyWith(filled: true)]),
      CodeProblem.crowded,
    );
    expect(
      check(inside, above: [frame.copyWith(shape: FrameShape.ellipse)]),
      CodeProblem.crowded,
    );
    expect(
      check(inside, above: [frame.copyWith(shape: FrameShape.wave)]),
      CodeProblem.crowded,
    );
  });
}
