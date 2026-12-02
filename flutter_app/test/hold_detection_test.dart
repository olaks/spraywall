import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:spraywall/marks/hold_detection.dart';
import 'package:spraywall/marks/outline.dart';

// Finding a photo's holds by itself: the model stands in as [outlineAt],
// which knows three square holds.
void main() {
  const photo = Size(1000, 1000);
  Outline square(double x, double y, double s) =>
      [Offset(x, y), Offset(x + s, y), Offset(x + s, y + s), Offset(x, y + s)];
  final holds = [square(0.1, 0.1, 0.2), square(0.6, 0.6, 0.15), square(0.6, 0.1, 0.1)];

  late List<Offset> asked;
  Future<Outline?> outlineAt(Offset p) async {
    asked.add(p);
    for (final h in holds) {
      if (pointInPolygon(p, h)) return h;
    }
    return null;
  }
  setUp(() => asked = []);

  test('each hold is found once, and a point inside one found is not asked',
      () async {
    final found = await detectHolds(outlineAt, photo: photo, grid: 10);
    expect(found, unorderedEquals(holds));
    // 100 points, less the ones inside a hold after its first.
    final inside = [for (final p in asked) if (holds.any((h) => pointInPolygon(p, h))) p];
    expect(inside, hasLength(3));
    expect(asked.length, lessThan(100));
  });

  test("a known hold isn't asked about or found again", () async {
    final found = await detectHolds(outlineAt,
        photo: photo, grid: 10, known: [holds[0]]);
    expect(found, unorderedEquals([holds[1], holds[2]]));
    expect(asked.where((p) => pointInPolygon(p, holds[0])), isEmpty);
  });

  test('an outline that mostly repeats one found is dropped', () async {
    final nudged = square(0.12, 0.12, 0.2);
    var first = true;
    final found = await detectHolds((p) async {
      if (!pointInPolygon(p, square(0.1, 0.1, 0.24))) return null;
      final o = first ? holds[0] : nudged;
      first = false;
      return o;
    }, photo: photo, grid: 20);
    expect(found, [holds[0]]);
  });

  test("onRow gets each grid row's finds as the row is done", () async {
    final rows = <(List<Outline>, int)>[];
    await detectHolds(outlineAt, photo: photo, grid: 10,
        onRow: (row) async => rows.add((row, asked.length)));
    // Row 1 (y 0.15) meets the two top holds, row 6 (y 0.65) the third;
    // each is handed over before the next row is asked about.
    expect([for (final r in rows) r.$1], [[holds[0], holds[2]], [holds[1]]]);
    expect(rows[0].$2, 19, reason: "row 1 past the first hold is inside it");
    expect(rows[1].$2, inInclusiveRange(51, 70));
  });

  test('stop ends it early, with what was found so far', () async {
    var n = 0;
    final found = await detectHolds(outlineAt,
        photo: photo, grid: 10, stop: () => ++n > 5);
    expect(asked, hasLength(5));
    expect(found, isEmpty);
  });
}
