import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spraywall/database/database.dart';
import 'package:spraywall/marks/mark_editor.dart';
import 'package:spraywall/marks/mark_layer.dart';
import 'package:spraywall/marks/outline.dart';
import 'package:spraywall/providers/app_providers.dart';

import 'helpers/app.dart';
import 'helpers/images.dart';
import 'helpers/test_db.dart';

/// Hold outlines in the app: a tap on a hold in the editor traces it, and
/// the outline is what's saved, edited and shown. Zoom is set on the
/// transformation controller, as in problem_editor_test.dart.
void main() {
  const photoSize = Size(1600, 1200);
  // A red hold of radius 60 px in the middle of the photo.
  const hold = Offset(800, 600);
  late AppDatabase db;
  late String      wall;
  late String      layout;
  late String      photo;
  setUp(() async {
    db     = openTestDb();
    wall   = await seedWall(db, name: 'Home wall');
    layout = await currentLayoutId(db, wall);
    photo  = await seedPhoto(db, layout,
        jpeg: jpegWithHold(centre: (800, 600), radius: 60));
  });
  tearDown(() => db.close());

  TransformationController controller(WidgetTester tester) =>
      tester.widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!;

  List<EditMark> marks(WidgetTester tester) =>
      tester.widget<MarkLayer>(find.byType(MarkLayer)).marks;

  Offset screen(WidgetTester tester, Offset p) =>
      tester.getTopLeft(find.byType(InteractiveViewer)) +
      MatrixUtils.transformPoint(controller(tester).value, p);

  Future<void> tapPhoto(WidgetTester tester, Offset p) async {
    await tester.tapAt(screen(tester, p));
    await tester.pump();
  }

  Future<void> zoomTo(WidgetTester tester, double zoom, Offset at) async {
    final viewport = tester.getSize(find.byType(InteractiveViewer));
    final shift    = viewport.center(Offset.zero) - at * zoom;
    controller(tester).value = Matrix4.diagonal3Values(zoom, zoom, zoom)
      ..setTranslationRaw(shift.dx, shift.dy, 0);
    await tester.pump();
  }

  Future<void> drag(WidgetTester tester, Offset from, Offset by) async {
    final gesture = await tester.startGesture(from);
    for (var i = 1; i <= 10; i++) {
      await gesture.moveTo(from + by * (i / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
  }

  List<Offset> px(EditMark m) => outlinePx(m.outline!, photoSize);

  testApp('a tap on a hold places its outline; drag moves it, the handle '
      'scales it, and the shape is saved and comes back', (tester) async {
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall/problems/new');
    await tapPhoto(tester, hold + const Offset(15, -10));

    final traced = marks(tester).single;
    expect(traced.outline, isNotNull);
    expect(traced.cx * 1600, closeTo(800, 4));
    expect(traced.cy * 1200, closeTo(600, 4));
    expect(pointInPolygon(hold + const Offset(55, 0), px(traced)), isTrue);
    expect(pointInPolygon(hold + const Offset(80, 0), px(traced)), isFalse);

    // Drag it 100 photo px right, at 1:1.
    await zoomTo(tester, 1, hold);
    await drag(tester, screen(tester, hold), const Offset(100, 0));
    final moved = marks(tester).single;
    expect(moved.cx * 1600, closeTo(traced.cx * 1600 + 100, 2));
    expect(px(moved).first.dx, closeTo(px(traced).first.dx + 100, 2));

    // The handle sits on its circle's right; dragging it out grows the hold.
    await zoomTo(tester, 1, Offset(moved.cx * 1600, moved.cy * 1200));
    await drag(tester,
        tester.getCenter(find.byKey(const ValueKey('resize-handle'))),
        const Offset(60, 0));   // past the 36 px pan slop
    final grown = marks(tester).single;
    expect(grown.r, greaterThan(moved.r));
    final factor = grown.r / moved.r;
    final from   = px(moved).first, to = px(grown).first;
    final c      = Offset(moved.cx * 1600, moved.cy * 1200);
    expect((to - c).distance, closeTo((from - c).distance * factor, 1));

    // Saved, and back in the editor as it was.
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('problem-name')), 'Pinch');
    await tester.pump();
    await tester.tap(find.text('Save problem'));
    await tester.pumpAndSettle();
    final saved = (await tester.runAsync(() => db.watchProblems(layout).first))!
        .single;
    final stored = (await db.marksOf(saved.id)).single;
    expect(decodeOutline(stored.outline), hasLength(grown.outline!.length));
    expect(stored.r, closeTo(grown.r, 1e-9));

    await goTo(tester, '/walls/$wall/problems/${saved.id}/edit');
    final back = marks(tester).single;
    expect(back.outline, isNotNull);
    for (final (a, b) in [for (var i = 0; i < back.outline!.length; i++)
                            (back.outline![i], grown.outline![i])]) {
      expect((a - b).distance, lessThan(1e-4), reason: 'four decimals');
    }
  });

  testApp("a traced outline's points fix it up: drag one, add one on an "
      'edge, double-tap one away', (tester) async {
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall/problems/new');
    await tapPhoto(tester, hold);
    final traced = marks(tester).single;
    final n      = traced.outline!.length;

    // At fit zoom the points crowd, so only some have handles; zoomed in,
    // more of them do.
    int handles() => find.byWidgetPredicate((w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('point-')).evaluate().length;
    final atFit = handles();
    expect(atFit, inExclusiveRange(2, n));
    await zoomTo(tester, 1, hold);
    expect(handles(), greaterThan(atFit));

    // Drag point 0 outward, 60 px away from the hold's middle.
    final p0  = px(traced)[0];
    final out = (p0 - hold) / (p0 - hold).distance * 60;
    await drag(tester,
        tester.getCenter(find.byKey(const ValueKey('point-0'))), out);
    final pulled = marks(tester).single;
    expect((px(pulled)[0] - (p0 + out)).distance, lessThan(3));
    expect(px(pulled)[1], px(traced)[1], reason: 'the others stay');
    expect(pulled.r, greaterThan(traced.r), reason: 'the circle refits');

    // The edge from the dragged point is long now: its midpoint adds one.
    await tester.tap(find.byKey(const ValueKey('mid-0')));
    await tester.pump();
    final added = marks(tester).single;
    expect(added.outline, hasLength(n + 1));
    // On the curve between them, so the shape stays as it was.
    expect((px(added)[1] - curveMidpoint(px(pulled), 0)).distance,
        lessThan(1));

    // Double-tapped, the new point goes again.
    final p1 = find.byKey(const ValueKey('point-1'));
    await tester.tap(p1);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(p1);
    await tester.pump(kDoubleTapTimeout);
    expect(marks(tester).single.outline, hasLength(n));
  });

  testApp("a hold another problem outlined keeps that outline: a tap on it "
      'takes the saved shape, not a fresh trace', (tester) async {
    // Fixed up by hand into a triangle, which no trace would give.
    const fixed = [Offset(0.46, 0.44), Offset(0.56, 0.47), Offset(0.49, 0.56)];
    final c     = enclosingCircle(fixed, photoSize);
    await db.createProblem(layoutId: layout, name: 'Older',
        setOn: DateTime(2026, 11, 20), marks: [
      (id: newId(), photoId: photo, role: Role.hand,
       cx: c.cx, cy: c.cy, r: c.r, outline: encodeOutline(fixed), holdId: null),
    ]);
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall/problems/new');
    await tapPhoto(tester, hold);
    final reused = marks(tester).single;
    expect(reused.outline, fixed);
    expect((reused.cx, reused.cy, reused.r), (c.cx, c.cy, c.r));

    // Off the triangle, on the bare wall, it's a circle as before.
    await tapPhoto(tester, const Offset(300, 300));
    expect(marks(tester).last.outline, isNull);
  });

  testApp('with Draw on, a finger draws an outline: a new mark, simplified, '
      'and the photo stays put; a slip draws nothing', (tester) async {
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall/problems/new');
    await zoomTo(tester, 1, const Offset(300, 300));
    await tester.tap(find.byKey(const ValueKey('draw')));
    await tester.pump();
    final view = controller(tester).value.clone();

    // A 120 px square on bare wall, drawn in many small steps.
    const corners = [Offset(240, 240), Offset(360, 240), Offset(360, 360),
                     Offset(240, 360), Offset(240, 240)];
    final gesture = await tester.startGesture(screen(tester, corners.first));
    for (var k = 0; k < 4; k++) {
      for (var i = 1; i <= 12; i++) {
        await gesture.moveTo(screen(tester,
            Offset.lerp(corners[k], corners[k + 1], i / 12)!));
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    await gesture.up();
    await tester.pump();

    expect(controller(tester).value, view, reason: 'the pad, not the photo, '
        'takes the finger');
    final drawn = marks(tester).single;
    expect(drawn.outline!.length, inInclusiveRange(4, 16));
    for (final p in px(drawn)) {
      expect(p.dx, inInclusiveRange(236, 364));
      expect(p.dy, inInclusiveRange(236, 364));
    }
    expect(drawn.cx * 1600, closeTo(300, 4));

    // A flick encloses nothing: no mark.
    await drag(tester, screen(tester, const Offset(600, 900)),
        const Offset(80, 10));
    expect(marks(tester), hasLength(1));

    // Draw off: a tap traces again.
    await tester.tap(find.byKey(const ValueKey('draw')));
    await tester.pump();
    await zoomTo(tester, 1, hold);
    await tapPhoto(tester, hold);
    expect(marks(tester), hasLength(2));
    expect(marks(tester).last.outline, isNotNull);
  });

  testApp('a tap on bare wall places a circle', (tester) async {
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall/problems/new');
    await tapPhoto(tester, const Offset(300, 300));
    expect(marks(tester).single.outline, isNull);
  });

  testApp('the tracer looks as far as the zoom: zoomed far in on a big '
      'hold, it sees no edge and places a circle', (tester) async {
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall/problems/new');
    // At 8×, 200 screen px is 25 photo px: inside the 60 px hold.
    await zoomTo(tester, 8, hold);
    await tapPhoto(tester, hold);
    expect(marks(tester).single.outline, isNull);
    // Back at 1:1, the same hold traces.
    await zoomTo(tester, 1, hold);
    // Past the circle the first tap left, still on the hold.
    await tapPhoto(tester, hold + const Offset(0, 45));
    expect(marks(tester).last.outline, isNotNull);
  });

  Future<void> saveAs(WidgetTester tester, String name) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('problem-name')), name);
    await tester.pump();
    await tester.tap(find.text('Save problem'));
    await tester.pumpAndSettle();
  }

  List<Outline> shown(WidgetTester tester) =>
      tester.widget<MarkLayer>(find.byType(MarkLayer)).holds;

  group('a detected hold', () {
    // The hold model's own outline: a sliver of the hold.
    const sliver = [Offset(0.49, 0.45), Offset(0.52, 0.45), Offset(0.505, 0.55)];
    // What the model outlines at a tap on it, once it has read the photo.
    const whole  = [Offset(0.46, 0.45), Offset(0.54, 0.45), Offset(0.54, 0.55),
                    Offset(0.46, 0.55)];
    late Hold detected;
    setUp(() async {
      final c = enclosingCircle(sliver, photoSize);
      await db.putDetectedHolds(photo, [
        HoldsCompanion.insert(photoId: photo, outline: encodeOutline(sliver),
            cx: c.cx, cy: c.cy, r: c.r),
      ], on: DateTime(2026, 11, 20));
      detected = (await db.select(db.holds).get()).single;
    });

    testApp("shows faintly; before the model has read the photo a tap keeps "
        "its outline (the tracer would do worse)", (tester) async {
      await pumpApp(tester, db);
      await goTo(tester, '/walls/$wall/problems/new');
      expect(shown(tester), [sliver]);
      await tapPhoto(tester, const Offset(805, 600));
      final m = marks(tester).single;
      expect((m.holdId, encodeOutline(m.outline!)), (detected.id, encodeOutline(sliver)));
      expect(shown(tester), isEmpty, reason: 'the mark is on it now');
    });

    testApp("once the model has read the photo a tap outlines it afresh, and "
        "saving makes it the problem's hold, no longer detected",
        (tester) async {
      final asked = <Offset>[];
      await pumpApp(tester, db, overrides: [
        modelOutlineProvider.overrideWith((ref, photoId) => (tap) async {
          asked.add(tap);
          return whole;
        }),
      ]);
      await goTo(tester, '/walls/$wall/problems/new');
      await tapPhoto(tester, const Offset(805, 600));
      final m = marks(tester).single;
      expect((m.holdId, m.outline), (detected.id, whole));
      expect(asked, hasLength(1));

      await saveAs(tester, 'Pinch');
      final hold = (await db.select(db.holds).get()).single;
      expect((hold.id, hold.detected, hold.outline),
          (detected.id, false, encodeOutline(whole)));
    });
  });

  testApp("a long press on a hold no problem marks deletes it, with an "
      "undo; one another problem marks stays, and says which", (tester) async {
    const fixed = [Offset(0.46, 0.44), Offset(0.56, 0.47), Offset(0.49, 0.56)];
    final c     = enclosingCircle(fixed, photoSize);
    await db.createProblem(layoutId: layout, name: 'Older',
        setOn: DateTime(2026, 11, 20), marks: [
      (id: newId(), photoId: photo, role: Role.hand,
       cx: c.cx, cy: c.cy, r: c.r, outline: encodeOutline(fixed), holdId: null),
    ]);
    const junk = [Offset(0.15, 0.2), Offset(0.22, 0.2), Offset(0.22, 0.3),
                  Offset(0.15, 0.3)];
    final j    = enclosingCircle(junk, photoSize);
    await db.putDetectedHolds(photo, [
      HoldsCompanion.insert(photoId: photo, outline: encodeOutline(junk),
          cx: j.cx, cy: j.cy, r: j.r),
    ], on: DateTime(2026, 11, 20));
    await pumpApp(tester, db);
    await goTo(tester, '/walls/$wall/problems/new');
    expect(shown(tester), hasLength(2));

    await tester.longPressAt(screen(tester, const Offset(296, 300)));
    await tester.pumpAndSettle();
    expect(await db.select(db.holds).get(), hasLength(1));
    expect(find.text('Deleted hold'), findsOneWidget);
    await tester.tap(find.text('UNDO'));
    await tester.pumpAndSettle();
    expect(await db.select(db.holds).get(), hasLength(2));

    await tester.longPressAt(screen(tester, hold));
    await tester.pumpAndSettle();
    expect(await db.select(db.holds).get(), hasLength(2));
    expect(find.textContaining('Older'), findsOneWidget);
    expect(marks(tester), isEmpty);
  });

  testApp("says it's finding holds while the photo's are still coming",
      (tester) async {
    final finding = StreamController<bool>();
    addTearDown(finding.close);
    await pumpApp(tester, db, overrides: [
      findingHoldsProvider.overrideWith((ref, id) => finding.stream),
    ]);
    await goTo(tester, '/walls/$wall/problems/new');
    expect(find.text('Finding holds…'), findsNothing);
    finding.add(true);
    await tester.pump();
    await tester.pump();
    expect(find.text('Finding holds…'), findsOneWidget);
    finding.add(false);
    await tester.pump();
    await tester.pump();
    expect(find.text('Finding holds…'), findsNothing);
  });
}
