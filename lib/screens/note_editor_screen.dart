import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../config/app_config.dart';
import '../models/note_models.dart';
import '../services/audio_stt_service.dart';
import '../services/copilot_engine.dart';
import '../services/fast_ink_bridge.dart';
import '../services/handwriting_learning_service.dart';
import '../services/handwriting_recognizer_service.dart';
import '../services/ink_crop_renderer.dart';
import '../services/pdf_service.dart';
import '../services/pdf_slot_analyzer.dart';
import '../services/timely_ai_service.dart';
import '../theme/skynote_theme.dart';
import '../widgets/ai_handwriting_box.dart';
import '../widgets/atelier_chrome.dart';
import '../widgets/compliance_modals.dart';
import '../widgets/ink_renderer.dart';
import '../widgets/native_pencilkit_canvas.dart';
import '../widgets/note_canvas.dart';
import '../widgets/precision_ruler.dart';
import '../widgets/studio_modals.dart';
import 'handwriting_calibration_screen.dart';

class NoteEditorScreen extends StatefulWidget {
  const NoteEditorScreen({
    super.key,
    required this.notebook,
    required this.settings,
    required this.onNotebookUpdated,
    required this.onSettingsUpdated,
    required this.onOpenPaywall,
    required this.onOpenSettings,
  });

  final Notebook notebook;
  final AppSettingsState settings;
  final ValueChanged<Notebook> onNotebookUpdated;
  final ValueChanged<AppSettingsState> onSettingsUpdated;
  final VoidCallback onOpenPaywall;
  final VoidCallback onOpenSettings;

  @override
  State<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends State<NoteEditorScreen> {
  static const _uuid = Uuid();

  late Notebook _notebook = widget.notebook;
  late AppSettingsState _settings = widget.settings;
  int _activePageIndex = 0;

  // Drawing Tool State
  DrawingTool _activeTool = DrawingTool.fountainPen;
  DrawingTool _lastPenTool = DrawingTool.fountainPen;
  AtelierFlyoutKind _openFlyout = AtelierFlyoutKind.none;
  final ValueNotifier<bool> _writingNotifier = ValueNotifier<bool>(false);
  String? _lastFastInkSig;
  Color _penColor = SkyNoteColors.penPalette.first;
  double _penOpacity = 1.0;
  Color _highlighterColor = SkyNoteColors.highlighterPalette.first;
  double _highlighterOpacity = 1.0;
  double _strokeWidth = 4.2;
  PrecisionRulerState _rulerState = const PrecisionRulerState();
  AiHandwritingBoxState _aiBoxState = const AiHandwritingBoxState();
  int _ignoreInkUntilMs = 0;

  void _armModalInkGuard() {
    _ignoreInkUntilMs = DateTime.now().millisecondsSinceEpoch + 280;
  }
  final TransformationController _singlePageTransform =
      TransformationController();
  final ScrollController _continuousScrollCtrl = ScrollController();

  // Undo / Redo Stacks (entire pages list snapshots so multi-page continuous edits undo cleanly)
  final List<List<NotePage>> _undoStack = [];
  final List<List<NotePage>> _redoStack = [];

  // Live Audio + Sky-Dive AI Copilot State
  final AudioSttService _audioService = AudioSttService();
  final LiveCopilotEngine _copilotEngine = LiveCopilotEngine();
  final SkyNotePdfService _pdfService = SkyNotePdfService();
  final PdfSlotAnalyzerService _slotAnalyzer = PdfSlotAnalyzerService();
  final TextEditingController _manualSpeechCtrl = TextEditingController();

  bool _isRecording = false;
  bool _aiCopilotActive = false;
  bool _copilotThinking = false;
  bool _importingPdf = false;
  int _currentAudioMs = 0;
  String? _latestAiCaption;
  String? _pendingBoardBanner;
  String? _toastMessage;

  // Continuous-scroll 2-finger pinch zoom and 2/3-finger tap Undo/Redo state
  double _continuousZoom = 1.0;
  final Map<int, Offset> _touchDownPos = {};
  final Map<int, Offset> _touchCurPos = {};
  int _touchDownTimeMs = 0;
  int _maxTouchesInGesture = 0;
  double? _pinchStartDist;
  double _pinchStartZoom = 1.0;

  // Inline "Next-to-My-Handwriting" AI pause trigger
  Rect? _lastStrokeBounds;
  Timer? _inlineAiPauseTimer;

  // 1-Tap Exam Masking Recall Mode
  bool _examMaskingMode = false;
  final Set<String> _revealedMaskIds = {};
  final Map<String, GlobalKey<SkyNotePageSurfaceState>> _pageSurfaceKeys = {};
  final Map<String, NativePencilKitController> _pencilKitControllers = {};

  NativePencilKitController _pencilKitControllerForPage(String pageId) =>
      _pencilKitControllers.putIfAbsent(pageId, NativePencilKitController.new);

  GlobalKey<SkyNotePageSurfaceState> _keyForPage(String pageId) =>
      _pageSurfaceKeys.putIfAbsent(
        pageId,
        () => GlobalKey<SkyNotePageSurfaceState>(),
      );

  void _flushAllPendingStrokes() {
    for (final key in _pageSurfaceKeys.values) {
      key.currentState?.flushPendingStrokes();
    }
  }

  Timer? _toastTimer;

  // Real-time pen anchor tracking
  Offset? _lastUserPenPos;
  DateTime? _lastUserPenEndedAt;

  NotePage get _activePage => _notebook.pages[_activePageIndex];

  Color get _effectiveColor => _activeTool == DrawingTool.highlighter
      ? _highlighterColor
      : _penColor;

  double get _effectiveOpacity => _activeTool == DrawingTool.highlighter
      ? _highlighterOpacity
      : _penOpacity;

  int get _totalPendingGhosts {
    var total = 0;
    for (final p in _notebook.pages) {
      total += p.ghostSuggestions
          .where((g) => g.status == GhostInkStatus.pending)
          .length;
    }
    return total;
  }

  @override
  void initState() {
    super.initState();
    _currentAudioMs = _notebook.totalRecordedMs;
  }

  @override
  void didUpdateWidget(covariant NoteEditorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _settings = widget.settings;
  }

  @override
  void dispose() {
    FastInkBridge.clearOverlay();
    FastInkBridge.syncToolState(
      enabled: false,
      hexColor: '#1E2430',
      strokeWidth: 4.2,
      toolName: 'fountainPen',
      topExclusionPx: 58,
      sideExclusionSide: 'left',
      sideExclusionPx: 66,
      stabilizer: 0.35,
      pressureSensitivity: 0.60,
      tiltShading: true,
      darkPaper: false,
    );
    _inlineAiPauseTimer?.cancel();
    _toastTimer?.cancel();
    _writingNotifier.dispose();
    _audioService.dispose();
    _singlePageTransform.dispose();
    _continuousScrollCtrl.dispose();
    _manualSpeechCtrl.dispose();
    super.dispose();
  }

  /// Syncs active pen physics settings to the Web low-latency overlay canvas (diff-guarded).
  void _syncWebFastInkOverlay(double pageDisplayScale) {
    final enabled = _activeTool.isPenLike &&
        _openFlyout == AtelierFlyoutKind.none &&
        !_rulerState.visible &&
        !_aiBoxState.visible;
    final darkPaper = _activePage.paperTheme?.isDarkPaper ?? _settings.darkTheme;
    final c = SmoothInkRenderer.adaptColorForPaper(
      _effectiveColor,
      darkPaper: darkPaper,
    );
    final hex =
        '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final feel = _settings.inkFeel;
    final scaledW = (_strokeWidth * pageDisplayScale).toStringAsFixed(2);
    final side = _settings.leftHandedToolbar ? 'right' : 'left';
    final sig =
        '$enabled|$hex|$scaledW|${_effectiveOpacity.toStringAsFixed(2)}|${_activeTool.name}|$side|${feel.stabilizer.toStringAsFixed(2)}|${feel.pressureSensitivity.toStringAsFixed(2)}|${feel.tiltShading}|$darkPaper|${_settings.stylusOnlyPalmRejection}|${_aiBoxState.visible}';
    if (_lastFastInkSig == sig) return;
    _lastFastInkSig = sig;
    FastInkBridge.syncToolState(
      enabled: enabled,
      hexColor: hex,
      strokeWidth: _strokeWidth * pageDisplayScale,
      opacity: _effectiveOpacity,
      toolName: _activeTool.name,
      topExclusionPx: 58.0,
      sideExclusionSide: side,
      sideExclusionPx: 66.0,
      stabilizer: feel.stabilizer,
      pressureSensitivity: feel.pressureSensitivity,
      tiltShading: feel.tiltShading,
      darkPaper: darkPaper,
      palmRejection: _settings.stylusOnlyPalmRejection,
    );
  }

  /// Opens pen feel and stabilizer settings dialog.
  Future<void> _openInkFeelTuningDialog() async {
    FastInkBridge.clearOverlay();
    var feel = _settings.inkFeel;
    final isDark = _settings.darkTheme;
    final fg = isDark ? Colors.white : const Color(0xFF141821);
    final muted = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF64748B);

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          void apply(InkFeelSettings next) {
            setDialogState(() => feel = next);
            final updated = _settings.copyWith(inkFeel: next);
            setState(() => _settings = updated);
            widget.onSettingsUpdated(updated);
          }

          return Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: AtelierSurface(
                darkTheme: isDark,
                borderRadius: 26,
                opacity: isDark ? 0.95 : 0.97,
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.tune_rounded,
                            color: SkyNoteColors.ghostIndigo,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '필기감 설정',
                              style: TextStyle(
                                color: fg,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.close_rounded,
                              color: muted,
                              size: 20,
                            ),
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _feelPresetChip('원본 필기 (보정 0%)', fg, () {
                            apply(
                              feel.copyWith(
                                stabilizer: 0.0,
                                shapeAutoSnap: false,
                                highlighterStraighten: false,
                              ),
                            );
                          }),
                          _feelPresetChip('만화 G-펜', fg, () {
                            setState(() {
                              _activeTool = DrawingTool.fountainPen;
                              _lastPenTool = DrawingTool.fountainPen;
                            });
                            apply(
                              feel.copyWith(
                                stabilizer: 0.25,
                                pressureSensitivity: 0.85,
                                tipTaper: true,
                              ),
                            );
                          }),
                          _feelPresetChip('붓펜', fg, () {
                            setState(() {
                              _activeTool = DrawingTool.brushPen;
                              _lastPenTool = DrawingTool.brushPen;
                            });
                            apply(
                              feel.copyWith(
                                stabilizer: 0.30,
                                pressureSensitivity: 0.92,
                                tipTaper: true,
                              ),
                            );
                          }),
                          _feelPresetChip('볼펜', fg, () {
                            setState(() {
                              _activeTool = DrawingTool.ballpointPen;
                              _lastPenTool = DrawingTool.ballpointPen;
                            });
                            apply(
                              feel.copyWith(
                                stabilizer: 0.0,
                                pressureSensitivity: 0.20,
                                tipTaper: true,
                              ),
                            );
                          }),
                          _feelPresetChip('2B 연필', fg, () {
                            setState(() {
                              _activeTool = DrawingTool.pencil;
                              _lastPenTool = DrawingTool.pencil;
                            });
                            apply(
                              feel.copyWith(
                                stabilizer: 0.0,
                                tiltShading: true,
                              ),
                            );
                          }),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _atelierSlider(
                        label:
                            '손떨림 보정 (${(feel.stabilizer * 100).round()}%)',
                        hint: '0%: 내 손 그대로 원본 필기 ↔ 높음: 곡선 부드럽게 보정',
                        value: feel.stabilizer,
                        fg: fg,
                        muted: muted,
                        onChanged: (v) => apply(feel.copyWith(stabilizer: v)),
                      ),
                      const SizedBox(height: 8),
                      _atelierSlider(
                        label:
                            '필압 감도 (${(feel.pressureSensitivity * 100).round()}%)',
                        hint: '낮음: 균일한 굵기 ↔ 높음: 풍부한 강약',
                        value: feel.pressureSensitivity,
                        fg: fg,
                        muted: muted,
                        onChanged: (v) =>
                            apply(feel.copyWith(pressureSensitivity: v)),
                      ),
                      const SizedBox(height: 8),
                      _atelierSwitch(
                        title: '도형 자동 보정 (길게 대면 스냅)',
                        subtitle: '꺼짐 권장: 필기 중 글씨가 직선·원으로 변형되지 않음',
                        value: feel.shapeAutoSnap,
                        fg: fg,
                        muted: muted,
                        onChanged: (v) =>
                            apply(feel.copyWith(shapeAutoSnap: v)),
                      ),
                      _atelierSwitch(
                        title: '두 손가락 탭 실행 취소',
                        subtitle: '꺼짐 권장: 손바닥 접촉으로 필기가 취소되는 현상 방지',
                        value: feel.twoFingerUndo,
                        fg: fg,
                        muted: muted,
                        onChanged: (v) =>
                            apply(feel.copyWith(twoFingerUndo: v)),
                      ),
                      _atelierSwitch(
                        title: '펜 끝 테이퍼',
                        subtitle: '획의 시작과 끝을 자연스럽게 가늘게 처리',
                        value: feel.tipTaper,
                        fg: fg,
                        muted: muted,
                        onChanged: (v) => apply(feel.copyWith(tipTaper: v)),
                      ),
                      _atelierSwitch(
                        title: '연필 기울기 음영',
                        subtitle: '펜을 눕히면 넓고 부드럽게 음영 표현',
                        value: feel.tiltShading,
                        fg: fg,
                        muted: muted,
                        onChanged: (v) => apply(feel.copyWith(tiltShading: v)),
                      ),
                      _atelierSwitch(
                        title: '형광펜 직선 보정',
                        subtitle: '문장 밑줄을 반듯하게 자동 정렬',
                        value: feel.highlighterStraighten,
                        fg: fg,
                        muted: muted,
                        onChanged: (v) =>
                            apply(feel.copyWith(highlighterStraighten: v)),
                      ),
                      _atelierSwitch(
                        title: '햅틱 피드백',
                        subtitle: '작업 완료 시 짧은 진동',
                        value: feel.hapticFeedback,
                        fg: fg,
                        muted: muted,
                        onChanged: (v) =>
                            apply(feel.copyWith(hapticFeedback: v)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _feelPresetChip(String label, Color fg, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: SkyNoteColors.ghostIndigo.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: SkyNoteColors.ghostIndigo.withValues(alpha: 0.38),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: fg,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _atelierSlider({
    required String label,
    required String hint,
    required double value,
    required Color fg,
    required Color muted,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: fg,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          hint,
          style: TextStyle(color: muted, fontSize: 10.5),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: SkyNoteColors.ghostIndigo,
            inactiveTrackColor: muted.withValues(alpha: 0.25),
            thumbColor: SkyNoteColors.ghostIndigo,
            trackHeight: 3,
          ),
          child: Slider(
            value: value.clamp(0.0, 1.0),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _atelierSwitch({
    required String title,
    required String subtitle,
    required bool value,
    required Color fg,
    required Color muted,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile.adaptive(
      dense: true,
      contentPadding: EdgeInsets.zero,
      activeTrackColor: SkyNoteColors.ghostIndigo,
      title: Text(
        title,
        style: TextStyle(
          color: fg,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: muted, fontSize: 10.5),
      ),
      value: value,
      onChanged: onChanged,
    );
  }

  /// Handles 2-finger pinch zoom (`0.85x..3.0x`) and 2/3-finger tap Undo/Redo.
  void _onCanvasMultiTouchDown(PointerDownEvent e) {
    if (e.kind != PointerDeviceKind.touch) return;
    if (_touchDownPos.isEmpty) {
      _touchDownTimeMs = DateTime.now().millisecondsSinceEpoch;
      _maxTouchesInGesture = 0;
    }
    _touchDownPos[e.pointer] = e.position;
    _touchCurPos[e.pointer] = e.position;
    if (_touchDownPos.length > _maxTouchesInGesture) {
      _maxTouchesInGesture = _touchDownPos.length;
    }
    if (_touchCurPos.length == 2) {
      final pts = _touchCurPos.values.toList();
      _pinchStartDist = (pts[0] - pts[1]).distance;
      _pinchStartZoom = _continuousZoom;
    }
  }

  void _onCanvasMultiTouchMove(PointerMoveEvent e) {
    if (e.kind != PointerDeviceKind.touch) return;
    if (!_touchCurPos.containsKey(e.pointer)) return;
    _touchCurPos[e.pointer] = e.position;

    if (_settings.continuousScroll &&
        _touchCurPos.length == 2 &&
        _pinchStartDist != null &&
        _pinchStartDist! > 24) {
      final pts = _touchCurPos.values.toList();
      final curDist = (pts[0] - pts[1]).distance;
      final ratio = curDist / _pinchStartDist!;
      if ((ratio - 1.0).abs() > 0.03) {
        final nextZoom = (_pinchStartZoom * ratio).clamp(0.85, 3.0);
        if ((nextZoom - _continuousZoom).abs() > 0.015) {
          setState(() => _continuousZoom = nextZoom);
        }
      }
    }
  }

  void _onCanvasMultiTouchEnd(PointerEvent e) {
    if (e.kind != PointerDeviceKind.touch) return;
    _touchCurPos.remove(e.pointer);
    if (_touchCurPos.length < 2) {
      _pinchStartDist = null;
    }
    if (_touchCurPos.isEmpty && _touchDownPos.isNotEmpty) {
      final elapsed = DateTime.now().millisecondsSinceEpoch - _touchDownTimeMs;
      var maxMove = 0.0;
      for (final entry in _touchDownPos.entries) {
        final endPos = entry.key == e.pointer ? e.position : entry.value;
        final d = (endPos - entry.value).distance;
        if (d > maxMove) maxMove = d;
      }
      final count = _maxTouchesInGesture;
      _touchDownPos.clear();
      _maxTouchesInGesture = 0;

      if (_settings.inkFeel.twoFingerUndo &&
          elapsed >= 25 &&
          elapsed <= 240 &&
          maxMove <= 18) {
        final recentPenMs = _lastUserPenEndedAt == null
            ? 9999
            : DateTime.now().difference(_lastUserPenEndedAt!).inMilliseconds;
        if (recentPenMs >= 700) {
          if (count == 2) {
            if (_settings.inkFeel.hapticFeedback) HapticFeedback.lightImpact();
            _undo();
            _showToast('↶ 두 손가락 실행 취소');
          } else if (count == 3) {
            if (_settings.inkFeel.hapticFeedback) HapticFeedback.lightImpact();
            _redo();
            _showToast('↷ 세 손가락 다시 실행');
          }
        }
      }
    }
  }

  /// Computes a collision-free inline Ghost Ink position right beside the user's stroke,
  /// respecting right-side engineering diagrams (`tv_dome`, `dehumidifier_cv`) so AI never
  /// overlaps charts or gets clipped off the right edge!
  Offset _safeInlinePlacementNextTo(Rect b, SlideContent? slide) {
    final hasRightDiagram = slide?.diagramHint == 'tv_dome' ||
        slide?.diagramHint == 'dehumidifier_cv';
    final maxRightStart = hasRightDiagram ? 310.0 : 660.0;
    final rightX = b.right + 14.0;
    if (rightX <= maxRightStart) {
      return Offset(
        rightX.clamp(54.0, maxRightStart),
        (b.top - 4.0).clamp(64.0, 565.0),
      );
    }
    return Offset(
      b.left.clamp(54.0, hasRightDiagram ? 260.0 : 520.0),
      (b.bottom + 12.0).clamp(80.0, 575.0),
    );
  }

  /// Schedules a Cursor-Tab translucent inline Ghost Ink right beside the user's
  /// most recent handwriting when `✨ AI ON` is active and the user pauses 0.95s!
  void _scheduleInlineNextToHandwritingAi(int pageIdx) {
    _inlineAiPauseTimer?.cancel();
    if (!_aiCopilotActive || _lastStrokeBounds == null) return;
    final b = _lastStrokeBounds!;
    // Ignore tiny accidental tap dots (width < 18 && height < 18)
    if (b.width < 18.0 && b.height < 18.0) return;

    _inlineAiPauseTimer = Timer(const Duration(milliseconds: 950), () async {
      if (!mounted || !_aiCopilotActive || _lastStrokeBounds == null) return;
      final page = _notebook.pages[pageIdx];
      final bounds = _lastStrokeBounds!;
      if (bounds.width < 18.0 && bounds.height < 18.0) return;

      final slide = page.slideContent;
      final pos = _safeInlinePlacementNextTo(bounds, slide);

      // Avoid stacking duplicate inline ghosts right next to the same stroke
      final alreadyNear = page.ghostSuggestions.any(
        (g) =>
            g.status == GhostInkStatus.pending &&
            (Offset(g.x, g.y) - pos).distance < 70,
      );
      if (alreadyNear) return;

      final openSlot = slide?.blankSlots.firstWhere(
        (s) =>
            !page.textAnnotations.any((t) => t.targetSlotId == s.id) &&
            !page.ghostSuggestions.any(
              (g) => g.status == GhostInkStatus.pending && g.targetSlotId == s.id,
            ),
        orElse: () => const SlideBlankSlot(
          id: '',
          label: '',
          kind: BlankSlotKind.equationGap,
          x: 0,
          y: 0,
          width: 0,
          height: 0,
          expectedHandwriting: '',
        ),
      );

      // First try live 전남대 타임리 AI Vision inline continuation on the cropped recent handwriting!
      final recentStrokes =
          InkCropRenderer.selectRecentCluster(page.strokes, bounds);
      String? timelyGhostText;
      String? timelyRationale;
      bool timelyExam = false;
      if (recentStrokes.isNotEmpty) {
        final timelyRes = await TimelyAiService.evaluateInlineCopilot(
          page: page,
          transcriptChunk: '',
          userPaused: true,
          matchedSlotLabel: (openSlot != null && openSlot.id.isNotEmpty)
              ? openSlot.label
              : null,
          recentStrokes: recentStrokes,
          settings: _settings,
        );
        if (!mounted || !_aiCopilotActive) return;
        if (timelyRes != null &&
            timelyRes.decision != 'WAIT' &&
            timelyRes.ghostText.isNotEmpty) {
          timelyGhostText = timelyRes.ghostText;
          timelyRationale = '${timelyRes.rationale} · Timely AI (${timelyRes.model})';
          timelyExam = timelyRes.isExamCritical;
        }
      }

      final suggestionText = timelyGhostText ??
          ((openSlot != null && openSlot.id.isNotEmpty)
              ? openSlot.expectedHandwriting
              : _contextualInlineHintForSlide(slide));

      // Deduplicate identical suggestion text already pending on this page
      final duplicateText = page.ghostSuggestions.any(
        (g) =>
            g.status == GhostInkStatus.pending &&
            g.text.split('\n').first.trim() ==
                suggestionText.split('\n').first.trim(),
      );
      if (duplicateText) return;

      final ghost = GhostInkSuggestion(
        id: _uuid.v4(),
        decisionType: CopilotDecisionType.completeAtCursor,
        text: suggestionText,
        rationale: timelyRationale ?? '내 필기 멈춤 감지 → 바로 옆 반투명 인라인 자동 이어쓰기',
        x: pos.dx,
        y: pos.dy,
        targetSlotId: (openSlot != null && openSlot.id.isNotEmpty)
            ? openSlot.id
            : null,
        audioTimestampMs: _currentAudioMs == 0 ? 48000 : _currentAudioMs,
        confidence: timelyGhostText != null ? 0.96 : 0.94,
        status: GhostInkStatus.pending,
        isExamCritical: timelyExam,
        handwritingStyleId: _settings.selectedHandwritingId,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );

      _commitPageMutation(
        pageIdx,
        page.copyWith(ghostSuggestions: [...page.ghostSuggestions, ghost]),
        recordUndo: false,
      );
      setState(() {
        _latestAiCaption = '내 필기 옆에 반투명 AI 보충을 띄웠습니다 (탭 확정 · 덧쓰면 자동 숨김)';
      });
    });
  }

  String _contextualInlineHintForSlide(SlideContent? slide) {
    final title = (slide?.title ?? '').toLowerCase();
    if (title.contains('dalton') || title.contains('relative')) {
      return '→ φ = p_v / p_g(T)  (포화 시 φ = 100%)';
    }
    if (title.contains('properties') || title.contains('빈칸')) {
      return '→ ṁ_a 일정, 기준: per kg of dry air';
    }
    if (title.contains('humidity') || title.contains('ω')) {
      return '→ ω = 0.622 · p_v / (p - p_v)';
    }
    if (title.contains('psychrometric')) {
      return '→ T_wb 일정선 ≈ 혼합물 엔탈피 h 일정선';
    }
    if (title.contains('gradient') || title.contains('경사')) {
      return '→ θ_{t+1} = θ_t − α · ∇J(θ_t)';
    }
    return '→ 핵심 공식/정의 보충 (탭하여 확정)';
  }

  Future<void> _openQuickSpeechInputDialog() async {
    _manualSpeechCtrl.clear();
    final txt = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('교수님 발언 빠른 입력 (AI 인라인)'),
        content: SingleChildScrollView(
          child: TextField(
            controller: _manualSpeechCtrl,
            autofocus: false,
            decoration: const InputDecoration(
              hintText: '예: 이상기체 가정, 기말 필수 공식 ω = 0.622...',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('취소'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SkyNoteColors.ghostIndigo,
            ),
            onPressed: () =>
                Navigator.of(ctx).pop(_manualSpeechCtrl.text.trim()),
            child: const Text('반투명 표시'),
          ),
        ],
      ),
    );
    if (txt != null && txt.isNotEmpty && mounted) {
      await _processLiveTranscriptChunk(txt);
    }
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastMessage = msg);
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _toastMessage == msg) {
        setState(() => _toastMessage = null);
      }
    });
  }

  void _commitPageMutation(
    int pageIndex,
    NotePage updatedPage, {
    bool recordUndo = true,
  }) {
    if (recordUndo) {
      _undoStack.add(List<NotePage>.from(_notebook.pages));
      if (_undoStack.length > 40) _undoStack.removeAt(0);
      _redoStack.clear();
    }
    final pages = List<NotePage>.from(_notebook.pages);
    pages[pageIndex] = updatedPage;
    setState(() {
      _activePageIndex = pageIndex;
      _notebook = _notebook.copyWith(
        pages: pages,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    });
    widget.onNotebookUpdated(_notebook);
  }

  void _handleCommittedStrokesBatch(int pageIdx, List<InkStroke> batch) {
    if (batch.isEmpty || pageIdx < 0 || pageIdx >= _notebook.pages.length) {
      return;
    }
    final currentPage = _notebook.pages[pageIdx];
    _commitPageMutation(
      pageIdx,
      currentPage.copyWith(strokes: [...currentPage.strokes, ...batch]),
    );

    // Run passive handwriting adaptation once per pause batch (instead of every single Jamo!)
    var cal = _settings.calibration;
    var anySyncIncreased = false;
    for (final stroke in batch) {
      final learned = HandwritingLearningService.observeLiveStroke(
        stroke: stroke,
        current: cal,
      );
      cal = learned.updatedCalibration;
      if (learned.syncIncreased) anySyncIncreased = true;
    }
    if (cal != _settings.calibration) {
      final nextSettings = _settings.copyWith(calibration: cal);
      _settings = nextSettings;
      widget.onSettingsUpdated(nextSettings);
      if (anySyncIncreased) {
        _showToast(
          '내 필기체 자동 진화! 싱크로율 ${cal.syncPercent}% (누적 ${cal.harvestedStrokeCount}획)',
        );
      }
    }
  }

  Future<void> _undo() async {
    if (NativePencilKitCanvas.isSupportedOnCurrentPlatform) {
      final pk = _pencilKitControllers[_activePage.id];
      if (pk != null && pk.canUndo) {
        final ok = await pk.undo();
        if (ok) {
          if (mounted) setState(() {});
          return;
        }
      }
    }
    _flushAllPendingStrokes();
    if (_undoStack.isEmpty) return;
    _redoStack.add(List<NotePage>.from(_notebook.pages));
    final prev = _undoStack.removeLast();
    setState(() {
      _notebook = _notebook.copyWith(
        pages: prev,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      if (_activePageIndex >= prev.length) _activePageIndex = prev.length - 1;
    });
    widget.onNotebookUpdated(_notebook);
  }

  Future<void> _redo() async {
    if (NativePencilKitCanvas.isSupportedOnCurrentPlatform) {
      final pk = _pencilKitControllers[_activePage.id];
      if (pk != null && pk.canRedo) {
        final ok = await pk.redo();
        if (ok) {
          if (mounted) setState(() {});
          return;
        }
      }
    }
    if (_redoStack.isEmpty) return;
    _undoStack.add(List<NotePage>.from(_notebook.pages));
    final next = _redoStack.removeLast();
    setState(() {
      _notebook = _notebook.copyWith(
        pages: next,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    });
    widget.onNotebookUpdated(_notebook);
  }

  Future<bool> _ensureAiConsent() async {
    if (_settings.aiThirdPartyOptIn) return true;
    final consent = await showAiDataConsentModal(
      context,
      providerName: _settings.aiProviderName,
    );
    if (!mounted) return false;
    if (consent == true) {
      final updated = _settings.copyWith(
        aiThirdPartyOptIn: true,
        aiOptInTimestampMs: DateTime.now().millisecondsSinceEpoch,
      );
      setState(() => _settings = updated);
      widget.onSettingsUpdated(updated);
      return true;
    }
    _showToast('AI 전송 미동의: 100% 오프라인 필기 전용 모드로 유지됩니다.');
    return false;
  }

  Future<void> _toggleLiveSession() async {
    if (_isRecording) {
      await _stopLiveSession();
      return;
    }

    // 1. Korean Law Recording Compliance Gate
    if (!_settings.lectureRecordingLegalAck) {
      final ack = await showLectureRecordingLegalModal(context);
      if (ack != true || !mounted) return;
      final next = _settings.copyWith(lectureRecordingLegalAck: true);
      setState(() => _settings = next);
      widget.onSettingsUpdated(next);
    }

    // 2. Apple 5.1.2(i) AI Consent Gate (fallback to offline local recording if declined)
    var enableAi = await _ensureAiConsent();
    if (!mounted) return;

    // 3. Fair Usage Quota Check (active only when paid subscriptions are enabled)
    if (PadnoConfig.enablePaidSubscriptions &&
        enableAi &&
        !_settings.hasRemainingAiQuota) {
      enableAi = false;
      _showToast('월간 AI 사용 한도에 도달했습니다. 오프라인 녹음은 계속 가능합니다.');
    }

    setState(() {
      _isRecording = true;
      _aiCopilotActive = enableAi;
      _latestAiCaption = enableAi
          ? '실시간 AI 듣는 중 · 필기 후 잠시 멈추면 옆에 반투명 표시'
          : null;
    });
    if (enableAi) {
      _showToast('✨ AI ON — 필기 옆에 반투명으로 자동 보충됩니다 (탭 확정 · 덧쓰면 자동 숨김)');
    }

    await _audioService.startSession(
      initialElapsedMs: _currentAudioMs,
      onTick: (ms) {
        if (mounted) setState(() => _currentAudioMs = ms);
      },
      onSpeechChunk: (chunk) {
        if (_aiCopilotActive) {
          _processLiveTranscriptChunk(chunk);
        } else {
          _recordOfflineTranscriptOnly(chunk);
        }
      },
    );
  }

  Future<void> _stopLiveSession() async {
    _inlineAiPauseTimer?.cancel();
    await _audioService.stopSession();
    final updated = _notebook.copyWith(
      totalRecordedMs: _currentAudioMs,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    setState(() {
      _isRecording = false;
      _aiCopilotActive = false;
      _latestAiCaption = null;
      _notebook = updated;
    });
    widget.onNotebookUpdated(updated);
  }

  void _recordOfflineTranscriptOnly(String chunk) {
    final seg = TranscriptSegment(
      id: _uuid.v4(),
      timestampMs: _currentAudioMs,
      text: chunk,
      pageIndex: _activePageIndex,
      decisionType: CopilotDecisionType.wait,
      decisionSummary: '오프라인 로컬 기록 (AI 미전송)',
    );
    final updated = _notebook.copyWith(
      transcripts: [seg, ..._notebook.transcripts],
      totalRecordedMs: _currentAudioMs,
    );
    setState(() => _notebook = updated);
    widget.onNotebookUpdated(updated);
  }

  Future<void> _processLiveTranscriptChunk(
    String chunk, {
    int? targetPageIdx,
    SimulatedLectureCue? demoCue,
  }) async {
    if (chunk.trim().isEmpty) return;
    final allowed = await _ensureAiConsent();
    if (!mounted) return;
    if (!allowed) {
      _recordOfflineTranscriptOnly(chunk);
      return;
    }

    final pIdx = targetPageIdx ?? _activePageIndex;
    final page = _notebook.pages[pIdx];
    final pausedRecently = _lastUserPenEndedAt != null &&
        DateTime.now().difference(_lastUserPenEndedAt!).inSeconds <= 15;

    setState(() => _copilotThinking = true);
    final result = await _copilotEngine.evaluateLiveChunk(
      page: page,
      pageIndex: pIdx,
      transcriptChunk: chunk,
      lastUserPenPos: _lastUserPenPos,
      userRecentlyPausedAfterWriting: pausedRecently,
      handwritingStyleId: _settings.selectedHandwritingId,
      audioTimestampMs: _currentAudioMs == 0 ? 15000 : _currentAudioMs,
      geminiApiKey: _settings.geminiApiKey,
      settings: _settings,
      recentStrokes:
          InkCropRenderer.selectRecentCluster(page.strokes, _lastStrokeBounds),
      demoCue: demoCue,
    );
    if (!mounted) return;

    GhostInkSuggestion? placedSuggestion = result.suggestion;
    // Deduplicate identical pending suggestion on same page & avoid overlapping right-side diagrams!
    if (placedSuggestion != null) {
      final firstLine = placedSuggestion.text.split('\n').first.trim();
      final isDup = page.ghostSuggestions.any(
        (g) =>
            g.status == GhostInkStatus.pending &&
            g.text.split('\n').first.trim() == firstLine,
      );
      if (isDup) {
        placedSuggestion = null;
      } else if (!placedSuggestion.isInlineSlotSnap &&
          _lastStrokeBounds != null &&
          (_lastStrokeBounds!.width >= 18 || _lastStrokeBounds!.height >= 18)) {
        final safe = _safeInlinePlacementNextTo(
          _lastStrokeBounds!,
          page.slideContent,
        );
        placedSuggestion = placedSuggestion.copyWith(x: safe.dx, y: safe.dy);
      }
    }

    final updatedPage = placedSuggestion != null
        ? page.copyWith(
            ghostSuggestions: [...page.ghostSuggestions, placedSuggestion],
          )
        : page;

    final pages = List<NotePage>.from(_notebook.pages);
    pages[pIdx] = updatedPage;

    final updatedNotebook = _notebook.copyWith(
      pages: pages,
      transcripts: [result.transcriptSegment, ..._notebook.transcripts],
      totalRecordedMs: _currentAudioMs,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    setState(() {
      _copilotThinking = false;
      _latestAiCaption = '"$chunk"';
      _notebook = updatedNotebook;
      if (result.boardPromptMessage != null) {
        _pendingBoardBanner = result.boardPromptMessage;
      }
    });
    widget.onNotebookUpdated(updatedNotebook);

    if (_settings.usedAiMinutesThisMonth <
        _settings.plan.monthlyAiMinutesCap) {
      final next = _settings.copyWith(
        usedAiMinutesThisMonth: _settings.usedAiMinutesThisMonth + 1,
      );
      setState(() => _settings = next);
      widget.onSettingsUpdated(next);
    }
  }

  /// Directly fills a tapped lecture blank slot using Ghost Ink (after AI consent check).
  Future<void> _handleBlankSlotTapped(int pageIdx, SlideBlankSlot slot) async {
    final allowed = await _ensureAiConsent();
    if (!allowed || !mounted) return;

    final page = _notebook.pages[pageIdx];
    final ghost = GhostInkSuggestion(
      id: _uuid.v4(),
      decisionType: CopilotDecisionType.fillBlank,
      text: slot.expectedHandwriting,
      rationale: '강의안 [${slot.label}] 빈칸 슬롯 감지 → 인라인 Ghost Ink 채우기',
      x: slot.x,
      y: slot.y,
      targetSlotId: slot.id,
      audioTimestampMs: _currentAudioMs == 0 ? 30000 : _currentAudioMs,
      confidence: 0.97,
      status: GhostInkStatus.pending,
      isExamCritical: slot.kind == BlankSlotKind.workedExample,
      handwritingStyleId: _settings.selectedHandwritingId,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    _commitPageMutation(
      pageIdx,
      page.copyWith(ghostSuggestions: [...page.ghostSuggestions, ghost]),
    );
    _showToast('[${slot.label}] 빈칸에 AI 보충을 채웠습니다. 탭하여 확정하세요.');
  }

  void _acceptGhost(int pageIdx, GhostInkSuggestion ghost) {
    final page = _notebook.pages[pageIdx];
    // Auto-associate overlapping SlideBlankSlot so empty placeholder guide hides cleanly
    String? resolvedSlotId = ghost.targetSlotId;
    if (resolvedSlotId == null && page.slideContent != null) {
      final gRect = Rect.fromLTWH(ghost.x, ghost.y, 260, 54);
      for (final slot in page.slideContent!.blankSlots) {
        final sRect = Rect.fromLTWH(slot.x, slot.y, slot.width, slot.height);
        if (sRect.overlaps(gRect)) {
          resolvedSlotId = slot.id;
          break;
        }
      }
    }
    final acceptedText = TextAnnotation(
      id: _uuid.v4(),
      x: ghost.x,
      y: ghost.y,
      text: ghost.text,
      colorValue: ghost.isExamCritical
          ? const Color(0xFFB45309).toARGB32()
          : const Color(0xFF1D4ED8).toARGB32(),
      fontSize: 16.5,
      handwritingStyleId: _settings.selectedHandwritingId,
      audioTimestampMs: ghost.audioTimestampMs,
      isFromAi: true,
      isExamCritical: ghost.isExamCritical,
      anchorX: ghost.anchorX,
      anchorY: ghost.anchorY,
      targetSlotId: resolvedSlotId,
    );

    final updatedGhosts = page.ghostSuggestions
        .map((g) => g.id == ghost.id
            ? g.copyWith(status: GhostInkStatus.accepted)
            : g)
        .toList();

    _commitPageMutation(
      pageIdx,
      page.copyWith(
        ghostSuggestions: updatedGhosts,
        textAnnotations: [...page.textAnnotations, acceptedText],
      ),
    );
    if (_settings.inkFeel.hapticFeedback) {
      HapticFeedback.selectionClick();
    }
  }

  void _pushUndoSnapshot() {
    _undoStack.add(List<NotePage>.from(_notebook.pages));
    if (_undoStack.length > 40) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _acceptAllPendingGhosts() {
    _pushUndoSnapshot();
    final updatedPages = _notebook.pages.map((page) {
      final pending = page.ghostSuggestions
          .where((g) => g.status == GhostInkStatus.pending)
          .toList();
      if (pending.isEmpty) return page;
      final added = pending
          .map(
            (g) => TextAnnotation(
              id: _uuid.v4(),
              x: g.x,
              y: g.y,
              text: g.text,
              colorValue: g.isExamCritical
                  ? const Color(0xFFB45309).toARGB32()
                  : const Color(0xFF1D4ED8).toARGB32(),
              fontSize: 16.5,
              handwritingStyleId: _settings.selectedHandwritingId,
              audioTimestampMs: g.audioTimestampMs,
              isFromAi: true,
              isExamCritical: g.isExamCritical,
              anchorX: g.anchorX,
              anchorY: g.anchorY,
              targetSlotId: g.targetSlotId,
            ),
          )
          .toList();
      final nextGhosts = page.ghostSuggestions
          .map((g) => g.status == GhostInkStatus.pending
              ? g.copyWith(status: GhostInkStatus.accepted)
              : g)
          .toList();
      return page.copyWith(
        ghostSuggestions: nextGhosts,
        textAnnotations: [...page.textAnnotations, ...added],
      );
    }).toList();

    setState(() {
      _notebook = _notebook.copyWith(
        pages: updatedPages,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    });
    widget.onNotebookUpdated(_notebook);
    _showToast('모든 대기 Ghost Ink를 내 필기로 확정했습니다.');
  }

  void _dismissGhost(int pageIdx, GhostInkSuggestion ghost) {
    final page = _notebook.pages[pageIdx];
    final updated = page.ghostSuggestions
        .map((g) => g.id == ghost.id
            ? g.copyWith(status: GhostInkStatus.dismissed)
            : g)
        .toList();
    _commitPageMutation(pageIdx, page.copyWith(ghostSuggestions: updated));
  }

  Future<void> _reportGhost(int pageIdx, GhostInkSuggestion ghost) async {
    final reason = await showReportAiContentDialog(
      context,
      excerpt: ghost.text,
    );
    if (reason == null || !mounted) return;
    final page = _notebook.pages[pageIdx];
    final updated = page.ghostSuggestions
        .map((g) => g.id == ghost.id
            ? g.copyWith(status: GhostInkStatus.reported)
            : g)
        .toList();
    _commitPageMutation(pageIdx, page.copyWith(ghostSuggestions: updated));
    final nextSettings = _settings.copyWith(
      reportedAiIds: [..._settings.reportedAiIds, '${ghost.id}:$reason'],
    );
    setState(() => _settings = nextSettings);
    widget.onSettingsUpdated(nextSettings);
    _showToast('AI 필기를 신고하고 즉시 숨겼습니다 ($reason).');
  }

  Future<void> _captureBoardSnapshot() async {
    String? imgBase64;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 900,
        imageQuality: 78,
      );
      if (picked != null) {
        imgBase64 = base64Encode(await picked.readAsBytes());
      }
    } catch (_) {}

    if (!mounted || imgBase64 == null) return;
    final snap = BoardSnapshot(
      id: _uuid.v4(),
      x: 620,
      y: 420,
      width: 320,
      height: 155,
      caption: '판서 이미지 메모',
      extractedFormula: '',
      imageBase64: imgBase64,
      audioTimestampMs: _currentAudioMs,
    );

    _commitPageMutation(
      _activePageIndex,
      _activePage.copyWith(
        boardSnapshots: [..._activePage.boardSnapshots, snap],
      ),
    );
    setState(() => _pendingBoardBanner = null);
    _showToast('판서 이미지를 현재 페이지에 삽입했습니다.');
  }

  Future<void> _importPdfIntoCurrentNotebook() async {
    if (_importingPdf) return;
    _flushAllPendingStrokes();
    FastInkBridge.clearOverlay();
    setState(() => _importingPdf = true);
    _showToast('PDF 강의안을 선택해 주세요...');
    try {
      final imported = await _pdfService.importPdfAsPages(
        backendUrl: _settings.parserBackendUrl,
        onPageProgress: (n) {
          if (mounted) _showToast('PDF 강의안 변환 중... ($n페이지 완료)');
        },
      );
      if (!mounted) return;
      if (imported == null || imported.pages.isEmpty) {
        setState(() => _importingPdf = false);
        return;
      }
      _pushUndoSnapshot();
      final startIdx = _notebook.pages.length;
      final reindexed = [
        for (var i = 0; i < imported.pages.length; i++)
          imported.pages[i].copyWith(index: startIdx + i),
      ];
      final updated = _notebook.copyWith(
        pages: [..._notebook.pages, ...reindexed],
        hasImportedPdf: true,
        pdfFileName: imported.fileName,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      setState(() {
        _notebook = updated;
        _activePageIndex = startIdx;
      });
      widget.onNotebookUpdated(updated);
      _jumpToPage(startIdx);
      _showToast(
        '${imported.fileName} (${reindexed.length}페이지)을 현재 노트에 추가했습니다.',
      );
    } catch (_) {
      if (mounted) {
        _showToast('PDF 파일을 불러오지 못했습니다. 암호 없는 표준 PDF인지 확인해 주세요.');
      }
    } finally {
      if (mounted) setState(() => _importingPdf = false);
      _armModalInkGuard();
    }
  }

  void _appendExtraPage(PaperTemplate template) {
    final newPage = NotePage(
      id: _uuid.v4(),
      index: _notebook.pages.length,
      template: template,
      cornellMarginEnabled: false,
    );
    final updated = _notebook.copyWith(
      pages: [..._notebook.pages, newPage],
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    setState(() {
      _notebook = updated;
      _activePageIndex = updated.pages.length - 1;
    });
    widget.onNotebookUpdated(updated);
    _showToast('${template.label} 페이지를 추가했습니다.');
  }

  void _openContentManagerSheet() {
    final isDark = _settings.darkTheme;
    final bg = isDark ? const Color(0xFF161B26) : const Color(0xFFFAF9F6);
    final fg = isDark ? Colors.white : const Color(0xFF141821);
    final muted = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF64748B);
    final cardBg = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFFFFFFF);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        builder: (_, ctrl) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '페이지 관리 · ${_notebook.pages.length}p',
                    style: TextStyle(
                      color: fg,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _importPdfIntoCurrentNotebook();
                    },
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                    label: const Text('PDF 추가'),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _appendExtraPage(PaperTemplate.mangaManuscript);
                    },
                    icon: const Icon(Icons.auto_stories_outlined, size: 15),
                    label: const Text('만화지'),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _appendExtraPage(PaperTemplate.grid);
                    },
                    icon: const Icon(Icons.grid_on_rounded, size: 15),
                    label: const Text('모눈 추가'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: SkyNoteColors.ghostIndigo,
                    ),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _appendExtraPage(PaperTemplate.blank);
                    },
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('백지 추가'),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: muted),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: GridView.builder(
                  controller: ctrl,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.32,
                  ),
                  itemCount: _notebook.pages.length,
                  itemBuilder: (_, idx) {
                    final p = _notebook.pages[idx];
                    final selected = idx == _activePageIndex;
                    final slots = p.slideContent?.blankSlots.length ?? 0;
                    final ghosts = p.ghostSuggestions
                        .where((g) => g.status == GhostInkStatus.pending)
                        .length;
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        setState(() => _activePageIndex = idx);
                        Navigator.of(ctx).pop();
                        if (_settings.continuousScroll &&
                            _continuousScrollCtrl.hasClients) {
                          _continuousScrollCtrl.animateTo(
                            idx * 680.0,
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOut,
                          );
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: selected
                                ? SkyNoteColors.ghostIndigo
                                : muted.withValues(alpha: 0.22),
                            width: selected ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'p.${p.slideContent?.slideNumber ?? (idx + 1)}',
                                  style: const TextStyle(
                                    color: SkyNoteColors.ghostIndigo,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                                const Spacer(),
                                if (ghosts > 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: SkyNoteColors.examAmber,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'AI $ghosts',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              p.slideContent?.title ?? p.template.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: fg,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '빈칸 $slots · 필기 ${p.strokes.length}획',
                              style: TextStyle(color: muted, fontSize: 10.5),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _exportPdf() async {
    try {
      await _pdfService.exportAndSharePdf(_notebook);
    } catch (_) {
      _showToast('PDF 내보내기 중 문제가 발생했습니다. 잠시 후 다시 시도해 주세요.');
    }
  }

  void _openHandwritingPicker() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HandwritingCalibrationScreen(
          selectedPresetId: _settings.selectedHandwritingId,
          calibration: _settings.calibration,
          onSaved: (presetId, cal) {
            final updated = _settings.copyWith(
              selectedHandwritingId: presetId,
              calibration: cal,
            );
            setState(() => _settings = updated);
            widget.onSettingsUpdated(updated);
          },
        ),
      ),
    );
  }

  int get _totalMaskableItems {
    var count = 0;
    for (final p in _notebook.pages) {
      count += p.textAnnotations
          .where((a) => a.isFromAi || a.isExamCritical || a.targetSlotId != null)
          .length;
    }
    return count;
  }

  void _toggleExamMaskingMode() {
    if (!_examMaskingMode && _totalMaskableItems == 0 && _totalPendingGhosts > 0) {
      _acceptAllPendingGhosts();
    }
    setState(() {
      _examMaskingMode = !_examMaskingMode;
      if (_examMaskingMode) _revealedMaskIds.clear();
    });
    _showToast(
      _examMaskingMode
          ? '시험 빈칸 암기 모드 ON · 가림막을 탭해 정답을 확인하거나 SymPy 수식 채점을 해보세요!'
          : '시험 빈칸 암기 모드를 종료했습니다.',
    );
  }

  Future<void> _openSymPyGradeDialog(TextAnnotation target) async {
    final ctrl = TextEditingController();
    final studentInput = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.functions_rounded, color: SkyNoteColors.ghostIndigo),
            SizedBox(width: 8),
            Text('수식 자동 채점'),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '기억나는 공식이나 수식을 입력하면 정답 식과 수학적으로 같은지 확인합니다.',
                style: TextStyle(fontSize: 12.5, height: 1.45),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: false,
                decoration: const InputDecoration(
                  labelText: '내 풀이 수식 입력',
                  hintText: '예: p = p_a + p_v  또는  0.622 * p_v / (p - p_v)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('취소'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SkyNoteColors.ghostIndigo,
            ),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('채점하기'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (studentInput == null || studentInput.isEmpty || !mounted) return;

    // Extract canonical formula line (remove Korean trailing notes in parentheses)
    final canonical = target.text
        .split('\n')
        .first
        .replaceAll(RegExp(r'\([^()가-힣]*[가-힣]+[^()]*\)'), '')
        .replaceAll(RegExp(r'[★※].*?!'), '')
        .trim();

    final res = await _slotAnalyzer.gradeMathFormula(
      studentInput: studentInput,
      expectedFormula: canonical,
      backendUrl: _settings.parserBackendUrl,
    );
    if (!mounted) return;

    if (res.isEquivalent) {
      setState(() => _revealedMaskIds.add(target.id));
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              res.isEquivalent
                  ? Icons.check_circle_rounded
                  : Icons.cancel_rounded,
              color: res.isEquivalent
                  ? SkyNoteColors.successEmerald
                  : SkyNoteColors.recordingRed,
            ),
            const SizedBox(width: 8),
            Text(res.isEquivalent ? '정답입니다! (수학적 동치)' : '다시 확인해 보세요'),
          ],
        ),
        content: Text(
          '${res.reason}\n\n• 내 답안: $studentInput\n• 기준 정답: $canonical',
          style: const TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: [
          if (!res.isEquivalent)
            TextButton(
              onPressed: () {
                setState(() => _revealedMaskIds.add(target.id));
                Navigator.of(ctx).pop();
              },
              child: const Text('정답 펼치기'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('확인'),
          ),
        ],
      ),
    );
  }

  Future<void> _openCustomColorStudio() async {
    FastInkBridge.clearOverlay();
    await showCustomColorStudioDialog(
      context: context,
      initialColor: _effectiveColor,
      initialOpacity: _effectiveOpacity,
      savedCustomColors: _settings.customColors,
      darkTheme: _settings.darkTheme,
      onApply: (color, opacity, pinToPalette) {
        setState(() {
          if (_activeTool == DrawingTool.highlighter) {
            _highlighterColor = color;
            _highlighterOpacity = opacity;
          } else {
            _penColor = color;
            _penOpacity = opacity;
          }
        });
        if (pinToPalette) {
          final argb = color.toARGB32();
          final nextCustom = [
            argb,
            ..._settings.customColors.where((c) => c != argb),
          ].take(12).toList();
          final updated = _settings.copyWith(customColors: nextCustom);
          setState(() => _settings = updated);
          widget.onSettingsUpdated(updated);
        }
        _showToast('커스텀 잉크 적용 (불투명도 ${(opacity * 100).round()}%)');
      },
    );
    _armModalInkGuard();
  }

  Future<void> _openPhotoInsertStudio() async {
    FastInkBridge.clearOverlay();
    await showPhotoInsertStudioDialog(
      context: context,
      darkTheme: _settings.darkTheme,
      onPhotoSelected: (b64, label, aspect) {
        const defaultW = 280.0;
        final defaultH = (defaultW / aspect.clamp(0.45, 2.2)).clamp(120.0, 340.0);
        final item = CanvasImageItem(
          id: _uuid.v4(),
          x: 560,
          y: 150,
          width: defaultW,
          height: defaultH,
          imageBase64: b64,
          label: label,
          opacity: 1.0,
        );
        _commitPageMutation(
          _activePageIndex,
          _activePage.copyWith(images: [..._activePage.images, item]),
        );
        _showToast('사진 삽입 완료 · 상단 바에서 이동/투명도/회전, 우하단 핸들로 크기 조절');
      },
    );
    _armModalInkGuard();
  }

  Future<void> _openPaperThemeStudio() async {
    FastInkBridge.clearOverlay();
    await showPaperThemeStudioDialog(
      context: context,
      currentPattern: _activePage.template,
      currentTheme: _activePage.paperTheme,
      customThemes: _settings.customPaperThemes,
      settings: _settings,
      darkTheme: _settings.darkTheme,
      onApplyTheme: (
        theme,
        pattern, {
        required bool applyToAllPages,
        required bool isNewlyGenerated,
      }) {
        final effectiveTheme = PaperThemeConfig(
          id: theme.id,
          name: theme.name,
          subtitle: theme.subtitle,
          paperColorValue: theme.paperColorValue,
          lineColorValue: theme.lineColorValue,
          accentColorValue: theme.accentColorValue,
          recommendedInkColorValue: theme.recommendedInkColorValue,
          defaultPattern: pattern,
          grainIntensity: theme.grainIntensity,
          isDarkPaper: theme.isDarkPaper,
          isAiGenerated: theme.isAiGenerated,
          aiPrompt: theme.aiPrompt,
        );

        if (isNewlyGenerated) {
          final nextThemes = [
            effectiveTheme,
            ..._settings.customPaperThemes.where((t) => t.id != effectiveTheme.id),
          ].take(12).toList();
          final nextSettings = _settings.copyWith(customPaperThemes: nextThemes);
          setState(() => _settings = nextSettings);
          widget.onSettingsUpdated(nextSettings);
        }

        if (applyToAllPages) {
          _pushUndoSnapshot();
          final pages = _notebook.pages.map((p) {
            return p.copyWith(
              template: p.slideContent != null ? p.template : pattern,
              paperTheme: effectiveTheme,
            );
          }).toList();
          setState(() {
            _notebook = _notebook.copyWith(
              pages: pages,
              updatedAtMs: DateTime.now().millisecondsSinceEpoch,
            );
          });
          widget.onNotebookUpdated(_notebook);
        } else {
          final p = _activePage;
          _commitPageMutation(
            _activePageIndex,
            p.copyWith(
              template: p.slideContent != null ? p.template : pattern,
              paperTheme: effectiveTheme,
            ),
          );
        }
        _showToast('종이 테마 적용: ${effectiveTheme.name} (${pattern.label})');
      },
    );
    _armModalInkGuard();
  }

  Future<void> _openHandwritingDiagnostics([List<InkStroke>? subset]) async {
    _flushAllPendingStrokes();
    FastInkBridge.clearOverlay();
    final targetStrokes = subset ?? _activePage.strokes;
    final report = HandwritingRecognizerService.analyzeStrokes(targetStrokes);
    final visionFuture = (report.totalStrokes > 0 && _settings.aiThirdPartyOptIn)
        ? TimelyAiService.recognizeHandwritingVision(
            strokes: targetStrokes,
            slideContext: _activePage.slideContent?.fullContextText ?? '',
            localHint: report.recognizedPreview,
            settings: _settings,
          )
        : null;
    await showHandwritingDiagnosticsDialog(
      context: context,
      report: report,
      visionFuture: visionFuture,
      darkTheme: _settings.darkTheme,
      onInsertRecognizedText: (recognizedText) {
        if (recognizedText.trim().isEmpty || report.totalStrokes == 0) {
          return;
        }
        final ann = TextAnnotation(
          id: _uuid.v4(),
          x: 60,
          y: 560,
          text: recognizedText.trim(),
          colorValue: SkyNoteColors.ghostIndigo.toARGB32(),
          fontSize: 15.5,
          handwritingStyleId: _settings.selectedHandwritingId,
          isFromAi: true,
        );
        _commitPageMutation(
          _activePageIndex,
          _activePage.copyWith(
            textAnnotations: [..._activePage.textAnnotations, ann],
          ),
        );
        _showToast('인식된 텍스트를 노트에 삽입했습니다.');
      },
    );
    _armModalInkGuard();
  }

  void _toggleRuler() {
    final nextVisible = !_rulerState.visible;
    setState(() {
      _openFlyout = AtelierFlyoutKind.none;
      _rulerState = _rulerState.copyWith(visible: nextVisible);
    });
    if (nextVisible) {
      FastInkBridge.clearOverlay();
      _showToast('정밀 자 ON · 자 가장자리 근처를 그으면 자석처럼 직선이 그어집니다');
    }
  }

  Future<void> _generateIntoAiBox(String prompt) async {
    FastInkBridge.clearOverlay();
    setState(() {
      _aiBoxState = _aiBoxState.copyWith(
        visible: true,
        isGenerating: true,
        sourceLabel: '생성 중...',
      );
    });
    try {
      final res = await TimelyAiService.generateBoxHandwriting(
        prompt: prompt,
        page: _activePage,
        settings: _settings,
      );
      if (!mounted) return;
      setState(() {
        _aiBoxState = _aiBoxState.copyWith(
          visible: true,
          isGenerating: false,
          text: res.text,
          sourceLabel: res.sourceLabel,
        );
      });
      if (!res.usedLiveAi && _settings.aiApiKey.trim().isEmpty) {
        _showToast('오프라인 요약이 채워졌습니다 · 타임리 토큰을 연결하면 실시간 AI가 작성합니다');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _aiBoxState = _aiBoxState.copyWith(
          isGenerating: false,
          sourceLabel: '생성 실패',
        );
      });
      _showToast('AI 필기 생성에 실패했습니다. 토큰과 네트워크를 확인해 주세요.');
    }
  }

  void _confirmAiBoxToPage() {
    final text = _aiBoxState.text.trim();
    if (text.isEmpty) {
      _showToast('먼저 AI 필기 내용을 생성해 주세요.');
      return;
    }
    _armModalInkGuard();
    final stampedColor = Color(_aiBoxState.colorValue)
        .withValues(alpha: _aiBoxState.opacity.clamp(0.35, 1.0))
        .toARGB32();
    final ann = TextAnnotation(
      id: _uuid.v4(),
      x: _aiBoxState.x + 10,
      y: _aiBoxState.y + 10,
      text: text,
      colorValue: stampedColor,
      fontSize: _aiBoxState.fontSize,
      handwritingStyleId: _aiBoxState.handwritingStyleId,
      audioTimestampMs: _isRecording ? _currentAudioMs : null,
      isFromAi: true,
    );
    _commitPageMutation(
      _activePageIndex,
      _activePage.copyWith(
        textAnnotations: [..._activePage.textAnnotations, ann],
      ),
    );
    setState(() {
      _aiBoxState = _aiBoxState.copyWith(visible: false, text: '');
      if (_openFlyout == AtelierFlyoutKind.aiBox) {
        _openFlyout = AtelierFlyoutKind.none;
      }
    });
    _showToast('AI 필기를 노트에 확정했습니다.');
  }

  Future<void> _openQuickTimelyTokenDialog() async {
    FastInkBridge.clearOverlay();
    final isDark = _settings.darkTheme;
    final fg = isDark ? Colors.white : const Color(0xFF141821);
    final muted = isDark
        ? Colors.white.withValues(alpha: 0.65)
        : const Color(0xFF64748B);
    var selectedProvider = _settings.aiBackendProvider;
    var obscureToken = true;
    var testing = false;
    TimelyPingResult? pingResult;
    final tokenCtrl = TextEditingController(text: _settings.aiApiKey);
    final preset = TimelyProviderPreset.byId(selectedProvider);
    final modelCtrl = TextEditingController(
      text: _settings.aiModelName.trim().isEmpty
          ? preset.defaultModel
          : _settings.aiModelName,
    );

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          AppSettingsState buildCandidate() {
            final p = TimelyProviderPreset.byId(selectedProvider);
            final trimmedKey = tokenCtrl.text.trim();
            final trimmedModel = modelCtrl.text.trim().isEmpty
                ? p.defaultModel
                : modelCtrl.text.trim();
            return _settings.copyWith(
              aiBackendProvider: p.id,
              aiBaseUrl: p.baseUrl,
              aiModelName: trimmedModel,
              aiProviderName: '${p.label} ($trimmedModel)',
              geminiApiKey: trimmedKey,
              aiThirdPartyOptIn:
                  trimmedKey.isNotEmpty ? true : _settings.aiThirdPartyOptIn,
              aiOptInTimestampMs: trimmedKey.isNotEmpty
                  ? (_settings.aiOptInTimestampMs ??
                      DateTime.now().millisecondsSinceEpoch)
                  : _settings.aiOptInTimestampMs,
            );
          }

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: AtelierSurface(
                darkTheme: isDark,
                borderRadius: 22,
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.vpn_key_rounded,
                            color: SkyNoteColors.ghostIndigo,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '타임리 AI 토큰 연결',
                              style: TextStyle(
                                color: fg,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: Icon(Icons.close_rounded, color: muted),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '전남대 타임리(Timely AI) 연동 키를 입력하면 이 기기 로컬에만 안전하게 저장되며, GitHub Pages / 아이패드에서도 바로 AI 필기 박스를 쓸 수 있습니다.',
                        style: TextStyle(color: muted, fontSize: 12, height: 1.4),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: TimelyProviderPreset.presets.map((p) {
                          final active = selectedProvider == p.id;
                          return ChoiceChip(
                            label: Text(
                              p.label,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            selected: active,
                            onSelected: (_) {
                              setDialogState(() {
                                selectedProvider = p.id;
                                modelCtrl.text = p.defaultModel;
                                pingResult = null;
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: tokenCtrl,
                        obscureText: obscureToken,
                        style: TextStyle(color: fg, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: '타임리 API 토큰 (API Key)',
                          hintText: '여기에 발급받은 타임리 토큰을 붙여넣으세요',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          suffixIcon: IconButton(
                            onPressed: () => setDialogState(
                              () => obscureToken = !obscureToken,
                            ),
                            icon: Icon(
                              obscureToken
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 18,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: modelCtrl,
                        style: TextStyle(color: fg, fontSize: 12.5),
                        decoration: InputDecoration(
                          labelText: '모델명',
                          hintText: 'gpt-4o-mini / gemini-2.5-flash',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      if (pingResult != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: (pingResult!.ok
                                    ? const Color(0xFF16A34A)
                                    : const Color(0xFFDC2626))
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            pingResult!.message,
                            style: TextStyle(
                              color: pingResult!.ok
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFFB91C1C),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: testing
                                ? null
                                : () async {
                                    setDialogState(() {
                                      testing = true;
                                      pingResult = null;
                                    });
                                    final cand = buildCandidate();
                                    final res =
                                        await TimelyAiService.testConnection(
                                      cand,
                                    );
                                    if (!ctx.mounted) return;
                                    setDialogState(() {
                                      testing = false;
                                      pingResult = res;
                                    });
                                  },
                            icon: testing
                                ? const SizedBox(
                                    width: 13,
                                    height: 13,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.wifi_tethering_rounded, size: 16),
                            label: const Text('연결 테스트'),
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: () {
                              final next = buildCandidate();
                              setState(() => _settings = next);
                              widget.onSettingsUpdated(next);
                              Navigator.of(ctx).pop();
                              _showToast(
                                next.aiApiKey.trim().isNotEmpty
                                    ? '타임리 토큰을 저장했습니다 · AI 필기 박스에서 바로 생성해 보세요!'
                                    : '타임리 토큰을 비웠습니다.',
                              );
                            },
                            icon: const Icon(Icons.check_rounded, size: 16),
                            label: const Text('토큰 저장'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    tokenCtrl.dispose();
    modelCtrl.dispose();
    _armModalInkGuard();
  }

  Future<void> _openBentoHub() async {
    if (_openFlyout != AtelierFlyoutKind.none) {
      setState(() => _openFlyout = AtelierFlyoutKind.none);
    }
    FastInkBridge.clearOverlay();
    await showSkyNoteBentoHub(
      context: context,
      notebook: _notebook,
      settings: _settings,
      onOpenPageGrid: _openContentManagerSheet,
      onImportPdf: _importPdfIntoCurrentNotebook,
      onOpenPaperThemes: _openPaperThemeStudio,
      onOpenPhotoInsert: _openPhotoInsertStudio,
      onOpenHandwritingDiagnostics: _openHandwritingDiagnostics,
      onQuickExportPdf: _exportPdf,
      onCaptureBoard: _captureBoardSnapshot,
      onOpenSkyInkTuning: _openInkFeelTuningDialog,
      onToggleDarkTheme: () {
        final next = _settings.copyWith(darkTheme: !_settings.darkTheme);
        setState(() => _settings = next);
        widget.onSettingsUpdated(next);
      },
      onToggleLeftHanded: () {
        final next = _settings.copyWith(
          leftHandedToolbar: !_settings.leftHandedToolbar,
        );
        setState(() => _settings = next);
        widget.onSettingsUpdated(next);
        _showToast(
          next.leftHandedToolbar
              ? '잉크 레일을 우측으로 이동했습니다 (왼손 최적화)'
              : '잉크 레일을 좌측으로 이동했습니다',
        );
      },
      onToggleContinuousScroll: () {
        final next =
            _settings.copyWith(continuousScroll: !_settings.continuousScroll);
        setState(() => _settings = next);
        widget.onSettingsUpdated(next);
      },
      onOpenHandwriting: _openHandwritingPicker,
      onOpenSettings: widget.onOpenSettings,
    );
    _armModalInkGuard();
  }

  Widget _buildSinglePageSurface(int pageIdx) {
    final page = _notebook.pages[pageIdx];
    return SkyNotePageSurface(
      key: _keyForPage(page.id),
      page: page,
      activeTool: _activeTool,
      activeColor: _effectiveColor,
      activeOpacity: _effectiveOpacity,
      strokeWidth: _strokeWidth,
      stylusOnlyPalmRejection: _settings.stylusOnlyPalmRejection,
      darkTheme: _settings.darkTheme,
      selectedHandwritingId: _settings.selectedHandwritingId,
      calibration: _settings.calibration,
      inkFeel: _settings.inkFeel,
      rulerState: pageIdx == _activePageIndex
          ? _rulerState
          : const PrecisionRulerState(),
      aiBoxState: pageIdx == _activePageIndex
          ? _aiBoxState
          : const AiHandwritingBoxState(),
      ignoreInkUntilMs: _ignoreInkUntilMs,
      onRulerChanged: (next) => setState(() => _rulerState = next),
      onRulerClose: () {
        _armModalInkGuard();
        setState(() => _rulerState = _rulerState.copyWith(visible: false));
      },
      onAiBoxChanged: (next) => setState(() => _aiBoxState = next),
      onAiBoxConfirm: _confirmAiBoxToPage,
      onAiBoxClose: () {
        _armModalInkGuard();
        setState(() {
          _aiBoxState = _aiBoxState.copyWith(visible: false);
          if (_openFlyout == AtelierFlyoutKind.aiBox) {
            _openFlyout = AtelierFlyoutKind.none;
          }
        });
      },
      pencilKitController: NativePencilKitCanvas.isSupportedOnCurrentPlatform
          ? _pencilKitControllerForPage(page.id)
          : null,
      onPencilKitDrawingChanged: (b64, canUndo, canRedo) {
        _activePageIndex = pageIdx;
        _commitPageMutation(
          pageIdx,
          page.copyWith(pencilKitDataBase64: b64),
          recordUndo: false,
        );
      },
      isRecording: _isRecording,
      currentAudioMs: _currentAudioMs,
      examMaskingMode: _examMaskingMode,
      revealedMaskIds: _revealedMaskIds,
      onImageUpdated: (imgItem) {
        final next = page.images
            .map((e) => e.id == imgItem.id ? imgItem : e)
            .toList();
        _commitPageMutation(
          pageIdx,
          page.copyWith(images: next),
          recordUndo: false,
        );
      },
      onImageDeleted: (imgId) {
        final next = page.images.where((e) => e.id != imgId).toList();
        _commitPageMutation(pageIdx, page.copyWith(images: next));
        _showToast('삽입 사진을 삭제했습니다.');
      },
      onRecognizeStrokes: (selected) => _openHandwritingDiagnostics(selected),
      onToggleMaskReveal: (id) {
        setState(() {
          if (_revealedMaskIds.contains(id)) {
            _revealedMaskIds.remove(id);
          } else {
            _revealedMaskIds.add(id);
          }
        });
      },
      onGradeMaskedAnnotation: _openSymPyGradeDialog,
      onStrokeAdded: (stroke) => _handleCommittedStrokesBatch(pageIdx, [stroke]),
      onStrokesBatchAdded: (batch) =>
          _handleCommittedStrokesBatch(pageIdx, batch),
      onStrokesReplaced: (strokes) =>
          _commitPageMutation(pageIdx, page.copyWith(strokes: strokes)),
      onShapeAdded: (shape) => _commitPageMutation(
        pageIdx,
        page.copyWith(shapes: [...page.shapes, shape]),
      ),
      onTextAdded: (txt) => _commitPageMutation(
        pageIdx,
        page.copyWith(textAnnotations: [...page.textAnnotations, txt]),
      ),
      onTextMoved: (id, x, y) {
        final next = page.textAnnotations
            .map((t) => t.id == id ? t.copyWith(x: x, y: y) : t)
            .toList();
        _commitPageMutation(
          pageIdx,
          page.copyWith(textAnnotations: next),
          recordUndo: false,
        );
      },
      onTextDeleted: (id) {
        final next = page.textAnnotations.where((t) => t.id != id).toList();
        _commitPageMutation(pageIdx, page.copyWith(textAnnotations: next));
      },
      onGhostAccepted: (g) => _acceptGhost(pageIdx, g),
      onGhostDismissed: (g) => _dismissGhost(pageIdx, g),
      onGhostMoved: (id, x, y) {
        final next = page.ghostSuggestions
            .map((g) => g.id == id ? g.copyWith(x: x, y: y) : g)
            .toList();
        _commitPageMutation(
          pageIdx,
          page.copyWith(ghostSuggestions: next),
          recordUndo: false,
        );
      },
      onGhostReported: (g) => _reportGhost(pageIdx, g),
      onBoardMoved: (id, x, y) {
        final next = page.boardSnapshots
            .map((b) => b.id == id ? b.copyWith(x: x, y: y) : b)
            .toList();
        _commitPageMutation(
          pageIdx,
          page.copyWith(boardSnapshots: next),
          recordUndo: false,
        );
      },
      onBoardDeleted: (id) {
        final next = page.boardSnapshots.where((b) => b.id != id).toList();
        _commitPageMutation(pageIdx, page.copyWith(boardSnapshots: next));
      },
      onBlankSlotTapped: (slot) => _handleBlankSlotTapped(pageIdx, slot),
      onUserPenActivity: (pos, ended) {
        _activePageIndex = pageIdx;
        _lastUserPenPos = pos;
        if (!ended) {
          _inlineAiPauseTimer?.cancel();
          if (!_writingNotifier.value) {
            _writingNotifier.value = true;
          }
          if (_openFlyout != AtelierFlyoutKind.none) {
            setState(() => _openFlyout = AtelierFlyoutKind.none);
          }
        } else {
          _lastUserPenEndedAt = DateTime.now();
          if (_writingNotifier.value) {
            _writingNotifier.value = false;
          }
          _scheduleInlineNextToHandwritingAi(pageIdx);
        }
      },
      onLastStrokeBounds: (bounds) {
        _lastStrokeBounds = bounds;
      },
      onShapeSnapped: (shapeLabel) {
        _showToast('✨ $shapeLabel 완료');
      },
      onStylusDetected: () {
        if (!_settings.stylusOnlyPalmRejection) {
          final next = _settings.copyWith(stylusOnlyPalmRejection: true);
          setState(() => _settings = next);
          widget.onSettingsUpdated(next);
          _showToast(
            'Apple Pencil 감지 · 팜 리젝션 자동 활성화 (손가락으로 부드럽게 스크롤하세요)',
          );
        }
      },
      onAudioTimestampTapped: (ms) {
        _showToast(
          '강의 메모 기록 시점: ${AudioSttService.formatDuration(ms)}',
        );
      },
    );
  }

  void _jumpToPage(int targetIdx) {
    final clamped = targetIdx.clamp(0, _notebook.pages.length - 1);
    setState(() => _activePageIndex = clamped);
    if (_settings.continuousScroll && _continuousScrollCtrl.hasClients) {
      _continuousScrollCtrl.animateTo(
        clamped * 684.0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final compact = screenSize.width < 900;
    final isDark = _settings.darkTheme;
    final rightRail = _settings.leftHandedToolbar;
    final pendingTotal = _totalPendingGhosts;

    // Studio canvas backdrop: warm stone in Light Mode, deep obsidian in Dark Mode.
    final canvasSurround =
        isDark ? const Color(0xFF0E1117) : const Color(0xFFECEAE4);
    final fg = isDark ? Colors.white : const Color(0xFF181C26);
    final muted = isDark
        ? Colors.white.withValues(alpha: 0.65)
        : const Color(0xFF475569);

    // Reserve clean breathing room along the side where the vertical Thumb Ink Rail floats
    final railGutter = compact ? 66.0 : 76.0;
    final farEdgePad = compact ? 12.0 : 28.0;
    final leftPad = rightRail ? farEdgePad : railGutter;
    final rightPad = rightRail ? railGutter : farEdgePad;
    final basePageWidth =
        math.max(320.0, screenSize.width - leftPad - rightPad);
    final zoomedPageWidth = basePageWidth * _continuousZoom;
    final pageDisplayScale =
        zoomedPageWidth / SkyNotePageSurface.logicalWidth;

    // Keep iPad Safari HTML5 low-latency Apple Pencil overlay synchronized
    _syncWebFastInkOverlay(pageDisplayScale);

    final mainCanvas = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (_openFlyout != AtelierFlyoutKind.none) {
          setState(() => _openFlyout = AtelierFlyoutKind.none);
        }
        _onCanvasMultiTouchDown(e);
      },
      onPointerMove: _onCanvasMultiTouchMove,
      onPointerUp: _onCanvasMultiTouchEnd,
      onPointerCancel: _onCanvasMultiTouchEnd,
      child: Container(
        color: canvasSurround,
        child: _settings.continuousScroll
            ? ScrollConfiguration(
                behavior: _SkyNoteInkScrollBehavior(
                  allowStylusScroll: _activeTool == DrawingTool.handPan,
                ),
                child: ListView.separated(
                  controller: _continuousScrollCtrl,
                  physics: (_activeTool == DrawingTool.handPan ||
                          _settings.stylusOnlyPalmRejection)
                      ? const BouncingScrollPhysics()
                      : const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(leftPad, 60, rightPad, 84),
                  itemCount: _notebook.pages.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 14),
                  itemBuilder: (_, idx) {
                    final pageWidget = Container(
                      width: zoomedPageWidth,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: isDark ? 0.38 : 0.08),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: FittedBox(
                          fit: BoxFit.fitWidth,
                          child: _buildSinglePageSurface(idx),
                        ),
                      ),
                    );
                    if (_continuousZoom > 1.02) {
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        physics: (_activeTool == DrawingTool.handPan ||
                                _settings.stylusOnlyPalmRejection)
                            ? const BouncingScrollPhysics()
                            : const NeverScrollableScrollPhysics(),
                        child: pageWidget,
                      );
                    }
                    return Center(child: pageWidget);
                  },
                ),
              )
            : InteractiveViewer(
                transformationController: _singlePageTransform,
                minScale: 0.55,
                maxScale: 3.5,
                panEnabled: _activeTool == DrawingTool.handPan ||
                    _settings.stylusOnlyPalmRejection,
                boundaryMargin: const EdgeInsets.all(140),
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(leftPad, 60, rightPad, 28),
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: _buildSinglePageSurface(_activePageIndex),
                    ),
                  ),
                ),
              ),
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: canvasSurround,
        body: Stack(
          children: [
            Positioned.fill(child: mainCanvas),

            // Transparent flyout dismiss barrier right above canvas (below Top Bar & Rail!)
            // Prevents stray 1-point ink dots when tapping canvas to close an open Pen/Highlighter flyout!
            if (_openFlyout != AtelierFlyoutKind.none)
              Positioned.fill(
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) {
                    _armModalInkGuard();
                    setState(() => _openFlyout = AtelierFlyoutKind.none);
                  },
                ),
              ),

            // 1. Whisper-Quiet Top Bar (2 minimal corner capsules — ZERO center dock!)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: AtelierWhisperTopBar(
                    pageIndex: _activePageIndex,
                    pageCount: _notebook.pages.length,
                    canUndo: _undoStack.isNotEmpty ||
                        (_pencilKitControllers[_activePage.id]?.canUndo ??
                            false),
                    canRedo: _redoStack.isNotEmpty ||
                        (_pencilKitControllers[_activePage.id]?.canRedo ??
                            false),
                    aiActive: _aiCopilotActive,
                    pendingGhostCount: pendingTotal,
                    darkTheme: isDark,
                    onBack: () => Navigator.of(context).pop(),
                    onPrevPage: _activePageIndex > 0
                        ? () => _jumpToPage(_activePageIndex - 1)
                        : null,
                    onNextPage: _activePageIndex < _notebook.pages.length - 1
                        ? () => _jumpToPage(_activePageIndex + 1)
                        : null,
                    onOpenPageGrid: _openContentManagerSheet,
                    onImportPdf: _importPdfIntoCurrentNotebook,
                    onUndo: _undo,
                    onRedo: _redo,
                    onToggleAi: _toggleLiveSession,
                    onOpenBentoHub: _openBentoHub,
                  ),
                ),
              ),
            ),

            // 2. Ergonomic Floating Side Thumb Ink Rail (auto-dims while writing!)
            Positioned(
              top: 0,
              bottom: 0,
              left: rightRail ? null : 12,
              right: rightRail ? 12 : null,
              child: SafeArea(
                child: Align(
                  alignment:
                      rightRail ? Alignment.centerRight : Alignment.centerLeft,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _writingNotifier,
                    builder: (_, isWriting, _) => AtelierThumbInkRail(
                      activeTool: _activeTool,
                      lastPenTool: _lastPenTool,
                      penColor: _penColor,
                      penOpacity: _penOpacity,
                      highlighterColor: _highlighterColor,
                      highlighterOpacity: _highlighterOpacity,
                      strokeWidth: _strokeWidth,
                      customColors: _settings.customColors,
                      rulerActive: _rulerState.visible,
                      aiBoxState: _aiBoxState,
                      hasTimelyToken: _settings.aiApiKey.trim().isNotEmpty,
                      stylusOnlyPalmRejection: _settings.stylusOnlyPalmRejection,
                      examMaskingMode: _examMaskingMode,
                      darkTheme: isDark,
                      rightAligned: rightRail,
                      isActivelyWriting: isWriting,
                      openFlyout: _openFlyout,
                    onSelectTool: (t) {
                      setState(() {
                        _activeTool = t;
                        if (t == DrawingTool.fountainPen ||
                            t == DrawingTool.ballpointPen ||
                            t == DrawingTool.pencil ||
                            t == DrawingTool.brushPen) {
                          _lastPenTool = t;
                        }
                      });
                    },
                    onToggleFlyout: (f) => setState(() => _openFlyout = f),
                    onSelectColor: (c) {
                      setState(() {
                        if (_activeTool == DrawingTool.highlighter) {
                          _highlighterColor = c;
                        } else {
                          _penColor = c;
                        }
                      });
                    },
                    onSelectOpacity: (op) {
                      setState(() {
                        if (_activeTool == DrawingTool.highlighter) {
                          _highlighterOpacity = op;
                        } else {
                          _penOpacity = op;
                        }
                      });
                    },
                    onSelectWidth: (w) => setState(() => _strokeWidth = w),
                    onOpenCustomColorStudio: _openCustomColorStudio,
                    onToggleRuler: _toggleRuler,
                    onOpenPhotoInsert: _openPhotoInsertStudio,
                    onAiBoxChanged: (next) {
                      if (next.visible) {
                        FastInkBridge.clearOverlay();
                      }
                      setState(() => _aiBoxState = next);
                    },
                    onAiBoxGenerate: _generateIntoAiBox,
                    onAiBoxConfirm: _confirmAiBoxToPage,
                    onOpenTimelyTokenDialog: _openQuickTimelyTokenDialog,
                    onTogglePalmRejection: () {
                      final next = _settings.copyWith(
                        stylusOnlyPalmRejection:
                            !_settings.stylusOnlyPalmRejection,
                      );
                      setState(() {
                        _settings = next;
                        _openFlyout = AtelierFlyoutKind.none;
                      });
                      widget.onSettingsUpdated(next);
                      _showToast(
                        next.stylusOnlyPalmRejection
                            ? '애플펜슬 전용 켜짐 · 손가락으로 부드럽게 스크롤하세요'
                            : '터치 + 스타일러스 동시 필기 모드로 전환했습니다',
                      );
                    },
                    onToggleExamMasking: () {
                      setState(() => _openFlyout = AtelierFlyoutKind.none);
                      _toggleExamMaskingMode();
                    },
                      onOpenSkyInkTuning: _openInkFeelTuningDialog,
                    ),
                  ),
                ),
              ),
            ),

            // 3. Exam Masking Recall Progress Pill (centered in open top sky — never covers slides!)
            if (_examMaskingMode)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: EdgeInsets.only(top: compact ? 52 : 9),
                    child: Center(
                      child: AtelierSurface(
                        darkTheme: isDark,
                        borderRadius: 20,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 7,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.quiz_rounded,
                              size: 16,
                              color: SkyNoteColors.examAmber,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '시험 빈칸 암기 ${_revealedMaskIds.length} / $_totalMaskableItems 확인됨',
                              style: TextStyle(
                                color: fg,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 10),
                            InkWell(
                              onTap: () =>
                                  setState(() => _revealedMaskIds.clear()),
                              child: const Text(
                                '다시 가리기',
                                style: TextStyle(
                                  color: SkyNoteColors.ghostIndigo,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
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

            // 4. Continuous-Scroll Zoom Indicator & 1-Tap Reset Pill
            if (_settings.continuousScroll &&
                (_continuousZoom - 1.0).abs() > 0.03)
              Positioned(
                bottom: 18,
                right: rightRail ? 76 : 18,
                child: AtelierSurface(
                  darkTheme: isDark,
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: InkWell(
                    onTap: () => setState(() => _continuousZoom = 1.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.zoom_in_rounded,
                          size: 14,
                          color: muted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${(_continuousZoom * 100).round()}% · 1:1',
                          style: TextStyle(
                            color: fg,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // 5. Ultra-Slim Floating Bottom Live AI Caption Pill
            if (_aiCopilotActive && _pendingBoardBanner == null)
              Positioned(
                bottom: 16,
                left: 16,
                right: 16,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: AtelierSurface(
                      darkTheme: isDark,
                      borderRadius: 22,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: SkyNoteColors.recordingRed,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            AudioSttService.formatDuration(_currentAudioMs),
                            style: const TextStyle(
                              color: SkyNoteColors.recordingRed,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              _copilotThinking
                                  ? '강의 문맥 분석 중...'
                                  : (_latestAiCaption ??
                                      '실시간 AI 듣는 중 · 필기 후 잠시 멈추면 옆에 반투명 표시'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: fg,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (pendingTotal > 0) ...[
                            const SizedBox(width: 8),
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: _acceptAllPendingGhosts,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: SkyNoteColors.successEmerald,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '✓ $pendingTotal 확정',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 4),
                          Tooltip(
                            message: '교수님 발언 직접 입력',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: _openQuickSpeechInputDialog,
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  Icons.edit_note_rounded,
                                  size: 16,
                                  color: muted,
                                ),
                              ),
                            ),
                          ),
                          Tooltip(
                            message: '칠판 판서 스캔',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: _captureBoardSnapshot,
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(
                                  Icons.camera_alt_outlined,
                                  size: 15,
                                  color: Color(0xFF0D9488),
                                ),
                              ),
                            ),
                          ),
                          Tooltip(
                            message: 'AI 끄기',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: _stopLiveSession,
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(
                                  Icons.stop_circle_outlined,
                                  size: 16,
                                  color: SkyNoteColors.recordingRed,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // 6. Single-page Prev/Next Floating Arrows when not in Continuous Scroll
            if (!_settings.continuousScroll)
              Positioned(
                bottom: 18,
                right: rightRail ? 76 : 18,
                child: AtelierSurface(
                  darkTheme: isDark,
                  borderRadius: 20,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.chevron_left_rounded, color: fg),
                        onPressed: _activePageIndex > 0
                            ? () => setState(() => _activePageIndex--)
                            : null,
                      ),
                      Text(
                        '${_activePageIndex + 1} / ${_notebook.pages.length}',
                        style: TextStyle(
                          color: fg,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.chevron_right_rounded, color: fg),
                        onPressed:
                            _activePageIndex < _notebook.pages.length - 1
                                ? () => setState(() => _activePageIndex++)
                                : null,
                      ),
                    ],
                  ),
                ),
              ),

            // 7. Proactive Board Capture Prompt Banner
            if (_pendingBoardBanner != null)
              Positioned(
                bottom: 20,
                left: 16,
                right: 16,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: AtelierSurface(
                      darkTheme: isDark,
                      borderRadius: 18,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.camera_alt_rounded,
                            color: Color(0xFF0D9488),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _pendingBoardBanner!,
                              style: TextStyle(color: fg, fontSize: 12.5),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0D9488),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                            ),
                            onPressed: _captureBoardSnapshot,
                            child: const Text('판서 스캔'),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              color: muted,
                              size: 18,
                            ),
                            onPressed: () =>
                                setState(() => _pendingBoardBanner = null),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // 8. Non-intrusive Adaptive Atelier Toast
            if (_toastMessage != null && _pendingBoardBanner == null)
              Positioned(
                bottom: _aiCopilotActive ? 58 : 20,
                left: 0,
                right: 0,
                child: Center(
                  child: AtelierSurface(
                    darkTheme: isDark,
                    borderRadius: 22,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 9,
                    ),
                    child: Text(
                      _toastMessage!,
                      style: TextStyle(
                        color: fg,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Prevents stylus dragging the vertical scroll view while a drawing tool is active.
class _SkyNoteInkScrollBehavior extends MaterialScrollBehavior {
  const _SkyNoteInkScrollBehavior({required this.allowStylusScroll});

  final bool allowStylusScroll;

  @override
  Set<PointerDeviceKind> get dragDevices => allowStylusScroll
      ? const {
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
          PointerDeviceKind.trackpad,
        }
      : const {
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.trackpad,
        };
}
