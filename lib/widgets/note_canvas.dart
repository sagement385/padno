import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../models/note_models.dart';
import '../services/audio_stt_service.dart';
import '../services/fast_ink_bridge.dart';
import '../theme/skynote_theme.dart';
import 'ai_handwriting_box.dart';
import 'handwritten_math_widget.dart';
import 'ink_renderer.dart';
import 'native_pencilkit_canvas.dart';
import 'precision_ruler.dart';

/// Renders a single logical 1000×680 page with paper/slide layers, vector ink,
/// shapes, annotations, inserted images, and interactive overlays.
class SkyNotePageSurface extends StatefulWidget {
  const SkyNotePageSurface({
    super.key,
    required this.page,
    required this.activeTool,
    required this.activeColor,
    this.activeOpacity = 1.0,
    required this.strokeWidth,
    required this.stylusOnlyPalmRejection,
    required this.darkTheme,
    required this.selectedHandwritingId,
    required this.calibration,
    this.inkFeel = const InkFeelSettings(),
    this.rulerState = const PrecisionRulerState(),
    this.aiBoxState = const AiHandwritingBoxState(),
    this.ignoreInkUntilMs = 0,
    this.onRulerChanged,
    this.onRulerClose,
    this.onAiBoxChanged,
    this.onAiBoxConfirm,
    this.onAiBoxClose,
    this.pencilKitController,
    this.onPencilKitDrawingChanged,
    required this.isRecording,
    required this.currentAudioMs,
    this.examMaskingMode = false,
    this.revealedMaskIds = const {},
    required this.onStrokeAdded,
    this.onStrokesBatchAdded,
    required this.onStrokesReplaced,
    required this.onShapeAdded,
    required this.onTextAdded,
    required this.onTextMoved,
    required this.onTextDeleted,
    required this.onGhostAccepted,
    required this.onGhostDismissed,
    required this.onGhostMoved,
    required this.onGhostReported,
    required this.onBoardMoved,
    required this.onBoardDeleted,
    this.onImageUpdated,
    this.onImageDeleted,
    this.onRecognizeStrokes,
    required this.onBlankSlotTapped,
    required this.onUserPenActivity,
    required this.onAudioTimestampTapped,
    this.onStylusDetected,
    this.onLastStrokeBounds,
    this.onShapeSnapped,
    this.onToggleMaskReveal,
    this.onGradeMaskedAnnotation,
  });

  static const double logicalWidth = 1000.0;
  static const double logicalHeight = 680.0;
  static const int _maxDecodedImageCacheEntries = 20;
  static final LinkedHashMap<String, Uint8List> _sharedDecodedImagesCache =
      LinkedHashMap<String, Uint8List>();

  /// Clears cached decoded photo bytes (called during full local data reset).
  static void clearDecodedImageCache() {
    _sharedDecodedImagesCache.clear();
  }

  final NotePage page;
  final DrawingTool activeTool;
  final Color activeColor;
  final double activeOpacity;
  final double strokeWidth;
  final bool stylusOnlyPalmRejection;
  final bool darkTheme;
  final String selectedHandwritingId;
  final HandwritingCalibration calibration;
  final InkFeelSettings inkFeel;
  final PrecisionRulerState rulerState;
  final AiHandwritingBoxState aiBoxState;
  final int ignoreInkUntilMs;
  final ValueChanged<PrecisionRulerState>? onRulerChanged;
  final VoidCallback? onRulerClose;
  final ValueChanged<AiHandwritingBoxState>? onAiBoxChanged;
  final VoidCallback? onAiBoxConfirm;
  final VoidCallback? onAiBoxClose;
  final NativePencilKitController? pencilKitController;
  final void Function(String dataBase64, bool canUndo, bool canRedo)?
      onPencilKitDrawingChanged;
  final bool isRecording;
  final int currentAudioMs;
  final bool examMaskingMode;
  final Set<String> revealedMaskIds;

  final ValueChanged<InkStroke> onStrokeAdded;
  final ValueChanged<List<InkStroke>>? onStrokesBatchAdded;
  final ValueChanged<List<InkStroke>> onStrokesReplaced;
  final ValueChanged<ShapeAnnotation> onShapeAdded;
  final ValueChanged<TextAnnotation> onTextAdded;
  final void Function(String id, double x, double y) onTextMoved;
  final ValueChanged<String> onTextDeleted;
  final ValueChanged<GhostInkSuggestion> onGhostAccepted;
  final ValueChanged<GhostInkSuggestion> onGhostDismissed;
  final void Function(String id, double x, double y) onGhostMoved;
  final ValueChanged<GhostInkSuggestion> onGhostReported;
  final void Function(String id, double x, double y) onBoardMoved;
  final ValueChanged<String> onBoardDeleted;
  final ValueChanged<CanvasImageItem>? onImageUpdated;
  final ValueChanged<String>? onImageDeleted;
  final ValueChanged<List<InkStroke>>? onRecognizeStrokes;
  final ValueChanged<SlideBlankSlot> onBlankSlotTapped;
  final void Function(Offset canvasPos, bool ended) onUserPenActivity;
  final ValueChanged<int> onAudioTimestampTapped;
  final VoidCallback? onStylusDetected;
  final ValueChanged<Rect>? onLastStrokeBounds;
  final ValueChanged<String>? onShapeSnapped;
  final ValueChanged<String>? onToggleMaskReveal;
  final ValueChanged<TextAnnotation>? onGradeMaskedAnnotation;

  @override
  State<SkyNotePageSurface> createState() => SkyNotePageSurfaceState();
}

class SkyNotePageSurfaceState extends State<SkyNotePageSurface> {
  static const _uuid = Uuid();

  // Isolated high-frequency live stroke state (ZERO setState during 120Hz Apple Pencil move!)
  final ValueNotifier<int> _liveInkTick = ValueNotifier<int>(0);
  final List<InkPoint> _activePoints = [];
  final OneEuroPointFilter _oneEuroFilter = OneEuroPointFilter();
  // Local buffer of just-finished strokes flushed after 650ms pause (zero rebuild during rapid Korean writing!)
  final List<InkStroke> _pendingBatchStrokes = [];
  Timer? _batchCommitTimer;
  Timer? _holdSnapTimer;
  bool _strokeSnappedToShape = false;
  int _activeRulerEdge = 0; // -1 = top edge, +1 = bottom edge, 0 = freehand
  double? _activeRulerStrokeLenPx;
  String? _selectedImageId;
  Offset? _eraserCursorPos;
  Offset? _shapeStart;
  Offset? _shapeCurrent;
  final List<Offset> _lassoPath = [];
  Set<String> _selectedStrokeIds = {};
  Offset? _lassoDragLast;
  final List<Offset> _laserPoints = [];
  Timer? _laserTimer;

  // Strict single-pointer & Apple Pencil palm-rejection state (self-healing against missed Safari pointerups)
  final Map<int, int> _activeTouchTimestamps = {};
  int? _drawingPointerId;
  PointerDeviceKind? _drawingPointerKind;
  int _lastDrawEventMs = 0;
  bool _pendingStylusNotify = false;

  Uint8List? _cachedPdfBytes;
  String? _cachedPdfSource;
  late final int _mountedAtMs;

  @override
  void initState() {
    super.initState();
    _mountedAtMs = DateTime.now().millisecondsSinceEpoch;
    _syncPdfCache();
  }

  @override
  void dispose() {
    _holdSnapTimer?.cancel();
    _batchCommitTimer?.cancel();
    if (_pendingBatchStrokes.isNotEmpty) {
      final batch = List<InkStroke>.from(_pendingBatchStrokes);
      _pendingBatchStrokes.clear();
      if (widget.onStrokesBatchAdded != null) {
        widget.onStrokesBatchAdded!(batch);
      } else {
        for (final s in batch) {
          widget.onStrokeAdded(s);
        }
      }
    }
    _laserTimer?.cancel();
    _liveInkTick.dispose();
    super.dispose();
  }

  /// Synchronously flushes any buffered rapid strokes before Undo/Eraser/Export.
  void flushPendingStrokes() {
    _batchCommitTimer?.cancel();
    if (_pendingBatchStrokes.isEmpty) return;
    final batch = List<InkStroke>.from(_pendingBatchStrokes);
    _pendingBatchStrokes.clear();
    _liveInkTick.value++;
    if (widget.onStrokesBatchAdded != null) {
      widget.onStrokesBatchAdded!(batch);
    } else {
      for (final s in batch) {
        widget.onStrokeAdded(s);
      }
    }
  }

  @override
  void didUpdateWidget(covariant SkyNotePageSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.id != widget.page.id) {
      flushPendingStrokes();
      _selectedStrokeIds = {};
      _lassoPath.clear();
      _activePoints.clear();
      _shapeStart = null;
      _shapeCurrent = null;
      _drawingPointerId = null;
      _drawingPointerKind = null;
      _liveInkTick.value++;
    } else if (oldWidget.activeTool != widget.activeTool &&
        _pendingBatchStrokes.isNotEmpty) {
      // Flush buffered strokes when switching tools (e.g., Pen -> Eraser)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) flushPendingStrokes();
      });
    }
    _syncPdfCache();
  }

  void _syncPdfCache() {
    final raw = widget.page.slideContent?.pdfRasterBase64;
    if (raw == _cachedPdfSource) return;
    _cachedPdfSource = raw;
    if (raw == null || raw.isEmpty) {
      _cachedPdfBytes = null;
    } else {
      try {
        _cachedPdfBytes = base64Decode(raw);
      } catch (_) {
        _cachedPdfBytes = null;
      }
    }
  }

  bool _isStylus(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.stylus ||
      kind == PointerDeviceKind.invertedStylus;

  void _pruneStaleTouches(int nowMs) {
    _activeTouchTimestamps.removeWhere((_, ts) => nowMs - ts > 1200);
  }

  bool _isNativePencilKitHandlingInk() {
    return NativePencilKitCanvas.isSupportedOnCurrentPlatform &&
        !widget.rulerState.visible &&
        !widget.aiBoxState.visible &&
        _selectedImageId == null &&
        NativePencilKitCanvas.toolUsesNativePencilKit(widget.activeTool);
  }

  bool _shouldClaimPointerForDrawing(PointerDownEvent e) {
    if (_isNativePencilKitHandlingInk()) return false;
    if (widget.activeTool == DrawingTool.handPan) return false;
    if (_isStylus(e.kind)) return true;
    if (e.kind == PointerDeviceKind.mouse) return true;
    // Touch pointer: allowed only when palm rejection is OFF and no other finger/stylus is active
    if (widget.stylusOnlyPalmRejection) return false;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _pruneStaleTouches(nowMs);
    if (_drawingPointerKind != null &&
        _isStylus(_drawingPointerKind!) &&
        nowMs - _lastDrawEventMs < 400) {
      return false;
    }
    return _activeTouchTimestamps.length <= 1;
  }

  void _abortActiveDrawing({bool preserveInProgressStroke = false}) {
    _holdSnapTimer?.cancel();
    final wasSnapped = _strokeSnappedToShape;
    _strokeSnappedToShape = false;
    if (preserveInProgressStroke && _activePoints.length >= 2) {
      _finalizeActiveStroke(_activePoints.last.offset, wasSnapped: wasSnapped);
      _drawingPointerId = null;
      _drawingPointerKind = null;
      return;
    }
    final hadLive = _activePoints.isNotEmpty ||
        _shapeStart != null ||
        _lassoPath.isNotEmpty ||
        _eraserCursorPos != null;
    _activePoints.clear();
    _eraserCursorPos = null;
    _shapeStart = null;
    _shapeCurrent = null;
    _lassoPath.clear();
    _lassoDragLast = null;
    _drawingPointerId = null;
    _drawingPointerKind = null;
    if (hadLive) _liveInkTick.value++;
  }

  void _handlePointerDown(PointerDownEvent e) {
    if (_isNativePencilKitHandlingInk()) return;
    final nowEpoch = DateTime.now().millisecondsSinceEpoch;
    _pruneStaleTouches(nowEpoch);
    // Tiny guard against tap bleed-through right after closing a modal dialog
    if (nowEpoch - _mountedAtMs < 40 || nowEpoch < widget.ignoreInkUntilMs) {
      return;
    }
    final isStylus = _isStylus(e.kind);

    if (e.kind == PointerDeviceKind.touch) {
      _activeTouchTimestamps[e.pointer] = nowEpoch;
      // 2+ fingers on glass = pinch/scroll -> only cancel if touch stroke just started (< 160ms, < 18px)
      if (_activeTouchTimestamps.length >= 2 &&
          _drawingPointerKind == PointerDeviceKind.touch) {
        final shortAccidental = _activePoints.length < 4;
        _abortActiveDrawing(preserveInProgressStroke: !shortAccidental);
        return;
      }
    }

    // Self-heal stale pointer lock if Safari dropped a prior pointerup event!
    if (_drawingPointerId != null && nowEpoch - _lastDrawEventMs > 280) {
      _abortActiveDrawing(preserveInProgressStroke: true);
    }

    // Stylus ALWAYS takes priority over resting palm!
    if (isStylus) {
      if (!widget.stylusOnlyPalmRejection) {
        _pendingStylusNotify = true;
      }
      if (_drawingPointerId != null &&
          _drawingPointerKind == PointerDeviceKind.touch) {
        _abortActiveDrawing(preserveInProgressStroke: false);
      } else if (_drawingPointerId != null && _drawingPointerId != e.pointer) {
        _abortActiveDrawing(preserveInProgressStroke: true);
      }
    } else {
      if (!_shouldClaimPointerForDrawing(e)) return;
      if (_drawingPointerId != null) return;
    }

    if (widget.activeTool == DrawingTool.handPan) return;

    // Cancel pending batch timer immediately when next Korean stroke begins!
    _batchCommitTimer?.cancel();

    _drawingPointerId = e.pointer;
    _drawingPointerKind = e.kind;
    _lastDrawEventMs = nowEpoch;
    final pos = e.localPosition;

    if (widget.activeTool == DrawingTool.textBox) {
      _drawingPointerId = null;
      _drawingPointerKind = null;
      _promptNewTextBox(pos);
      return;
    }

    if (widget.activeTool == DrawingTool.lasso) {
      if (_selectedStrokeIds.isNotEmpty && _isInsideSelectedBounds(pos)) {
        _lassoDragLast = pos;
        return;
      }
      if (_selectedStrokeIds.isNotEmpty) {
        setState(() => _selectedStrokeIds = {});
      }
      _lassoPath
        ..clear()
        ..add(pos);
      _lassoDragLast = null;
      _liveInkTick.value++;
      return;
    }

    if (widget.activeTool.isShape) {
      _shapeStart = pos;
      _shapeCurrent = pos;
      _liveInkTick.value++;
      widget.onUserPenActivity(pos, false);
      return;
    }

    if (widget.activeTool == DrawingTool.laserPointer) {
      _laserTimer?.cancel();
      _laserPoints
        ..clear()
        ..add(pos);
      _liveInkTick.value++;
      return;
    }

    if (widget.activeTool.isEraser) {
      flushPendingStrokes();
      _eraserCursorPos = pos;
      _liveInkTick.value++;
      _eraseAt(pos);
      return;
    }

    final pressure = SmoothInkRenderer.normalizePressure(
      rawPressure: e.pressure,
      pressureMin: e.pressureMin,
      pressureMax: e.pressureMax,
      fallback: 0.45,
    );
    _holdSnapTimer?.cancel();
    _strokeSnappedToShape = false;
    _activeRulerEdge = 0;
    _activeRulerStrokeLenPx = null;
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Magnetic precision ruler straightedge detection
    var startPos = pos;
    if (widget.activeTool.isPenLike && widget.rulerState.visible) {
      final edge = widget.rulerState.detectMagneticEdge(pos);
      if (edge != 0) {
        _activeRulerEdge = edge;
        startPos = widget.rulerState.projectOntoEdge(
          pos,
          edge,
          inkOffset: widget.strokeWidth * 0.5 + 1.5,
        );
      }
    }

    FastInkBridge.drainCoalescedSamples();
    _oneEuroFilter.reset(stabilizer: widget.inkFeel.stabilizer);
    final filtered0 = _activeRulerEdge != 0
        ? startPos
        : _oneEuroFilter.filter(startPos, nowMs);

    _activePoints
      ..clear()
      ..add(
        InkPoint(
          x: filtered0.dx,
          y: filtered0.dy,
          pressure: pressure,
          timestampMs: nowMs,
          tilt: e.tilt,
          orientation: e.orientation,
        ),
      );
    // On Web with active Apple Pencil, HTML5 dual-canvas renders live stroke at ~4-8ms
    // so Flutter skips redundant WebGL live repaints until Hold-to-Snap, Ruler lock, or Pen-Up!
    if (!_shouldSkipFlutterLivePaint) {
      _liveInkTick.value++;
    }
    widget.onUserPenActivity(startPos, false);
  }

  bool get _shouldSkipFlutterLivePaint {
    if (!FastInkBridge.usesExternalStylusOverlay) return false;
    if (!widget.activeTool.isPenLike ||
        widget.rulerState.visible ||
        widget.aiBoxState.visible ||
        _strokeSnappedToShape) {
      return false;
    }
    final kind = _drawingPointerKind;
    if (kind == null) return false;
    if (_isStylus(kind)) return true;
    return kind == PointerDeviceKind.touch && !widget.stylusOnlyPalmRejection;
  }

  void _handlePointerMove(PointerMoveEvent e) {
    // STRICT pointer-ID lock: palm touches NEVER interleave with active Apple Pencil stroke!
    if (e.pointer != _drawingPointerId) return;
    _lastDrawEventMs = DateTime.now().millisecondsSinceEpoch;
    final pos = e.localPosition;

    if (widget.activeTool == DrawingTool.lasso) {
      if (_lassoDragLast != null && _selectedStrokeIds.isNotEmpty) {
        final delta = pos - _lassoDragLast!;
        _lassoDragLast = pos;
        final updated = widget.page.strokes.map((s) {
          if (!_selectedStrokeIds.contains(s.id)) return s;
          return s.copyWith(
            points:
                s.points.map((p) => p.translated(delta.dx, delta.dy)).toList(),
          );
        }).toList();
        widget.onStrokesReplaced(updated);
      } else if (_lassoPath.isNotEmpty) {
        if ((_lassoPath.last - pos).distance >= 2.0) {
          _lassoPath.add(pos);
          _liveInkTick.value++;
        }
      }
      return;
    }

    if (widget.activeTool.isShape && _shapeStart != null) {
      _shapeCurrent = pos;
      _liveInkTick.value++;
      return;
    }

    if (widget.activeTool == DrawingTool.laserPointer) {
      _laserPoints.add(pos);
      if (_laserPoints.length > 26) {
        _laserPoints.removeAt(0);
      }
      _liveInkTick.value++;
      return;
    }

    if (widget.activeTool.isEraser) {
      _eraserCursorPos = pos;
      _liveInkTick.value++;
      _eraseAt(pos);
      return;
    }

    if (_activePoints.isNotEmpty) {
      final last = _activePoints.last;
      final lastOffset = Offset(last.x, last.y);

      // Magnetic Precision Ruler Straightedge Projection
      if (_activeRulerEdge != 0 && widget.rulerState.visible) {
        final snapped = widget.rulerState.projectOntoEdge(
          pos,
          _activeRulerEdge,
          inkOffset: widget.strokeWidth * 0.5 + 1.5,
        );
        if ((snapped - lastOffset).distance < 0.70) return;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final pressure = SmoothInkRenderer.normalizePressure(
          rawPressure: e.pressure,
          pressureMin: e.pressureMin,
          pressureMax: e.pressureMax,
          fallback: last.pressure,
        );
        _activePoints.add(
          InkPoint(
            x: snapped.dx,
            y: snapped.dy,
            pressure: pressure,
            timestampMs: nowMs,
            tilt: e.tilt,
            orientation: e.orientation,
          ),
        );
        final len = (snapped - _activePoints.first.offset).distance;
        if ((len - (_activeRulerStrokeLenPx ?? 0)).abs() > 3.0) {
          setState(() => _activeRulerStrokeLenPx = len);
        }
        _liveInkTick.value++;
        return;
      }

      // If already snapped to a geometric shape, holding & dragging lets user adjust endpoint smoothly!
      if (_strokeSnappedToShape && _activePoints.length == 2) {
        if ((pos - lastOffset).distance < 0.70) return;
        _activePoints[1] = InkPoint(
          x: pos.dx,
          y: pos.dy,
          pressure: last.pressure,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          tilt: e.tilt,
          orientation: e.orientation,
        );
        FastInkBridge.clearOverlay();
        _liveInkTick.value++;
        return;
      }

      // Minimum 1.35 logical px spacing prevents 1px hardware staircase jitter (1,0)->(1,1)
      const minStepPx = 1.35;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      var addedAny = false;
      var curLastOffset = lastOffset;
      var curLastPressure = last.pressure;

      // Consume high-rate browser getCoalescedEvents() samples (120Hz-1000Hz!) when aligned
      final coalesced = FastInkBridge.drainCoalescedSamples();
      if (coalesced.length >= 2) {
        final tail = coalesced.last;
        final aligned = (tail.x - e.position.dx).abs() <= 6.0 &&
            (tail.y - e.position.dy).abs() <= 6.0;
        final ro = aligned ? context.findRenderObject() : null;
        if (ro is RenderBox && ro.hasSize) {
          for (final sample in coalesced) {
            final localPt = ro.globalToLocal(Offset(sample.x, sample.y));
            if ((localPt - curLastOffset).distance < minStepPx) continue;
            final filtered = _oneEuroFilter.filter(localPt, sample.tsMs);
            final pRaw = sample.pressure > 0.001 ? sample.pressure : e.pressure;
            final pressure = SmoothInkRenderer.normalizePressure(
              rawPressure: pRaw,
              pressureMin: e.pressureMin,
              pressureMax: e.pressureMax,
              fallback: curLastPressure,
            );
            _activePoints.add(
              InkPoint(
                x: filtered.dx,
                y: filtered.dy,
                pressure: pressure,
                timestampMs: sample.tsMs,
                tilt: sample.tilt > 0 ? sample.tilt : e.tilt,
                orientation: e.orientation,
              ),
            );
            curLastOffset = filtered;
            curLastPressure = pressure;
            addedAny = true;
          }
        }
      }

      final rawDist = (pos - curLastOffset).distance;
      if (rawDist >= minStepPx) {
        final filtered = _oneEuroFilter.filter(pos, nowMs);
        final pressure = SmoothInkRenderer.normalizePressure(
          rawPressure: e.pressure,
          pressureMin: e.pressureMin,
          pressureMax: e.pressureMax,
          fallback: curLastPressure,
        );
        _activePoints.add(
          InkPoint(
            x: filtered.dx,
            y: filtered.dy,
            pressure: pressure,
            timestampMs: nowMs,
            tilt: e.tilt,
            orientation: e.orientation,
          ),
        );
        addedAny = true;
      }

      if (!addedAny) return;
      if (!_shouldSkipFlutterLivePaint) {
        _liveInkTick.value++;
      }

      // Cursor-Tab Auto-Dismiss on Real Overwrite Stroke (length >= 20px, NEVER on 1-tap!)
      if (widget.activeTool.isPenLike &&
          widget.activeTool != DrawingTool.highlighter &&
          _activePoints.length >= 4 &&
          (pos - _activePoints.first.offset).distance >= 20.0) {
        for (final g in widget.page.ghostSuggestions) {
          if (g.status != GhostInkStatus.pending) continue;
          final ghostRect = Rect.fromLTWH(g.x - 12, g.y - 8, 290, 74);
          if (ghostRect.contains(pos)) {
            widget.onGhostDismissed(g);
            break;
          }
        }
      }

      // Optional Hold-to-Snap geometric shape auto-correction (OFF by default so letters never warp)
      if (widget.inkFeel.shapeAutoSnap &&
          rawDist > 3.2 &&
          !_strokeSnappedToShape &&
          widget.activeTool.isPenLike &&
          widget.activeTool != DrawingTool.highlighter) {
        _holdSnapTimer?.cancel();
        _holdSnapTimer = Timer(const Duration(milliseconds: 700), () {
          if (!mounted || _drawingPointerId == null || _activePoints.length < 10) {
            return;
          }
          _trySnapActiveStrokeToShape();
        });
      }
    }
  }

  /// Snaps a held stroke into a straight line, ellipse, or rectangle before pen-up.
  void _trySnapActiveStrokeToShape() {
    if (_activePoints.length < 8) return;
    final first = _activePoints.first.offset;
    final last = _activePoints.last.offset;

    var minX = first.dx, maxX = first.dx, minY = first.dy, maxY = first.dy;
    var pathLen = 0.0;
    for (var i = 0; i < _activePoints.length; i++) {
      final o = _activePoints[i].offset;
      if (o.dx < minX) minX = o.dx;
      if (o.dx > maxX) maxX = o.dx;
      if (o.dy < minY) minY = o.dy;
      if (o.dy > maxY) maxY = o.dy;
      if (i > 0) pathLen += (o - _activePoints[i - 1].offset).distance;
    }
    final width = maxX - minX;
    final height = maxY - minY;
    final diag = math.sqrt(width * width + height * height);
    if (pathLen < 38 || diag < 26) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final avgP = _activePoints.last.pressure;

    // 1. Straight Line Check (chord close to total length & small perpendicular deviation)
    final chord = (last - first).distance;
    if (chord >= 36 && pathLen <= chord * 1.18) {
      var maxDev = 0.0;
      for (final pt in _activePoints) {
        final dev = ((last.dy - first.dy) * pt.x -
                    (last.dx - first.dx) * pt.y +
                    last.dx * first.dy -
                    last.dy * first.dx)
                .abs() /
            chord;
        if (dev > maxDev) maxDev = dev;
      }
      if (maxDev < math.max(9.0, chord * 0.085)) {
        _activePoints
          ..clear()
          ..addAll([
            InkPoint(x: first.dx, y: first.dy, pressure: avgP, timestampMs: nowMs),
            InkPoint(x: last.dx, y: last.dy, pressure: avgP, timestampMs: nowMs + 10),
          ]);
        _strokeSnappedToShape = true;
        FastInkBridge.clearOverlay();
        _liveInkTick.value++;
        if (widget.inkFeel.hapticFeedback) HapticFeedback.selectionClick();
        widget.onShapeSnapped?.call('직선 자동 보정');
        return;
      }
    }

    // 2. Closed Shape Check (Circle / Ellipse or Rectangle)
    final closeDist = (last - first).distance;
    if (closeDist < math.max(30.0, diag * 0.32) && width > 22 && height > 22) {
      final cx = (minX + maxX) * 0.5;
      final cy = (minY + maxY) * 0.5;
      final rx = width * 0.5;
      final ry = height * 0.5;

      // Measure ellipse fit error vs rectangle perimeter fit error
      var ellipseErr = 0.0;
      var rectErr = 0.0;
      for (final pt in _activePoints) {
        final nx = (pt.x - cx) / math.max(1.0, rx);
        final ny = (pt.y - cy) / math.max(1.0, ry);
        ellipseErr += (math.sqrt(nx * nx + ny * ny) - 1.0).abs();

        final dLeft = (pt.x - minX).abs();
        final dRight = (maxX - pt.x).abs();
        final dTop = (pt.y - minY).abs();
        final dBottom = (maxY - pt.y).abs();
        rectErr += math.min(math.min(dLeft, dRight), math.min(dTop, dBottom));
      }
      final avgEllipseErr = ellipseErr / _activePoints.length;
      final avgRectErr = rectErr / _activePoints.length;
      final minSide = math.min(width, height);

      if (avgEllipseErr < 0.22 && avgEllipseErr * minSide * 0.5 <= avgRectErr * 1.15) {
        // Snap to silky 48-segment ellipse/circle
        final circlePts = <InkPoint>[];
        const steps = 48;
        for (var i = 0; i <= steps; i++) {
          final theta = (i / steps) * math.pi * 2;
          circlePts.add(
            InkPoint(
              x: cx + rx * math.cos(theta),
              y: cy + ry * math.sin(theta),
              pressure: avgP,
              timestampMs: nowMs + i,
            ),
          );
        }
        _activePoints
          ..clear()
          ..addAll(circlePts);
        _strokeSnappedToShape = true;
        FastInkBridge.clearOverlay();
        _liveInkTick.value++;
        if (widget.inkFeel.hapticFeedback) HapticFeedback.selectionClick();
        widget.onShapeSnapped?.call('원형 도형 자동 보정');
        return;
      }

      if (avgRectErr < math.max(11.0, minSide * 0.17)) {
        // Snap to crisp 4-corner rectangle
        _activePoints
          ..clear()
          ..addAll([
            InkPoint(x: minX, y: minY, pressure: avgP, timestampMs: nowMs),
            InkPoint(x: maxX, y: minY, pressure: avgP, timestampMs: nowMs + 10),
            InkPoint(x: maxX, y: maxY, pressure: avgP, timestampMs: nowMs + 20),
            InkPoint(x: minX, y: maxY, pressure: avgP, timestampMs: nowMs + 30),
            InkPoint(x: minX, y: minY, pressure: avgP, timestampMs: nowMs + 40),
          ]);
        _strokeSnappedToShape = true;
        FastInkBridge.clearOverlay();
        _liveInkTick.value++;
        if (widget.inkFeel.hapticFeedback) HapticFeedback.selectionClick();
        widget.onShapeSnapped?.call('사각형 도형 자동 보정');
        return;
      }
    }
  }

  void _handlePointerUp(PointerUpEvent e) {
    _activeTouchTimestamps.remove(e.pointer);
    if (e.pointer != _drawingPointerId) return;
    _holdSnapTimer?.cancel();
    _drawingPointerId = null;
    _drawingPointerKind = null;
    final wasSnapped = _strokeSnappedToShape;
    _strokeSnappedToShape = false;
    final pos = e.localPosition;

    if (widget.activeTool.isEraser) {
      _eraserCursorPos = null;
      _liveInkTick.value++;
      return;
    }

    if (widget.activeTool == DrawingTool.lasso) {
      if (_lassoDragLast != null) {
        _lassoDragLast = null;
      } else if (_lassoPath.length >= 3) {
        final bounds = _pathBounds(_lassoPath);
        final hits = <String>{};
        for (final s in widget.page.strokes) {
          if (s.bounds.overlaps(bounds)) hits.add(s.id);
        }
        _lassoPath.clear();
        _liveInkTick.value++;
        setState(() => _selectedStrokeIds = hits);
      } else {
        _lassoPath.clear();
        _liveInkTick.value++;
      }
      return;
    }

    if (widget.activeTool.isShape &&
        _shapeStart != null &&
        _shapeCurrent != null) {
      final start = _shapeStart!;
      final end = _shapeCurrent!;
      _shapeStart = null;
      _shapeCurrent = null;
      _liveInkTick.value++;
      if ((end - start).distance > 6) {
        widget.onShapeAdded(
          ShapeAnnotation(
            id: _uuid.v4(),
            tool: widget.activeTool == DrawingTool.ruler
                ? DrawingTool.shapeLine
                : widget.activeTool,
            startX: start.dx,
            startY: start.dy,
            endX: end.dx,
            endY: end.dy,
            colorValue: widget.activeColor.toARGB32(),
            strokeWidth: widget.strokeWidth,
            audioTimestampMs:
                widget.isRecording ? widget.currentAudioMs : null,
          ),
        );
      }
      widget.onUserPenActivity(pos, true);
      return;
    }

    if (widget.activeTool == DrawingTool.laserPointer) {
      _laserTimer?.cancel();
      _laserTimer = Timer(const Duration(milliseconds: 520), () {
        if (!mounted) return;
        _laserPoints.clear();
        _liveInkTick.value++;
      });
      return;
    }

    if (_activePoints.isNotEmpty) {
      _finalizeActiveStroke(pos, wasSnapped: wasSnapped);
    } else if (_pendingStylusNotify) {
      _pendingStylusNotify = false;
      widget.onStylusDetected?.call();
    }
  }

  /// Commits `_activePoints` into the lossless batch buffer without altering raw handwriting.
  void _finalizeActiveStroke(Offset pos, {required bool wasSnapped}) {
    if (_activePoints.isEmpty) return;
    final wasRulerLocked = _activeRulerEdge != 0;
    final rulerEdge = _activeRulerEdge;
    _activeRulerEdge = 0;
    if (_activeRulerStrokeLenPx != null) {
      setState(() => _activeRulerStrokeLenPx = null);
    }

    final last = _activePoints.last;
    final liftPos = wasRulerLocked && widget.rulerState.visible
        ? widget.rulerState.projectOntoEdge(
            pos,
            rulerEdge,
            inkOffset: widget.strokeWidth * 0.5 + 1.5,
          )
        : pos;
    if (!wasSnapped && (Offset(last.x, last.y) - liftPos).distance >= 0.75) {
      _activePoints.add(
        InkPoint(
          x: liftPos.dx,
          y: liftPos.dy,
          pressure: last.pressure,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }

    // Preserve exact user handwriting (only ultra-tight compression on marathon >260pt strokes)
    List<InkPoint> finalPts = List<InkPoint>.from(_activePoints);
    if (wasRulerLocked && finalPts.length >= 2) {
      finalPts = [finalPts.first, finalPts.last];
    } else if (widget.activeTool == DrawingTool.highlighter) {
      finalPts = SmoothInkRenderer.maybeStraightenHighlighter(
        finalPts,
        enabled: widget.inkFeel.highlighterStraighten,
      );
    } else if (!wasSnapped && finalPts.length > 260) {
      finalPts = SmoothInkRenderer.compressStrokeRdp(finalPts, epsilon: 0.05);
    }

    final stroke = InkStroke(
      id: _uuid.v4(),
      tool: widget.activeTool,
      colorValue: widget.activeColor.toARGB32(),
      strokeWidth: widget.strokeWidth,
      opacity: widget.activeOpacity,
      points: finalPts,
      audioTimestampMs: widget.isRecording ? widget.currentAudioMs : null,
    );
    _activePoints.clear();
    _pendingBatchStrokes.add(stroke);
    _liveInkTick.value++;
    if (FastInkBridge.usesExternalStylusOverlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        FastInkBridge.clearOverlay();
      });
    }
    widget.onLastStrokeBounds?.call(stroke.bounds);
    widget.onUserPenActivity(pos, true);

    // Fast lossless flush (220ms pause) so strokes persist immediately without slowing rapid writing
    _batchCommitTimer?.cancel();
    _batchCommitTimer = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      flushPendingStrokes();
      if (_pendingStylusNotify) {
        _pendingStylusNotify = false;
        widget.onStylusDetected?.call();
      }
    });
  }

  void _handlePointerCancel(PointerCancelEvent e) {
    _activeTouchTimestamps.remove(e.pointer);
    if (e.pointer != _drawingPointerId) return;
    // NEVER discard an in-progress stroke when Safari sends a late pointercancel!
    _abortActiveDrawing(preserveInProgressStroke: _activePoints.length >= 2);
  }

  void _eraseAt(Offset pos) {
    final radius = math.max(14.0, widget.strokeWidth * 3.2);
    if (widget.activeTool == DrawingTool.strokeEraser) {
      final remaining = widget.page.strokes.where((stroke) {
        for (final p in stroke.points) {
          if ((p.offset - pos).distance <= radius) return false;
        }
        return true;
      }).toList();
      if (remaining.length != widget.page.strokes.length) {
        widget.onStrokesReplaced(remaining);
      }
    } else {
      var changed = false;
      final out = <InkStroke>[];
      for (final stroke in widget.page.strokes) {
        var currentSeg = <InkPoint>[];
        var hit = false;
        for (final p in stroke.points) {
          if ((p.offset - pos).distance <= radius) {
            hit = true;
            if (currentSeg.length >= 2) {
              out.add(
                InkStroke(
                  id: _uuid.v4(),
                  tool: stroke.tool,
                  colorValue: stroke.colorValue,
                  strokeWidth: stroke.strokeWidth,
                  points: currentSeg,
                  audioTimestampMs: stroke.audioTimestampMs,
                  isFromAi: stroke.isFromAi,
                ),
              );
            }
            currentSeg = [];
          } else {
            currentSeg.add(p);
          }
        }
        if (!hit) {
          out.add(stroke);
        } else {
          changed = true;
          if (currentSeg.length >= 2) {
            out.add(
              InkStroke(
                id: _uuid.v4(),
                tool: stroke.tool,
                colorValue: stroke.colorValue,
                strokeWidth: stroke.strokeWidth,
                points: currentSeg,
                audioTimestampMs: stroke.audioTimestampMs,
                isFromAi: stroke.isFromAi,
              ),
            );
          }
        }
      }
      if (changed) widget.onStrokesReplaced(out);
    }
  }

  bool _isInsideSelectedBounds(Offset p) {
    final r = _selectedStrokesBounds();
    return r != null && r.inflate(14).contains(p);
  }

  Rect? _selectedStrokesBounds() {
    Rect? union;
    for (final s in widget.page.strokes) {
      if (!_selectedStrokeIds.contains(s.id)) continue;
      union = union == null ? s.bounds : union.expandToInclude(s.bounds);
    }
    return union;
  }

  Rect _pathBounds(List<Offset> pts) {
    var minX = pts.first.dx;
    var maxX = pts.first.dx;
    var minY = pts.first.dy;
    var maxY = pts.first.dy;
    for (final p in pts) {
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  Future<void> _promptNewTextBox(Offset pos) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('손글씨 / 텍스트 추가'),
        content: SingleChildScrollView(
          child: TextField(
            controller: controller,
            autofocus: false,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: '노트에 넣을 메모나 수식을 입력하세요...',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('추가'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || text.isEmpty) return;
    widget.onTextAdded(
      TextAnnotation(
        id: _uuid.v4(),
        x: pos.dx.clamp(16, SkyNotePageSurface.logicalWidth - 240),
        y: pos.dy.clamp(16, SkyNotePageSurface.logicalHeight - 80),
        text: text,
        colorValue: widget.activeColor.toARGB32(),
        fontSize: 16.5,
        handwritingStyleId: widget.selectedHandwritingId,
        audioTimestampMs: widget.isRecording ? widget.currentAudioMs : null,
      ),
    );
  }

  void _deleteSelectedLassoStrokes() {
    if (_selectedStrokeIds.isEmpty) return;
    final remaining = widget.page.strokes
        .where((s) => !_selectedStrokeIds.contains(s.id))
        .toList();
    setState(() => _selectedStrokeIds = {});
    widget.onStrokesReplaced(remaining);
  }

  @override
  Widget build(BuildContext context) {
    final selectedBounds = _selectedStrokesBounds();
    final pendingGhosts = widget.page.ghostSuggestions
        .where((g) => g.status == GhostInkStatus.pending)
        .toList();

    final filledSlotIds = <String>{
      ...widget.page.textAnnotations
          .where((t) => t.targetSlotId != null)
          .map((t) => t.targetSlotId!),
      ...pendingGhosts
          .where((g) => g.targetSlotId != null)
          .map((g) => g.targetSlotId!),
    };
    final openBlankSlots = (widget.page.slideContent?.blankSlots ?? const [])
        .where((slot) {
      if (filledSlotIds.contains(slot.id)) return false;
      final slotRect = Rect.fromLTWH(slot.x, slot.y, slot.width, slot.height);
      final coveredByText = widget.page.textAnnotations.any(
        (t) => slotRect.overlaps(Rect.fromLTWH(t.x, t.y, 240, 48)),
      );
      if (coveredByText) return false;
      final coveredByGhost = pendingGhosts.any(
        (g) => slotRect.overlaps(Rect.fromLTWH(g.x, g.y, 240, 48)),
      );
      return !coveredByGhost;
    }).toList();

    final effectiveDarkPaper =
        widget.page.paperTheme?.isDarkPaper ?? widget.darkTheme;
    final pageBgColor = widget.page.paperTheme?.paperColor ??
        (widget.darkTheme ? SkyNoteColors.paperDark : Colors.white);

    Uint8List? decodePhotoBytes(CanvasImageItem item) {
      final existing = SkyNotePageSurface._sharedDecodedImagesCache.remove(item.id);
      if (existing != null) {
        SkyNotePageSurface._sharedDecodedImagesCache[item.id] = existing;
        return existing;
      }
      Uint8List bytes;
      try {
        bytes = base64Decode(item.imageBase64);
      } catch (_) {
        bytes = Uint8List(0);
      }
      SkyNotePageSurface._sharedDecodedImagesCache[item.id] = bytes;
      while (SkyNotePageSurface._sharedDecodedImagesCache.length >
          SkyNotePageSurface._maxDecodedImageCacheEntries) {
        SkyNotePageSurface._sharedDecodedImagesCache.remove(
          SkyNotePageSurface._sharedDecodedImagesCache.keys.first,
        );
      }
      return bytes;
    }

    return Container(
      width: SkyNotePageSurface.logicalWidth,
      height: SkyNotePageSurface.logicalHeight,
      color: pageBgColor,
      child: ClipRect(
        child: Stack(
          children: [
            // Base Ink Drawing Layer sits BELOW interactive overlays so 1-tap on [✓]/[×],
            // Blank Slots, Ruler, or Photo Handles works on the FIRST tap even in Pen mode!
            Positioned.fill(
              child: RawGestureDetector(
                behavior: HitTestBehavior.opaque,
                gestures: {
                  _InkCaptureGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                          _InkCaptureGestureRecognizer>(
                    () => _InkCaptureGestureRecognizer(
                      shouldCapture: _shouldClaimPointerForDrawing,
                    ),
                    (_InkCaptureGestureRecognizer instance) {
                      instance.shouldCapture = _shouldClaimPointerForDrawing;
                    },
                  ),
                },
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) {
                    if (_selectedImageId != null) {
                      setState(() => _selectedImageId = null);
                    }
                    _handlePointerDown(e);
                  },
                  onPointerMove: _handlePointerMove,
                  onPointerUp: _handlePointerUp,
                  onPointerCancel: _handlePointerCancel,
                  child: Stack(
                    children: [
                      // Layer 0 (Isolated RepaintBoundary): Static Professor Slide / Diagrams / Paper Theme
                      Positioned.fill(
                        child: RepaintBoundary(
                          child: _buildPaperAndSlideLayer(effectiveDarkPaper),
                        ),
                      ),

                      // Layer 0.3: Inserted Photos rendered UNDER Ink so users can annotate & trace over them!
                      ...widget.page.images.map((item) {
                        final bytes = decodePhotoBytes(item);
                        if (bytes == null || bytes.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return Positioned(
                          left: item.x,
                          top: item.y,
                          width: item.width,
                          height: item.height,
                          child: IgnorePointer(
                            child: Transform.rotate(
                              angle: item.rotationDeg * math.pi / 180.0,
                              child: Opacity(
                                opacity: item.opacity,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.memory(
                                    bytes,
                                    fit: BoxFit.cover,
                                    gaplessPlayback: true,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),

                      // Layer 1: Committed Static Ink + Shapes + Anchors (isolated RepaintBoundary!)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              isComplex: true,
                              willChange: false,
                              painter: _CommittedInkPainter(
                                pageId: widget.page.id,
                                strokes: widget.page.strokes,
                                shapes: widget.page.shapes,
                                selectedStrokeIds: _selectedStrokeIds,
                                selectedBounds: selectedBounds,
                                pendingGhosts: pendingGhosts,
                                confirmedTexts: widget.page.textAnnotations,
                                darkPaper: effectiveDarkPaper,
                                inkFeel: widget.inkFeel,
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Layer 1.2: Isolated RepaintBoundary for Pending Batch + Live Stroke + Eraser Halo
                      Positioned.fill(
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              willChange: true,
                              painter: _LiveInkOverlayPainter(
                                repaint: _liveInkTick,
                                pendingBatchStrokes: _pendingBatchStrokes,
                                activePoints: _activePoints,
                                activeTool: widget.activeTool,
                                activeColor: widget.activeColor,
                                activeOpacity: widget.activeOpacity,
                                activeStrokeWidth: widget.strokeWidth,
                                darkPaper: effectiveDarkPaper,
                                inkFeel: widget.inkFeel,
                                shouldSkipActiveStroke: () =>
                                    _shouldSkipFlutterLivePaint,
                                getEraserPos: () => _eraserCursorPos,
                                getShapeStart: () => _shapeStart,
                                getShapeEnd: () => _shapeCurrent,
                                lassoPath: _lassoPath,
                                laserPoints: _laserPoints,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Layer 1.5 (Native iPadOS Hardware Apple PencilKit — 120Hz ProMotion Metal GPU!)
            if (NativePencilKitCanvas.isSupportedOnCurrentPlatform)
              Positioned.fill(
                child: NativePencilKitCanvas(
                  pageId: widget.page.id,
                  initialDataBase64: widget.page.pencilKitDataBase64,
                  activeTool: widget.activeTool,
                  activeColor: widget.activeColor,
                  activeOpacity: widget.activeOpacity,
                  strokeWidth: widget.strokeWidth,
                  darkPaper: effectiveDarkPaper,
                  pencilOnly: widget.stylusOnlyPalmRejection,
                  interactive: !widget.rulerState.visible &&
                      !widget.aiBoxState.visible &&
                      _selectedImageId == null,
                  controller: widget.pencilKitController,
                  onDrawingChanged: (b64, canUndo, canRedo, _) {
                    widget.onPencilKitDrawingChanged?.call(b64, canUndo, canRedo);
                  },
                ),
              ),

            // Layer 0.4: Interactive Photo Controls (Move grip, Resize corner, Opacity cycle, Rotate, Delete)
            ...widget.page.images.map(
              (item) => Positioned.fill(
                child: _CanvasPhotoControlOverlay(
                  item: item,
                  selected: _selectedImageId == item.id,
                  onSelect: () => setState(() => _selectedImageId = item.id),
                  onUpdated: (next) => widget.onImageUpdated?.call(next),
                  onDeleted: () {
                    if (_selectedImageId == item.id) {
                      setState(() => _selectedImageId = null);
                    }
                    widget.onImageDeleted?.call(item.id);
                  },
                ),
              ),
            ),

            // Layer 0.5: Subtle Interactive Blank Slot Detection Guides (above ink listener!)
            ...openBlankSlots.map(
                (slot) => Positioned(
                  left: slot.x,
                  top: slot.y,
                  width: slot.width,
                  height: slot.height,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => widget.onBlankSlotTapped(slot),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: SkyNoteColors.ghostIndigo.withValues(alpha: 0.045),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: SkyNoteColors.ghostIndigo.withValues(alpha: 0.26),
                          width: 1.0,
                        ),
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 13,
                              color: SkyNoteColors.ghostIndigo
                                  .withValues(alpha: 0.65),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '${slot.label} · 탭하여 AI 채우기 또는 직접 필기',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: SkyNoteColors.ghostIndigo
                                      .withValues(alpha: 0.7),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Layer 1.5: Board Snapshots
              ...widget.page.boardSnapshots.map(
                (snap) => Positioned(
                  left: snap.x,
                  top: snap.y,
                  child: _BoardSnapshotCard(
                    snapshot: snap,
                    onMoved: (dx, dy) => widget.onBoardMoved(
                      snap.id,
                      (snap.x + dx).clamp(16, 740),
                      (snap.y + dy).clamp(16, 520),
                    ),
                    onDeleted: () => widget.onBoardDeleted(snap.id),
                  ),
                ),
              ),

                      // Layer 1.8: Confirmed Handwriting / Inline Filled Blanks (with 1-Tap Exam Masking Recall!)
              ...widget.page.textAnnotations.map(
                (ann) => Positioned(
                  left: ann.x,
                  top: ann.y,
                  child: _ConfirmedTextChip(
                    annotation: ann,
                    calibration: widget.calibration,
                    darkTheme: widget.darkTheme,
                    isMasked: widget.examMaskingMode &&
                        (ann.isFromAi ||
                            ann.isExamCritical ||
                            ann.targetSlotId != null) &&
                        !widget.revealedMaskIds.contains(ann.id),
                    examMaskingMode: widget.examMaskingMode,
                    onToggleReveal: () =>
                        widget.onToggleMaskReveal?.call(ann.id),
                    onGradeFormula: () =>
                        widget.onGradeMaskedAnnotation?.call(ann),
                    onMoved: (dx, dy) => widget.onTextMoved(
                      ann.id,
                      (ann.x + dx).clamp(12, 740),
                      (ann.y + dy).clamp(12, 590),
                    ),
                    onDeleted: () => widget.onTextDeleted(ann.id),
                    onTapAudio: ann.audioTimestampMs != null
                        ? () => widget.onAudioTimestampTapped(
                              ann.audioTimestampMs!,
                            )
                        : null,
                  ),
                ),
              ),

              // Layer 2: Live AI Ghost Ink Suggestions (Inline Blank Snap + Margin Notes)
              ...pendingGhosts.map(
                (ghost) => Positioned(
                  left: ghost.x,
                  top: ghost.y,
                  child: _GhostInkOverlayCard(
                    suggestion: ghost,
                    calibration: widget.calibration,
                    darkTheme: widget.darkTheme,
                    onAccept: () => widget.onGhostAccepted(ghost),
                    onDismiss: () => widget.onGhostDismissed(ghost),
                    onReport: () => widget.onGhostReported(ghost),
                    onMoved: (dx, dy) => widget.onGhostMoved(
                      ghost.id,
                      (ghost.x + dx).clamp(16, 720),
                      (ghost.y + dy).clamp(16, 560),
                    ),
                    onTapAudio: () => widget.onAudioTimestampTapped(
                      ghost.audioTimestampMs,
                    ),
                  ),
                ),
              ),

              // Lasso action pill (Drag Move + Recognize Handwriting + Delete)
              if (selectedBounds != null)
                Positioned(
                  left: selectedBounds.left.clamp(20, 700),
                  top: (selectedBounds.top - 42).clamp(10, 620),
                  child: Material(
                    elevation: 6,
                    borderRadius: BorderRadius.circular(20),
                    color: const Color(0xFF1F2430),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${_selectedStrokeIds.length}획 선택',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (widget.onRecognizeStrokes != null) ...[
                            const SizedBox(width: 8),
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                final picked = widget.page.strokes
                                    .where((s) =>
                                        _selectedStrokeIds.contains(s.id))
                                    .toList();
                                widget.onRecognizeStrokes!(picked);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: SkyNoteColors.ghostIndigo,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Text(
                                  '✨ 필기 인식',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: _deleteSelectedLassoStrokes,
                            child: const Icon(
                              Icons.delete_outline_rounded,
                              size: 16,
                              color: Color(0xFFFCA5A5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Layer 2.5: Draggable & Resizable AI Handwriting Box
              if (widget.aiBoxState.visible && widget.onAiBoxChanged != null)
                Positioned.fill(
                  child: AiHandwritingBoxOverlay(
                    state: widget.aiBoxState,
                    calibration: widget.calibration,
                    darkTheme: effectiveDarkPaper,
                    onChanged: widget.onAiBoxChanged!,
                    onConfirmToPage: widget.onAiBoxConfirm ?? () {},
                    onClose: widget.onAiBoxClose ?? () {},
                  ),
                ),

              // Layer 3: Interactive Precision Ruler
              if (widget.rulerState.visible && widget.onRulerChanged != null)
                Positioned.fill(
                  child: PrecisionRulerWidget(
                    state: widget.rulerState,
                    darkTheme: effectiveDarkPaper,
                    activeMeasurePx: _activeRulerStrokeLenPx,
                    onChanged: widget.onRulerChanged!,
                    onClose: widget.onRulerClose ?? () {},
                  ),
                ),

              // Subtle bottom-right page number badge
              Positioned(
                right: 14,
                bottom: 10,
                child: Text(
                  'p.${widget.page.slideContent?.slideNumber ?? (widget.page.index + 1)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: widget.darkTheme
                        ? Colors.white30
                        : Colors.black.withValues(alpha: 0.30),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaperAndSlideLayer(bool effectiveDark) {
    final theme = widget.page.paperTheme;
    final lineColor = theme?.lineColor ??
        (effectiveDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.07));
    final accentColor = theme?.accentColor.withValues(alpha: 0.35) ??
        SkyNoteColors.ghostIndigo.withValues(alpha: 0.25);

    if (widget.page.template == PaperTemplate.lectureSlide &&
        widget.page.slideContent != null) {
      final slide = widget.page.slideContent!;
      final slideWidth = widget.page.cornellMarginEnabled
          ? 660.0
          : SkyNotePageSurface.logicalWidth;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (theme != null)
            CustomPaint(
              painter: _PaperPatternPainter(
                template: theme.defaultPattern,
                lineColor: lineColor,
                accentColor: accentColor,
                grainIntensity: theme.grainIntensity,
                darkPaper: effectiveDark,
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: slideWidth,
                child: _cachedPdfBytes != null
                    ? Padding(
                        padding: const EdgeInsets.all(14),
                        child: Image.memory(
                          _cachedPdfBytes!,
                          fit: BoxFit.contain,
                        ),
                      )
                    : _ProfessorSlideRenderer(
                        slide: slide,
                        darkTheme: effectiveDark,
                        narrowMode: widget.page.cornellMarginEnabled,
                      ),
              ),
              if (widget.page.cornellMarginEnabled)
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: effectiveDark
                          ? const Color(0xFF1B1E28)
                          : const Color(0xFFF6F7FB),
                      border: Border(
                        left: BorderSide(
                          color: SkyNoteColors.ghostIndigo.withValues(alpha: 0.28),
                          width: 1.5,
                        ),
                      ),
                    ),
                    child: CustomPaint(
                      painter: _DotGridPainter(
                        dotColor: effectiveDark
                            ? Colors.white.withValues(alpha: 0.09)
                            : SkyNoteColors.ghostIndigo.withValues(alpha: 0.14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Row(
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                size: 14,
                                color: SkyNoteColors.ghostIndigo
                                    .withValues(alpha: 0.75),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '코넬 확장 여백 · AI Ghost Ink',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: effectiveDark
                                        ? const Color(0xFFA5B4FC)
                                        : SkyNoteColors.ghostIndigo
                                            .withValues(alpha: 0.8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      );
    }

    return CustomPaint(
      painter: _PaperPatternPainter(
        template: widget.page.template,
        lineColor: lineColor,
        accentColor: accentColor,
        grainIntensity: theme?.grainIntensity ?? 0.0,
        darkPaper: effectiveDark,
      ),
    );
  }
}

/// Renders authentic university engineering / thermodynamics professor slides
/// with underlined titles, fill-in blanks, equation gaps, and vector charts!
class _ProfessorSlideRenderer extends StatelessWidget {
  const _ProfessorSlideRenderer({
    required this.slide,
    required this.darkTheme,
    required this.narrowMode,
  });

  final SlideContent slide;
  final bool darkTheme;
  final bool narrowMode;

  @override
  Widget build(BuildContext context) {
    final textPrimary =
        darkTheme ? SkyNoteColors.inkPrimaryDark : const Color(0xFF111318);
    final textMuted = darkTheme
        ? Colors.white.withValues(alpha: 0.65)
        : const Color(0xFF4B5563);

    final hasRightDiagram = !narrowMode &&
        (slide.diagramHint == 'tv_dome' ||
            slide.diagramHint == 'dehumidifier_cv');
    final hasBottomDiagram = slide.diagramHint == 'psychrometric_chart' ||
        slide.diagramHint == 'duct_heating' ||
        slide.diagramHint == 'loss_curve' ||
        slide.diagramHint == 'momentum_path';

    return Padding(
      padding: EdgeInsets.fromLTRB(
        narrowMode ? 28 : 42,
        28,
        narrowMode ? 22 : 38,
        24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Professor-style Centered Underlined Slide Header
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: SkyNoteColors.ghostIndigo.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  slide.courseCode,
                  style: const TextStyle(
                    color: SkyNoteColors.ghostIndigo,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                'SLIDE ${slide.slideNumber.toString().padLeft(2, '0')}',
                style: TextStyle(
                  color: textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Center(
            child: Container(
              padding: const EdgeInsets.only(bottom: 3),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: textPrimary, width: 2.2),
                ),
              ),
              child: Text(
                slide.title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: textPrimary,
                  fontSize: narrowMode ? 20 : 24,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            slide.subtitle,
            style: TextStyle(
              color: textMuted,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 14),

          // Main Content Area (Split with Right Diagram OR Full Width + Bottom Diagram)
          Expanded(
            child: hasRightDiagram
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 56,
                        child: _buildBulletList(textPrimary),
                      ),
                      const SizedBox(width: 22),
                      Expanded(
                        flex: 44,
                        child: Container(
                          height: 360,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: darkTheme
                                ? Colors.white.withValues(alpha: 0.03)
                                : const Color(0xFFFAFAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.black.withValues(alpha: 0.08),
                            ),
                          ),
                          child: CustomPaint(
                            painter: _EngineeringDiagramPainter(
                              diagramType: slide.diagramHint!,
                              darkTheme: darkTheme,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildBulletList(textPrimary),
                      if (slide.formula != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: darkTheme
                                ? Colors.white.withValues(alpha: 0.05)
                                : const Color(0xFFF3F5FA),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: SkyNoteColors.ghostIndigo
                                  .withValues(alpha: 0.22),
                            ),
                          ),
                          child: Text(
                            slide.formula!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                      if (hasBottomDiagram) ...[
                        const SizedBox(height: 12),
                        Expanded(
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: darkTheme
                                  ? Colors.white.withValues(alpha: 0.03)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: darkTheme
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.08),
                              ),
                            ),
                            child: CustomPaint(
                              painter: _EngineeringDiagramPainter(
                                diagramType: slide.diagramHint!,
                                darkTheme: darkTheme,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildBulletList(Color textPrimary) {
    final hasEquationGaps = slide.blankSlots
        .any((s) => s.kind == BlankSlotKind.equationGap);
    final hasInlineFormulaBox = slide.formula != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: slide.bullets.map((b) {
        final expectsInlineEqBelow =
            hasEquationGaps && !hasInlineFormulaBox && b.trimRight().endsWith(':');
        final bottomPad = expectsInlineEqBelow
            ? 68.0
            : (hasInlineFormulaBox ? 18.0 : 20.0);
        return Padding(
          padding: EdgeInsets.only(bottom: bottomPad),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 3, right: 6),
                child: Icon(
                  Icons.play_arrow_rounded,
                  color: Color(0xFFDC2626),
                  size: 16,
                ),
              ),
              Expanded(
                child: Text(
                  b,
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 14.5,
                    height: 1.40,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

/// Draws crisp vector Thermodynamics & Engineering diagrams directly on the slide!
class _EngineeringDiagramPainter extends CustomPainter {
  const _EngineeringDiagramPainter({
    required this.diagramType,
    required this.darkTheme,
  });

  final String diagramType;
  final bool darkTheme;

  void _label(Canvas canvas, String text, Offset pos,
      {Color? color, double size = 11.5, FontWeight weight = FontWeight.w600}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color ?? (darkTheme ? Colors.white70 : const Color(0xFF1F2937)),
          fontSize: size,
          fontWeight: weight,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final axisColor = darkTheme ? Colors.white54 : const Color(0xFF374151);
    final axisPaint = Paint()
      ..color = axisColor
      ..strokeWidth = 1.6;

    if (diagramType == 'tv_dome') {
      // Authentic Thermodynamics T-v Vapor Dome (Pages 5, 6, 20-22)
      final left = 28.0;
      final bottom = size.height - 26;
      canvas.drawLine(Offset(left, bottom), Offset(size.width - 14, bottom), axisPaint);
      canvas.drawLine(Offset(left, bottom), const Offset(28, 16), axisPaint);
      _label(canvas, 'T', const Offset(12, 12), weight: FontWeight.w800);
      _label(canvas, 'v', Offset(size.width - 20, bottom + 4), weight: FontWeight.w800);

      // Vapor Dome fill
      final dome = Path()
        ..moveTo(left + 16, bottom - 10)
        ..cubicTo(
          size.width * 0.28,
          size.height * 0.14,
          size.width * 0.48,
          size.height * 0.14,
          size.width * 0.68,
          bottom - 10,
        )
        ..close();
      canvas.drawPath(
        dome,
        Paint()..color = const Color(0xFFD99B8C).withValues(alpha: 0.45),
      );
      canvas.drawPath(
        dome,
        Paint()
          ..color = const Color(0xFF9A3412)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );

      // Horizontal Mixture Temp T dashed line
      final ty = size.height * 0.48;
      for (double x = left; x < size.width - 20; x += 10) {
        canvas.drawLine(
          Offset(x, ty),
          Offset(x + 5, ty),
          Paint()
            ..color = const Color(0xFF9A3412)
            ..strokeWidth = 1.4,
        );
      }

      // p_g and p_v isobars
      final isoPaint = Paint()
        ..color = const Color(0xFF9A3412)
        ..strokeWidth = 1.8;
      canvas.drawLine(
        Offset(size.width * 0.50, ty),
        Offset(size.width * 0.57, 24),
        isoPaint,
      );
      canvas.drawLine(
        Offset(size.width * 0.62, bottom - 48),
        Offset(size.width * 0.74, 24),
        isoPaint,
      );

      // State point on p_v (superheated)
      final pt = Offset(size.width * 0.68, ty);
      canvas.drawCircle(pt, 5, Paint()..color = const Color(0xFF1D4ED8));
      _label(canvas, 'p_g', Offset(size.width * 0.58, 18), color: const Color(0xFF9A3412));
      _label(canvas, 'p_v', Offset(size.width * 0.76, 18), color: const Color(0xFF9A3412));
      _label(canvas, 'T (Mixture)', Offset(size.width * 0.72, ty - 18),
          color: const Color(0xFF1D4ED8), size: 10.5);
      _label(canvas, 'Superheated\nwater vapor', Offset(size.width * 0.63, ty + 16),
          color: const Color(0xFF1D4ED8), size: 10.5);
      return;
    }

    if (diagramType == 'psychrometric_chart') {
      // Authentic Psychrometric Chart (matching Pages 37-43 & Image 1!)
      final left = 24.0;
      final right = size.width * 0.56;
      final top = 26.0;
      final bottom = size.height - 28.0;

      // Baseline & Right ω axis
      canvas.drawLine(Offset(left, bottom), Offset(right, bottom), axisPaint);
      canvas.drawLine(Offset(right, bottom), Offset(right, top), axisPaint);
      _label(canvas, 'Barometric pressure = 1 atm', Offset(left + 4, 4), size: 11);
      _label(canvas, 'Dry-bulb temperature (T_db)',
          Offset((left + right) / 2 - 75, bottom + 6),
          size: 11);
      _label(canvas, 'ω', Offset(right + 10, (top + bottom) / 2 - 8),
          size: 13, weight: FontWeight.w800);

      // φ = 100%, 50%, 10% curves
      final curveBrown = Paint()
        ..color = const Color(0xFF92400E)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;

      final sat100 = Path()
        ..moveTo(left, bottom - 12)
        ..quadraticBezierTo(right * 0.62, bottom - 30, right - 18, top);
      canvas.drawPath(sat100, curveBrown);

      final phi50 = Path()
        ..moveTo(left, bottom - 7)
        ..quadraticBezierTo(right * 0.66, bottom - 18, right, top + 90);
      canvas.drawPath(phi50, curveBrown);

      final phi10 = Path()
        ..moveTo(left, bottom - 3)
        ..quadraticBezierTo(right * 0.66, bottom - 7, right, bottom - 38);
      canvas.drawPath(phi10, curveBrown);

      // Slanted constant T_wb / enthalpy lines
      final twbPaint = Paint()
        ..color = const Color(0xFF92400E).withValues(alpha: 0.55)
        ..strokeWidth = 1.4;
      canvas.drawLine(
        Offset(left + 120, top + 58),
        Offset(left + 210, bottom),
        twbPaint,
      );
      canvas.drawLine(
        Offset(left + 225, top + 20),
        Offset(left + 335, bottom),
        twbPaint,
      );

      // Moist Air State Point + Red Dashed Projection Arrows (T_db, ω, T_wb)
      final statePt = Offset(right * 0.74, bottom - 76);
      final redDash = Paint()
        ..color = const Color(0xFFDC2626)
        ..strokeWidth = 2.2;
      // Down to T_db
      for (double y = statePt.dy; y < bottom; y += 9) {
        canvas.drawLine(Offset(statePt.dx, y), Offset(statePt.dx, math.min(y + 5, bottom)), redDash);
      }
      // Right to ω
      for (double x = statePt.dx; x < right; x += 9) {
        canvas.drawLine(Offset(x, statePt.dy), Offset(math.min(x + 5, right), statePt.dy), redDash);
      }
      // Up-left along constant T_wb to saturation curve
      canvas.drawLine(
        statePt,
        Offset(statePt.dx - 44, statePt.dy - 64),
        redDash,
      );

      canvas.drawCircle(statePt, 6, Paint()..color = const Color(0xFF1D4ED8));
      _label(canvas, 'φ = 100%', Offset(right - 108, top + 34),
          color: const Color(0xFF92400E), size: 10.5);
      _label(canvas, 'φ = 50%', Offset(right - 68, top + 110),
          color: const Color(0xFF92400E), size: 10.5);
      _label(canvas, 'T_wb = 25°C', Offset(statePt.dx - 98, statePt.dy - 82),
          color: const Color(0xFFDC2626), size: 11, weight: FontWeight.w800);
      _label(canvas, 'Moist air state', Offset(statePt.dx - 38, statePt.dy - 26),
          color: const Color(0xFF1D4ED8), size: 11, weight: FontWeight.w800);
      _label(canvas, 'T_db=30°C', Offset(statePt.dx - 26, bottom - 16),
          color: const Color(0xFFDC2626), size: 10.5, weight: FontWeight.w700);
      return;
    }

    if (diagramType == 'duct_heating') {
      // Heating Moist Air in a Duct (Page 15!)
      final ductRect = Rect.fromLTWH(size.width * 0.28, 36, size.width * 0.44, 68);
      canvas.drawRRect(
        RRect.fromRectAndRadius(ductRect, const Radius.circular(8)),
        Paint()..color = const Color(0xFF94A3B8).withValues(alpha: 0.35),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(ductRect, const Radius.circular(8)),
        Paint()
          ..color = axisColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
      // Inlet & Exit arrows
      canvas.drawLine(
        Offset(ductRect.left - 70, ductRect.center.dy),
        Offset(ductRect.left, ductRect.center.dy),
        axisPaint,
      );
      canvas.drawLine(
        Offset(ductRect.right, ductRect.center.dy),
        Offset(ductRect.right + 70, ductRect.center.dy),
        axisPaint,
      );
      // Heat input Q_cv arrow from top
      canvas.drawLine(
        Offset(ductRect.center.dx, 6),
        Offset(ductRect.center.dx, ductRect.top + 14),
        Paint()
          ..color = const Color(0xFFDC2626)
          ..strokeWidth = 2.2,
      );
      _label(canvas, 'T₁ = 10°C, φ₁ = 80%', Offset(ductRect.left - 135, 40), size: 12);
      _label(canvas, 'Q̇_cv (Heat Input)', Offset(ductRect.center.dx + 8, 6),
          color: const Color(0xFFDC2626), size: 11.5);
      _label(canvas, 'T₂ = 30°C  (ω₂ = ω₁)', Offset(ductRect.right + 12, 46), size: 12);
      _label(canvas, 'Boundary (Steady-State, p = 1 bar)',
          Offset(ductRect.left + 68, ductRect.bottom + 8),
          size: 11);
      return;
    }

    if (diagramType == 'dehumidifier_cv') {
      // Dehumidifier Cooling Coil Control Volume (Pages 46-48!)
      final box = Rect.fromLTWH(size.width * 0.24, 52, size.width * 0.52, 160);
      canvas.drawRect(
        box,
        Paint()
          ..color = const Color(0xFF1D4ED8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      // Cooling coil loop
      final coil = Path()
        ..moveTo(box.center.dx - 16, 20)
        ..lineTo(box.center.dx - 16, 145)
        ..lineTo(box.center.dx + 16, 145)
        ..lineTo(box.center.dx + 16, 20);
      canvas.drawPath(
        coil,
        Paint()
          ..color = const Color(0xFF0284C7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
      // Condensate bottom basin
      canvas.drawRect(
        Rect.fromLTWH(box.left + 8, box.bottom - 38, box.width - 16, 30),
        Paint()..color = const Color(0xFFD99B8C).withValues(alpha: 0.55),
      );
      // Condensate exit pipe 3
      canvas.drawLine(
        Offset(box.center.dx, box.bottom),
        Offset(box.center.dx, box.bottom + 48),
        axisPaint,
      );
      _label(canvas, 'Cooling coil', Offset(box.center.dx - 34, 4),
          color: const Color(0xFF0284C7), size: 11);
      _label(canvas, '1: ṁ_a, T₁, ω₁ →', Offset(4, box.center.dy - 14),
          color: const Color(0xFF1D4ED8), size: 10.5);
      _label(canvas, '→ 2: φ₂=100%\nT₂<T₁, ω₂<ω₁', Offset(box.right + 6, box.center.dy - 22),
          color: const Color(0xFF1D4ED8), size: 10.5);
      _label(canvas, '3: Condensate ṁ_w (T₃ = T₂)',
          Offset(box.center.dx - 76, box.bottom + 54),
          color: const Color(0xFF9A3412), size: 10.5);
      return;
    }

    // Default ML Loss Curve / Momentum diagram
    final curvePaint = Paint()
      ..color = SkyNoteColors.ghostIndigo
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(28, size.height - 22), Offset(size.width - 16, size.height - 22), axisPaint);
    canvas.drawLine(Offset(28, size.height - 22), const Offset(28, 12), axisPaint);
    final path = Path()
      ..moveTo(46, 20)
      ..quadraticBezierTo(size.width * 0.45, size.height + 24, size.width - 42, 24);
    canvas.drawPath(path, curvePaint);
  }

  @override
  bool shouldRepaint(covariant _EngineeringDiagramPainter oldDelegate) =>
      oldDelegate.diagramType != diagramType ||
      oldDelegate.darkTheme != darkTheme;
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter({required this.dotColor});
  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = dotColor;
    for (double x = 18; x < size.width; x += 22) {
      for (double y = 44; y < size.height; y += 22) {
        canvas.drawCircle(Offset(x, y), 1.1, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor;
}

class _PaperPatternPainter extends CustomPainter {
  const _PaperPatternPainter({
    required this.template,
    required this.lineColor,
    required this.accentColor,
    this.grainIntensity = 0.0,
    this.darkPaper = false,
  });

  final PaperTemplate template;
  final Color lineColor;
  final Color accentColor;
  final double grainIntensity;
  final bool darkPaper;

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Optional subtle deterministic paper fiber texture (zero shimmer!)
    if (grainIntensity > 0.02) {
      final fiberPaint = Paint()
        ..color = (darkPaper ? Colors.white : const Color(0xFF5C4024))
            .withValues(alpha: (grainIntensity * 0.08).clamp(0.01, 0.06));
      for (var i = 0; i < 420; i++) {
        final h1 = ((i * 73856093) ^ 19349663) & 0xFFFF;
        final h2 = ((i * 83492791) ^ 2971215073) & 0xFFFF;
        final x = (h1 / 65535.0) * size.width;
        final y = (h2 / 65535.0) * size.height;
        canvas.drawRect(Rect.fromLTWH(x, y, 2.2, 1.0), fiberPaint);
      }
    }

    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.0;

    switch (template) {
      case PaperTemplate.blank:
      case PaperTemplate.lectureSlide:
        return;
      case PaperTemplate.ruled:
        for (double y = 56; y < size.height; y += 32) {
          canvas.drawLine(Offset(24, y), Offset(size.width - 24, y), linePaint);
        }
        return;
      case PaperTemplate.grid:
        for (double x = 24; x < size.width; x += 26) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
        }
        for (double y = 24; y < size.height; y += 26) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
        }
        return;
      case PaperTemplate.dotGrid:
        final dotPaint = Paint()..color = lineColor.withValues(alpha: 0.72);
        for (double x = 28; x < size.width - 16; x += 24) {
          for (double y = 28; y < size.height - 16; y += 24) {
            canvas.drawCircle(Offset(x, y), 1.25, dotPaint);
          }
        }
        return;
      case PaperTemplate.isometric:
        // Precision 30° / 150° / Vertical 3D Isometric Grid (Architecture & Manga Backgrounds)
        const step = 32.0;
        final tan30 = math.tan(math.pi / 6);
        for (double x = 0; x <= size.width; x += step) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
        }
        final spanY = size.width * tan30;
        for (double y = -spanY; y <= size.height + spanY; y += step * 2 * tan30) {
          canvas.drawLine(
            Offset(0, y),
            Offset(size.width, y + spanY),
            linePaint,
          );
          canvas.drawLine(
            Offset(0, y + spanY),
            Offset(size.width, y),
            linePaint,
          );
        }
        return;
      case PaperTemplate.mangaManuscript:
        // Authentic B4 Comic Manuscript Sheet: non-photo cyan crop marks (Tonbo),
        // outer bleed border, inner live drawing safe frame, and subtle center crosshairs!
        final cyan = accentColor.withValues(alpha: 0.55);
        final outer = Rect.fromLTWH(38, 28, size.width - 76, size.height - 56);
        final inner = Rect.fromLTWH(78, 56, size.width - 156, size.height - 112);

        // Subtle light draft grid inside safe frame
        final faint = Paint()
          ..color = lineColor.withValues(alpha: 0.45)
          ..strokeWidth = 0.8;
        for (double x = inner.left + 32; x < inner.right; x += 32) {
          canvas.drawLine(Offset(x, inner.top), Offset(x, inner.bottom), faint);
        }
        for (double y = inner.top + 32; y < inner.bottom; y += 32) {
          canvas.drawLine(Offset(inner.left, y), Offset(inner.right, y), faint);
        }

        // Outer bleed frame & Inner live panel frame
        canvas.drawRect(
          outer,
          Paint()
            ..color = cyan.withValues(alpha: 0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
        canvas.drawRect(
          inner,
          Paint()
            ..color = cyan.withValues(alpha: 0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );

        // Corner Tonbo (재단선 Crop Marks) & Center register crosshairs
        final crop = Paint()
          ..color = cyan
          ..strokeWidth = 1.3;
        void drawCorner(double x, double y, double dx, double dy) {
          canvas.drawLine(Offset(x, y), Offset(x + dx * 18, y), crop);
          canvas.drawLine(Offset(x, y), Offset(x, y + dy * 18), crop);
        }
        drawCorner(outer.left - 8, outer.top - 8, -1, -1);
        drawCorner(outer.right + 8, outer.top - 8, 1, -1);
        drawCorner(outer.left - 8, outer.bottom + 8, -1, 1);
        drawCorner(outer.right + 8, outer.bottom + 8, 1, 1);

        // Center top/bottom/left/right alignment crosshairs
        final cx = size.width * 0.5;
        final cy = size.height * 0.5;
        canvas.drawLine(Offset(cx - 10, 14), Offset(cx + 10, 14), crop);
        canvas.drawLine(Offset(cx, 6), Offset(cx, 22), crop);
        canvas.drawLine(Offset(cx - 10, size.height - 14),
            Offset(cx + 10, size.height - 14), crop);
        canvas.drawLine(
            Offset(cx, size.height - 22), Offset(cx, size.height - 6), crop);
        canvas.drawLine(Offset(14, cy - 10), Offset(14, cy + 10), crop);
        canvas.drawLine(Offset(6, cy), Offset(22, cy), crop);
        canvas.drawLine(Offset(size.width - 14, cy - 10),
            Offset(size.width - 14, cy + 10), crop);
        canvas.drawLine(
            Offset(size.width - 22, cy), Offset(size.width - 6, cy), crop);
        return;
      case PaperTemplate.cornell:
        for (double y = 78; y < size.height - 110; y += 32) {
          canvas.drawLine(Offset(28, y), Offset(size.width - 28, y), linePaint);
        }
        final divider = Paint()
          ..color = accentColor
          ..strokeWidth = 1.8;
        canvas.drawLine(
            Offset(260, 68), Offset(260, size.height - 110), divider);
        canvas.drawLine(Offset(24, size.height - 110),
            Offset(size.width - 24, size.height - 110), divider);
        return;
    }
  }

  @override
  bool shouldRepaint(covariant _PaperPatternPainter oldDelegate) =>
      oldDelegate.template != template ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.grainIntensity != grainIntensity ||
      oldDelegate.darkPaper != darkPaper;
}

/// Claims drawing pointers (Apple Pencil / active finger pen) immediately in the gesture arena
/// so ancestor `ListView` NEVER steals vertical strokes or fires `PointerCancelEvent` mid-letter,
/// while leaving 1-finger scroll untouched when Apple Pencil palm rejection is active.
class _InkCaptureGestureRecognizer extends OneSequenceGestureRecognizer {
  _InkCaptureGestureRecognizer({required this.shouldCapture});

  bool Function(PointerDownEvent event) shouldCapture;
  int? _claimedPointer;

  @override
  String get debugDescription => 'skynote_ink_capture';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (!shouldCapture(event)) return;
    startTrackingPointer(event.pointer, event.transform);
    _claimedPointer = event.pointer;
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      if (event.pointer == _claimedPointer) {
        _claimedPointer = null;
      }
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _claimedPointer = null;
  }
}

/// Layer 1 Painter: Renders committed strokes (via LRU Path Cache), shapes, selection box,
/// and Ghost Ink anchor curves. Strictly skips repainting unless committed data changed!
class _CommittedInkPainter extends CustomPainter {
  const _CommittedInkPainter({
    required this.pageId,
    required this.strokes,
    required this.shapes,
    required this.selectedStrokeIds,
    required this.selectedBounds,
    required this.pendingGhosts,
    required this.confirmedTexts,
    required this.darkPaper,
    required this.inkFeel,
  });

  final String pageId;
  final List<InkStroke> strokes;
  final List<ShapeAnnotation> shapes;
  final Set<String> selectedStrokeIds;
  final Rect? selectedBounds;
  final List<GhostInkSuggestion> pendingGhosts;
  final List<TextAnnotation> confirmedTexts;
  final bool darkPaper;
  final InkFeelSettings inkFeel;

  @override
  void paint(Canvas canvas, Size size) {
    for (final g in pendingGhosts) {
      if (g.anchorX != null && g.anchorY != null) {
        _drawAnchorCurve(
          canvas,
          Offset(g.anchorX!, g.anchorY!),
          Offset(g.x, g.y + 18),
          g.isExamCritical
              ? SkyNoteColors.examAmber.withValues(alpha: 0.45)
              : SkyNoteColors.ghostIndigo.withValues(alpha: 0.35),
        );
      }
    }
    for (final t in confirmedTexts) {
      if (t.isFromAi && t.anchorX != null && t.anchorY != null) {
        _drawAnchorCurve(
          canvas,
          Offset(t.anchorX!, t.anchorY!),
          Offset(t.x, t.y + 16),
          t.color.withValues(alpha: 0.22),
        );
      }
    }

    // Whole-page baked ui.Picture vector cache: 2,000+ strokes paint in ONE GPU call (<0.08ms)!
    SmoothInkRenderer.paintCommittedPageStrokes(
      canvas,
      pageId: pageId,
      strokes: strokes,
      selectedStrokeIds: selectedStrokeIds,
      darkPaper: darkPaper,
      inkFeel: inkFeel,
    );

    for (final sh in shapes) {
      _drawShapeHelper(
        canvas,
        sh.tool,
        sh.start,
        sh.end,
        SmoothInkRenderer.adaptColorForPaper(sh.color, darkPaper: darkPaper),
        sh.strokeWidth,
      );
    }

    if (selectedBounds != null) {
      final padded = selectedBounds!.inflate(10);
      canvas.drawRRect(
        RRect.fromRectAndRadius(padded, const Radius.circular(8)),
        Paint()
          ..color = SkyNoteColors.ghostIndigo.withValues(alpha: 0.08)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(padded, const Radius.circular(8)),
        Paint()
          ..color = SkyNoteColors.ghostIndigo
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
  }

  void _drawAnchorCurve(Canvas canvas, Offset from, Offset to, Color color) {
    final midX = (from.dx + to.dx) / 2;
    final path = Path()
      ..moveTo(from.dx, from.dy)
      ..cubicTo(midX, from.dy, midX, to.dy, to.dx, to.dy);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke,
    );
    canvas.drawCircle(from, 3.2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _CommittedInkPainter oldDelegate) =>
      oldDelegate.pageId != pageId ||
      oldDelegate.strokes != strokes ||
      oldDelegate.shapes != shapes ||
      oldDelegate.selectedStrokeIds != selectedStrokeIds ||
      oldDelegate.selectedBounds != selectedBounds ||
      oldDelegate.pendingGhosts.length != pendingGhosts.length ||
      oldDelegate.confirmedTexts.length != confirmedTexts.length ||
      oldDelegate.darkPaper != darkPaper ||
      oldDelegate.inkFeel != inkFeel;
}

/// Layer 2 Painter: Repaints ONLY buffered recent strokes + single active stroke + eraser halo
/// via `ValueNotifier` directly onto main swapchain (zero WebGL FBO copy lag, zero widget rebuilds!).
class _LiveInkOverlayPainter extends CustomPainter {
  _LiveInkOverlayPainter({
    required super.repaint,
    required this.pendingBatchStrokes,
    required this.activePoints,
    required this.activeTool,
    required this.activeColor,
    required this.activeOpacity,
    required this.activeStrokeWidth,
    required this.darkPaper,
    required this.inkFeel,
    required this.shouldSkipActiveStroke,
    required this.getEraserPos,
    required this.getShapeStart,
    required this.getShapeEnd,
    required this.lassoPath,
    required this.laserPoints,
  });

  final List<InkStroke> pendingBatchStrokes;
  final List<InkPoint> activePoints;
  final DrawingTool activeTool;
  final Color activeColor;
  final double activeOpacity;
  final double activeStrokeWidth;
  final bool darkPaper;
  final InkFeelSettings inkFeel;
  final bool Function() shouldSkipActiveStroke;
  final Offset? Function() getEraserPos;
  final Offset? Function() getShapeStart;
  final Offset? Function() getShapeEnd;
  final List<Offset> lassoPath;
  final List<Offset> laserPoints;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in pendingBatchStrokes) {
      SmoothInkRenderer.paintCommittedStroke(
        canvas,
        s,
        darkPaper: darkPaper,
        inkFeel: inkFeel,
      );
    }

    if (activePoints.isNotEmpty && !shouldSkipActiveStroke()) {
      SmoothInkRenderer.paintLiveStroke(
        canvas,
        activePoints,
        activeTool,
        activeColor,
        activeStrokeWidth,
        opacity: activeOpacity,
        darkPaper: darkPaper,
        inkFeel: inkFeel,
      );
    }

    final eraserPos = getEraserPos();
    if (eraserPos != null && activeTool.isEraser) {
      final radius = math.max(14.0, activeStrokeWidth * 3.2);
      canvas.drawCircle(
        eraserPos,
        radius,
        Paint()
          ..color = SkyNoteColors.ghostIndigo.withValues(alpha: 0.12)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        eraserPos,
        radius,
        Paint()
          ..color = darkPaper
              ? Colors.white.withValues(alpha: 0.65)
              : SkyNoteColors.ghostIndigo.withValues(alpha: 0.72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }

    final sStart = getShapeStart();
    final sEnd = getShapeEnd();
    if (sStart != null && sEnd != null) {
      _drawShapeHelper(
        canvas,
        activeTool == DrawingTool.ruler ? DrawingTool.shapeLine : activeTool,
        sStart,
        sEnd,
        activeColor.withValues(alpha: 0.85),
        activeStrokeWidth,
      );
    }

    if (lassoPath.length >= 2) {
      final path = Path()..moveTo(lassoPath.first.dx, lassoPath.first.dy);
      for (var i = 1; i < lassoPath.length; i++) {
        path.lineTo(lassoPath[i].dx, lassoPath[i].dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = SkyNoteColors.ghostIndigo.withValues(alpha: 0.78)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }

    if (laserPoints.length >= 2) {
      for (var i = 1; i < laserPoints.length; i++) {
        final alpha = i / laserPoints.length;
        canvas.drawLine(
          laserPoints[i - 1],
          laserPoints[i],
          Paint()
            ..color = SkyNoteColors.recordingRed.withValues(alpha: alpha * 0.85)
            ..strokeWidth = 4.5 * alpha
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LiveInkOverlayPainter oldDelegate) =>
      oldDelegate.activeTool != activeTool ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.activeOpacity != activeOpacity ||
      oldDelegate.activeStrokeWidth != activeStrokeWidth ||
      oldDelegate.darkPaper != darkPaper ||
      oldDelegate.inkFeel != inkFeel;
}

/// Interactive Move/Resize/Opacity/Rotate/Delete handles for a placed canvas photo,
/// while leaving the central photo area transparent to ink strokes when unselected!
class _CanvasPhotoControlOverlay extends StatelessWidget {
  const _CanvasPhotoControlOverlay({
    required this.item,
    required this.selected,
    required this.onSelect,
    required this.onUpdated,
    required this.onDeleted,
  });

  final CanvasImageItem item;
  final bool selected;
  final VoidCallback onSelect;
  final ValueChanged<CanvasImageItem> onUpdated;
  final VoidCallback onDeleted;

  double _nextOpacity(double cur) {
    if (cur > 0.85) return 0.65;
    if (cur > 0.50) return 0.35;
    return 1.0;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // When selected, show subtle border & full drag-to-move frame
        if (selected)
          Positioned(
            left: item.x,
            top: item.y,
            width: item.width,
            height: item.height,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (d) => onUpdated(
                item.copyWith(
                  x: (item.x + d.delta.dx).clamp(0.0, 940.0),
                  y: (item.y + d.delta.dy).clamp(0.0, 620.0),
                ),
              ),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: SkyNoteColors.ghostIndigo,
                    width: 2.0,
                  ),
                ),
              ),
            ),
          ),

        // Always-accessible tiny Top-Left Grip Chip (drag to move, tap to toggle controls!)
        Positioned(
          left: item.x.clamp(4.0, 820.0),
          top: (item.y - 26).clamp(4.0, 646.0),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onSelect,
            onPanUpdate: (d) => onUpdated(
              item.copyWith(
                x: (item.x + d.delta.dx).clamp(0.0, 940.0),
                y: (item.y + d.delta.dy).clamp(0.0, 620.0),
              ),
            ),
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              color: const Color(0xFF1A202E).withValues(alpha: 0.90),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.open_with_rounded,
                      size: 12,
                      color: Color(0xFFA5B4FC),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      item.label.length > 12
                          ? '${item.label.substring(0, 11)}…'
                          : item.label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: '사진 투명도 전환 (100% / 65% / 35% 트레이싱)',
                      child: InkWell(
                        onTap: () => onUpdated(
                          item.copyWith(opacity: _nextOpacity(item.opacity)),
                        ),
                        child: Text(
                          '${(item.opacity * 100).round()}%',
                          style: const TextStyle(
                            color: Color(0xFF38BDF8),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Tooltip(
                      message: '15° 회전',
                      child: InkWell(
                        onTap: () => onUpdated(
                          item.copyWith(
                            rotationDeg: (item.rotationDeg + 15) % 360,
                          ),
                        ),
                        child: const Icon(
                          Icons.rotate_right_rounded,
                          size: 13,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: '사진 삭제',
                      child: InkWell(
                        onTap: onDeleted,
                        child: const Icon(
                          Icons.close_rounded,
                          size: 13,
                          color: Color(0xFFFCA5A5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Bottom-Right Corner Resize Handle (always grabbable cleanly!)
        Positioned(
          left: (item.x + item.width - 11).clamp(20.0, 976.0),
          top: (item.y + item.height - 11).clamp(20.0, 656.0),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) {
              final nextW = (item.width + d.delta.dx).clamp(90.0, 760.0);
              final ratio = item.height / math.max(1.0, item.width);
              final nextH = (nextW * ratio).clamp(70.0, 580.0);
              onUpdated(item.copyWith(width: nextW, height: nextH));
            },
            child: Tooltip(
              message: '드래그하여 사진 크기 조절',
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: SkyNoteColors.ghostIndigo,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: const [
                    BoxShadow(color: Colors.black26, blurRadius: 4),
                  ],
                ),
                child: const Icon(
                  Icons.open_in_full_rounded,
                  size: 11,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

void _drawShapeHelper(
  Canvas canvas,
  DrawingTool tool,
  Offset start,
  Offset end,
  Color color,
  double width,
) {
  final paint = Paint()
    ..color = color
    ..strokeWidth = width
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  switch (tool) {
    case DrawingTool.shapeLine:
    case DrawingTool.ruler:
      canvas.drawLine(start, end, paint);
      break;
    case DrawingTool.shapeRect:
      canvas.drawRect(Rect.fromPoints(start, end), paint);
      break;
    case DrawingTool.shapeCircle:
      canvas.drawOval(Rect.fromPoints(start, end), paint);
      break;
    case DrawingTool.shapeArrow:
      canvas.drawLine(start, end, paint);
      final angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
      const headLen = 14.0;
      final p1 = Offset(
        end.dx - headLen * math.cos(angle - math.pi / 6),
        end.dy - headLen * math.sin(angle - math.pi / 6),
      );
      final p2 = Offset(
        end.dx - headLen * math.cos(angle + math.pi / 6),
        end.dy - headLen * math.sin(angle + math.pi / 6),
      );
      canvas.drawLine(end, p1, paint);
      canvas.drawLine(end, p2, paint);
      break;
    default:
      break;
  }
}

/// Inline translucent AI suggestion overlay with 1-tap accept, dismiss, and visible report control.
class _GhostInkOverlayCard extends StatelessWidget {
  const _GhostInkOverlayCard({
    required this.suggestion,
    required this.calibration,
    required this.darkTheme,
    required this.onAccept,
    required this.onDismiss,
    required this.onReport,
    required this.onMoved,
    required this.onTapAudio,
  });

  final GhostInkSuggestion suggestion;
  final HandwritingCalibration calibration;
  final bool darkTheme;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;
  final VoidCallback onReport;
  final void Function(double dx, double dy) onMoved;
  final VoidCallback onTapAudio;

  void _openLongPressActions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '반투명 AI 필기 옵션 · ${suggestion.decisionType.label}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                suggestion.rationale,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 10),
              ListTile(
                dense: true,
                leading: const Icon(
                  Icons.check_circle_outline_rounded,
                  color: SkyNoteColors.ghostIndigo,
                ),
                title: const Text('내 필기로 확정하기'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onAccept();
                },
              ),
              ListTile(
                dense: true,
                leading: const Icon(
                  Icons.play_arrow_rounded,
                  color: SkyNoteColors.ghostIndigo,
                ),
                title: Text(
                  '교수님 음성 ${AudioSttService.formatDuration(suggestion.audioTimestampMs)} 구간 다시 듣기',
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onTapAudio();
                },
              ),
              ListTile(
                dense: true,
                leading: const Icon(
                  Icons.flag_outlined,
                  color: SkyNoteColors.recordingRed,
                ),
                title: const Text('AI 제안 신고 및 숨기기'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onReport();
                },
              ),
              ListTile(
                dense: true,
                leading: const Icon(Icons.close_rounded, color: Colors.grey),
                title: const Text('지우기 (무시)'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onDismiss();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isExam = suggestion.isExamCritical;
    final accent = isExam ? SkyNoteColors.examAmber : SkyNoteColors.ghostIndigo;
    final inkColor = isExam
        ? (darkTheme ? const Color(0xFFFDE68A) : const Color(0xFFB45309))
        : (darkTheme ? const Color(0xFFA5B4FC) : const Color(0xFF1D4ED8));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onAccept,
      onLongPress: () => _openLongPressActions(context),
      onPanUpdate: (d) => onMoved(d.delta.dx, d.delta.dy),
      child: Material(
        type: MaterialType.transparency,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, minWidth: 110),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isExam)
              Padding(
                padding: const EdgeInsets.only(top: 3, right: 3),
                child: Icon(
                  Icons.star_rounded,
                  size: 14,
                  color: accent.withValues(alpha: 0.72),
                ),
              ),
            Flexible(
              child: Opacity(
                opacity: 0.48,
                child: HandwrittenMathText(
                  text: suggestion.text,
                  presetId: suggestion.handwritingStyleId,
                  color: inkColor,
                  fontSize: 16.5,
                  calibration: calibration,
                ),
              ),
            ),
            const SizedBox(width: 6),
            // Ultra-compact floating micro-accept/dismiss pill (22px tall, unobtrusive!)
            Container(
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: darkTheme
                    ? const Color(0xFF252936).withValues(alpha: 0.85)
                    : Colors.white.withValues(alpha: 0.86),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: accent.withValues(alpha: 0.35),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Tooltip(
                    message: '탭하여 내 필기로 확정',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: onAccept,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: accent,
                        ),
                      ),
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 11,
                    color: Colors.grey.withValues(alpha: 0.25),
                  ),
                  Tooltip(
                    message: 'AI 제안 신고 및 숨기기',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: onReport,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(
                          Icons.flag_outlined,
                          size: 12.5,
                          color: SkyNoteColors.recordingRed,
                        ),
                      ),
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 11,
                    color: Colors.grey.withValues(alpha: 0.25),
                  ),
                  Tooltip(
                    message: '무시',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: onDismiss,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 13,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _ConfirmedTextChip extends StatelessWidget {
  const _ConfirmedTextChip({
    required this.annotation,
    required this.calibration,
    required this.darkTheme,
    required this.isMasked,
    required this.examMaskingMode,
    required this.onToggleReveal,
    required this.onGradeFormula,
    required this.onMoved,
    required this.onDeleted,
    this.onTapAudio,
  });

  final TextAnnotation annotation;
  final HandwritingCalibration calibration;
  final bool darkTheme;
  final bool isMasked;
  final bool examMaskingMode;
  final VoidCallback onToggleReveal;
  final VoidCallback onGradeFormula;
  final void Function(double dx, double dy) onMoved;
  final VoidCallback onDeleted;
  final VoidCallback? onTapAudio;

  @override
  Widget build(BuildContext context) {
    if (isMasked) {
      final accent = annotation.isExamCritical
          ? SkyNoteColors.examAmber
          : SkyNoteColors.ghostIndigo;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onToggleReveal,
        child: Material(
          type: MaterialType.transparency,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 220, maxWidth: 440),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                accent.withValues(alpha: 0.90),
                accent.withValues(alpha: 0.76),
              ],
            ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.35),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.25),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline_rounded,
                  size: 15, color: Colors.white),
              const SizedBox(width: 7),
              Flexible(
                child: InkWell(
                  onTap: onToggleReveal,
                  child: Text(
                    annotation.isExamCritical
                        ? '★ 시험 핵심 빈칸 가림막 (탭하여 확인)'
                        : '빈칸 암기 테이프 (탭하여 정답 보기)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(7),
                onTap: onGradeFormula,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: const Text(
                    '수식 채점',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        ),
        ),
      );
    }

    return GestureDetector(
      onPanUpdate: (d) => onMoved(d.delta.dx, d.delta.dy),
      onLongPress: onDeleted,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: annotation.isExamCritical
                ? SkyNoteColors.examSurfaceLight.withValues(
                    alpha: darkTheme ? 0.22 : 0.78,
                  )
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: annotation.isExamCritical
                ? Border.all(
                    color: SkyNoteColors.examAmber.withValues(alpha: 0.55),
                  )
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              HandwrittenMathText(
                text: annotation.text,
                presetId: annotation.handwritingStyleId,
                color: darkTheme && annotation.colorValue == 0xFF1E2430
                    ? SkyNoteColors.inkPrimaryDark
                    : annotation.color,
                fontSize: annotation.fontSize,
                calibration: calibration,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onTapAudio != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 1, right: 8),
                      child: InkWell(
                        onTap: onTapAudio,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.play_arrow_rounded,
                              size: 12,
                              color: SkyNoteColors.ghostIndigo
                                  .withValues(alpha: 0.80),
                            ),
                            const SizedBox(width: 1),
                            Text(
                              '${AudioSttService.formatDuration(annotation.audioTimestampMs!)} 복습',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: SkyNoteColors.ghostIndigo
                                    .withValues(alpha: 0.78),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (examMaskingMode)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: InkWell(
                        onTap: onToggleReveal,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 11,
                              color: SkyNoteColors.examAmber,
                            ),
                            SizedBox(width: 2),
                            Text(
                              '다시 가리기',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: SkyNoteColors.examAmber,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BoardSnapshotCard extends StatelessWidget {
  const _BoardSnapshotCard({
    required this.snapshot,
    required this.onMoved,
    required this.onDeleted,
  });

  final BoardSnapshot snapshot;
  final void Function(double dx, double dy) onMoved;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context) {
    Uint8List? imgBytes;
    final b64 = snapshot.imageBase64;
    if (b64 != null && b64.isNotEmpty) {
      final cacheKey = 'board_${snapshot.id}';
      final cached = SkyNotePageSurface._sharedDecodedImagesCache.remove(cacheKey);
      if (cached != null) {
        SkyNotePageSurface._sharedDecodedImagesCache[cacheKey] = cached;
        imgBytes = cached;
      } else {
        try {
          final decoded = base64Decode(b64);
          SkyNotePageSurface._sharedDecodedImagesCache[cacheKey] = decoded;
          while (SkyNotePageSurface._sharedDecodedImagesCache.length >
              SkyNotePageSurface._maxDecodedImageCacheEntries) {
            SkyNotePageSurface._sharedDecodedImagesCache.remove(
              SkyNotePageSurface._sharedDecodedImagesCache.keys.first,
            );
          }
          imgBytes = decoded;
        } catch (_) {}
      }
    }

    return GestureDetector(
      onPanUpdate: (d) => onMoved(d.delta.dx, d.delta.dy),
      child: Container(
        width: snapshot.width,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF0F2925),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF2DD4BF), width: 1.4),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 12,
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.camera_enhance_rounded,
                  size: 13,
                  color: Color(0xFF5EEAD4),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    snapshot.caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF5EEAD4),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                InkWell(
                  onTap: onDeleted,
                  child: const Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: Colors.white60,
                  ),
                ),
              ],
            ),
            if (imgBytes != null) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.memory(
                  imgBytes,
                  height: 82,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              snapshot.extractedFormula,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontFamily: 'monospace',
                height: 1.38,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
