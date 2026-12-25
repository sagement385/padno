import 'dart:convert';
import 'dart:ui';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../models/note_models.dart';
import 'timely_ai_service.dart';

class CopilotDecisionResult {
  const CopilotDecisionResult({
    required this.decisionType,
    required this.transcriptSegment,
    this.suggestion,
    this.boardPromptMessage,
    this.usedLiveGeminiApi = false,
  });

  final CopilotDecisionType decisionType;
  final TranscriptSegment transcriptSegment;
  final GhostInkSuggestion? suggestion;
  final String? boardPromptMessage;
  final bool usedLiveGeminiApi;
}

class SimulatedLectureCue {
  const SimulatedLectureCue({
    required this.spokenText,
    required this.defaultDecision,
    required this.ghostText,
    required this.rationale,
    required this.isExamCritical,
    this.boardHint,
  });

  final String spokenText;
  final CopilotDecisionType defaultDecision;
  final String ghostText;
  final String rationale;
  final bool isExamCritical;
  final String? boardHint;
}

/// Real-time "Sky Dive" Slot-Aware Multimodal Decision Engine.
/// Understands:
/// (1) Current PDF Slide text + intentional blank underlines / equation derivation gaps (`blankSlots`),
/// (2) User live pen strokes, cursor coordinates & writing pauses,
/// (3) Live professor speech stream (On-Device STT or interactive demo/manual speech).
/// Snaps Ghost Ink directly onto open slide blanks when matched, or avoids the user's Active Writing Zone.
class LiveCopilotEngine {
  static const _uuid = Uuid();

  /// Realistic Applied Thermodynamics Ch.14 (Psychrometrics) professor lecture cues!
  static const List<SimulatedLectureCue> demoLectureStream = [
    SimulatedLectureCue(
      spokenText: '자, 출석 체크 마감했고 12주차 과제 파일은 LMS에 올려두었습니다.',
      defaultDecision: CopilotDecisionType.wait,
      ghostText: '',
      rationale: '행정 안내로 판단 → 필기 방해 방지를 위해 침묵(WAIT) 유지',
      isExamCritical: false,
    ),
    SimulatedLectureCue(
      spokenText: '습공기에서 건공기와 수증기 혼합물은 이상기체 가정(Ideal Gases)을 따릅니다. 그래서 9페이지 마지막 빈칸에는 ideal gases를 적으시면 됩니다.',
      defaultDecision: CopilotDecisionType.fillBlank,
      ghostText: 'ideal gases (이상기체 혼합물)',
      rationale: '강의안 밑줄 빈칸 슬롯 매칭 → 해당 빈칸 좌표에 Ghost Ink 직접 기입',
      isExamCritical: false,
    ),
    SimulatedLectureCue(
      spokenText: '칠판에 적는 에너지 평형식을 보세요. 제습기에서 냉각 코일로 열이 빠져나가므로 Q̇_cv / ṁ_a 값은 항상 음수(-)가 나옵니다. 이 식 유도 과정은 기말고사에 반드시 출제합니다!',
      defaultDecision: CopilotDecisionType.flagExam,
      ghostText: '★ 기말고사 출제! 제습기 열전달 Q̇_cv/ṁ_a < 0 (음수)\n= (h_a2 − h_a1) + ω_2·h_g2 − ω_1·h_g1 + (ω_1 − ω_2)·h_f(T_2)',
      rationale: '시험 출제 언급 + 칠판 판서 수식 감지 → ★ 강조 Ghost Ink + 판서 촬영 제안',
      isExamCritical: true,
      boardHint: '교수님이 칠판에 제습기 에너지 평형식을 판서했습니다. 판서 스냅샷을 찍어 옮길까요?',
    ),
    SimulatedLectureCue(
      spokenText: '습공기선도(Psychrometric Chart) 44페이지 예제에서 건구온도 30도, 습구온도 25도 교점을 읽으면 상대습도는 약 67%, 절대습도 ω는 0.018, 엔탈피는 약 76 kJ/kg입니다.',
      defaultDecision: CopilotDecisionType.fillBlank,
      ghostText: '선도 판독 (T_db=30°C, T_wb=25°C):\n• φ ≈ 67%  |  ω ≈ 0.018 kg_v/kg_a\n• h ≈ 76.2 kJ/kg_a',
      rationale: '습공기선도 판독 수치 감지 → 차트 인접 여백/슬롯에 깔끔하게 정리',
      isExamCritical: false,
    ),
    SimulatedLectureCue(
      spokenText: '노점온도(Dew Point Temperature) 이하로 냉각되면 응축(Condensation)이 시작됩니다. 이때 냉각 초기에는 수증기 분압 p_v가 일정하게 유지되다가 포화선에 닿는 지점이 바로 state d입니다.',
      defaultDecision: CopilotDecisionType.completeAtCursor,
      ghostText: '→ 냉각 1단계: p_v = 일정 (수직/등압 이동 → state d 도달)\n→ T < T_dp 부터 수증기 응축 시작!',
      rationale: '사용자 최근 필기 위치 기반 맥락 이어쓰기 보완',
      isExamCritical: false,
    ),
  ];

  /// Evaluates a live lecture chunk against the active page's blank slots + user's pen state.
  Future<CopilotDecisionResult> evaluateLiveChunk({
    required NotePage page,
    required int pageIndex,
    required String transcriptChunk,
    required Offset? lastUserPenPos,
    required bool userRecentlyPausedAfterWriting,
    required String handwritingStyleId,
    required int audioTimestampMs,
    required String geminiApiKey,
    AppSettingsState? settings,
    List<InkStroke> recentStrokes = const [],
    SimulatedLectureCue? demoCue,
  }) async {
    // 1. First check if the speech or user's pen proximity matches an unfilled SlideBlankSlot!
    final matchedSlot = _matchUnfilledBlankSlot(
      page: page,
      transcriptChunk: transcriptChunk,
      lastUserPenPos: lastUserPenPos,
    );

    final Offset targetPos = matchedSlot != null
        ? Offset(matchedSlot.x, matchedSlot.y)
        : _findSafeNonOverlappingPosition(
            page: page,
            lastUserPenPos: lastUserPenPos,
            preferNearUser: userRecentlyPausedAfterWriting,
          );

    // 2. Primary Live AI Path: 전남대 타임리 AI (Timely API) / Unified FastAPI Multimodal Proxy
    if (settings != null) {
      try {
        final timely = await TimelyAiService.evaluateInlineCopilot(
          page: page,
          transcriptChunk: transcriptChunk,
          userPaused: userRecentlyPausedAfterWriting,
          matchedSlotLabel: matchedSlot?.label,
          recentStrokes: recentStrokes,
          settings: settings,
        );
        if (timely != null) {
          final decision = _parseDecision(timely.decision);
          final segment = TranscriptSegment(
            id: _uuid.v4(),
            timestampMs: audioTimestampMs,
            text: transcriptChunk,
            pageIndex: pageIndex,
            decisionType: decision,
            decisionSummary: '${timely.rationale} (${timely.model})',
            wasExamHint: timely.isExamCritical,
          );
          GhostInkSuggestion? suggestion;
          if (decision != CopilotDecisionType.wait &&
              timely.ghostText.isNotEmpty) {
            suggestion = GhostInkSuggestion(
              id: _uuid.v4(),
              decisionType: decision,
              text: timely.ghostText,
              rationale: '${timely.rationale} · Timely AI (${timely.model})',
              x: targetPos.dx,
              y: targetPos.dy,
              anchorX: matchedSlot == null ? lastUserPenPos?.dx : null,
              anchorY: matchedSlot == null ? lastUserPenPos?.dy : null,
              targetSlotId: matchedSlot?.id,
              audioTimestampMs: audioTimestampMs,
              confidence: 0.96,
              status: GhostInkStatus.pending,
              isExamCritical: timely.isExamCritical,
              handwritingStyleId: handwritingStyleId,
              createdAtMs: DateTime.now().millisecondsSinceEpoch,
            );
          }
          return CopilotDecisionResult(
            decisionType: decision,
            transcriptSegment: segment,
            suggestion: suggestion,
            boardPromptMessage:
                timely.boardHint.isNotEmpty ? timely.boardHint : null,
            usedLiveGeminiApi: true,
          );
        }
      } catch (_) {
        // Gracefully fall through to direct Gemini or local engine
      }
    }

    // 3. Direct Google Gemini API Path (only when direct AIza key is explicitly set)
    if (geminiApiKey.trim().startsWith('AIza')) {
      try {
        final live = await _callGeminiDecisionApi(
          apiKey: geminiApiKey.trim(),
          page: page,
          pageIndex: pageIndex,
          transcriptChunk: transcriptChunk,
          userPaused: userRecentlyPausedAfterWriting,
          matchedSlot: matchedSlot,
          targetPos: targetPos,
          anchorPos: lastUserPenPos,
          handwritingStyleId: handwritingStyleId,
          audioTimestampMs: audioTimestampMs,
        );
        if (live != null) return live;
      } catch (_) {
        // Fallback to local contextual engine cleanly
      }
    }

    // 3. Slot-Aware On-Device Contextual Engine
    return _evaluateLocally(
      page: page,
      pageIndex: pageIndex,
      transcriptChunk: transcriptChunk,
      matchedSlot: matchedSlot,
      targetPos: targetPos,
      lastUserPenPos: lastUserPenPos,
      userPaused: userRecentlyPausedAfterWriting,
      handwritingStyleId: handwritingStyleId,
      audioTimestampMs: audioTimestampMs,
      demoCue: demoCue,
    );
  }

  /// Detects if an unfilled blank underline / equation gap on the current slide matches
  /// either the spoken keywords OR the user's pen hovering/writing right inside that gap!
  SlideBlankSlot? _matchUnfilledBlankSlot({
    required NotePage page,
    required String transcriptChunk,
    required Offset? lastUserPenPos,
  }) {
    final slots = page.slideContent?.blankSlots ?? const [];
    if (slots.isEmpty) return null;

    final filledIds = <String>{
      ...page.textAnnotations
          .where((t) => t.targetSlotId != null)
          .map((t) => t.targetSlotId!),
      ...page.ghostSuggestions
          .where((g) =>
              g.targetSlotId != null && g.status == GhostInkStatus.pending)
          .map((g) => g.targetSlotId!),
    };

    final openSlots = slots.where((s) => !filledIds.contains(s.id)).toList();
    if (openSlots.isEmpty) return null;

    final lower = transcriptChunk.toLowerCase();

    // Priority 1: Exact keyword match in professor's speech
    for (final slot in openSlots) {
      for (final kw in slot.keywords) {
        if (lower.contains(kw.toLowerCase())) {
          return slot;
        }
      }
    }

    // Priority 2: User just wrote inside/near a specific blank slot and paused
    if (lastUserPenPos != null) {
      for (final slot in openSlots) {
        if (slot.rect.inflate(48).contains(lastUserPenPos)) {
          return slot;
        }
      }
    }

    return null;
  }

  Offset _findSafeNonOverlappingPosition({
    required NotePage page,
    required Offset? lastUserPenPos,
    required bool preferNearUser,
  }) {
    final double baseX = page.cornellMarginEnabled ? 678.0 : 580.0;
    const double activeZoneRadius = 82.0;

    final occupiedRects = <Rect>[];
    for (final t in page.textAnnotations) {
      occupiedRects.add(Rect.fromLTWH(t.x, t.y, 260, 74));
    }
    for (final g in page.ghostSuggestions) {
      if (g.status == GhostInkStatus.pending) {
        occupiedRects.add(Rect.fromLTWH(g.x, g.y, 260, 78));
      }
    }
    for (final s in page.strokes) {
      if (s.points.isNotEmpty) {
        occupiedRects.add(s.bounds.inflate(14));
      }
    }

    bool collides(Offset candidate) {
      final box = Rect.fromLTWH(candidate.dx, candidate.dy, 250, 72);
      if (lastUserPenPos != null &&
          (candidate - lastUserPenPos).distance < activeZoneRadius) {
        return true;
      }
      for (final r in occupiedRects) {
        if (box.overlaps(r)) return true;
      }
      return false;
    }

    if (preferNearUser && lastUserPenPos != null) {
      final nearCandidates = [
        Offset((lastUserPenPos.dx + 18).clamp(48, 660),
            (lastUserPenPos.dy + 68).clamp(110, 560)),
        Offset(baseX, (lastUserPenPos.dy - 12).clamp(90, 520)),
      ];
      for (final c in nearCandidates) {
        if (!collides(c)) return c;
      }
    }

    for (double y = 110; y <= 530; y += 94) {
      final slot = Offset(baseX, y);
      if (!collides(slot)) return slot;
    }

    final stackOffset = (page.ghostSuggestions.length % 4) * 28.0;
    return Offset(baseX, 460 + stackOffset);
  }

  Future<CopilotDecisionResult?> _callGeminiDecisionApi({
    required String apiKey,
    required NotePage page,
    required int pageIndex,
    required String transcriptChunk,
    required bool userPaused,
    required SlideBlankSlot? matchedSlot,
    required Offset targetPos,
    required Offset? anchorPos,
    required String handwritingStyleId,
    required int audioTimestampMs,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-lite:generateContent',
    );

    final slideContext =
        page.slideContent?.fullContextText ?? '자유 노트 페이지 (슬라이드 텍스트 없음)';
    final existingNotes = page.textAnnotations.map((e) => e.text).join(' | ');

    final prompt = '''
당신은 대학 강의 실시간 필기 보조(Padno)의 의사결정 엔진입니다.
교수님의 최근 발화, 현재 PDF 슬라이드 내용 및 빈칸 슬롯, 사용자의 실시간 필기 상태를 보고 아래 6개 액션 중 하나를 JSON으로만 응답하세요.
- WAIT: 잡담/출석/중복 설명 → 방해 금지
- FILL_BLANK: 강의안의 밑줄 빈칸(____) 또는 수식 유도 빈 공간에 정확히 채워 넣을 답/공식
- COMPLETE_AT_CURSOR: 사용자가 필기를 멈춘 직후 이어서 보완할 핵심 내용
- ANNOTATE_SLIDE: 슬라이드에 없는 구두 설명/예외/물리적 직관을 2~3줄 손글씨로 정리
- FLAG_EXAM: 시험 출제/과제/필수 암기 강조 포착
- CAPTURE_BOARD_HINT: 칠판 판서/수식/선도 언급 감지

[현재 슬라이드]
$slideContext

[매칭된 빈칸 슬롯]
${matchedSlot?.label ?? '없음'}

[이미 적힌 필기]
$existingNotes

[사용자 필기 멈춤 여부]: $userPaused
[최근 교수님 발화]: "$transcriptChunk"

반드시 JSON만 출력하세요:
{"decision":"WAIT|FILL_BLANK|COMPLETE_AT_CURSOR|ANNOTATE_SLIDE|FLAG_EXAM|CAPTURE_BOARD_HINT","ghost_text":"자연스러운 손글씨 노트/수식 (WAIT면 빈문자열)","rationale":"판단 근거 1줄","is_exam_critical":false,"board_hint":"판서 언급 시 짧은 제안 또는 빈문자열"}
''';

    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey,
          },
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': prompt}
                ]
              }
            ],
            'generationConfig': {
              'temperature': 0.2,
              'maxOutputTokens': 260,
              'responseMimeType': 'application/json',
            },
          }),
        )
        .timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) return null;

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = body['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) return null;
    final text = ((candidates.first as Map<String, dynamic>)['content']
            as Map<String, dynamic>)['parts'][0]['text'] as String;

    final parsed = jsonDecode(text.trim()) as Map<String, dynamic>;
    final decision = _parseDecision(
      (parsed['decision'] as String? ?? 'WAIT').toUpperCase(),
    );
    final ghostText = (parsed['ghost_text'] as String? ?? '').trim();
    final rationale = (parsed['rationale'] as String? ?? '실시간 맥락 판단').trim();
    final isExam = parsed['is_exam_critical'] as bool? ??
        decision == CopilotDecisionType.flagExam;
    final boardHint = (parsed['board_hint'] as String? ?? '').trim();

    final segment = TranscriptSegment(
      id: _uuid.v4(),
      timestampMs: audioTimestampMs,
      text: transcriptChunk,
      pageIndex: pageIndex,
      decisionType: decision,
      decisionSummary: rationale,
      wasExamHint: isExam,
    );

    GhostInkSuggestion? suggestion;
    if (decision != CopilotDecisionType.wait && ghostText.isNotEmpty) {
      suggestion = GhostInkSuggestion(
        id: _uuid.v4(),
        decisionType: decision,
        text: ghostText,
        rationale: rationale,
        x: targetPos.dx,
        y: targetPos.dy,
        anchorX: matchedSlot == null ? anchorPos?.dx : null,
        anchorY: matchedSlot == null ? anchorPos?.dy : null,
        targetSlotId: matchedSlot?.id,
        audioTimestampMs: audioTimestampMs,
        confidence: 0.95,
        status: GhostInkStatus.pending,
        isExamCritical: isExam,
        handwritingStyleId: handwritingStyleId,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    }

    return CopilotDecisionResult(
      decisionType: decision,
      transcriptSegment: segment,
      suggestion: suggestion,
      boardPromptMessage: boardHint.isNotEmpty ? boardHint : null,
      usedLiveGeminiApi: true,
    );
  }

  CopilotDecisionResult _evaluateLocally({
    required NotePage page,
    required int pageIndex,
    required String transcriptChunk,
    required SlideBlankSlot? matchedSlot,
    required Offset targetPos,
    required Offset? lastUserPenPos,
    required bool userPaused,
    required String handwritingStyleId,
    required int audioTimestampMs,
    SimulatedLectureCue? demoCue,
  }) {
    final lower = transcriptChunk.toLowerCase();

    CopilotDecisionType decision;
    String ghostText;
    String rationale;
    bool isExam;
    String? boardHint;

    if (matchedSlot != null &&
        !(lower.contains('출석') || lower.contains('과제 파일'))) {
      isExam = lower.contains('시험') ||
          lower.contains('중간') ||
          lower.contains('기말') ||
          lower.contains('별표');
      decision =
          isExam ? CopilotDecisionType.flagExam : CopilotDecisionType.fillBlank;
      ghostText = isExam
          ? '★ 시험 출제! ${matchedSlot.expectedHandwriting}'
          : matchedSlot.expectedHandwriting;
      rationale =
          '강의안 [${matchedSlot.label}] 빈칸 좌표 자동 인식 → 인라인 Ghost Ink 스냅';
      boardHint = (lower.contains('칠판') || lower.contains('판서'))
          ? '교수님이 칠판 수식 판서를 언급했습니다. 원탭 스캔으로 옮길까요?'
          : null;
    } else if (demoCue != null) {
      decision = (userPaused &&
              demoCue.defaultDecision == CopilotDecisionType.annotateSlide)
          ? CopilotDecisionType.completeAtCursor
          : demoCue.defaultDecision;
      ghostText = demoCue.ghostText;
      rationale = demoCue.rationale;
      isExam = demoCue.isExamCritical;
      boardHint = demoCue.boardHint;
    } else if (lower.contains('시험') ||
        lower.contains('중간') ||
        lower.contains('기말') ||
        lower.contains('별표') ||
        lower.contains('중요') ||
        lower.contains('exam')) {
      decision = CopilotDecisionType.flagExam;
      ghostText = '★ 시험 강조 포인트!\n${_condenseToNote(transcriptChunk)}';
      rationale = '시험/중요 키워드 감지 → ★ 강조 Ghost Ink 생성';
      isExam = true;
    } else if (lower.contains('칠판') ||
        lower.contains('판서') ||
        lower.contains('수식') ||
        lower.contains('선도') ||
        lower.contains('그래프') ||
        lower.contains('board')) {
      decision = CopilotDecisionType.captureBoardHint;
      ghostText = '※ 판서/선도 연계 메모:\n${_condenseToNote(transcriptChunk)}';
      rationale = '칠판 판서 언급 감지 → 카메라 스냅샷 제안';
      isExam = false;
      boardHint = '교수님이 칠판 판서를 언급했습니다. 원탭으로 판서를 촬영해 수식을 추출할까요?';
    } else if (lower.contains('출석') ||
        lower.contains('쉬는 시간') ||
        lower.contains('과제 제출') ||
        transcriptChunk.trim().length < 12) {
      decision = CopilotDecisionType.wait;
      ghostText = '';
      rationale = '비핵심 발화(행정/짧은 말)로 판단 → 침묵 유지';
      isExam = false;
    } else if (userPaused && lastUserPenPos != null) {
      decision = CopilotDecisionType.completeAtCursor;
      ghostText = '→ 이어쓰기 보완:\n${_condenseToNote(transcriptChunk)}';
      rationale = '사용자 필기 멈춤 위치 감지 → 인접 여백 자동 보완';
      isExam = false;
    } else {
      decision = CopilotDecisionType.annotateSlide;
      ghostText = '• 핵심 정리:\n${_condenseToNote(transcriptChunk)}';
      rationale = '슬라이드 문맥 연계 구두 설명 요약 배치';
      isExam = false;
    }

    final segment = TranscriptSegment(
      id: _uuid.v4(),
      timestampMs: audioTimestampMs,
      text: transcriptChunk,
      pageIndex: pageIndex,
      decisionType: decision,
      decisionSummary: rationale,
      wasExamHint: isExam,
    );

    GhostInkSuggestion? suggestion;
    if (decision != CopilotDecisionType.wait && ghostText.isNotEmpty) {
      suggestion = GhostInkSuggestion(
        id: _uuid.v4(),
        decisionType: decision,
        text: ghostText,
        rationale: rationale,
        x: targetPos.dx,
        y: targetPos.dy,
        anchorX: matchedSlot == null ? (lastUserPenPos?.dx ?? 520.0) : null,
        anchorY: matchedSlot == null ? (lastUserPenPos?.dy ?? (targetPos.dy + 18)) : null,
        targetSlotId: matchedSlot?.id,
        audioTimestampMs: audioTimestampMs,
        confidence: matchedSlot != null ? 0.96 : 0.91,
        status: GhostInkStatus.pending,
        isExamCritical: isExam,
        handwritingStyleId: handwritingStyleId,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    }

    return CopilotDecisionResult(
      decisionType: decision,
      transcriptSegment: segment,
      suggestion: suggestion,
      boardPromptMessage: boardHint,
      usedLiveGeminiApi: false,
    );
  }

  String _condenseToNote(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.length <= 62) return cleaned;
    return '${cleaned.substring(0, 60)}…';
  }

  CopilotDecisionType _parseDecision(String value) {
    switch (value) {
      case 'FILL_BLANK':
        return CopilotDecisionType.fillBlank;
      case 'COMPLETE_AT_CURSOR':
        return CopilotDecisionType.completeAtCursor;
      case 'ANNOTATE_SLIDE':
        return CopilotDecisionType.annotateSlide;
      case 'FLAG_EXAM':
        return CopilotDecisionType.flagExam;
      case 'CAPTURE_BOARD_HINT':
        return CopilotDecisionType.captureBoardHint;
      default:
        return CopilotDecisionType.wait;
    }
  }
}
