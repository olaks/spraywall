import 'dart:ui' show Offset, Size;

import 'outline.dart';

// Finding a wall photo's holds by itself, ahead of setting (ADR 0004): the
// hold model is asked for the hold at each point of a grid over the photo,
// as if tapped there. A point inside a hold already known or found is
// skipped (it would only find that hold again), and an outline that is
// mostly another one found already is dropped. What it finds are detected
// holds: a tap on one outlines the hold afresh.

/// Points along each side of the grid. 32 found 48 of 78 reference holds
/// well against 45 for 24, in half as long again.
const kDetectGrid = 32;

/// The holds found on a photo of [photo] px: [outlineAt] asked at each grid
/// point (normalised) not inside one of [known] or of those found so far.
/// [stop] is checked between points, to give up early (the photo deleted,
/// the app closing); then what was found so far is returned. [onRow] gets
/// each grid row's finds as the row is done, so they can be shown before
/// the whole photo is.
Future<List<Outline>> detectHolds(
  Future<Outline?> Function(Offset at) outlineAt, {
  required Size  photo,
  List<Outline>  known = const [],
  int            grid  = kDetectGrid,
  bool Function()? stop,
  Future<void> Function(List<Outline> row)? onRow,
}) async {
  final found = <Outline>[];
  bool inside(Offset p) =>
      known.any((o) => pointInPolygon(p, o)) ||
      found.any((o) => pointInPolygon(p, o));
  for (var gy = 0; gy < grid; gy++) {
    final rowStart = found.length;
    for (var gx = 0; gx < grid; gx++) {
      if (stop?.call() ?? false) return found;
      final p = Offset((gx + 0.5) / grid, (gy + 0.5) / grid);
      if (inside(p)) continue;
      final o = await outlineAt(p);
      if (o == null || _repeats(o, [...known, ...found], photo)) continue;
      found.add(o);
    }
    if (found.length > rowStart) await onRow?.call(found.sublist(rowStart));
  }
  return found;
}

/// Whether [o] is mostly one of [others]: each one's circle centre inside
/// the other.
bool _repeats(Outline o, List<Outline> others, Size photo) {
  final c = enclosingCircle(o, photo);
  final at = Offset(c.cx, c.cy);
  for (final x in others) {
    final cx = enclosingCircle(x, photo);
    if (pointInPolygon(at, x) && pointInPolygon(Offset(cx.cx, cx.cy), o)) {
      return true;
    }
  }
  return false;
}
