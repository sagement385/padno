import 'dart:math' as math;
import '../models/note_models.dart';

class StrokeLearningFeedback {
  const StrokeLearningFeedback({
    required this.updatedCalibration,
    required this.acceptedForLearning,
    required this.rejectionReason,
    required this.syncIncreased,
  });

  final HandwritingCalibration updatedCalibration;
  final bool acceptedForLearning;
  final String? rejectionReason;
  final bool syncIncreased;
}

/// Passive On-Device Handwriting Continuous Adaptation Engine.
/// Evaluates live strokes drawn during class, rejects sloppy scribbles / underlines
/// (악필 오염 방지 필터), and incrementally updates the user's style profile & sync percentage.
class HandwritingLearningService {
  /// Guided 90-second Cold-Start onboarding prompts covering Korean Jamo, English, and Engineering Math.
  static const List<Map<String, String>> coldStartPrompts = [
    {
      'step': '1 / 3 · 한글 자소 커버 (30초)',
      'prompt': '다람쥐 헌 쳇바퀴에 타고파',
      'hint': '초성·중성·종성 및 한글 기울기·자간 리듬을 추출합니다.',
    },
    {
      'step': '2 / 3 · 전공 한영 혼용 (30초)',
      'prompt': '습공기 압력 변화 확인 / Ideal Gas',
      'hint': '한글과 영어 대소문자 혼용 비율 및 행 간격을 맞춥니다.',
    },
    {
      'step': '3 / 3 · 공학 수식·기호 (30초)',
      'prompt': 'ω = 0.622 p_v / (p - p_v) → ★',
      'hint': '그리스 문자, 분수선, 첨자, 화살표·별표 필압 패턴을 학습합니다.',
    },
  ];

  /// Analyzes a newly drawn live lecture stroke and updates calibration via EMA
  /// while filtering out messy scribbles, long underlines, and single-dot taps.
  static StrokeLearningFeedback observeLiveStroke({
    required InkStroke stroke,
    required HandwritingCalibration current,
  }) {
    if (!stroke.tool.isPenLike || stroke.tool == DrawingTool.highlighter) {
      return StrokeLearningFeedback(
        updatedCalibration: current,
        acceptedForLearning: false,
        rejectionReason: '형광펜/비필기 도구 제외',
        syncIncreased: false,
      );
    }

    final pts = stroke.points;
    if (pts.length < 4) {
      return StrokeLearningFeedback(
        updatedCalibration: current,
        acceptedForLearning: false,
        rejectionReason: '너무 짧은 점/탭 제외',
        syncIncreased: false,
      );
    }

    final bounds = stroke.bounds;
    final aspect = bounds.height > 1 ? bounds.width / bounds.height : 99.0;

    // Sloppy / non-character filter 1a: Long horizontal underline or cross-out bar
    if (bounds.width > 120 && aspect > 6.5) {
      return StrokeLearningFeedback(
        updatedCalibration: current.copyWith(
          rejectedSloppyCount: current.rejectedSloppyCount + 1,
        ),
        acceptedForLearning: false,
        rejectionReason: '밑줄/취소선 자동 제외 (악필 오염 방지)',
        syncIncreased: false,
      );
    }

    // Sloppy / non-character filter 1b: Tall vertical page-scroll or divider line
    if (bounds.height > 90 && aspect < 0.25) {
      return StrokeLearningFeedback(
        updatedCalibration: current.copyWith(
          rejectedSloppyCount: current.rejectedSloppyCount + 1,
        ),
        acceptedForLearning: false,
        rejectionReason: '세로 스크롤/구분선 자동 제외',
        syncIncreased: false,
      );
    }

    // Sloppy / non-character filter 2: Excessive average speed (frantic scribble)
    var totalDist = 0.0;
    for (var i = 1; i < pts.length; i++) {
      totalDist += (pts[i].offset - pts[i - 1].offset).distance;
    }
    final durationMs = math.max(
      16,
      pts.last.timestampMs - pts.first.timestampMs,
    );
    final pxPerMs = totalDist / durationMs;
    if (pxPerMs > 2.4 && pts.length > 10) {
      return StrokeLearningFeedback(
        updatedCalibration: current.copyWith(
          rejectedSloppyCount: current.rejectedSloppyCount + 1,
        ),
        acceptedForLearning: false,
        rejectionReason: '과속 휘갈김 획 자동 제외 (악필 필터)',
        syncIncreased: false,
      );
    }

    // Clean character-like stroke! Extract slant sample & update via gentle EMA
    var nextSlant = current.slantDegrees;
    final dx = pts.last.x - pts.first.x;
    final dy = pts.last.y - pts.first.y;
    if (dy.abs() > 10 && dy.abs() > dx.abs() * 0.65) {
      final measured = (-(math.atan2(dx, dy) * 180 / math.pi)).clamp(-9.5, 5.5);
      nextSlant = double.parse(
        (current.slantDegrees * 0.88 + measured * 0.12).toStringAsFixed(1),
      );
    }

    final prevSync = current.syncPercent;
    final updated = current.copyWith(
      slantDegrees: nextSlant,
      isCalibrated: true,
      harvestedStrokeCount: current.harvestedStrokeCount + 1,
    );

    return StrokeLearningFeedback(
      updatedCalibration: updated,
      acceptedForLearning: true,
      rejectionReason: null,
      syncIncreased: updated.syncPercent > prevSync,
    );
  }
}
