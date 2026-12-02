import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:spraywall/database/database.dart';

import 'helpers/test_db.dart';

// Holds as records (docs/adr/0004-recorded-holds.md): marks on a hold share
// its outline, a hold in use can't be deleted, and every delete that takes
// holds gives them back on undo.

const a = '0.1000 0.2000 0.3000 0.2000 0.2000 0.4000';
const b = '0.1000 0.2000 0.3500 0.2000 0.2000 0.4500';

void main() {
  late AppDatabase db;
  late String wall, layout, photo;
  setUp(() async {
    db     = openTestDb();
    wall   = await seedWall(db);
    layout = await currentLayoutId(db, wall);
    photo  = await seedPhoto(db, layout);
  });
  tearDown(() => db.close());

  MarkInput onHold(String? holdId, String outline, {String? photoId}) => (
        id: newId(), photoId: photoId ?? photo, role: Role.hand,
        cx: 0.2, cy: 0.3, r: 0.1, outline: outline, holdId: holdId,
      );
  Future<String> problem(String name, List<MarkInput> marks) => db.createProblem(
      layoutId: layout, name: name, setOn: DateTime(2026, 11, 1), marks: marks);

  test('an outline mark makes its hold; another problem on it shares it, '
      'and fixing the outline in one fixes it in both', () async {
    final p1 = await problem('One', [onHold(null, a)]);
    final hold = (await db.select(db.holds).get()).single;
    expect((hold.photoId, hold.outline, hold.detected), (photo, a, false));
    final p2 = await problem('Two', [onHold(hold.id, a)]);
    expect((await db.marksOf(p2)).single.holdId, hold.id);

    final m = (await db.marksOf(p1)).single;
    await db.updateProblem(p1,
        details: (name: 'One', grade: null, description: '', setOn: DateTime(2026, 11, 1)),
        marks: [(id: m.id, photoId: photo, role: m.role, cx: 0.2, cy: 0.3,
                 r: 0.12, outline: b, holdId: hold.id)]);
    expect((await db.select(db.holds).get()).single.outline, b);
    final two = (await db.marksOf(p2)).single;
    expect((two.outline, two.r), (b, 0.12));
  });

  test("a hold that's marked can't be deleted, the problems named; one "
      "that isn't can, and comes back", () async {
    await problem('Crimps', [onHold(null, a)]);
    final hold = (await db.select(db.holds).get()).single;
    await expectLater(db.deleteHold(hold.id),
        throwsA(isA<HoldInUse>().having((e) => e.problems, 'problems', ['Crimps'])));

    final free = await db.into(db.holds).insertReturning(HoldsCompanion.insert(
        photoId: photo, outline: b, cx: 0.5, cy: 0.5, r: 0.05, detected: const Value(true)));
    final gone = await db.deleteHold(free.id);
    expect(await db.select(db.holds).get(), [hold]);
    await db.restoreHold(gone);
    expect(await db.select(db.holds).get(), unorderedEquals([hold, free]));
  });

  test("deleting a problem keeps its holds; undo puts back one deleted "
      "since", () async {
    final p = await problem('Slab', [onHold(null, a)]);
    final hold = (await db.select(db.holds).get()).single;
    final d = await db.deleteProblem(p);
    expect(await db.select(db.holds).get(), [hold]);
    await db.deleteHold(hold.id);
    await db.restoreProblem(d);
    expect(await db.select(db.holds).get(), [hold]);
    expect((await db.marksOf(p)).single.outline, a);
  });

  test('deleting a photo, a layout or a wall takes their holds, and undo '
      'gives them back', () async {
    final h = await db.into(db.holds).insertReturning(HoldsCompanion.insert(
        photoId: photo, outline: a, cx: 0.2, cy: 0.3, r: 0.1));
    final dp = await db.deletePhoto(photo);
    expect(await db.select(db.holds).get(), isEmpty);
    await db.restorePhoto(dp);
    expect(await db.select(db.holds).get(), [h]);

    await problem('Arête', [onHold(h.id, a)]);
    await db.resetLayout(wall, startedOn: DateTime(2026, 12, 1));
    final dl = await db.deleteLayout(layout);
    expect(await db.select(db.holds).get(), isEmpty);
    await db.restoreLayout(dl);
    expect(await db.select(db.holds).get(), [h]);

    final dw = await db.deleteWall(wall);
    expect(await db.select(db.holds).get(), isEmpty);
    await db.restoreWall(dw);
    expect(await db.select(db.holds).get(), [h]);
  });

  test("detection replaces the detected holds no mark is on, keeps the rest, "
      "and dates the photo", () async {
    await problem('Kept', [onHold(null, a)]);
    final tapped = (await db.select(db.holds).get()).single;
    HoldsCompanion found(double cx) => HoldsCompanion.insert(
        photoId: photo, outline: b, cx: cx, cy: 0.5, r: 0.05);
    await db.putDetectedHolds(photo, [found(0.5), found(0.6)], on: DateTime(2026, 11, 2));
    await db.putDetectedHolds(photo, [found(0.7)], on: DateTime(2026, 11, 3));
    final holds = await db.select(db.holds).get();
    expect(holds, hasLength(2));
    expect(holds, contains(tapped));
    expect(holds.firstWhere((h) => h.detected).cx, 0.7);
    final p = await (db.select(db.wallPhotos)..where((p) => p.id.equals(photo))).getSingle();
    expect(p.detectedOn, '2026-11-03');
  });

  test("finding holds a row at a time: a fresh start clears an unfinished "
      "run's detected holds, keeping marked and tapped ones; the photo is "
      "to do until it's dated", () async {
    await problem('Kept', [onHold(null, a)]);
    final tapped = await db.into(db.holds).insertReturning(HoldsCompanion.insert(
        photoId: photo, outline: b, cx: 0.4, cy: 0.4, r: 0.05));
    HoldsCompanion found(double cx) => HoldsCompanion.insert(
        photoId: photo, outline: b, cx: cx, cy: 0.5, r: 0.05);
    final toDo = db.watchPhotoToDetect(photo);
    expect(await toDo.first, isTrue);

    await db.addDetectedHolds(photo, [found(0.5)]);
    await db.addDetectedHolds(photo, [found(0.6)]);
    expect((await db.select(db.holds).get()).where((h) => h.detected), hasLength(2));
    expect(await toDo.first, isTrue, reason: 'not dated yet');

    // Stopped there; the next run starts the photo over.
    await db.clearDetectedHolds(photo);
    final left = await db.select(db.holds).get();
    expect(left, hasLength(2));
    expect(left, contains(tapped));
    expect(left.where((h) => h.detected), isEmpty);

    await db.addDetectedHolds(photo, [found(0.7)]);
    await db.setDetectedOn(photo, DateTime(2026, 11, 2));
    expect(await toDo.first, isFalse);
    expect((await db.select(db.holds).get()).where((h) => h.detected).single.cx, 0.7);
  });

  test("a mark can't be on a hold of another photo", () async {
    await problem('One', [onHold(null, a)]);
    final hold  = (await db.select(db.holds).get()).single;
    final other = await seedPhoto(db, layout);
    await expectLater(problem('Two', [onHold(hold.id, a, photoId: other)]),
        throwsArgumentError);
  });

  test("the photos to find holds on: the current layouts', not yet done, "
      'oldest first', () async {
    final second = await seedPhoto(db, layout);
    expect([for (final p in await db.photosToDetect()) p.id], [photo, second]);
    await db.putDetectedHolds(photo, const [], on: DateTime(2026, 11, 2));
    expect([for (final p in await db.photosToDetect()) p.id], [second]);
    await db.setDetectedOn(second, DateTime(2026, 11, 2));
    expect(await db.photosToDetect(), isEmpty);
    // A reset's new layout has its own photos; the archived one's are done.
    await db.resetLayout(wall, startedOn: DateTime(2026, 12, 1));
    final fresh = await seedPhoto(db, await currentLayoutId(db, wall));
    expect([for (final p in await db.photosToDetect()) p.id], [fresh]);
  });

  test("cleaning up a photo's holds: what it writes is confirmed, what it "
      "removes goes; a marked hold can't go, and then nothing is written",
      () async {
    await problem('Kept', [onHold(null, a)]);
    final marked = (await db.select(db.holds).get()).single;
    await db.putDetectedHolds(photo, [
      HoldsCompanion.insert(photoId: photo, outline: b, cx: 0.5, cy: 0.5, r: 0.05),
      HoldsCompanion.insert(photoId: photo, outline: b, cx: 0.7, cy: 0.5, r: 0.05),
    ], on: DateTime(2026, 11, 2));
    final found = (await db.select(db.holds).get()).where((h) => h.detected).toList();

    await expectLater(db.saveHolds(photo, put: [
      HoldsCompanion.insert(id: Value(found[0].id), photoId: photo, outline: a,
          cx: 0.5, cy: 0.5, r: 0.06),
    ], remove: [marked.id]), throwsA(isA<HoldInUse>()));
    expect((await db.select(db.holds).get()).where((h) => h.detected), hasLength(2));

    await db.saveHolds(photo, put: [
      HoldsCompanion.insert(id: Value(found[0].id), photoId: photo, outline: a,
          cx: 0.5, cy: 0.5, r: 0.06),
    ], remove: [found[1].id]);
    final holds = {for (final h in await db.select(db.holds).get()) h.id: h};
    expect(holds.keys, unorderedEquals([marked.id, found[0].id]));
    expect((holds[found[0].id]!.detected, holds[found[0].id]!.outline), (false, a));
  });
}
