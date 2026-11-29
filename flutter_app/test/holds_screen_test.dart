import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spraywall/database/database.dart';
import 'package:spraywall/marks/mark_layer.dart';
import 'package:spraywall/marks/outline.dart';

import 'helpers/app.dart';
import 'helpers/images.dart';
import 'helpers/test_db.dart';

/// The Holds screen: a photo's holds to clean up, from the photo viewer.
void main() {
  const photoSize = Size(1600, 1200);
  late AppDatabase db;
  late String wall, layout, photo;
  late Hold found, junk;
  setUp(() async {
    db     = openTestDb();
    wall   = await seedWall(db, name: 'Home wall');
    layout = await currentLayoutId(db, wall);
    // A red hold of radius 60 px in the middle of the photo.
    photo  = await seedPhoto(db, layout,
        jpeg: jpegWithHold(centre: (800, 600), radius: 60));
    HoldsCompanion at(double x, double y) {
      final o = [Offset(x, y), Offset(x + 0.05, y), Offset(x + 0.05, y + 0.05),
                 Offset(x, y + 0.05)];
      final c = enclosingCircle(o, photoSize);
      return HoldsCompanion.insert(photoId: photo, outline: encodeOutline(o),
          cx: c.cx, cy: c.cy, r: c.r);
    }
    await db.putDetectedHolds(photo, [at(0.1, 0.1), at(0.8, 0.8)],
        on: DateTime(2026, 11, 20));
    final hs = await db.select(db.holds).get();
    found = hs.firstWhere((h) => h.cx < 0.5);
    junk  = hs.firstWhere((h) => h.cx > 0.5);
  });
  tearDown(() => db.close());

  MarkLayer layer(WidgetTester tester) =>
      tester.widget<MarkLayer>(find.byType(MarkLayer));

  Offset screen(WidgetTester tester, Offset p) =>
      tester.getTopLeft(find.byType(InteractiveViewer)) +
      MatrixUtils.transformPoint(
          tester.widget<InteractiveViewer>(find.byType(InteractiveViewer))
              .transformationController!.value, p);

  testApp('the photo viewer opens it; every hold shows, those the app '
      'found in their own colour', (tester) async {
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall/photos/$photo');
    await tester.tap(find.byKey(const ValueKey('holds')));
    await tester.pumpAndSettle();
    expect(find.text('Holds'), findsWidgets);
    expect(layer(tester).marks, hasLength(2));
    expect(find.textContaining('2 found by the app'), findsOneWidget);
  });

  testApp('a tap on bare wall outlines a hold there; a found one is '
      "selected and deleted; Save writes both, the new one confirmed",
      (tester) async {
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall/photos/$photo/holds');
    await tester.tapAt(screen(tester, const Offset(800, 600)));
    await tester.pump();
    expect(layer(tester).marks, hasLength(3));

    await tester.tapAt(screen(tester, Offset(0.825 * 1600, 0.825 * 1200)));
    await tester.pump();
    expect(layer(tester).selectedId, junk.id);
    await tester.tap(find.byTooltip('Delete hold'));
    await tester.pumpAndSettle();
    expect(layer(tester).marks, hasLength(2));

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final holds = await db.select(db.holds).get();
    expect(holds, hasLength(2));
    expect(holds.map((h) => h.id), contains(found.id));
    expect(holds.map((h) => h.id), isNot(contains(junk.id)));
    final added = holds.firstWhere((h) => h.id != found.id);
    expect((added.detected, added.r * 1600 > 50), (false, true));
    expect(holds.firstWhere((h) => h.id == found.id).detected, isTrue,
        reason: 'untouched, still as found');
  });

  testApp('leaving with changes asks first', (tester) async {
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall/photos/$photo/holds');
    await tester.tapAt(screen(tester, Offset(0.825 * 1600, 0.825 * 1200)));
    await tester.pump();
    await tester.tap(find.byTooltip('Delete hold'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(await db.select(db.holds).get(), hasLength(2));
  });

  testApp('a hold inside a bigger one can be selected, even with the big one '
      'selected or stored after it', (tester) async {
    HoldsCompanion box(double x, double y, double s) {
      final o = [Offset(x, y), Offset(x + s, y), Offset(x + s, y + s),
                 Offset(x, y + s)];
      final c = enclosingCircle(o, photoSize);
      return HoldsCompanion.insert(photoId: photo, outline: encodeOutline(o),
          cx: c.cx, cy: c.cy, r: c.r);
    }
    // The small one first, so the big one (a volume) would draw over it.
    final small = await db.into(db.holds).insertReturning(box(0.45, 0.2, 0.06));
    final big   = await db.into(db.holds).insertReturning(box(0.35, 0.1, 0.3));
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall/photos/$photo/holds');
    final inSmall = screen(tester, Offset(0.48 * 1600, 0.23 * 1200));
    final inBig   = screen(tester, Offset(0.38 * 1600, 0.35 * 1200));

    await tester.tapAt(inSmall);
    await tester.pump();
    expect(layer(tester).selectedId, small.id);
    await tester.tapAt(inBig);
    await tester.pump();
    expect(layer(tester).selectedId, big.id);
    await tester.tapAt(inSmall);
    await tester.pump();
    expect(layer(tester).selectedId, small.id);
  });

  testApp("the wall menu's Holds opens a lone photo's holds; each photo's "
      'menu in Photos has Edit holds', (tester) async {
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall');
    await tester.tap(find.byTooltip('Wall menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Holds'));
    await tester.pumpAndSettle();
    expect(layer(tester).marks, hasLength(2));

    await seedPhoto(db, layout);
    await goTo(tester, '/walls/$wall/photos');
    await tester.tap(find.byTooltip('Photo menu').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit holds'));
    await tester.pumpAndSettle();
    expect(layer(tester).marks, hasLength(2));
  });
}
