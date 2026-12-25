import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import '../models/note_models.dart';
import '../services/handwriting_learning_service.dart';
import '../theme/skynote_theme.dart';
import '../widgets/handwritten_math_widget.dart';
import '../widgets/ink_renderer.dart';

class HandwritingCalibrationScreen extends StatefulWidget {
  const HandwritingCalibrationScreen({
    super.key,
    required this.selectedPresetId,
    required this.calibration,
    required this.onSaved,
  });

  final String selectedPresetId;
  final HandwritingCalibration calibration;
  final void Function(String presetId, HandwritingCalibration calibration)
      onSaved;

  @override
  State<HandwritingCalibrationScreen> createState() =>
      _HandwritingCalibrationScreenState();
}

class _HandwritingCalibrationScreenState
    extends State<HandwritingCalibrationScreen> {
  late String _selectedId = widget.selectedPresetId;
  late HandwritingCalibration _cal = widget.calibration;
  int _seedStepIndex = 0;

  final List<List<Offset>> _sampleStrokes = [];
  List<Offset> _currentStroke = [];
  final ValueNotifier<int> _padTick = ValueNotifier<int>(0);
  int? _padPointerId;

  @override
  void dispose() {
    _padTick.dispose();
    super.dispose();
  }

  void _completeCurrentSeedStep() {
    if (_sampleStrokes.isEmpty) return;

    var sumDx = 0.0;
    var sumDy = 0.0;
    var verticalSegments = 0;
    for (final s in _sampleStrokes) {
      if (s.length < 2) continue;
      final dx = s.last.dx - s.first.dx;
      final dy = s.last.dy - s.first.dy;
      if (dy.abs() > 8 && dy.abs() > dx.abs() * 0.7) {
        sumDx += dx;
        sumDy += dy;
        verticalSegments++;
      }
    }

    double estimatedSlant = _cal.slantDegrees;
    if (verticalSegments > 0 && sumDy.abs() > 1) {
      final angleRad = math.atan2(sumDx, sumDy);
      estimatedSlant = (-(angleRad * 180 / math.pi)).clamp(-10.0, 6.0);
    }

    final completedSteps = math.max(_cal.seedStepsCompleted, _seedStepIndex + 1);
    final newPatterns = List<String>.from(_cal.learnedPatterns);
    if (_seedStepIndex == 0 && !newPatterns.contains('한글 자소(초·중·종성)')) {
      newPatterns.insert(0, '한글 자소(초·중·종성)');
    } else if (_seedStepIndex == 1 && !newPatterns.contains('한영 혼용')) {
      newPatterns.insert(0, '한영 혼용');
    } else if (_seedStepIndex == 2 && !newPatterns.contains('분수·첨자 수식')) {
      newPatterns.insert(0, '분수·첨자 수식');
    }

    setState(() {
      _selectedId = 'my_handwriting';
      _cal = _cal.copyWith(
        slantDegrees: double.parse(estimatedSlant.toStringAsFixed(1)),
        isCalibrated: true,
        sampleStrokeCount: _cal.sampleStrokeCount + _sampleStrokes.length,
        seedStepsCompleted: completedSteps,
        learnedPatterns: newPatterns,
      );
      _sampleStrokes.clear();
      _currentStroke.clear();
      if (_seedStepIndex < HandwritingLearningService.coldStartPrompts.length - 1) {
        _seedStepIndex++;
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '시드 단계 반영 완료! 내 필기체 싱크로율 ${_cal.syncPercent}% (기울기 ${_cal.slantDegrees}°)',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '내 필기체 설정',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: SkyNoteColors.ghostIndigo,
              ),
              onPressed: () {
                widget.onSaved(_selectedId, _cal);
                Navigator.of(context).pop();
              },
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('적용하기'),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 860;
          final leftPane = _buildPresetAndSyncPane(isDark);
          final rightPane = _buildCalibrationLab(isDark);
          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 5, child: leftPane),
                const VerticalDivider(width: 1),
                Expanded(flex: 6, child: rightPane),
              ],
            );
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                leftPane,
                const SizedBox(height: 16),
                rightPane,
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildPresetAndSyncPane(bool isDark) {
    final syncRatio = _cal.syncPercent / 100.0;

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
      children: [
        // Continuous Adaptation Evolution Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF312E81), Color(0xFF4F46E5)],
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_graph_rounded,
                    color: Colors.white,
                    size: 19,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '내 필기체 지속 진화 상태 (On-Device)',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '싱크로율 ${_cal.syncPercent}%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: syncRatio,
                  minHeight: 7,
                  backgroundColor: Colors.white.withValues(alpha: 0.22),
                  color: const Color(0xFF34D399),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '• 초기 시드 완료: ${_cal.seedStepsCompleted} / 3단계   • 수업 중 자동 채굴: ${_cal.harvestedStrokeCount}획\n'
                '• 악필 오염 필터 차단: ${_cal.rejectedSloppyCount}획 (휘갈김·밑줄 자동 제외)\n'
                '※ 내 필기 학습 데이터는 오직 기기 로컬에만 보관됩니다.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.88),
                  fontSize: 11.5,
                  height: 1.48,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: _cal.learnedPatterns
                    .take(6)
                    .map(
                      (p) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          p,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          '필기체 스타일 선택',
          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        ...HandwritingPreset.presets.map((preset) {
          final selected = preset.id == _selectedId;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _selectedId = preset.id),
              child: Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: selected
                      ? (isDark
                          ? SkyNoteColors.ghostSurfaceDark
                          : SkyNoteColors.ghostSurfaceLight)
                      : Theme.of(context).cardTheme.color,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selected
                        ? SkyNoteColors.ghostIndigo
                        : Colors.grey.withValues(alpha: 0.25),
                    width: selected ? 1.8 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          selected
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          size: 19,
                          color: selected
                              ? SkyNoteColors.ghostIndigo
                              : Colors.grey,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            preset.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        if (preset.isCustomProfile)
                          Text(
                            '${_cal.syncPercent}%',
                            style: const TextStyle(
                              color: SkyNoteColors.ghostIndigo,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? SkyNoteColors.paperDark
                            : SkyNoteColors.paperLight,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        preset.sampleText,
                        style: SkyNoteTheme.handwritingTextStyle(
                          presetId: preset.id,
                          color: isDark
                              ? SkyNoteColors.inkPrimaryDark
                              : SkyNoteColors.inkPrimaryLight,
                          fontSize: 16,
                          customLetterSpacing: preset.isCustomProfile
                              ? _cal.letterSpacing
                              : preset.defaultLetterSpacing,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildCalibrationLab(bool isDark) {
    final currentPrompt =
        HandwritingLearningService.coldStartPrompts[_seedStepIndex];

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '90초 초기 필기체 시드 학습 (3단계)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            SegmentedButton<int>(
              showSelectedIcon: false,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                textStyle: WidgetStateProperty.all(
                  const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
              segments: const [
                ButtonSegment(value: 0, label: Text('1.한글')),
                ButtonSegment(value: 1, label: Text('2.한영')),
                ButtonSegment(value: 2, label: Text('3.수식')),
              ],
              selected: {_seedStepIndex},
              onSelectionChanged: (v) {
                setState(() {
                  _seedStepIndex = v.first;
                  _sampleStrokes.clear();
                  _currentStroke.clear();
                });
                _padTick.value++;
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.05)
                : const Color(0xFFF3F4FA),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                currentPrompt['step']!,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: SkyNoteColors.ghostIndigo,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '"${currentPrompt['prompt']!}"',
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                currentPrompt['hint']!,
                style: const TextStyle(fontSize: 11.5, color: Colors.grey),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          height: 128,
          decoration: BoxDecoration(
            color: isDark ? SkyNoteColors.paperDark : SkyNoteColors.paperLight,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: SkyNoteColors.ghostIndigo.withValues(alpha: 0.35),
              width: 1.5,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              children: [
                if (_sampleStrokes.isEmpty && _currentStroke.isEmpty)
                  Center(
                    child: Text(
                      '위 문장을 스타일러스나 손가락으로 따라 써 보세요',
                      style: TextStyle(
                        color: Colors.grey.withValues(alpha: 0.65),
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) {
                    if (_padPointerId != null &&
                        e.kind == PointerDeviceKind.touch) {
                      return;
                    }
                    _padPointerId = e.pointer;
                    _currentStroke = [e.localPosition];
                    _padTick.value++;
                  },
                  onPointerMove: (e) {
                    if (e.pointer != _padPointerId || _currentStroke.isEmpty) {
                      return;
                    }
                    final last = _currentStroke.last;
                    if ((e.localPosition - last).distance < 1.3) return;
                    _currentStroke.add(
                      SmoothInkRenderer.smoothPosition(last, e.localPosition),
                    );
                    _padTick.value++;
                  },
                  onPointerUp: (e) {
                    if (e.pointer != _padPointerId) return;
                    _padPointerId = null;
                    if (_currentStroke.isNotEmpty) {
                      setState(() {
                        _sampleStrokes.add(List<Offset>.from(_currentStroke));
                        _currentStroke = [];
                      });
                      _padTick.value++;
                    }
                  },
                  onPointerCancel: (e) {
                    if (e.pointer != _padPointerId) return;
                    _padPointerId = null;
                    _currentStroke = [];
                    _padTick.value++;
                  },
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _SamplePadPainter(
                        repaint: _padTick,
                        strokes: _sampleStrokes,
                        getCurrent: () => _currentStroke,
                        color: isDark
                            ? SkyNoteColors.inkPrimaryDark
                            : SkyNoteColors.inkPrimaryLight,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _sampleStrokes.clear();
                  _currentStroke.clear();
                });
                _padTick.value++;
              },
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('지우기'),
            ),
            const SizedBox(width: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: SkyNoteColors.ghostIndigo,
              ),
              onPressed:
                  _sampleStrokes.isEmpty ? null : _completeCurrentSeedStep,
              icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
              label: Text('이 단계 학습 반영 (${_sampleStrokes.length}획)'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          '악필 정돈 보정 & 세부 스타일',
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        _sliderRow(
          label: '정돈 보정 (${(_cal.neatnessFactor * 100).round()}%)',
          subtitle: '날것 필기체 ↔ 컨디션 좋을 때 정자체',
          value: _cal.neatnessFactor,
          min: 0.0,
          max: 1.0,
          onChanged: (v) =>
              setState(() => _cal = _cal.copyWith(neatnessFactor: v)),
        ),
        _sliderRow(
          label: '글씨 기울기 (${_cal.slantDegrees.toStringAsFixed(1)}°)',
          value: _cal.slantDegrees,
          min: -10,
          max: 6,
          onChanged: (v) =>
              setState(() => _cal = _cal.copyWith(slantDegrees: v)),
        ),
        _sliderRow(
          label: '자간 간격 (${_cal.letterSpacing.toStringAsFixed(2)})',
          value: _cal.letterSpacing,
          min: -0.5,
          max: 2.0,
          onChanged: (v) =>
              setState(() => _cal = _cal.copyWith(letterSpacing: v)),
        ),
        const SizedBox(height: 8),
        const Text(
          '실시간 손글씨 분수·첨자 수식 미리보기',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark
                ? SkyNoteColors.ghostSurfaceDark
                : SkyNoteColors.ghostSurfaceLight,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: SkyNoteColors.ghostIndigo.withValues(alpha: 0.45),
            ),
          ),
          child: HandwrittenMathText(
            text:
                '★ 기말 필수 유도!\nω = 0.622 · \\frac{p_v}{p - p_v}  (Dalton 법칙)\n\\frac{\\dot{Q}_{cv}}{\\dot{m}_a} = (h_{a2} − h_{a1}) + ω_2·h_{g2} − ω_1·h_{g1}',
            presetId: _selectedId,
            color: isDark
                ? const Color(0xFFC7D2FE)
                : SkyNoteColors.ghostIndigo.withValues(alpha: 0.88),
            fontSize: 17.5,
            calibration: _cal,
          ),
        ),
      ],
    );
  }

  Widget _sliderRow({
    required String label,
    String? subtitle,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          SizedBox(
            width: 170,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600)),
                if (subtitle != null)
                  Text(subtitle,
                      style: const TextStyle(fontSize: 9.5, color: Colors.grey)),
              ],
            ),
          ),
          Expanded(
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              activeColor: SkyNoteColors.ghostIndigo,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _SamplePadPainter extends CustomPainter {
  const _SamplePadPainter({
    required super.repaint,
    required this.strokes,
    required this.getCurrent,
    required this.color,
  });

  final List<List<Offset>> strokes;
  final List<Offset> Function() getCurrent;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final guide = Paint()
      ..color = Colors.grey.withValues(alpha: 0.2)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(20, size.height * 0.65),
      Offset(size.width - 20, size.height * 0.65),
      guide,
    );

    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final current = getCurrent();
    for (final s in [...strokes, if (current.isNotEmpty) current]) {
      if (s.length == 1) {
        canvas.drawCircle(s.first, 1.4, Paint()..color = color);
        continue;
      }
      if (s.length < 2) continue;
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (var i = 1; i < s.length - 1; i++) {
        final mid = Offset(
          (s[i].dx + s[i + 1].dx) * 0.5,
          (s[i].dy + s[i + 1].dy) * 0.5,
        );
        path.quadraticBezierTo(s[i].dx, s[i].dy, mid.dx, mid.dy);
      }
      path.lineTo(s.last.dx, s.last.dy);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SamplePadPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strokes.length != strokes.length;
}
