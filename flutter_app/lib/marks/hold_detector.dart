import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value;

import '../database/database.dart';
import 'hold_detection.dart';
import 'hold_model.dart';
import 'hold_trace.dart';
import 'outline.dart';

/// Finds the holds on the current layouts' photos in the background, one
/// photo at a time, as they're added (and those from before, or from an old
/// backup). A photo's finds are written a grid row at a time, so they show
/// as they come, and the photo is dated when it's done, so it isn't done
/// again; holds a tap made or a mark is on are left alone.
class HoldDetector {
  final AppDatabase                            db;
  final HoldModel                              model;
  final Future<PhotoPixels> Function(Uint8List) decode;
  final DateTime Function()                    now;

  HoldDetector(this.db, this.model, this.decode, {DateTime Function()? now})
      : now = now ?? DateTime.now;

  StreamSubscription<List<WallPhoto>>? _sub;
  bool _running = false;
  bool _stopped = false;

  /// Starts watching for photos to outline.
  void start() {
    _sub = db.watchPhotosToDetect().listen((ps) {
      if (ps.isNotEmpty) unawaited(_run());
    });
  }

  /// Stops partway through the photo under way, leaving it undated: the
  /// next run starts it over.
  void stop() {
    _stopped = true;
    _sub?.cancel();
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    try {
      while (!_stopped) {
        final ps = await db.photosToDetect();
        if (ps.isEmpty) break;
        final p = ps.first;
        try {
          await _detect(p);
        } catch (_) {
          // The photo went, or the model failed on it: don't try it again.
          if (!_stopped) await db.setDetectedOn(p.id, now());
        }
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _detect(WallPhoto p) async {
    final image = await db.photoImage(p.id);
    if (image == null) return;
    final px = await decode(image.data);
    final e  = await model.encode(px);
    try {
      final size  = Size(px.width.toDouble(), px.height.toDouble());
      final known = [
        for (final h in await db.holdsOn(p.id))
          if (!h.detected) decodeOutline(h.outline)!,
      ];
      // What an earlier run left before it was stopped goes; each row's
      // finds are written as the row is done, so they show while the rest
      // of the photo is looked at, and the photo is dated at the end.
      await db.clearDetectedHolds(p.id);
      await detectHolds((at) => model.outline(e, at),
          photo: size, known: known, stop: () => _stopped,
          onRow: (row) async {
            if (_stopped) return;
            await db.addDetectedHolds(p.id, [
              for (final o in row)
                () {
                  final c = enclosingCircle(o, size);
                  return HoldsCompanion.insert(photoId: p.id,
                      outline: encodeOutline(o), cx: c.cx, cy: c.cy, r: c.r,
                      detected: const Value(true));
                }(),
            ]);
          });
      if (_stopped) return;
      await db.setDetectedOn(p.id, now());
    } finally {
      await e.dispose();
    }
  }
}
