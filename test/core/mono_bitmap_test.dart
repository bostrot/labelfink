import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';

void main() {
  test('top left of the label is the last dot of the first row', () {
    final bitmap = MonoBitmap(320, 96)..set(0, 0);
    final head = bitmap.packForHead();
    expect(head.length, 3840);
    expect(head[11], 0xfe);
    expect(head.where((byte) => byte != 0xff), hasLength(1));
  });

  test('bottom right is the first dot of the last row', () {
    final head = (MonoBitmap(320, 96)..set(319, 95)).packForHead();
    expect(head[319 * 12], 0x7f);
  });

  test('packing can be undone', () {
    final bitmap = MonoBitmap(40, 96);
    for (var i = 0; i < 40 * 96; i += 7) {
      bitmap.dots[i] = 1;
    }
    final back = MonoBitmap.fromHead(bitmap.packForHead(), 12, 40);
    expect(back.dots, bitmap.dots);
  });

  test('dots outside are ignored', () {
    final bitmap = MonoBitmap(8, 8)
      ..set(-1, 0)
      ..set(8, 0)
      ..set(0, 9);
    expect(bitmap.inkCount, 0);
  });

  test('cropping keeps the ink and says where it was', () {
    final bitmap = MonoBitmap(20, 10)
      ..set(3, 2)
      ..set(7, 8);
    final (cropped, left, top) = bitmap.cropToInk();
    expect((left, top, cropped.width, cropped.height), (3, 2, 5, 7));
    expect(cropped.isInk(0, 0) && cropped.isInk(4, 6), isTrue);
    expect(cropped.inkCount, 2);
    expect(MonoBitmap(4, 4).cropToInk().$1.width, 0);
  });
}
