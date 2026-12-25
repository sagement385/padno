import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skynote/config/app_config.dart';
import 'package:skynote/main.dart';
import 'package:skynote/models/note_models.dart';
import 'package:skynote/services/ai_paper_theme_service.dart';
import 'package:skynote/services/billing_service.dart';
import 'package:skynote/services/copilot_engine.dart';
import 'package:skynote/services/handwriting_learning_service.dart';
import 'package:skynote/services/handwriting_recognizer_service.dart';
import 'package:skynote/services/ink_crop_renderer.dart';
import 'package:skynote/services/timely_ai_service.dart';
import 'package:skynote/theme/skynote_theme.dart';
import 'package:skynote/widgets/handwritten_math_widget.dart';
import 'package:skynote/widgets/ink_renderer.dart';
import 'package:skynote/widgets/precision_ruler.dart';

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  group('TabletSpec & Responsive Layout Metrics', () {
    test('detects 4:3 iPad vs 16:10 Galaxy Tab aspect profiles accurately', () {
      final ipadPro13Land = TabletLayoutMetrics.fromSize(
        TabletSpec.ipadPro13.logicalSize(landscape: true),
      );
      expect(ipadPro13Land.tier, LayoutTier.ultra);
      expect(ipadPro13Land.isWide16x10, isFalse);

      final tabS9UltraLand = TabletLayoutMetrics.fromSize(
        TabletSpec.galaxyTabS9Ultra.logicalSize(landscape: true),
      );
      expect(tabS9UltraLand.tier, LayoutTier.ultra);
      expect(tabS9UltraLand.isWide16x10, isTrue);

      final ipadMiniPortrait = TabletLayoutMetrics.fromSize(
        TabletSpec.ipadMini83.logicalSize(landscape: false),
      );
      expect(ipadMiniPortrait.tier, LayoutTier.compact);
    });
  });

  group('Sky-Dive Slot-Aware Copilot Engine (Thermodynamics Ch.14)', () {
    test('snaps Ghost Ink directly onto matching slide blank slot', () async {
      final engine = LiveCopilotEngine();
      const page = NotePage(
        id: 'p_thermo',
        index: 0,
        template: PaperTemplate.lectureSlide,
        slideContent: SlideContent(
          slideNumber: 9,
          courseCode: 'Ch.14',
          title: 'Moist Air Properties',
          subtitle: 'Ideal gas mixture',
          bullets: ['Air and water vapor are a mixture of ______.'],
          blankSlots: [
            SlideBlankSlot(
              id: 'slot_ideal',
              label: '이상기체 빈칸',
              kind: BlankSlotKind.underlineBlank,
              x: 380,
              y: 520,
              width: 240,
              height: 40,
              expectedHandwriting: 'ideal gases',
              keywords: ['ideal gas', '이상기체'],
            ),
          ],
        ),
      );

      final res = await engine.evaluateLiveChunk(
        page: page,
        pageIndex: 0,
        transcriptChunk: '건공기와 수증기는 이상기체 혼합물로 가정합니다.',
        lastUserPenPos: null,
        userRecentlyPausedAfterWriting: false,
        handwritingStyleId: 'my_handwriting',
        audioTimestampMs: 55000,
        geminiApiKey: '',
      );
      expect(res.decisionType, CopilotDecisionType.fillBlank);
      expect(res.suggestion, isNotNull);
      expect(res.suggestion!.targetSlotId, 'slot_ideal');
    });
  });

  group('Continuous Handwriting Adaptation & Sloppy Filter', () {
    test('harvests clean character strokes and rejects long horizontal underlines', () {
      const initial = HandwritingCalibration(seedStepsCompleted: 1);

      // Clean vertical-ish character stroke
      final cleanStroke = InkStroke(
        id: 's1',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 3,
        points: const [
          InkPoint(x: 100, y: 100, timestampMs: 1000),
          InkPoint(x: 98, y: 112, timestampMs: 1050),
          InkPoint(x: 96, y: 124, timestampMs: 1100),
          InkPoint(x: 94, y: 136, timestampMs: 1150),
        ],
      );
      final cleanRes = HandwritingLearningService.observeLiveStroke(
        stroke: cleanStroke,
        current: initial,
      );
      expect(cleanRes.acceptedForLearning, isTrue);
      expect(cleanRes.updatedCalibration.harvestedStrokeCount, 1);

      // Long underline bar (should be rejected by sloppy filter!)
      final underline = InkStroke(
        id: 's2',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 3,
        points: const [
          InkPoint(x: 100, y: 200, timestampMs: 2000),
          InkPoint(x: 180, y: 202, timestampMs: 2060),
          InkPoint(x: 260, y: 201, timestampMs: 2120),
          InkPoint(x: 340, y: 203, timestampMs: 2180),
        ],
      );
      final rejectRes = HandwritingLearningService.observeLiveStroke(
        stroke: underline,
        current: cleanRes.updatedCalibration,
      );
      expect(rejectRes.acceptedForLearning, isFalse);
      expect(rejectRes.updatedCalibration.rejectedSloppyCount, 1);

      // Tall vertical page-scroll line (should also be rejected!)
      final verticalScroll = InkStroke(
        id: 's3',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 3,
        points: const [
          InkPoint(x: 200, y: 100, timestampMs: 3000),
          InkPoint(x: 202, y: 180, timestampMs: 3080),
          InkPoint(x: 201, y: 260, timestampMs: 3160),
          InkPoint(x: 203, y: 340, timestampMs: 3240),
        ],
      );
      final verticalRes = HandwritingLearningService.observeLiveStroke(
        stroke: verticalScroll,
        current: rejectRes.updatedCalibration,
      );
      expect(verticalRes.acceptedForLearning, isFalse);
      expect(verticalRes.updatedCalibration.rejectedSloppyCount, 2);
    });
  });

  group('Subscription Unit Economics (5,000 KRW / 50,000 KRW)', () {
    test('remains profitable with On-Device STT at 5,000 KRW/month', () {
      final econOnDevice = SkyNoteBillingService.estimateMonthlyEconomics(
        plan: SubscriptionPlan.proMonthly,
        smallBusiness15PercentFee: true,
        avgMonthlyLectureHours: 30,
        useOnDeviceStt: true,
      );
      expect(econOnDevice.contributionMarginKrw, greaterThan(2500));
    });
  });

  testWidgets('HandwrittenMathText renders stacked fractions, overdots, and subscripts',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HandwrittenMathText(
            text: r'ω = 0.622 \frac{p_v}{p - p_v}  |  \frac{\dot{Q}_{cv}}{\dot{m}_a}',
            presetId: 'my_handwriting',
            color: Color(0xFF1D4ED8),
            fontSize: 17,
            calibration: HandwritingCalibration(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(HandwrittenMathText), findsOneWidget);
    // Ensure nested LaTeX \frac{\dot{Q}_{cv}}{\dot{m}_a} parsed into a true stacked fraction (no raw \frac!)
    expect(find.textContaining(r'\frac'), findsNothing);
    expect(find.text('cv'), findsOneWidget);
  });

  testWidgets(
      'Padno Free 1.0 opens library without paywall, enters Thermodynamics Ch.14, toggles Exam Masking, Pen Flyout & Quick Hub cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const SkyNoteApp());
    await tester.pumpAndSettle();

    // Free 1st Release: Padno brand visible, paid subscription meter & pricing hidden!
    expect(PadnoConfig.enablePaidSubscriptions, isFalse);
    expect(find.text('Padno'), findsOneWidget);
    expect(find.textContaining('5,000'), findsNothing);

    await tester.tap(find.textContaining('Applied Thermodynamics').first);
    await tester.pumpAndSettle();

    // Ensure 1-tap accepting a translucent Ghost Ink works WHILE Pen tool is active (no stolen tap!)
    await tester.tap(find.byIcon(Icons.check_rounded).first);
    await tester.pumpAndSettle();

    // Tap active Pen icon in Left Thumb Ink Rail to open contextual flyout ribbon
    await tester.tap(find.byIcon(Icons.edit_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('G-펜'), findsOneWidget);
    expect(find.text('2B 연필'), findsOneWidget);
    expect(find.text('붓펜'), findsOneWidget);
    expect(find.text('필기감 튜닝'), findsOneWidget);

    // Toggle 1-Tap Exam Masking Recall Mode via Thumb Ink Rail
    await tester.tap(find.byIcon(Icons.quiz_outlined));
    await tester.pumpAndSettle();

    expect(find.textContaining('시험 빈칸 암기'), findsWidgets);
    expect(find.text('수식 채점'), findsWidgets);

    // Open Quick Command Hub and verify cleaned minimal Padno labels (zero subscription/jargon!)
    await tester.tap(find.byIcon(Icons.grid_view_rounded));
    await tester.pumpAndSettle();
    expect(find.text('내 필기체'), findsOneWidget);
    expect(find.text('종이 테마'), findsOneWidget);
    expect(find.text('필기감'), findsOneWidget);
    expect(find.text('필기 인식'), findsOneWidget);
    expect(find.text('설정'), findsOneWidget);
    expect(find.textContaining('구독'), findsNothing);
    expect(find.text('좌측 레일'), findsOneWidget);
  });

  test('SmoothInkRenderer normalizes Apple Pencil pressure cleanly and ignores WebKit 0.0 drops', () {
    final normal = SmoothInkRenderer.normalizePressure(
      rawPressure: 0.25,
      pressureMin: 0.0,
      pressureMax: 1.0,
      fallback: 0.45,
    );
    expect(normal, closeTo(0.25, 0.01));

    // Transient Safari 0.0 pressure flicker carries forward fallback cleanly
    final glitch = SmoothInkRenderer.normalizePressure(
      rawPressure: 0.0,
      pressureMin: 0.0,
      pressureMax: 1.0,
      fallback: 0.32,
    );
    expect(glitch, closeTo(0.32, 0.01));

    // Dark Paper auto-inverts black ink to crisp white for legibility
    final darkAdapted = SmoothInkRenderer.adaptColorForPaper(
      const Color(0xFF1E2430),
      darkPaper: true,
    );
    expect(darkAdapted.computeLuminance(), greaterThan(0.8));
  });

  group('SkyInk v4 Physics Engine (One-Euro, RDP Compression, Smart Highlighter)', () {
    test('OneEuroPointFilter preserves sharp 90-degree Korean corners cleanly', () {
      final filter = OneEuroPointFilter(stabilizer: 0.55);
      filter.filter(const Offset(100, 100), 1000);
      filter.filter(const Offset(130, 100), 1020);
      filter.filter(const Offset(160, 100), 1040);
      // Sharp 90-degree vertical drop (Korean 'ㄱ' corner!)
      final corner = filter.filter(const Offset(160, 130), 1060);
      expect(corner.dx, closeTo(160.0, 2.0));
      expect(corner.dy, greaterThan(118.0));
    });

    test('compressStrokeRdp shrinks redundant collinear points while preserving corners', () {
      final pts = <InkPoint>[
        for (var i = 0; i < 20; i++)
          InkPoint(x: 10.0 + i * 5.0, y: 20.0, pressure: 0.5, timestampMs: i * 10),
        for (var i = 1; i <= 20; i++)
          InkPoint(x: 105.0, y: 20.0 + i * 5.0, pressure: 0.5, timestampMs: 200 + i * 10),
      ];
      final compressed = SmoothInkRenderer.compressStrokeRdp(pts);
      expect(compressed.length, lessThan(pts.length ~/ 3));
      expect(compressed.first.offset, pts.first.offset);
      expect(compressed.last.offset, pts.last.offset);
    });

    test('maybeStraightenHighlighter snaps wavy horizontal highlight onto clean baseline', () {
      final wavy = const [
        InkPoint(x: 50, y: 100, timestampMs: 10),
        InkPoint(x: 90, y: 103, timestampMs: 20),
        InkPoint(x: 130, y: 98, timestampMs: 30),
        InkPoint(x: 170, y: 101, timestampMs: 40),
        InkPoint(x: 210, y: 99, timestampMs: 50),
      ];
      final straight = SmoothInkRenderer.maybeStraightenHighlighter(
        wavy,
        enabled: true,
      );
      expect(straight.length, 2);
      expect(straight.first.y, closeTo(straight.last.y, 0.01));
    });

    test('centripetalControlPoints avoids cusps on unequal mouse spacing', () {
      final (b1, b2) = SmoothInkRenderer.centripetalControlPoints(
        const Offset(0, 0),
        const Offset(2, 0),
        const Offset(102, 50),
        const Offset(104, 52),
      );
      expect(b1.dx, greaterThan(2.0));
      expect(b1.dx, lessThan(102.0));
      expect(b2.dx, greaterThan(2.0));
      expect(b2.dx, lessThan(102.0));
    });
  });

  group('Studio v5: Precision Ruler, AI Paper Themes & Handwriting Recognizer', () {
    test('PrecisionRulerState detects magnetic edges and projects onto exact straight line', () {
      const ruler = PrecisionRulerState(
        visible: true,
        center: Offset(500, 300),
        angleDeg: 0.0,
        length: 600,
        thickness: 46,
      );
      // Top edge is at y = 300 - 23 = 277; point at y = 265 is 12px away -> top edge (-1)
      expect(ruler.detectMagneticEdge(const Offset(420, 265)), -1);
      final p1 = ruler.projectOntoEdge(const Offset(350, 260), -1, inkOffset: 2.0);
      final p2 = ruler.projectOntoEdge(const Offset(650, 272), -1, inkOffset: 2.0);
      expect(p1.dy, closeTo(275.0, 0.01));
      expect(p2.dy, closeTo(275.0, 0.01));
      expect(PrecisionRulerState.snapAngleDeg(44.1), closeTo(45.0, 0.01));
    });

    test('AiPaperThemeService synthesizes accurate dark cyber, manga & isometric themes', () async {
      final cyber = await AiPaperThemeService.generateFromPrompt('사이버펑크 네온 다크 코딩 모눈');
      expect(cyber.isDarkPaper, isTrue);
      expect(cyber.defaultPattern, PaperTemplate.grid);

      final manga = await AiPaperThemeService.generateFromPrompt('순정만화 4컷 원고지 벚꽃');
      expect(manga.defaultPattern, PaperTemplate.mangaManuscript);

      final iso = await AiPaperThemeService.generateFromPrompt('3D 건축 아이소메트릭 청사진');
      expect(iso.defaultPattern, PaperTemplate.isometric);
      expect(iso.isDarkPaper, isTrue);
    });

    test('HandwritingRecognizerService classifies Korean corner ㄱ, loop ㅇ, and = with high scores', () {
      final giyeok = InkStroke(
        id: 'g1',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 4,
        points: const [
          InkPoint(x: 100, y: 100, timestampMs: 1000),
          InkPoint(x: 140, y: 100, timestampMs: 1040),
          InkPoint(x: 140, y: 145, timestampMs: 1090),
        ],
      );
      final equalsTop = InkStroke(
        id: 'e1',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 4,
        points: const [
          InkPoint(x: 200, y: 112, timestampMs: 1200),
          InkPoint(x: 235, y: 112, timestampMs: 1240),
        ],
      );
      final equalsBot = InkStroke(
        id: 'e2',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 4,
        points: const [
          InkPoint(x: 200, y: 126, timestampMs: 1280),
          InkPoint(x: 235, y: 126, timestampMs: 1320),
        ],
      );
      final report = HandwritingRecognizerService.analyzeStrokes([
        giyeok,
        equalsTop,
        equalsBot,
      ]);
      expect(report.clusterCount, 2);
      expect(report.curveSmoothnessScore, greaterThanOrEqualTo(80));
      expect(report.recognizedPreview, contains('ㄱ'));
      expect(report.recognizedPreview, contains('='));
    });

    test('HandwritingRecognizerService merges multi-stroke Korean 가 & ignores tiny dust specks', () {
      final ga1 = InkStroke(
        id: 'ga1',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 4,
        points: const [
          InkPoint(x: 180, y: 190, timestampMs: 1000),
          InkPoint(x: 220, y: 190, timestampMs: 1040),
          InkPoint(x: 216, y: 245, timestampMs: 1090),
        ],
      );
      final ga2 = InkStroke(
        id: 'ga2',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 4,
        points: const [
          InkPoint(x: 236, y: 182, timestampMs: 1150),
          InkPoint(x: 236, y: 252, timestampMs: 1210),
        ],
      );
      final ga3 = InkStroke(
        id: 'ga3',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 4,
        points: const [
          InkPoint(x: 236, y: 216, timestampMs: 1250),
          InkPoint(x: 252, y: 216, timestampMs: 1290),
        ],
      );
      final dustDot = InkStroke(
        id: 'dust',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 4,
        points: const [
          InkPoint(x: 400, y: 500, timestampMs: 1400),
          InkPoint(x: 401, y: 500, timestampMs: 1410),
        ],
      );
      final report = HandwritingRecognizerService.analyzeStrokes([
        ga1,
        ga2,
        ga3,
        dustDot,
      ]);
      expect(report.totalStrokes, 3); // dustDot filtered out!
      expect(report.clusterCount, 1); // merged into ONE syllable!
      expect(report.recognizedPreview, contains('가'));
    });

    test('HandwritingRecognizerService distinguishes closed triangle Δ from smooth oval ㅇ', () {
      final delta = InkStroke(
        id: 'tri',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 4,
        points: const [
          InkPoint(x: 468, y: 174, timestampMs: 1000),
          InkPoint(x: 442, y: 226, timestampMs: 1060),
          InkPoint(x: 494, y: 226, timestampMs: 1120),
          InkPoint(x: 468, y: 174, timestampMs: 1180),
        ],
      );
      final report = HandwritingRecognizerService.analyzeStrokes([delta]);
      expect(report.recognizedPreview, contains('Δ'));
    });

    test('InkCropRenderer rasterizes vector strokes to valid PNG Base64 for Timely Vision OCR', () {
      final stroke = InkStroke(
        id: 'crop1',
        tool: DrawingTool.fountainPen,
        colorValue: 0xFF1E2430,
        strokeWidth: 4,
        points: const [
          InkPoint(x: 100, y: 100, timestampMs: 1000),
          InkPoint(x: 160, y: 102, timestampMs: 1050),
          InkPoint(x: 158, y: 165, timestampMs: 1100),
        ],
      );
      final b64 = InkCropRenderer.renderStrokesToPngBase64([stroke]);
      expect(b64, isNotNull);
      // PNG files always begin with base64 'iVBORw0KGgo'
      expect(b64!.startsWith('iVBORw0KGgo'), isTrue);
    });

    test('TimelyProviderPreset & AppSettingsState preserve 전남대 타임리 AI config cleanly', () {
      final timelyGoogle = TimelyProviderPreset.byId('timely_google');
      expect(timelyGoogle.baseUrl, 'https://hello.timelyai.io/api/v2/chat/direct/google');
      final s = AppSettingsState(
        aiBackendProvider: timelyGoogle.id,
        aiBaseUrl: timelyGoogle.baseUrl,
        aiModelName: timelyGoogle.defaultModel,
      );
      final restored = AppSettingsState.fromJson(s.toJson());
      expect(restored.aiBackendProvider, 'timely_google');
      expect(restored.aiBaseUrl, timelyGoogle.baseUrl);
      expect(restored.aiModelName, 'gemini-2.5-flash');

      // Default ink feel preserves exact raw handwriting (0% auto-smoothing, no forced shape snap, no palm Undo)
      const feel = InkFeelSettings();
      expect(feel.stabilizer, 0.0);
      expect(feel.shapeAutoSnap, isFalse);
      expect(feel.twoFingerUndo, isFalse);
      expect(feel.highlighterStraighten, isFalse);
    });

    test('smoothCenterlineOffsets denoises 1px staircase jitter while locking 90-degree corners', () {
      // Staircase jitter oscillating ±1px around its centerline y = x - 1
      final jitter = const [
        InkPoint(x: 0, y: 0, timestampMs: 10),
        InkPoint(x: 2, y: 0, timestampMs: 20),
        InkPoint(x: 2, y: 2, timestampMs: 30),
        InkPoint(x: 4, y: 2, timestampMs: 40),
        InkPoint(x: 4, y: 4, timestampMs: 50),
        InkPoint(x: 6, y: 4, timestampMs: 60),
        InkPoint(x: 6, y: 6, timestampMs: 70),
      ];
      final denoised = SmoothInkRenderer.smoothCenterlineOffsets(jitter, passes: 2);
      // Endpoints anchored
      expect(denoised.first, const Offset(0, 0));
      expect(denoised.last, const Offset(6, 6));
      // Alternating ±1.0px zigzag amplitude around centerline (x - y = 1) is annihilated (< 0.05px!)
      for (var i = 2; i < denoised.length - 2; i++) {
        expect(((denoised[i].dx - denoised[i].dy) - 1.0).abs(), lessThan(0.05));
      }

      // Sharp 90-degree Korean 'ㄱ' corner stays locked to 0.0px
      final corner = const [
        InkPoint(x: 10, y: 10, timestampMs: 10),
        InkPoint(x: 30, y: 10, timestampMs: 20),
        InkPoint(x: 50, y: 10, timestampMs: 30),
        InkPoint(x: 50, y: 30, timestampMs: 40),
        InkPoint(x: 50, y: 50, timestampMs: 50),
      ];
      final smoothedCorner = SmoothInkRenderer.smoothCenterlineOffsets(corner, passes: 2);
      expect(smoothedCorner[2], const Offset(50, 10));

      // Native iPadOS PencilKit drawing data round-trips cleanly in NotePage JSON
      const pkPage = NotePage(
        id: 'pk_1',
        index: 0,
        template: PaperTemplate.grid,
        pencilKitDataBase64: 'UExLS19URVNU',
      );
      final restoredPk = NotePage.fromJson(pkPage.toJson());
      expect(restoredPk.pencilKitDataBase64, 'UExLS19URVNU');
    });
  });
}
