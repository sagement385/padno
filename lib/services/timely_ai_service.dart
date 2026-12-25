import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/note_models.dart';
import 'ink_crop_renderer.dart';

class TimelyProviderPreset {
  const TimelyProviderPreset({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.defaultModel,
    required this.sampleModels,
  });

  final String id;
  final String label;
  final String baseUrl;
  final String defaultModel;
  final List<String> sampleModels;

  static const List<TimelyProviderPreset> presets = [
    TimelyProviderPreset(
      id: 'timely_openai',
      label: '타임리 GPT (전남대)',
      baseUrl: 'https://hello.timelyai.io/api/v2/chat/direct/openai/v1',
      defaultModel: 'gpt-4o-mini',
      sampleModels: ['gpt-4o-mini', 'gpt-4o', 'gpt-4.1-mini'],
    ),
    TimelyProviderPreset(
      id: 'timely_google',
      label: '타임리 Gemini (전남대)',
      baseUrl: 'https://hello.timelyai.io/api/v2/chat/direct/google',
      defaultModel: 'gemini-2.5-flash',
      sampleModels: [
        'gemini-2.5-flash',
        'gemini-2.5-flash-lite',
        'gemini-2.5-pro',
      ],
    ),
    TimelyProviderPreset(
      id: 'timely_anthropic',
      label: '타임리 Claude (전남대)',
      baseUrl: 'https://hello.timelyai.io/api/v2/chat/direct/anthropic',
      defaultModel: 'claude-3-5-haiku-latest',
      sampleModels: ['claude-3-5-haiku-latest', 'claude-3-7-sonnet-latest'],
    ),
    TimelyProviderPreset(
      id: 'google_direct',
      label: 'Google 직접',
      baseUrl: 'https://generativelanguage.googleapis.com',
      defaultModel: 'gemini-2.5-flash-lite',
      sampleModels: ['gemini-2.5-flash-lite', 'gemini-2.5-flash'],
    ),
    TimelyProviderPreset(
      id: 'openai_direct',
      label: 'OpenAI 직접',
      baseUrl: 'https://api.openai.com/v1',
      defaultModel: 'gpt-4o-mini',
      sampleModels: ['gpt-4o-mini', 'gpt-4.1-mini'],
    ),
  ];

  static TimelyProviderPreset byId(String id) {
    return presets.firstWhere((p) => p.id == id, orElse: () => presets.first);
  }
}

class TimelyServerStatus {
  const TimelyServerStatus({
    required this.reachable,
    required this.configuredOnServer,
    required this.provider,
    required this.model,
  });

  final bool reachable;
  final bool configuredOnServer;
  final String provider;
  final String model;
}

class TimelyPingResult {
  const TimelyPingResult({
    required this.ok,
    required this.message,
    this.latencyMs,
    this.model,
  });

  final bool ok;
  final String message;
  final int? latencyMs;
  final String? model;
}

class TimelyVisionInkResult {
  const TimelyVisionInkResult({
    required this.ok,
    required this.usedLiveAi,
    required this.recognizedText,
    this.latexFormula = '',
    this.correctionHint = '',
    this.nextStepSuggestion = '',
    this.confidence = 0.0,
    this.provider = '',
    this.model = '',
    this.latencyMs,
    this.error,
  });

  final bool ok;
  final bool usedLiveAi;
  final String recognizedText;
  final String latexFormula;
  final String correctionHint;
  final String nextStepSuggestion;
  final double confidence;
  final String provider;
  final String model;
  final int? latencyMs;
  final String? error;
}

class TimelyInlineCopilotPayload {
  const TimelyInlineCopilotPayload({
    required this.decision,
    required this.ghostText,
    required this.rationale,
    required this.isExamCritical,
    this.boardHint = '',
    this.provider = '',
    this.model = '',
    this.latencyMs,
  });

  final String decision;
  final String ghostText;
  final String rationale;
  final bool isExamCritical;
  final String boardHint;
  final String provider;
  final String model;
  final int? latencyMs;
}

class TimelyBoxNoteResult {
  const TimelyBoxNoteResult({
    required this.text,
    required this.usedLiveAi,
    required this.sourceLabel,
  });

  final String text;
  final bool usedLiveAi;
  final String sourceLabel;
}

/// Unified AI client for Padno supporting BOTH local proxy server AND direct HTTPS calls
/// (works standalone on GitHub Pages / Netlify / iPad with a Timely, OpenAI, or Gemini token!).
class TimelyAiService {
  TimelyAiService._();

  static bool _isStaticPublicHost(String host) {
    final h = host.toLowerCase();
    return h.endsWith('.github.io') ||
        h.endsWith('.netlify.app') ||
        h.endsWith('.pages.dev') ||
        h.endsWith('.vercel.app');
  }

  static String resolveBackendOrigin(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/$'), '');
    if (kIsWeb) {
      final isLocalDefault = trimmed.isEmpty ||
          trimmed.contains('10.0.2.2') ||
          trimmed.contains('127.0.0.1') ||
          trimmed.contains('localhost');
      if (isLocalDefault) {
        if (_isStaticPublicHost(Uri.base.host)) {
          return '';
        }
        if (Uri.base.scheme == 'http' || Uri.base.scheme == 'https') {
          return Uri.base.origin;
        }
      }
    }
    if (trimmed.contains('10.0.2.2') &&
        defaultTargetPlatform != TargetPlatform.android) {
      return '';
    }
    return trimmed;
  }

  static Map<String, String> _proxyHeaders(AppSettingsState settings) => {
        'Content-Type': 'application/json',
        if (settings.aiApiKey.trim().isNotEmpty)
          'X-Padno-AI-Key': settings.aiApiKey.trim(),
      };

  /// Direct HTTPS LLM call when running standalone (GitHub Pages / Netlify / iPad native).
  static Future<(String, int)?> _callDirectHttps({
    required AppSettingsState settings,
    required String systemPrompt,
    required String userPrompt,
    String? imageBase64,
    int maxTokens = 320,
    double temperature = 0.25,
  }) async {
    final token = settings.aiApiKey.trim();
    if (token.isEmpty) return null;
    final preset = TimelyProviderPreset.byId(settings.aiBackendProvider);
    final baseUrl = (settings.aiBaseUrl.trim().isEmpty
            ? preset.baseUrl
            : settings.aiBaseUrl.trim())
        .replaceAll(RegExp(r'/$'), '');
    if (!baseUrl.startsWith('https://')) return null;
    final model = settings.aiModelName.trim().isEmpty
        ? preset.defaultModel
        : settings.aiModelName.trim();

    final sw = Stopwatch()..start();

    // 1. OpenAI-compatible (Timely OpenAI / Direct OpenAI)
    if (settings.aiBackendProvider == 'timely_openai' ||
        settings.aiBackendProvider == 'openai_direct') {
      final dynamic userContent = imageBase64 != null
          ? [
              {'type': 'text', 'text': userPrompt},
              {
                'type': 'image_url',
                'image_url': {'url': 'data:image/png;base64,$imageBase64'},
              },
            ]
          : userPrompt;

      final resp = await http
          .post(
            Uri.parse('$baseUrl/chat/completions'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'model': model,
              'messages': [
                {'role': 'system', 'content': systemPrompt},
                {'role': 'user', 'content': userContent},
              ],
              'temperature': temperature,
              'max_tokens': maxTokens,
            }),
          )
          .timeout(const Duration(seconds: 16));
      if (resp.statusCode != 200) {
        throw Exception('HTTP_${resp.statusCode}');
      }
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      final choices = j['choices'] as List<dynamic>? ?? const [];
      if (choices.isEmpty) return null;
      final content =
          ((choices.first as Map<String, dynamic>)['message']?['content'] ?? '')
              .toString()
              .trim();
      sw.stop();
      return (content, sw.elapsedMilliseconds);
    }

    // 2. Google Gemini compatible (Timely Google / Direct Google)
    if (settings.aiBackendProvider == 'timely_google' ||
        settings.aiBackendProvider == 'google_direct') {
      final url = baseUrl.contains('/v1beta')
          ? '$baseUrl/models/$model:generateContent'
          : '$baseUrl/v1beta/models/$model:generateContent';
      final parts = <Map<String, dynamic>>[
        {'text': '$systemPrompt\n\n$userPrompt'},
        if (imageBase64 != null)
          {
            'inline_data': {'mime_type': 'image/png', 'data': imageBase64},
          },
      ];
      final resp = await http
          .post(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': token,
            },
            body: jsonEncode({
              'contents': [
                {'parts': parts}
              ],
              'generationConfig': {
                'temperature': temperature,
                'maxOutputTokens': maxTokens,
              },
            }),
          )
          .timeout(const Duration(seconds: 16));
      if (resp.statusCode != 200) {
        throw Exception('HTTP_${resp.statusCode}');
      }
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      final cands = j['candidates'] as List<dynamic>? ?? const [];
      if (cands.isEmpty) return null;
      final resParts =
          (cands.first as Map<String, dynamic>)['content']?['parts']
                  as List<dynamic>? ??
              const [];
      final text =
          resParts.map((p) => (p['text'] ?? '').toString()).join().trim();
      sw.stop();
      return (text, sw.elapsedMilliseconds);
    }

    // 3. Anthropic Claude compatible (Timely Anthropic)
    final dynamic anthContent = imageBase64 != null
        ? [
            {
              'type': 'image',
              'source': {
                'type': 'base64',
                'media_type': 'image/png',
                'data': imageBase64,
              },
            },
            {'type': 'text', 'text': userPrompt},
          ]
        : userPrompt;

    final resp = await http
        .post(
          Uri.parse('$baseUrl/v1/messages'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': token,
            'anthropic-version': '2023-06-01',
          },
          body: jsonEncode({
            'model': model,
            'max_tokens': maxTokens,
            'temperature': temperature,
            'system': systemPrompt,
            'messages': [
              {'role': 'user', 'content': anthContent}
            ],
          }),
        )
        .timeout(const Duration(seconds: 16));
    if (resp.statusCode != 200) {
      throw Exception('HTTP_${resp.statusCode}');
    }
    final j = jsonDecode(resp.body) as Map<String, dynamic>;
    final blocks = j['content'] as List<dynamic>? ?? const [];
    final text = blocks
        .where((b) => b['type'] == 'text')
        .map((b) => (b['text'] ?? '').toString())
        .join()
        .trim();
    sw.stop();
    return (text, sw.elapsedMilliseconds);
  }

  static Future<TimelyServerStatus> fetchServerStatus(String backendUrl) async {
    final base = resolveBackendOrigin(backendUrl);
    if (base.isEmpty) {
      return const TimelyServerStatus(
        reachable: false,
        configuredOnServer: false,
        provider: 'timely_openai',
        model: 'gpt-4o-mini',
      );
    }
    try {
      final resp = await http
          .get(Uri.parse('$base/api/ai/status'))
          .timeout(const Duration(seconds: 3));
      if (resp.statusCode == 200) {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        return TimelyServerStatus(
          reachable: true,
          configuredOnServer: j['configuredOnServer'] as bool? ?? false,
          provider: j['provider'] as String? ?? 'timely_openai',
          model: j['model'] as String? ?? 'gpt-4o-mini',
        );
      }
    } catch (_) {}
    return const TimelyServerStatus(
      reachable: false,
      configuredOnServer: false,
      provider: 'timely_openai',
      model: 'gpt-4o-mini',
    );
  }

  static Future<TimelyPingResult> testConnection(
    AppSettingsState settings,
  ) async {
    final aiUrl = settings.aiBaseUrl.trim();
    if (aiUrl.isNotEmpty && !aiUrl.startsWith('https://')) {
      return const TimelyPingResult(
        ok: false,
        message: 'API Base URL은 보안을 위해 https:// 주소만 지원합니다.',
      );
    }

    // 1. Try local/configured proxy server first when present
    final base = resolveBackendOrigin(settings.parserBackendUrl);
    if (base.isNotEmpty) {
      try {
        final resp = await http
            .post(
              Uri.parse('$base/api/ai/test'),
              headers: _proxyHeaders(settings),
              body: jsonEncode({
                'provider': settings.aiBackendProvider,
                'baseUrl': settings.aiBaseUrl,
                'model': settings.aiModelName,
              }),
            )
            .timeout(const Duration(seconds: 12));
        if (resp.statusCode == 200) {
          final j = jsonDecode(resp.body) as Map<String, dynamic>;
          return TimelyPingResult(
            ok: j['ok'] as bool? ?? false,
            message: j['message'] as String? ?? '응답 수신',
            latencyMs: (j['latencyMs'] as num?)?.toInt(),
            model: j['model'] as String?,
          );
        }
      } catch (_) {}
    }

    // 2. Direct HTTPS connection test (works standalone on GitHub Pages / Netlify / iPad!)
    if (settings.aiApiKey.trim().isEmpty) {
      return const TimelyPingResult(
        ok: false,
        message: '타임리 API 토큰(키)을 먼저 입력해 주세요.',
      );
    }
    try {
      final direct = await _callDirectHttps(
        settings: settings,
        systemPrompt: 'Reply with OK.',
        userPrompt: 'Say OK.',
        maxTokens: 16,
        temperature: 0.0,
      );
      if (direct != null) {
        return TimelyPingResult(
          ok: true,
          message: 'AI 직접 연결 성공 (${settings.aiModelName} · ${direct.$2}ms)',
          latencyMs: direct.$2,
          model: settings.aiModelName,
        );
      }
      return const TimelyPingResult(
        ok: false,
        message: 'AI 응답이 비어 있습니다. 모델명과 토큰을 확인해 주세요.',
      );
    } catch (e) {
      final err = e.toString();
      if (err.contains('HTTP_401') || err.contains('HTTP_403')) {
        return const TimelyPingResult(
          ok: false,
          message: '토큰 인증 실패 (401/403). 타임리 연동 키와 허용 IP를 확인해 주세요.',
        );
      }
      if (err.contains('HTTP_404')) {
        return const TimelyPingResult(
          ok: false,
          message: '모델 또는 API 주소를 찾을 수 없습니다 (404).',
        );
      }
      return const TimelyPingResult(
        ok: false,
        message: '직접 연결 실패 (브라우저 CORS 제한 시 로컬 프록시 서버 URL을 입력해 주세요).',
      );
    }
  }

  /// Generates clean 1~4 line study notes/formulas directly for the draggable AI Handwriting Box.
  static Future<TimelyBoxNoteResult> generateBoxHandwriting({
    required String prompt,
    required NotePage page,
    required AppSettingsState settings,
  }) async {
    final slideCtx = page.slideContent?.fullContextText ?? '';
    final existing = page.textAnnotations.map((e) => e.text).join(' | ');
    final cleanPrompt = prompt.trim();

    // 1. Try live AI when user opted in OR explicitly entered a Timely token
    final canTryLive = settings.aiThirdPartyOptIn ||
        settings.aiApiKey.trim().isNotEmpty;

    if (canTryLive) {
      // 1a. Try proxy server first if available
      final proxyPayload = await evaluateInlineCopilot(
        page: page,
        transcriptChunk: cleanPrompt.isEmpty
            ? '현재 슬라이드의 핵심 정의와 수식을 손글씨 2~3줄로 깔끔하게 정리해 주세요.'
            : cleanPrompt,
        userPaused: true,
        matchedSlotLabel: page.slideContent?.blankSlots.isNotEmpty == true
            ? page.slideContent!.blankSlots.first.label
            : null,
        recentStrokes: page.strokes.length > 6
            ? page.strokes.sublist(page.strokes.length - 6)
            : page.strokes,
        settings: settings,
      );
      if (proxyPayload != null && proxyPayload.ghostText.trim().isNotEmpty) {
        return TimelyBoxNoteResult(
          text: proxyPayload.ghostText.trim(),
          usedLiveAi: true,
          sourceLabel: 'Timely AI (${proxyPayload.model})',
        );
      }

      // 1b. Direct HTTPS Timely/OpenAI/Gemini fallback (standalone GitHub Pages / Netlify / iPad!)
      if (settings.aiApiKey.trim().isNotEmpty) {
        try {
          final direct = await _callDirectHttps(
            settings: settings,
            systemPrompt:
                '당신은 대학생 필기 보조(Padno)입니다. 마크다운 기호(**, ##) 없이 '
                '노트 여백에 바로 적을 수 있는 간결한 손글씨 요약/수식(2~4줄)만 한국어로 작성하세요.',
            userPrompt:
                '[현재 슬라이드]\n${slideCtx.isEmpty ? "자유 필기 페이지" : slideCtx}\n\n'
                '[기존 메모]\n${existing.isEmpty ? "없음" : existing}\n\n'
                '[요청]: ${cleanPrompt.isEmpty ? "핵심 내용과 공식을 간결히 정리해 줘" : cleanPrompt}',
            maxTokens: 260,
            temperature: 0.25,
          );
          if (direct != null && direct.$1.trim().isNotEmpty) {
            return TimelyBoxNoteResult(
              text: direct.$1.trim(),
              usedLiveAi: true,
              sourceLabel: 'Timely AI (${settings.aiModelName})',
            );
          }
        } catch (_) {}
      }
    }

    // 2. Smart On-Device Contextual Fallback (works 100% offline even without a token!)
    final slots = page.slideContent?.blankSlots ?? const [];
    if (cleanPrompt.contains('빈칸') && slots.isNotEmpty) {
      final filled = slots
          .take(2)
          .map((s) => '• ${s.expectedHandwriting}')
          .join('\n');
      return TimelyBoxNoteResult(
        text: filled,
        usedLiveAi: false,
        sourceLabel: '오프라인 빈칸 보조',
      );
    }
    if (page.slideContent != null) {
      final s = page.slideContent!;
      final lines = <String>[
        if (s.formula != null && s.formula!.isNotEmpty) '★ ${s.formula!}',
        if (slots.isNotEmpty) '→ ${slots.first.expectedHandwriting}',
        if (s.bullets.isNotEmpty) '• ${s.bullets.first}',
      ];
      if (lines.isNotEmpty) {
        return TimelyBoxNoteResult(
          text: lines.take(3).join('\n'),
          usedLiveAi: false,
          sourceLabel: '오프라인 요약 (토큰 입력 시 실시간 AI)',
        );
      }
    }
    return TimelyBoxNoteResult(
      text: cleanPrompt.isEmpty
          ? '• 핵심 개념 정리\n→ 공식 및 예외 조건 확인'
          : '• $cleanPrompt\n→ 핵심 정의·예시 보충 (타임리 토큰 연결 시 AI 자동 작성)',
      usedLiveAi: false,
      sourceLabel: '오프라인 메모',
    );
  }

  static Future<TimelyVisionInkResult?> recognizeHandwritingVision({
    required List<InkStroke> strokes,
    required String slideContext,
    required String localHint,
    required AppSettingsState settings,
  }) async {
    final base = resolveBackendOrigin(settings.parserBackendUrl);
    if (base.isEmpty) return null;
    final cropB64 = InkCropRenderer.renderStrokesToPngBase64(strokes);
    if (cropB64 == null) return null;

    try {
      final resp = await http
          .post(
            Uri.parse('$base/api/ai/recognize-ink'),
            headers: _proxyHeaders(settings),
            body: jsonEncode({
              'provider': settings.aiBackendProvider,
              'baseUrl': settings.aiBaseUrl,
              'model': settings.aiModelName,
              'imageBase64': cropB64,
              'slideContext': slideContext,
              'localHint': localHint,
            }),
          )
          .timeout(const Duration(seconds: 16));
      if (resp.statusCode != 200) return null;
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      if (j['ok'] != true) {
        return TimelyVisionInkResult(
          ok: false,
          usedLiveAi: false,
          recognizedText: '',
          error: j['error'] as String? ?? j['message'] as String?,
        );
      }
      return TimelyVisionInkResult(
        ok: true,
        usedLiveAi: true,
        recognizedText: j['recognizedText'] as String? ?? '',
        latexFormula: j['latexFormula'] as String? ?? '',
        correctionHint: j['correctionHint'] as String? ?? '',
        nextStepSuggestion: j['nextStepSuggestion'] as String? ?? '',
        confidence: (j['confidence'] as num?)?.toDouble() ?? 0.94,
        provider: j['provider'] as String? ?? settings.aiBackendProvider,
        model: j['model'] as String? ?? settings.aiModelName,
        latencyMs: (j['latencyMs'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<TimelyInlineCopilotPayload?> evaluateInlineCopilot({
    required NotePage page,
    required String transcriptChunk,
    required bool userPaused,
    required String? matchedSlotLabel,
    required List<InkStroke> recentStrokes,
    required AppSettingsState settings,
  }) async {
    final base = resolveBackendOrigin(settings.parserBackendUrl);
    if (base.isEmpty) return null;

    final inkCrop = recentStrokes.isNotEmpty
        ? InkCropRenderer.renderStrokesToPngBase64(recentStrokes)
        : null;

    try {
      final resp = await http
          .post(
            Uri.parse('$base/api/ai/inline-copilot'),
            headers: _proxyHeaders(settings),
            body: jsonEncode({
              'provider': settings.aiBackendProvider,
              'baseUrl': settings.aiBaseUrl,
              'model': settings.aiModelName,
              'transcriptChunk': transcriptChunk,
              'slideContext': page.slideContent?.fullContextText ?? '',
              'existingNotes':
                  page.textAnnotations.map((e) => e.text).join(' | '),
              'matchedSlotLabel': matchedSlotLabel ?? '',
              'userPaused': userPaused,
              'inkCropBase64': ?inkCrop,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return null;
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      if (j['ok'] != true) return null;

      return TimelyInlineCopilotPayload(
        decision: j['decision'] as String? ?? 'WAIT',
        ghostText: j['ghost_text'] as String? ?? '',
        rationale: j['rationale'] as String? ?? '타임리 AI 판단',
        isExamCritical: j['is_exam_critical'] as bool? ?? false,
        boardHint: j['board_hint'] as String? ?? '',
        provider: j['provider'] as String? ?? settings.aiBackendProvider,
        model: j['model'] as String? ?? settings.aiModelName,
        latencyMs: (j['latencyMs'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> generatePaperThemeJson({
    required String prompt,
    required AppSettingsState settings,
  }) async {
    final base = resolveBackendOrigin(settings.parserBackendUrl);
    if (base.isEmpty) return null;
    try {
      final resp = await http
          .post(
            Uri.parse('$base/api/ai/paper-theme'),
            headers: _proxyHeaders(settings),
            body: jsonEncode({
              'provider': settings.aiBackendProvider,
              'baseUrl': settings.aiBaseUrl,
              'model': settings.aiModelName,
              'prompt': prompt,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return null;
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      if (j['ok'] == true && j['theme'] is Map<String, dynamic>) {
        return j['theme'] as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }
}
