import 'package:material_ui/material_ui.dart';
import '../models/note_models.dart';
import '../theme/skynote_theme.dart';
import 'handwritten_math_widget.dart';

/// State for the interactive draggable/resizable AI handwriting box on a page.
class AiHandwritingBoxState {
  const AiHandwritingBoxState({
    this.visible = false,
    this.x = 520.0,
    this.y = 140.0,
    this.width = 360.0,
    this.height = 170.0,
    this.text = '',
    this.fontSize = 16.5,
    this.opacity = 0.72,
    this.colorValue = 0xFF1D4ED8,
    this.handwritingStyleId = 'my_handwriting',
    this.isGenerating = false,
    this.sourceLabel = '',
  });

  final bool visible;
  final double x;
  final double y;
  final double width;
  final double height;
  final String text;
  final double fontSize;
  final double opacity;
  final int colorValue;
  final String handwritingStyleId;
  final bool isGenerating;
  final String sourceLabel;

  Color get color => Color(colorValue);

  AiHandwritingBoxState copyWith({
    bool? visible,
    double? x,
    double? y,
    double? width,
    double? height,
    String? text,
    double? fontSize,
    double? opacity,
    int? colorValue,
    String? handwritingStyleId,
    bool? isGenerating,
    String? sourceLabel,
  }) =>
      AiHandwritingBoxState(
        visible: visible ?? this.visible,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
        text: text ?? this.text,
        fontSize: fontSize ?? this.fontSize,
        opacity: opacity ?? this.opacity,
        colorValue: colorValue ?? this.colorValue,
        handwritingStyleId: handwritingStyleId ?? this.handwritingStyleId,
        isGenerating: isGenerating ?? this.isGenerating,
        sourceLabel: sourceLabel ?? this.sourceLabel,
      );
}

/// Draggable and resizable AI handwriting box overlay placed directly on the page canvas.
class AiHandwritingBoxOverlay extends StatelessWidget {
  const AiHandwritingBoxOverlay({
    super.key,
    required this.state,
    required this.calibration,
    required this.darkTheme,
    required this.onChanged,
    required this.onConfirmToPage,
    required this.onClose,
  });

  final AiHandwritingBoxState state;
  final HandwritingCalibration calibration;
  final bool darkTheme;
  final ValueChanged<AiHandwritingBoxState> onChanged;
  final VoidCallback onConfirmToPage;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    if (!state.visible) return const SizedBox.shrink();

    final accent = SkyNoteColors.ghostIndigo;
    final boxBg = darkTheme
        ? const Color(0xFF1B2135).withValues(alpha: 0.72)
        : const Color(0xFFEEF2FF).withValues(alpha: 0.62);
    final effectiveInk = (darkTheme && state.colorValue == 0xFF1E2430)
        ? SkyNoteColors.inkPrimaryDark
        : state.color;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Main draggable AI box
        Positioned(
          left: state.x,
          top: state.y,
          width: state.width,
          height: state.height,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) {
              onChanged(
                state.copyWith(
                  x: (state.x + d.delta.dx).clamp(12.0, 980.0 - state.width),
                  y: (state.y + d.delta.dy).clamp(28.0, 668.0 - state.height),
                ),
              );
            },
            child: Container(
              decoration: BoxDecoration(
                color: boxBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: accent.withValues(alpha: 0.72),
                  width: 1.6,
                ),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.14),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top grip & action header
                  Container(
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: darkTheme ? 0.34 : 0.14),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(12),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.open_with_rounded,
                          size: 13,
                          color: darkTheme ? Colors.white70 : accent,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            state.sourceLabel.isNotEmpty
                                ? 'AI 필기 박스 · ${state.sourceLabel}'
                                : 'AI 필기 박스 (드래그 이동)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: darkTheme ? Colors.white : accent,
                            ),
                          ),
                        ),
                        if (state.text.trim().isNotEmpty)
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: onConfirmToPage,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: accent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                '✓ 확정',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(width: 4),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: onClose,
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(
                              Icons.close_rounded,
                              size: 14,
                              color: darkTheme ? Colors.white70 : accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Box handwriting preview body
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 16, 10),
                      child: state.isGenerating
                          ? Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: accent,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'AI 필기 생성 중...',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: darkTheme ? Colors.white70 : accent,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : state.text.trim().isEmpty
                              ? Center(
                                  child: Text(
                                    '원하는 위치·크기로 맞춘 뒤\n왼쪽 AI 패널에서 내용을 생성하세요',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.45,
                                      color: darkTheme
                                          ? Colors.white54
                                          : accent.withValues(alpha: 0.72),
                                    ),
                                  ),
                                )
                              : SingleChildScrollView(
                                  child: Opacity(
                                    opacity: state.opacity.clamp(0.25, 1.0),
                                    child: HandwrittenMathText(
                                      text: state.text,
                                      presetId: state.handwritingStyleId,
                                      color: effectiveInk,
                                      fontSize: state.fontSize,
                                      calibration: calibration,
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

        // Bottom-right corner resize handle
        Positioned(
          left: (state.x + state.width - 11).clamp(40.0, 976.0),
          top: (state.y + state.height - 11).clamp(40.0, 656.0),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) {
              final nextW = (state.width + d.delta.dx)
                  .clamp(180.0, 988.0 - state.x);
              final nextH = (state.height + d.delta.dy)
                  .clamp(96.0, 668.0 - state.y);
              onChanged(state.copyWith(width: nextW, height: nextH));
            },
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: accent,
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
      ],
    );
  }
}
