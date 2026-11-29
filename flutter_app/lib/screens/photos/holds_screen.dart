import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../database/database.dart';
import '../../marks/hold_trace.dart';
import '../../marks/mark_editor.dart';
import '../../marks/mark_geometry.dart';
import '../../marks/mark_layer.dart';
import '../../marks/outline.dart';
import '../../providers/app_providers.dart';
import '../../utils/undo_snackbar.dart';
import '../../widgets/zoomable_photo.dart';
import '../not_found_screen.dart';

/// A wall photo's holds, to clean up (ADR 0004): every hold drawn, the ones
/// the app found by itself (detected holds) in their own colour. A tap on a
/// hold selects it to fix its outline or delete it; a tap on bare wall
/// outlines a new hold there; Draw outlines one by finger. Kept in memory
/// until Save, which confirms every hold it writes.
class HoldsScreen extends ConsumerWidget {
  final String photoId;
  const HoldsScreen({super.key, required this.photoId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = ref.watch(photoProvider(photoId));
    // The holds once, as they were: the screen keeps its own copy.
    final holds = ref.watch(_holdsOnceProvider(photoId));
    if (photo.isLoading || holds.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final p = photo.value;
    if (p == null || holds.value == null) return const NotFoundScreen();
    return _HoldsEditor(photo: p, holds: holds.value!);
  }
}

final _holdsOnceProvider = FutureProvider.autoDispose.family<List<Hold>, String>(
    (ref, photoId) => ref.watch(dbProvider).holdsOn(photoId));

/// A confirmed hold's colour, and a detected one's.
const _confirmed = Color(0xFF00E5FF);
const _detected  = Color(0xFFFFC400);

class _HoldsEditor extends ConsumerStatefulWidget {
  final WallPhoto  photo;
  final List<Hold> holds;
  const _HoldsEditor({required this.photo, required this.holds});

  @override
  ConsumerState<_HoldsEditor> createState() => _HoldsEditorState();
}

class _HoldsEditorState extends ConsumerState<_HoldsEditor> {
  late final Map<String, Hold> _was = {for (final h in widget.holds) h.id: h};
  late final _holds = MarkEditorController([
    for (final h in widget.holds)
      EditMark(id: h.id, photoId: h.photoId, holdId: h.id, role: Role.hand,
          cx: h.cx, cy: h.cy, r: h.r, outline: decodeOutline(h.outline)),
  ]);
  final _view    = PhotoViewController();
  bool  _holding = false;
  bool  _drawing = false;
  bool  _saving  = false;

  Size get _size =>
      Size(widget.photo.width.toDouble(), widget.photo.height.toDouble());

  @override
  void initState() {
    super.initState();
    _holds.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _holds.removeListener(_changed);
    _holds.dispose();
    _view.dispose();
    super.dispose();
  }

  /// Whether [m] is still the hold as it was found and nobody touched it.
  bool _untouched(EditMark m) {
    final h = _was[m.holdId];
    return h != null && h.outline == encodeOutline(m.outline!) &&
        h.cx == m.cx && h.cy == m.cy && h.r == m.r;
  }

  Color _colorOf(EditMark m) =>
      _untouched(m) && _was[m.holdId]!.detected ? _detected : _confirmed;

  /// A tap on bare wall: a new hold outlined there, by the hold model once
  /// it has read the photo, else traced.
  Future<void> _addAt(Offset p) async {
    final (cx, cy) = normalise(p, _size);
    final tap      = Offset(cx, cy);
    final viaModel = ref.read(modelOutlineProvider(widget.photo.id));
    final pixels   = ref.read(photoPixelsProvider(widget.photo.id)).value;
    final outline  = viaModel != null
        ? await viaModel(tap)
        : pixels == null
            ? null
            : traceHold(pixels, tap,
                traceRadius(_view.value.getMaxScaleOnAxis(), _size.width));
    if (!mounted) return;
    if (outline == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No hold found here: use Draw to outline it')));
      return;
    }
    _holds.place(widget.photo.id, cx, cy, outline: outline, photo: _size);
  }

  /// Deletes the selected hold, with an undo; a hold a problem marks stays.
  Future<void> _delete() async {
    final sel = _holds.selected;
    if (sel == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final users = _was.containsKey(sel.holdId)
        ? await ref.read(dbProvider).holdUsers(sel.holdId!)
        : const <String>[];
    if (!mounted) return;
    if (users.isNotEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(
          '${HoldInUse(users)}: delete those marks first')));
      return;
    }
    final gone = _holds.trash(sel.id);
    showUndoSnackBar(messenger,
        message: 'Deleted hold', onUndo: () {
          if (mounted) _holds.untrash(gone);
        });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final kept = {for (final m in _holds.marks) m.holdId};
    try {
      await ref.read(dbProvider).saveHolds(widget.photo.id,
          put: [
            for (final m in _holds.marks)
              if (!_untouched(m))
                HoldsCompanion.insert(
                  id: Value(m.holdId!), photoId: m.photoId,
                  outline: encodeOutline(m.outline!),
                  cx: m.cx, cy: m.cy, r: m.r,
                ),
          ],
          remove: [for (final id in _was.keys) if (!kept.contains(id)) id]);
      if (mounted) Navigator.of(context).pop();
    } on HoldInUse catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$e: not saved')));
    }
  }

  Future<void> _confirmLeave() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('The changes to these holds will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // Read, ready for the first tap.
    ref.watch(photoPixelsProvider(widget.photo.id));
    ref.watch(modelOutlineProvider(widget.photo.id));
    final selected = _holds.selected;
    final detected = [
      for (final m in _holds.marks) if (_colorOf(m) == _detected) m,
    ].length;
    final size = _size;
    return PopScope(
      canPop: !_holds.dirty || _saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Holds'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                onPressed: !_holds.dirty || _saving ? null : _save,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: Stack(children: [
              ZoomablePhoto(
                photo:      widget.photo,
                controller: _view,
                panEnabled: !_holding && !_drawing,
                overlay: MarkLayer(
                  photo:      size,
                  controller: _view,
                  marks:      _holds.marksOn(widget.photo.id),
                  selectedId: selected?.id,
                  colorOf:    _colorOf,
                  onTapEmpty: _addAt,
                  onTapMark:  _holds.select,
                  onMove: (id, d) => _holds.move(
                      id, d.dx / size.width, d.dy / size.height),
                  onResize: (id, dx) => _holds.resize(id, dx / size.width),
                  onMovePoint: (id, i, d) => _holds.movePoint(
                      id, i, d.dx / size.width, d.dy / size.height, size),
                  onAddPoint: (id, after, at) => _holds.insertPoint(id, after,
                      Offset(at.dx / size.width, at.dy / size.height), size),
                  onRemovePoint: (id, i) => _holds.removePoint(id, i, size),
                  onHold: (h) => setState(() => _holding = h),
                  onDraw: !_drawing ? null : (stroke) {
                    final o = simplifyOutline(stroke, size);
                    if (o == null) return;
                    _holds.place(widget.photo.id, o.first.dx, o.first.dy,
                        outline: o, photo: size);
                  },
                ),
              ),
              Positioned(
                top: 8, left: 8, right: 8,
                child: Center(
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      child: Text(
                        '${_holds.marks.length} holds'
                        '${detected == 0 ? '' : ', $detected found by the app (yellow)'}'
                        ' · tap bare wall to add one',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
          Material(
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: SafeArea(
              top: false,
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                IconButton(
                  key:          const ValueKey('draw'),
                  tooltip:      _drawing ? 'Stop drawing' : 'Draw a hold',
                  isSelected:   _drawing,
                  icon:         const Icon(Icons.gesture),
                  style: _drawing
                      ? IconButton.styleFrom(
                          backgroundColor:
                              Theme.of(context).colorScheme.secondaryContainer)
                      : null,
                  onPressed: () => setState(() => _drawing = !_drawing),
                ),
                IconButton(
                  tooltip:   'Delete hold',
                  icon:      const Icon(Icons.delete_outline),
                  onPressed: selected == null ? null : _delete,
                ),
                IconButton(
                  tooltip:   'Done',
                  icon:      const Icon(Icons.check),
                  onPressed: selected == null ? null : () => _holds.select(null),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
