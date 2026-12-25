import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../models/note_models.dart';
import '../theme/skynote_theme.dart';
import 'ai_handwriting_box.dart';
import 'padno_brand_mark.dart';

/// Adaptive translucent floating surface.
class AtelierSurface extends StatelessWidget {
  const AtelierSurface({
    super.key,
    required this.child,
    required this.darkTheme,
    this.borderRadius = 20,
    this.padding = EdgeInsets.zero,
    this.opacity,
  });

  final Widget child;
  final bool darkTheme;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final double? opacity;

  @override
  Widget build(BuildContext context) {
    final bgColor = darkTheme
        ? const Color(0xFF1A1F2B)
            .withValues(alpha: opacity ?? (kIsWeb ? 0.92 : 0.80))
        : const Color(0xFFFFFFFF)
            .withValues(alpha: opacity ?? (kIsWeb ? 0.94 : 0.84));
    final borderColor = darkTheme
        ? Colors.white.withValues(alpha: 0.14)
        : const Color(0xFF0F172A).withValues(alpha: 0.10);

    final container = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor, width: 1.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: darkTheme ? 0.36 : 0.09),
            blurRadius: darkTheme ? 20 : 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );

    if (kIsWeb) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: container,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: container,
      ),
    );
  }
}

/// Which contextual horizontal flyout ribbon is expanded next to the vertical Thumb Ink Rail.
enum AtelierFlyoutKind { none, pen, highlighter, eraser, aiBox }

/// Ergonomic floating side ink rail with contextual flyouts.
class AtelierThumbInkRail extends StatefulWidget {
  const AtelierThumbInkRail({
    super.key,
    required this.activeTool,
    required this.lastPenTool,
    required this.penColor,
    required this.penOpacity,
    required this.highlighterColor,
    required this.highlighterOpacity,
    required this.strokeWidth,
    required this.customColors,
    required this.rulerActive,
    required this.aiBoxState,
    required this.hasTimelyToken,
    required this.stylusOnlyPalmRejection,
    required this.examMaskingMode,
    required this.darkTheme,
    required this.rightAligned,
    required this.isActivelyWriting,
    required this.openFlyout,
    required this.onSelectTool,
    required this.onToggleFlyout,
    required this.onSelectColor,
    required this.onSelectOpacity,
    required this.onSelectWidth,
    required this.onOpenCustomColorStudio,
    required this.onToggleRuler,
    required this.onOpenPhotoInsert,
    required this.onAiBoxChanged,
    required this.onAiBoxGenerate,
    required this.onAiBoxConfirm,
    required this.onOpenTimelyTokenDialog,
    required this.onTogglePalmRejection,
    required this.onToggleExamMasking,
    required this.onOpenSkyInkTuning,
  });

  final DrawingTool activeTool;
  final DrawingTool lastPenTool;
  final Color penColor;
  final double penOpacity;
  final Color highlighterColor;
  final double highlighterOpacity;
  final double strokeWidth;
  final List<int> customColors;
  final bool rulerActive;
  final AiHandwritingBoxState aiBoxState;
  final bool hasTimelyToken;
  final bool stylusOnlyPalmRejection;
  final bool examMaskingMode;
  final bool darkTheme;
  final bool rightAligned;
  final bool isActivelyWriting;
  final AtelierFlyoutKind openFlyout;

  final ValueChanged<DrawingTool> onSelectTool;
  final ValueChanged<AtelierFlyoutKind> onToggleFlyout;
  final ValueChanged<Color> onSelectColor;
  final ValueChanged<double> onSelectOpacity;
  final ValueChanged<double> onSelectWidth;
  final VoidCallback onOpenCustomColorStudio;
  final VoidCallback onToggleRuler;
  final VoidCallback onOpenPhotoInsert;
  final ValueChanged<AiHandwritingBoxState> onAiBoxChanged;
  final ValueChanged<String> onAiBoxGenerate;
  final VoidCallback onAiBoxConfirm;
  final VoidCallback onOpenTimelyTokenDialog;
  final VoidCallback onTogglePalmRejection;
  final VoidCallback onToggleExamMasking;
  final VoidCallback onOpenSkyInkTuning;

  @override
  State<AtelierThumbInkRail> createState() => _AtelierThumbInkRailState();
}

class _AtelierThumbInkRailState extends State<AtelierThumbInkRail> {
  String _selectedCollection = SkyNoteColors.colorCollections.keys.first;
  static const _thicknessPresets = [1.8, 3.6, 6.2, 10.0];
  final TextEditingController _aiBoxPromptCtrl = TextEditingController();

  @override
  void dispose() {
    _aiBoxPromptCtrl.dispose();
    super.dispose();
  }

  bool get _isPenGroupActive =>
      widget.activeTool == DrawingTool.fountainPen ||
      widget.activeTool == DrawingTool.ballpointPen ||
      widget.activeTool == DrawingTool.pencil ||
      widget.activeTool == DrawingTool.brushPen;

  @override
  Widget build(BuildContext context) {
    final darkTheme = widget.darkTheme;
    final fg = darkTheme ? Colors.white : const Color(0xFF181C26);
    final muted = darkTheme
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF475569);

    final rail = AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: widget.isActivelyWriting ? 0.26 : 1.0,
      child: AtelierSurface(
        darkTheme: darkTheme,
        borderRadius: 24,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 1. Primary Pen Suite (G-Pen / Ballpoint / 2B Pencil / Manga Brush)
            _railButton(
              icon: _penIconFor(widget.lastPenTool),
              tooltip: '${widget.lastPenTool.label} (다시 탭하여 펜·색상·불투명도)',
              selected: _isPenGroupActive,
              indicatorColor:
                  widget.penColor.withValues(alpha: widget.penOpacity),
              fg: fg,
              muted: muted,
              onTap: () {
                if (_isPenGroupActive) {
                  widget.onToggleFlyout(
                    widget.openFlyout == AtelierFlyoutKind.pen
                        ? AtelierFlyoutKind.none
                        : AtelierFlyoutKind.pen,
                  );
                } else {
                  widget.onSelectTool(widget.lastPenTool);
                  widget.onToggleFlyout(AtelierFlyoutKind.none);
                }
              },
            ),
            const SizedBox(height: 3),

            // 2. Multiply Straightening Highlighter
            _railButton(
              icon: Icons.border_color_rounded,
              tooltip: '형광펜 (다시 탭하여 색상·투명도)',
              selected: widget.activeTool == DrawingTool.highlighter,
              indicatorColor: widget.highlighterColor
                  .withValues(alpha: widget.highlighterOpacity),
              fg: fg,
              muted: muted,
              onTap: () {
                if (widget.activeTool == DrawingTool.highlighter) {
                  widget.onToggleFlyout(
                    widget.openFlyout == AtelierFlyoutKind.highlighter
                        ? AtelierFlyoutKind.none
                        : AtelierFlyoutKind.highlighter,
                  );
                } else {
                  widget.onSelectTool(DrawingTool.highlighter);
                  widget.onToggleFlyout(AtelierFlyoutKind.none);
                }
              },
            ),
            const SizedBox(height: 3),

            // 3. Surgical Eraser (Stroke / Area)
            _railButton(
              icon: Icons.auto_fix_normal_rounded,
              tooltip: '지우개 (다시 탭하여 획/영역 전환)',
              selected: widget.activeTool.isEraser,
              fg: fg,
              muted: muted,
              onTap: () {
                if (widget.activeTool.isEraser) {
                  widget.onToggleFlyout(
                    widget.openFlyout == AtelierFlyoutKind.eraser
                        ? AtelierFlyoutKind.none
                        : AtelierFlyoutKind.eraser,
                  );
                } else {
                  widget.onSelectTool(DrawingTool.strokeEraser);
                  widget.onToggleFlyout(AtelierFlyoutKind.none);
                }
              },
            ),
            const SizedBox(height: 3),

            // 4. Lasso Selection
            _railButton(
              icon: Icons.crop_free_rounded,
              tooltip: '올가미 선택 · 이동 · 필기 인식',
              selected: widget.activeTool == DrawingTool.lasso,
              fg: fg,
              muted: muted,
              onTap: () {
                widget.onSelectTool(DrawingTool.lasso);
                widget.onToggleFlyout(AtelierFlyoutKind.none);
              },
            ),
            const SizedBox(height: 3),

            // 5. Interactive Precision Ruler (자 기능)
            _railButton(
              icon: Icons.straighten_rounded,
              tooltip: widget.rulerActive
                  ? '정밀 자 끄기'
                  : '정밀 자 켜기 (각도기 · 자석 직선 스냅)',
              selected: widget.rulerActive,
              activeTint: const Color(0xFF0EA5E9),
              fg: fg,
              muted: muted,
              onTap: widget.onToggleRuler,
            ),
            const SizedBox(height: 3),

            // 6. Insert Photo / Reference Image (사진 넣기)
            _railButton(
              icon: Icons.add_photo_alternate_outlined,
              tooltip: '사진 · 참고 이미지 삽입 (이동/크기/트레이싱)',
              selected: false,
              fg: fg,
              muted: muted,
              onTap: () {
                widget.onToggleFlyout(AtelierFlyoutKind.none);
                widget.onOpenPhotoInsert();
              },
            ),
            const SizedBox(height: 3),

            // 6.5. Draggable AI Handwriting Box (AI 필기 박스 꺼내기 & 조절)
            _railButton(
              icon: Icons.auto_awesome_mosaic_outlined,
              tooltip: 'AI 필기 박스 꺼내기 · 크기/투명도/글씨체 조절',
              selected: widget.aiBoxState.visible ||
                  widget.openFlyout == AtelierFlyoutKind.aiBox,
              activeTint: const Color(0xFF6366F1),
              fg: fg,
              muted: muted,
              onTap: () {
                final opening = widget.openFlyout != AtelierFlyoutKind.aiBox;
                widget.onToggleFlyout(
                  opening ? AtelierFlyoutKind.aiBox : AtelierFlyoutKind.none,
                );
                if (opening && !widget.aiBoxState.visible) {
                  widget.onAiBoxChanged(
                    widget.aiBoxState.copyWith(visible: true),
                  );
                }
              },
            ),

            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Container(
                width: 24,
                height: 1,
                color: muted.withValues(alpha: 0.22),
              ),
            ),

            // 7. Palm Rejection Quick Switch
            _railButton(
              icon: widget.stylusOnlyPalmRejection
                  ? Icons.draw_rounded
                  : Icons.pan_tool_alt_outlined,
              tooltip: widget.stylusOnlyPalmRejection
                  ? '애플펜슬 전용 켜짐 (손가락=스크롤 · 탭하여 해제)'
                  : '터치+펜 모두 필기 (탭하여 애플펜슬 전용 켜기)',
              selected: widget.stylusOnlyPalmRejection ||
                  widget.activeTool == DrawingTool.handPan,
              activeTint: const Color(0xFF0284C7),
              fg: fg,
              muted: muted,
              onTap: widget.onTogglePalmRejection,
            ),
            const SizedBox(height: 3),

            // 8. 1-Tap Exam Masking Recall Mode
            _railButton(
              icon: widget.examMaskingMode
                  ? Icons.visibility_off_rounded
                  : Icons.quiz_outlined,
              tooltip: widget.examMaskingMode
                  ? '시험 빈칸 암기 모드 켜짐 (탭하여 해제)'
                  : '1탭 시험 빈칸 암기 모드',
              selected: widget.examMaskingMode,
              activeTint: SkyNoteColors.examAmber,
              fg: fg,
              muted: muted,
              onTap: widget.onToggleExamMasking,
            ),
          ],
        ),
      ),
    );

    final flyout = _buildFlyoutRibbon(fg, muted);

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widget.rightAligned
          ? [
              if (flyout != null) ...[flyout, const SizedBox(width: 8)],
              rail,
            ]
          : [
              rail,
              if (flyout != null) ...[const SizedBox(width: 8), flyout],
            ],
    );
  }

  IconData _penIconFor(DrawingTool tool) {
    switch (tool) {
      case DrawingTool.ballpointPen:
        return Icons.create_rounded;
      case DrawingTool.pencil:
        return Icons.gesture_rounded;
      case DrawingTool.brushPen:
        return Icons.brush_rounded;
      case DrawingTool.fountainPen:
      default:
        return Icons.edit_rounded;
    }
  }

  Widget _railButton({
    required IconData icon,
    required String tooltip,
    required bool selected,
    required Color fg,
    required Color muted,
    Color? indicatorColor,
    Color? activeTint,
    required VoidCallback onTap,
  }) {
    final tint = activeTint ?? SkyNoteColors.ghostIndigo;
    final btn = InkWell(
      borderRadius: BorderRadius.circular(15),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: selected ? tint : Colors.transparent,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? Colors.white : muted,
            ),
            if (indicatorColor != null)
              Positioned(
                right: 4,
                bottom: 4,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: indicatorColor,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? Colors.white
                          : (widget.darkTheme ? Colors.black : Colors.white),
                      width: 1.3,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (widget.openFlyout != AtelierFlyoutKind.none) return btn;
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 650),
      child: btn,
    );
  }

  Widget? _buildFlyoutRibbon(Color fg, Color muted) {
    if (widget.openFlyout == AtelierFlyoutKind.none) return null;

    if (widget.openFlyout == AtelierFlyoutKind.pen) {
      final collectionColors =
          SkyNoteColors.colorCollections[_selectedCollection] ??
              SkyNoteColors.penPalette;
      final extraCustom = widget.customColors.take(4).map((e) => Color(e));

      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 332),
        child: AtelierSurface(
          darkTheme: widget.darkTheme,
          borderRadius: 22,
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: 4 Pro Manga & Study Pen Instruments
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  _modeChip(
                    label: 'G-펜',
                    icon: Icons.edit_rounded,
                    active: widget.activeTool == DrawingTool.fountainPen,
                    fg: fg,
                    onTap: () => widget.onSelectTool(DrawingTool.fountainPen),
                  ),
                  _modeChip(
                    label: '볼펜',
                    icon: Icons.create_rounded,
                    active: widget.activeTool == DrawingTool.ballpointPen,
                    fg: fg,
                    onTap: () => widget.onSelectTool(DrawingTool.ballpointPen),
                  ),
                  _modeChip(
                    label: '2B 연필',
                    icon: Icons.gesture_rounded,
                    active: widget.activeTool == DrawingTool.pencil,
                    fg: fg,
                    onTap: () => widget.onSelectTool(DrawingTool.pencil),
                  ),
                  _modeChip(
                    label: '붓펜',
                    icon: Icons.brush_rounded,
                    active: widget.activeTool == DrawingTool.brushPen,
                    fg: fg,
                    onTap: () => widget.onSelectTool(DrawingTool.brushPen),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Row 2: Color Collection Tabs + Custom HSV Picker
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ...SkyNoteColors.colorCollections.keys.map((name) {
                      final active = _selectedCollection == name;
                      return Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () =>
                              setState(() => _selectedCollection = name),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? SkyNoteColors.ghostIndigo
                                      .withValues(alpha: 0.18)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              name.split(' ').first,
                              style: TextStyle(
                                color: active
                                    ? SkyNoteColors.ghostIndigo
                                    : muted,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        widget.onToggleFlyout(AtelierFlyoutKind.none);
                        widget.onOpenCustomColorStudio();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFEC4899), Color(0xFF6366F1)],
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          '+ 커스텀 색',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),

              // Row 3: Swatches Grid
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  ...collectionColors,
                  ...extraCustom,
                ].map((c) {
                  final selected = widget.penColor.toARGB32() == c.toARGB32();
                  return InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => widget.onSelectColor(c),
                    child: Padding(
                      padding: const EdgeInsets.all(2.5),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? SkyNoteColors.ghostIndigo
                                : muted.withValues(alpha: 0.30),
                            width: selected ? 2.6 : 1.0,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),

              // Row 4: Stroke Width Quick Presets + Continuous Slider
              Row(
                children: [
                  Text(
                    '굵기 ${widget.strokeWidth.toStringAsFixed(1)}',
                    style: TextStyle(
                      color: muted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  ..._thicknessPresets.map((w) {
                    final selected = (widget.strokeWidth - w).abs() < 0.8;
                    final dot = w <= 2.0
                        ? 4.5
                        : (w <= 4.0 ? 7.5 : (w <= 7.0 ? 10.5 : 13.5));
                    return Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => widget.onSelectWidth(w),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: selected
                                ? SkyNoteColors.ghostIndigo
                                    .withValues(alpha: 0.16)
                                : muted.withValues(alpha: 0.08),
                            border: Border.all(
                              color: selected
                                  ? SkyNoteColors.ghostIndigo
                                  : Colors.transparent,
                              width: 1.3,
                            ),
                          ),
                          child: Center(
                            child: Container(
                              width: dot,
                              height: dot,
                              decoration: BoxDecoration(
                                color: fg,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      widget.onToggleFlyout(AtelierFlyoutKind.none);
                      widget.onOpenSkyInkTuning();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color:
                            SkyNoteColors.ghostIndigo.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 13,
                            color: SkyNoteColors.ghostIndigo,
                          ),
                          SizedBox(width: 3),
                          Text(
                            '필기감 튜닝',
                            style: TextStyle(
                              color: SkyNoteColors.ghostIndigo,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(
                height: 26,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2.5,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                    overlayShape: SliderComponentShape.noOverlay,
                  ),
                  child: Slider(
                    value: widget.strokeWidth.clamp(1.0, 16.0),
                    min: 1.0,
                    max: 16.0,
                    activeColor: SkyNoteColors.ghostIndigo,
                    onChanged: widget.onSelectWidth,
                  ),
                ),
              ),

              // Row 5: Live Opacity (불투명도) Slider + Quick Presets
              Row(
                children: [
                  Text(
                    '불투명도 ${(widget.penOpacity * 100).round()}%',
                    style: TextStyle(
                      color: muted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  for (final pct in [1.0, 0.65, 0.35])
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => widget.onSelectOpacity(pct),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: (widget.penOpacity - pct).abs() < 0.06
                                ? SkyNoteColors.ghostIndigo
                                : muted.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${(pct * 100).round()}%',
                            style: TextStyle(
                              color: (widget.penOpacity - pct).abs() < 0.06
                                  ? Colors.white
                                  : fg,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              SizedBox(
                height: 26,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2.5,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                    overlayShape: SliderComponentShape.noOverlay,
                  ),
                  child: Slider(
                    value: widget.penOpacity.clamp(0.10, 1.0),
                    min: 0.10,
                    max: 1.0,
                    activeColor: widget.penColor,
                    onChanged: widget.onSelectOpacity,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (widget.openFlyout == AtelierFlyoutKind.highlighter) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: AtelierSurface(
          darkTheme: widget.darkTheme,
          borderRadius: 20,
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '형광펜',
                    style: TextStyle(
                      color: muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      widget.onToggleFlyout(AtelierFlyoutKind.none);
                      widget.onOpenCustomColorStudio();
                    },
                    child: const Text(
                      '+ 커스텀',
                      style: TextStyle(
                        color: SkyNoteColors.ghostIndigo,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: SkyNoteColors.highlighterPalette.map((c) {
                  final selected =
                      widget.highlighterColor.toARGB32() == c.toARGB32();
                  return InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => widget.onSelectColor(c),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? SkyNoteColors.ghostIndigo
                                : muted.withValues(alpha: 0.28),
                            width: selected ? 2.5 : 1.0,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              Text(
                '투명도 / 진하기 ${(widget.highlighterOpacity * 100).round()}%',
                style: TextStyle(
                  color: muted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(
                height: 26,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2.5,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                    overlayShape: SliderComponentShape.noOverlay,
                  ),
                  child: Slider(
                    value: widget.highlighterOpacity.clamp(0.20, 1.0),
                    min: 0.20,
                    max: 1.0,
                    activeColor: SkyNoteColors.examAmber,
                    onChanged: widget.onSelectOpacity,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (widget.openFlyout == AtelierFlyoutKind.aiBox) {
      final box = widget.aiBoxState;
      const aiColors = [
        Color(0xFF1D4ED8),
        Color(0xFF1E2430),
        Color(0xFFDC2626),
        Color(0xFF059669),
        Color(0xFF7C3AED),
      ];
      const styleChips = [
        ('my_handwriting', '내 필기체'),
        ('neat_student', '노트체'),
        ('soft_pen', '만년필'),
        ('sharp_pencil', '샤프'),
        ('clean_gothic_hand', '반듯체'),
      ];

      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 332),
        child: AtelierSurface(
          darkTheme: widget.darkTheme,
          borderRadius: 22,
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header: AI Box title + Show/Hide + Timely Token shortcut
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_mosaic_rounded,
                    size: 16,
                    color: SkyNoteColors.ghostIndigo,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'AI 필기 박스',
                    style: TextStyle(
                      color: fg,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      widget.onToggleFlyout(AtelierFlyoutKind.none);
                      widget.onOpenTimelyTokenDialog();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: (widget.hasTimelyToken
                                ? SkyNoteColors.successEmerald
                                : SkyNoteColors.examAmber)
                            .withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        widget.hasTimelyToken ? '토큰 연결됨' : '타임리 토큰 입력',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: widget.hasTimelyToken
                              ? SkyNoteColors.successEmerald
                              : SkyNoteColors.examAmber,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => widget.onAiBoxChanged(
                      box.copyWith(visible: !box.visible),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: box.visible
                            ? SkyNoteColors.ghostIndigo
                            : fg.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        box.visible ? '박스 ON' : '꺼내기',
                        style: TextStyle(
                          color: box.visible ? Colors.white : fg,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Prompt input + Generate button
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _aiBoxPromptCtrl,
                      style: TextStyle(color: fg, fontSize: 11.5),
                      decoration: InputDecoration(
                        hintText: '박스에 넣을 내용/공식 요청...',
                        hintStyle: TextStyle(color: muted, fontSize: 11),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 8,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onSubmitted: (v) => widget.onAiBoxGenerate(v),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: SkyNoteColors.ghostIndigo,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 8,
                      ),
                      minimumSize: Size.zero,
                    ),
                    onPressed: box.isGenerating
                        ? null
                        : () => widget.onAiBoxGenerate(_aiBoxPromptCtrl.text),
                    child: Text(
                      box.isGenerating ? '...' : '생성',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // 3 Quick 1-Tap AI Actions
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (final q in [
                    ('슬라이드 요약', '현재 슬라이드 핵심 공식과 개념을 2~3줄로 요약해 줘'),
                    ('빈칸 채우기', '현재 슬라이드 빈칸에 들어갈 정답을 채워 줘'),
                    ('필기 이어쓰기', '방금 적은 내 필기 다음에 이어질 핵심 설명을 2줄로 써 줘'),
                  ])
                    InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: box.isGenerating
                          ? null
                          : () {
                              _aiBoxPromptCtrl.text = q.$1;
                              widget.onAiBoxGenerate(q.$2);
                            },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: SkyNoteColors.ghostIndigo
                              .withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          q.$1,
                          style: const TextStyle(
                            color: SkyNoteColors.ghostIndigo,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 9),

              // Font Style Chips
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: styleChips.map((item) {
                  final active = box.handwritingStyleId == item.$1;
                  return InkWell(
                    borderRadius: BorderRadius.circular(9),
                    onTap: () => widget.onAiBoxChanged(
                      box.copyWith(
                        visible: true,
                        handwritingStyleId: item.$1,
                      ),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? SkyNoteColors.ghostIndigo
                            : fg.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        item.$2,
                        style: TextStyle(
                          color: active ? Colors.white : fg,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),

              // Ink Color + Font Size + Opacity Sliders
              Row(
                children: [
                  Text(
                    '색상',
                    style: TextStyle(
                      color: muted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ...aiColors.map((c) {
                    final selected = box.colorValue == c.toARGB32();
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => widget.onAiBoxChanged(
                          box.copyWith(
                            visible: true,
                            colorValue: c.toARGB32(),
                          ),
                        ),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected
                                  ? SkyNoteColors.ghostIndigo
                                  : muted.withValues(alpha: 0.3),
                              width: selected ? 2.4 : 1.0,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    '글씨 크기 ${box.fontSize.round()}pt',
                    style: TextStyle(
                      color: muted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '투명도 ${(box.opacity * 100).round()}%',
                    style: TextStyle(
                      color: muted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 24,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.5,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: SliderComponentShape.noOverlay,
                        ),
                        child: Slider(
                          value: box.fontSize.clamp(12.0, 24.0),
                          min: 12.0,
                          max: 24.0,
                          activeColor: SkyNoteColors.ghostIndigo,
                          onChanged: (v) => widget.onAiBoxChanged(
                            box.copyWith(visible: true, fontSize: v),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 24,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.5,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: SliderComponentShape.noOverlay,
                        ),
                        child: Slider(
                          value: box.opacity.clamp(0.35, 1.0),
                          min: 0.35,
                          max: 1.0,
                          activeColor: SkyNoteColors.ghostIndigo,
                          onChanged: (v) => widget.onAiBoxChanged(
                            box.copyWith(visible: true, opacity: v),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Confirm / Close footer
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: SkyNoteColors.ghostIndigo,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                      onPressed: box.text.trim().isEmpty
                          ? null
                          : () {
                              widget.onToggleFlyout(AtelierFlyoutKind.none);
                              widget.onAiBoxConfirm();
                            },
                      icon: const Icon(Icons.check_rounded, size: 15),
                      label: const Text(
                        '노트에 확정',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    // Eraser Flyout
    final isStroke = widget.activeTool == DrawingTool.strokeEraser;
    return AtelierSurface(
      darkTheme: widget.darkTheme,
      borderRadius: 20,
      padding: const EdgeInsets.all(11),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _modeChip(
            label: '획 전체',
            icon: Icons.auto_fix_normal_rounded,
            active: isStroke,
            fg: fg,
            onTap: () => widget.onSelectTool(DrawingTool.strokeEraser),
          ),
          const SizedBox(width: 6),
          _modeChip(
            label: '부분 영역',
            icon: Icons.cleaning_services_outlined,
            active: !isStroke,
            fg: fg,
            onTap: () => widget.onSelectTool(DrawingTool.areaEraser),
          ),
        ],
      ),
    );
  }

  Widget _modeChip({
    required String label,
    required IconData icon,
    required bool active,
    required Color fg,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5.5),
        decoration: BoxDecoration(
          color: active ? SkyNoteColors.ghostIndigo : fg.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: active ? Colors.white : fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : fg,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whisper-Quiet Minimal Top Bar (ONLY 2 sleek corner capsules — ZERO giant top-center dock!).
class AtelierWhisperTopBar extends StatelessWidget {
  const AtelierWhisperTopBar({
    super.key,
    required this.pageIndex,
    required this.pageCount,
    required this.canUndo,
    required this.canRedo,
    required this.aiActive,
    required this.pendingGhostCount,
    required this.darkTheme,
    required this.onBack,
    required this.onPrevPage,
    required this.onNextPage,
    required this.onOpenPageGrid,
    this.onImportPdf,
    required this.onUndo,
    required this.onRedo,
    required this.onToggleAi,
    required this.onOpenBentoHub,
  });

  final int pageIndex;
  final int pageCount;
  final bool canUndo;
  final bool canRedo;
  final bool aiActive;
  final int pendingGhostCount;
  final bool darkTheme;

  final VoidCallback onBack;
  final VoidCallback? onPrevPage;
  final VoidCallback? onNextPage;
  final VoidCallback onOpenPageGrid;
  final VoidCallback? onImportPdf;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onToggleAi;
  final VoidCallback onOpenBentoHub;

  @override
  Widget build(BuildContext context) {
    final fg = darkTheme ? Colors.white : const Color(0xFF181C26);
    final disabledFg = fg.withValues(alpha: 0.28);

    return Row(
      children: [
        AtelierSurface(
          darkTheme: darkTheme,
          borderRadius: 20,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _iconBtn(Icons.arrow_back_rounded, '라이브러리로', fg, onBack),
              Container(
                width: 1,
                height: 16,
                color: fg.withValues(alpha: 0.12),
              ),
              _iconBtn(
                Icons.chevron_left_rounded,
                '이전 페이지',
                onPrevPage != null ? fg : disabledFg,
                onPrevPage,
              ),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onOpenPageGrid,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                  child: Text(
                    '${pageIndex + 1} / $pageCount',
                    style: TextStyle(
                      color: fg,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              _iconBtn(
                Icons.chevron_right_rounded,
                '다음 페이지',
                onNextPage != null ? fg : disabledFg,
                onNextPage,
              ),
              if (onImportPdf != null) ...[
                Container(
                  width: 1,
                  height: 16,
                  color: fg.withValues(alpha: 0.12),
                ),
                _iconBtn(
                  Icons.picture_as_pdf_outlined,
                  'PDF 강의안 가져오기',
                  SkyNoteColors.ghostIndigo,
                  onImportPdf,
                ),
              ],
            ],
          ),
        ),
        const Spacer(),
        AtelierSurface(
          darkTheme: darkTheme,
          borderRadius: 20,
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _iconBtn(
                Icons.undo_rounded,
                '실행 취소 (두 손가락 탭)',
                canUndo ? fg : disabledFg,
                canUndo ? onUndo : null,
              ),
              _iconBtn(
                Icons.redo_rounded,
                '다시 실행 (세 손가락 탭)',
                canRedo ? fg : disabledFg,
                canRedo ? onRedo : null,
              ),
              const SizedBox(width: 2),
              Tooltip(
                message: aiActive
                    ? '실시간 인라인 AI 켜짐 (탭하여 끄기)'
                    : '1탭 AI 켜기 — 내 필기 옆에 반투명 보충',
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: onToggleAi,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 92,
                    height: 32,
                    decoration: BoxDecoration(
                      gradient: aiActive
                          ? const LinearGradient(
                              colors: [Color(0xFF4F46E5), Color(0xFF0EA5E9)],
                            )
                          : null,
                      color: aiActive ? null : fg.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (aiActive)
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.only(right: 4),
                            decoration: const BoxDecoration(
                              color: Color(0xFF34D399),
                              shape: BoxShape.circle,
                            ),
                          ),
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 14,
                          color:
                              aiActive ? Colors.white : SkyNoteColors.ghostIndigo,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          aiActive ? 'AI ON' : 'AI',
                          style: TextStyle(
                            color: aiActive ? Colors.white : fg,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (pendingGhostCount > 0) ...[
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4.5,
                              vertical: 0.5,
                            ),
                            decoration: BoxDecoration(
                              color: SkyNoteColors.examAmber,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '$pendingGhostCount',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              _iconBtn(
                Icons.grid_view_rounded,
                '빠른 메뉴',
                fg,
                onOpenBentoHub,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _iconBtn(
    IconData icon,
    String tooltip,
    Color color,
    VoidCallback? onTap,
  ) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
  }
}

/// Center-docked quick command menu.
Future<void> showSkyNoteBentoHub({
  required BuildContext context,
  required Notebook notebook,
  required AppSettingsState settings,
  required VoidCallback onOpenPageGrid,
  required VoidCallback onImportPdf,
  required VoidCallback onOpenPaperThemes,
  required VoidCallback onOpenPhotoInsert,
  required VoidCallback onOpenHandwritingDiagnostics,
  required VoidCallback onQuickExportPdf,
  required VoidCallback onCaptureBoard,
  required VoidCallback onOpenSkyInkTuning,
  required VoidCallback onToggleDarkTheme,
  required VoidCallback onToggleLeftHanded,
  required VoidCallback onToggleContinuousScroll,
  required VoidCallback onOpenHandwriting,
  required VoidCallback onOpenSettings,
}) async {
  var isDark = settings.darkTheme;
  var leftHanded = settings.leftHandedToolbar;
  var continuous = settings.continuousScroll;

  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setHubState) {
        final fg = isDark ? Colors.white : const Color(0xFF141821);
        final muted = isDark
            ? Colors.white.withValues(alpha: 0.62)
            : const Color(0xFF64748B);
        final tileBg = isDark
            ? Colors.white.withValues(alpha: 0.07)
            : const Color(0xFFF3F4F8);

        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 470),
            child: AtelierSurface(
              darkTheme: isDark,
              borderRadius: 28,
              opacity: isDark ? 0.96 : 0.97,
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      children: [
                        const PadnoBrandMark(size: 34),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                notebook.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '${notebook.pages.length}페이지 · 빈칸 ${notebook.totalBlankSlotsCount}개',
                                style: TextStyle(color: muted, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: Icon(Icons.close_rounded, color: muted, size: 20),
                        ),
                      ],
                    ),
                    const SizedBox(height: 15),

                    // Row 1: Primary Studio Tiles
                    Row(
                      children: [
                        Expanded(
                          child: _bentoHeroCard(
                            gradient: const [
                              Color(0xFF4338CA),
                              Color(0xFF6366F1),
                            ],
                            icon: Icons.draw_rounded,
                            badge: '${settings.calibration.syncPercent}%',
                            title: '내 필기체',
                            subtitle: '필기 스타일 · 보정',
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onOpenHandwriting();
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _bentoHeroCard(
                            gradient: const [
                              Color(0xFF7C3AED),
                              Color(0xFFEC4899),
                            ],
                            icon: Icons.palette_outlined,
                            badge: '테마',
                            title: '종이 테마',
                            subtitle: '원고지 · 모눈 · AI 생성',
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onOpenPaperThemes();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Row 2: 3 Live Tactile Environment Switches
                    Row(
                      children: [
                        Expanded(
                          child: _bentoToggleTile(
                            icon: isDark
                                ? Icons.dark_mode_rounded
                                : Icons.light_mode_rounded,
                            label: isDark ? '야간 페이퍼' : '주간 페이퍼',
                            active: isDark,
                            tileBg: tileBg,
                            fg: fg,
                            muted: muted,
                            onTap: () {
                              setHubState(() => isDark = !isDark);
                              onToggleDarkTheme();
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _bentoToggleTile(
                            icon: Icons.swap_horiz_rounded,
                            label: leftHanded ? '우측 레일' : '좌측 레일',
                            active: leftHanded,
                            tileBg: tileBg,
                            fg: fg,
                            muted: muted,
                            onTap: () {
                              setHubState(() => leftHanded = !leftHanded);
                              onToggleLeftHanded();
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _bentoToggleTile(
                            icon: continuous
                                ? Icons.view_day_rounded
                                : Icons.crop_landscape_rounded,
                            label: continuous ? '연속 스크롤' : '단일 페이지',
                            active: continuous,
                            tileBg: tileBg,
                            fg: fg,
                            muted: muted,
                            onTap: () {
                              setHubState(() => continuous = !continuous);
                              onToggleContinuousScroll();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Row 3: Studio Action Grid
                    Row(
                      children: [
                        Expanded(
                          child: _bentoMiniChip(
                            icon: Icons.picture_as_pdf_outlined,
                            label: 'PDF 강의안 추가',
                            tileBg: tileBg,
                            fg: fg,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onImportPdf();
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _bentoMiniChip(
                            icon: Icons.collections_bookmark_outlined,
                            label: '페이지 관리',
                            tileBg: tileBg,
                            fg: fg,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onOpenPageGrid();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _bentoMiniChip(
                            icon: Icons.add_photo_alternate_outlined,
                            label: '사진 넣기',
                            tileBg: tileBg,
                            fg: fg,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onOpenPhotoInsert();
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _bentoMiniChip(
                            icon: Icons.tune_rounded,
                            label: '필기감',
                            tileBg: tileBg,
                            fg: fg,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onOpenSkyInkTuning();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _bentoMiniChip(
                            icon: Icons.analytics_outlined,
                            label: '필기 인식',
                            tileBg: tileBg,
                            fg: fg,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onOpenHandwritingDiagnostics();
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _bentoMiniChip(
                            icon: Icons.ios_share_rounded,
                            label: 'PDF 내보내기',
                            tileBg: tileBg,
                            fg: fg,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onQuickExportPdf();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _bentoMiniChip(
                      icon: Icons.settings_outlined,
                      label: '설정',
                      tileBg: tileBg,
                      fg: fg,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        onOpenSettings();
                      },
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

Widget _bentoHeroCard({
  required List<Color> gradient,
  required IconData icon,
  required String badge,
  required String title,
  required String subtitle,
  required VoidCallback onTap,
}) {
  return InkWell(
    borderRadius: BorderRadius.circular(20),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: Colors.white, size: 20),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badge,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.84),
              fontSize: 11,
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _bentoToggleTile({
  required IconData icon,
  required String label,
  required bool active,
  required Color tileBg,
  required Color fg,
  required Color muted,
  required VoidCallback onTap,
}) {
  return InkWell(
    borderRadius: BorderRadius.circular(18),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
      decoration: BoxDecoration(
        color: active
            ? SkyNoteColors.ghostIndigo.withValues(alpha: 0.14)
            : tileBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: active
              ? SkyNoteColors.ghostIndigo.withValues(alpha: 0.55)
              : Colors.transparent,
          width: 1.2,
        ),
      ),
      child: Column(
        children: [
          Icon(
            icon,
            size: 20,
            color: active ? SkyNoteColors.ghostIndigo : muted,
          ),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _bentoMiniChip({
  required IconData icon,
  required String label,
  required Color tileBg,
  required Color fg,
  required VoidCallback onTap,
}) {
  return InkWell(
    borderRadius: BorderRadius.circular(14),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tileBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: SkyNoteColors.ghostIndigo),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
