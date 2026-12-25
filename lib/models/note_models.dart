import 'dart:ui';

enum PaperTemplate {
  lectureSlide('강의안 PDF'),
  cornell('코넬 노트'),
  ruled('줄 노트'),
  grid('모눈 5mm'),
  dotGrid('도트 그리드'),
  isometric('3D 아이소메트릭'),
  mangaManuscript('만화 B4 원고지'),
  blank('백지');

  const PaperTemplate(this.label);
  final String label;
}

enum DrawingTool {
  fountainPen('G-펜 / 만년필'),
  ballpointPen('테크니컬 볼펜'),
  pencil('2B 연필'),
  brushPen('붓펜 / 브러시'),
  highlighter('형광펜'),
  strokeEraser('획 지우개'),
  areaEraser('영역 지우개'),
  ruler('자 (직선)'),
  lasso('올가미'),
  shapeLine('직선'),
  shapeRect('사각형'),
  shapeCircle('원'),
  shapeArrow('화살표'),
  textBox('텍스트'),
  handPan('손 이동'),
  laserPointer('레이저');

  const DrawingTool(this.label);
  final String label;

  bool get isPenLike =>
      this == DrawingTool.fountainPen ||
      this == DrawingTool.ballpointPen ||
      this == DrawingTool.pencil ||
      this == DrawingTool.brushPen ||
      this == DrawingTool.highlighter;

  bool get isEraser =>
      this == DrawingTool.strokeEraser || this == DrawingTool.areaEraser;

  bool get isShape =>
      this == DrawingTool.ruler ||
      this == DrawingTool.shapeLine ||
      this == DrawingTool.shapeRect ||
      this == DrawingTool.shapeCircle ||
      this == DrawingTool.shapeArrow;
}

enum CopilotDecisionType {
  wait('침묵 유지', '방해하지 않음'),
  fillBlank('빈칸 채우기', '강의안 밑줄/수식 빈칸 자동 기입'),
  completeAtCursor('이어 쓰기', '필기 흐름 보완'),
  annotateSlide('맥락 주석', '슬라이드 여백 정리'),
  flagExam('시험 강조 ★', '출제 포인트 포착'),
  captureBoardHint('판서 제안', '칠판 수식/도표 스캔');

  const CopilotDecisionType(this.label, this.shortDesc);
  final String label;
  final String shortDesc;
}

enum BlankSlotKind {
  underlineBlank('밑줄 빈칸'),
  equationGap('수식 유도 빈칸'),
  workedExample('예제 풀이 공간'),
  diagramCallout('선도/차트 주석');

  const BlankSlotKind(this.label);
  final String label;
}

enum GhostInkStatus { pending, accepted, dismissed, reported }

enum SubscriptionPlan {
  free('Free', '무료 체험', 0, 120, 10),
  proMonthly('Pro 월간', '월 5,000원', 5000, 2100, 100),
  proYearly('Pro 연간', '연 50,000원 (17% 할인)', 50000, 2100, 100);

  const SubscriptionPlan(
    this.title,
    this.priceLabel,
    this.priceKrw,
    this.monthlyAiMinutesCap,
    this.monthlyBoardScansCap,
  );

  final String title;
  final String priceLabel;
  final int priceKrw;
  final int monthlyAiMinutesCap;
  final int monthlyBoardScansCap;

  bool get isPro => this != SubscriptionPlan.free;
}

/// Spatial anchor for professor lecture slides with intentional fill-in blanks (`______`)
/// or blank white regions reserved for live equation derivations.
class SlideBlankSlot {
  const SlideBlankSlot({
    required this.id,
    required this.label,
    required this.kind,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.expectedHandwriting,
    this.keywords = const [],
  });

  final String id;
  final String label;
  final BlankSlotKind kind;
  final double x;
  final double y;
  final double width;
  final double height;
  final String expectedHandwriting;
  final List<String> keywords;

  Rect get rect => Rect.fromLTWH(x, y, width, height);

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'kind': kind.name,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'expectedHandwriting': expectedHandwriting,
        'keywords': keywords,
      };

  factory SlideBlankSlot.fromJson(Map<String, dynamic> json) => SlideBlankSlot(
        id: json['id'] as String,
        label: json['label'] as String? ?? '',
        kind: BlankSlotKind.values.firstWhere(
          (e) => e.name == json['kind'],
          orElse: () => BlankSlotKind.equationGap,
        ),
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        width: (json['width'] as num).toDouble(),
        height: (json['height'] as num).toDouble(),
        expectedHandwriting: json['expectedHandwriting'] as String? ?? '',
        keywords: (json['keywords'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
      );
}

class NotebookVersionEntry {
  const NotebookVersionEntry({
    required this.id,
    required this.savedAtMs,
    required this.label,
    required this.strokeCount,
    required this.noteCount,
  });

  final String id;
  final int savedAtMs;
  final String label;
  final int strokeCount;
  final int noteCount;

  Map<String, dynamic> toJson() => {
        'id': id,
        'savedAtMs': savedAtMs,
        'label': label,
        'strokeCount': strokeCount,
        'noteCount': noteCount,
      };

  factory NotebookVersionEntry.fromJson(Map<String, dynamic> json) =>
      NotebookVersionEntry(
        id: json['id'] as String,
        savedAtMs: (json['savedAtMs'] as num).toInt(),
        label: json['label'] as String,
        strokeCount: (json['strokeCount'] as num?)?.toInt() ?? 0,
        noteCount: (json['noteCount'] as num?)?.toInt() ?? 0,
      );
}

class InkPoint {
  const InkPoint({
    required this.x,
    required this.y,
    this.pressure = 0.5,
    this.timestampMs = 0,
    this.tilt = 0.0,
    this.orientation = 0.0,
  });

  final double x;
  final double y;
  final double pressure;
  final int timestampMs;
  /// Stylus tilt angle from vertical in radians (`0.0` = upright, `~1.05` = tilted sideways shading).
  final double tilt;
  /// Stylus azimuth orientation in radians (`-pi..pi`).
  final double orientation;

  Offset get offset => Offset(x, y);

  InkPoint translated(double dx, double dy) => InkPoint(
        x: x + dx,
        y: y + dy,
        pressure: pressure,
        timestampMs: timestampMs,
        tilt: tilt,
        orientation: orientation,
      );

  Map<String, dynamic> toJson() => {
        'x': double.parse(x.toStringAsFixed(2)),
        'y': double.parse(y.toStringAsFixed(2)),
        'p': double.parse(pressure.toStringAsFixed(3)),
        't': timestampMs,
        if (tilt > 0.05) 'tl': double.parse(tilt.toStringAsFixed(2)),
        if (orientation.abs() > 0.05)
          'or': double.parse(orientation.toStringAsFixed(2)),
      };

  factory InkPoint.fromJson(Map<String, dynamic> json) => InkPoint(
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        pressure: (json['p'] as num?)?.toDouble() ?? 0.5,
        timestampMs: (json['t'] as num?)?.toInt() ?? 0,
        tilt: (json['tl'] as num?)?.toDouble() ?? 0.0,
        orientation: (json['or'] as num?)?.toDouble() ?? 0.0,
      );
}

class InkStroke {
  const InkStroke({
    required this.id,
    required this.tool,
    required this.colorValue,
    required this.strokeWidth,
    required this.points,
    this.opacity = 1.0,
    this.audioTimestampMs,
    this.isFromAi = false,
  });

  final String id;
  final DrawingTool tool;
  final int colorValue;
  final double strokeWidth;
  final List<InkPoint> points;
  /// Per-stroke opacity (`0.08 .. 1.00`) for translucent layering, shading, and watercolor washes.
  final double opacity;
  final int? audioTimestampMs;
  final bool isFromAi;

  Color get color => Color(colorValue);

  Rect get bounds {
    if (points.isEmpty) return Rect.zero;
    var minX = points.first.x;
    var maxX = points.first.x;
    var minY = points.first.y;
    var maxY = points.first.y;
    for (final p in points) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  InkStroke copyWith({
    List<InkPoint>? points,
    int? colorValue,
    double? strokeWidth,
    double? opacity,
  }) =>
      InkStroke(
        id: id,
        tool: tool,
        colorValue: colorValue ?? this.colorValue,
        strokeWidth: strokeWidth ?? this.strokeWidth,
        points: points ?? this.points,
        opacity: opacity ?? this.opacity,
        audioTimestampMs: audioTimestampMs,
        isFromAi: isFromAi,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'tool': tool.name,
        'colorValue': colorValue,
        'strokeWidth': strokeWidth,
        if (opacity < 0.999) 'opacity': double.parse(opacity.toStringAsFixed(3)),
        'points': points.map((p) => p.toJson()).toList(),
        'audioTimestampMs': audioTimestampMs,
        'isFromAi': isFromAi,
      };

  factory InkStroke.fromJson(Map<String, dynamic> json) => InkStroke(
        id: json['id'] as String,
        tool: DrawingTool.values.firstWhere(
          (e) => e.name == json['tool'],
          orElse: () => DrawingTool.fountainPen,
        ),
        colorValue: (json['colorValue'] as num).toInt(),
        strokeWidth: (json['strokeWidth'] as num).toDouble(),
        opacity: ((json['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.08, 1.0),
        points: (json['points'] as List<dynamic>)
            .map((e) => InkPoint.fromJson(e as Map<String, dynamic>))
            .toList(),
        audioTimestampMs: (json['audioTimestampMs'] as num?)?.toInt(),
        isFromAi: json['isFromAi'] as bool? ?? false,
      );
}

/// Interactive photo/reference image placed directly onto a note page.
/// Supports drag-move, corner resize, opacity (great for manga tracing!), and rotation.
class CanvasImageItem {
  const CanvasImageItem({
    required this.id,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.imageBase64,
    this.label = '삽입 사진',
    this.opacity = 1.0,
    this.rotationDeg = 0.0,
  });

  final String id;
  final double x;
  final double y;
  final double width;
  final double height;
  final String imageBase64;
  final String label;
  final double opacity;
  final double rotationDeg;

  CanvasImageItem copyWith({
    double? x,
    double? y,
    double? width,
    double? height,
    String? label,
    double? opacity,
    double? rotationDeg,
  }) =>
      CanvasImageItem(
        id: id,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
        imageBase64: imageBase64,
        label: label ?? this.label,
        opacity: opacity ?? this.opacity,
        rotationDeg: rotationDeg ?? this.rotationDeg,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': double.parse(x.toStringAsFixed(1)),
        'y': double.parse(y.toStringAsFixed(1)),
        'width': double.parse(width.toStringAsFixed(1)),
        'height': double.parse(height.toStringAsFixed(1)),
        'imageBase64': imageBase64,
        'label': label,
        'opacity': double.parse(opacity.toStringAsFixed(2)),
        'rotationDeg': double.parse(rotationDeg.toStringAsFixed(1)),
      };

  factory CanvasImageItem.fromJson(Map<String, dynamic> json) =>
      CanvasImageItem(
        id: json['id'] as String,
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        width: (json['width'] as num).toDouble(),
        height: (json['height'] as num).toDouble(),
        imageBase64: json['imageBase64'] as String,
        label: json['label'] as String? ?? '삽입 사진',
        opacity: ((json['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.15, 1.0),
        rotationDeg: (json['rotationDeg'] as num?)?.toDouble() ?? 0.0,
      );
}

/// Custom or AI-synthesized Paper Color, Grain Texture, and Line/Grid Theme.
class PaperThemeConfig {
  const PaperThemeConfig({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.paperColorValue,
    required this.lineColorValue,
    required this.accentColorValue,
    required this.recommendedInkColorValue,
    this.defaultPattern = PaperTemplate.grid,
    this.grainIntensity = 0.0,
    this.isDarkPaper = false,
    this.isAiGenerated = false,
    this.aiPrompt = '',
  });

  final String id;
  final String name;
  final String subtitle;
  final int paperColorValue;
  final int lineColorValue;
  final int accentColorValue;
  final int recommendedInkColorValue;
  final PaperTemplate defaultPattern;
  /// Subtle procedural paper fiber texture intensity (`0.0 .. 1.0`).
  final double grainIntensity;
  final bool isDarkPaper;
  final bool isAiGenerated;
  final String aiPrompt;

  Color get paperColor => Color(paperColorValue);
  Color get lineColor => Color(lineColorValue);
  Color get accentColor => Color(accentColorValue);
  Color get recommendedInkColor => Color(recommendedInkColorValue);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'subtitle': subtitle,
        'paperColorValue': paperColorValue,
        'lineColorValue': lineColorValue,
        'accentColorValue': accentColorValue,
        'recommendedInkColorValue': recommendedInkColorValue,
        'defaultPattern': defaultPattern.name,
        'grainIntensity': grainIntensity,
        'isDarkPaper': isDarkPaper,
        'isAiGenerated': isAiGenerated,
        'aiPrompt': aiPrompt,
      };

  factory PaperThemeConfig.fromJson(Map<String, dynamic> json) =>
      PaperThemeConfig(
        id: json['id'] as String,
        name: json['name'] as String,
        subtitle: json['subtitle'] as String? ?? '',
        paperColorValue: (json['paperColorValue'] as num).toInt(),
        lineColorValue: (json['lineColorValue'] as num).toInt(),
        accentColorValue: (json['accentColorValue'] as num).toInt(),
        recommendedInkColorValue:
            (json['recommendedInkColorValue'] as num?)?.toInt() ?? 0xFF1E2430,
        defaultPattern: PaperTemplate.values.firstWhere(
          (e) => e.name == json['defaultPattern'],
          orElse: () => PaperTemplate.grid,
        ),
        grainIntensity: (json['grainIntensity'] as num?)?.toDouble() ?? 0.0,
        isDarkPaper: json['isDarkPaper'] as bool? ?? false,
        isAiGenerated: json['isAiGenerated'] as bool? ?? false,
        aiPrompt: json['aiPrompt'] as String? ?? '',
      );
}

class ShapeAnnotation {
  const ShapeAnnotation({
    required this.id,
    required this.tool,
    required this.startX,
    required this.startY,
    required this.endX,
    required this.endY,
    required this.colorValue,
    required this.strokeWidth,
    this.audioTimestampMs,
  });

  final String id;
  final DrawingTool tool;
  final double startX;
  final double startY;
  final double endX;
  final double endY;
  final int colorValue;
  final double strokeWidth;
  final int? audioTimestampMs;

  Offset get start => Offset(startX, startY);
  Offset get end => Offset(endX, endY);
  Color get color => Color(colorValue);

  Rect get bounds => Rect.fromPoints(start, end);

  Map<String, dynamic> toJson() => {
        'id': id,
        'tool': tool.name,
        'startX': startX,
        'startY': startY,
        'endX': endX,
        'endY': endY,
        'colorValue': colorValue,
        'strokeWidth': strokeWidth,
        'audioTimestampMs': audioTimestampMs,
      };

  factory ShapeAnnotation.fromJson(Map<String, dynamic> json) =>
      ShapeAnnotation(
        id: json['id'] as String,
        tool: DrawingTool.values.firstWhere(
          (e) => e.name == json['tool'],
          orElse: () => DrawingTool.shapeArrow,
        ),
        startX: (json['startX'] as num).toDouble(),
        startY: (json['startY'] as num).toDouble(),
        endX: (json['endX'] as num).toDouble(),
        endY: (json['endY'] as num).toDouble(),
        colorValue: (json['colorValue'] as num).toInt(),
        strokeWidth: (json['strokeWidth'] as num).toDouble(),
        audioTimestampMs: (json['audioTimestampMs'] as num?)?.toInt(),
      );
}

class TextAnnotation {
  const TextAnnotation({
    required this.id,
    required this.x,
    required this.y,
    required this.text,
    required this.colorValue,
    required this.fontSize,
    required this.handwritingStyleId,
    this.audioTimestampMs,
    this.isFromAi = false,
    this.isExamCritical = false,
    this.anchorX,
    this.anchorY,
    this.targetSlotId,
  });

  final String id;
  final double x;
  final double y;
  final String text;
  final int colorValue;
  final double fontSize;
  final String handwritingStyleId;
  final int? audioTimestampMs;
  final bool isFromAi;
  final bool isExamCritical;
  final double? anchorX;
  final double? anchorY;
  final String? targetSlotId;

  Color get color => Color(colorValue);

  TextAnnotation copyWith({
    double? x,
    double? y,
    String? text,
    int? colorValue,
    double? fontSize,
    String? handwritingStyleId,
  }) =>
      TextAnnotation(
        id: id,
        x: x ?? this.x,
        y: y ?? this.y,
        text: text ?? this.text,
        colorValue: colorValue ?? this.colorValue,
        fontSize: fontSize ?? this.fontSize,
        handwritingStyleId: handwritingStyleId ?? this.handwritingStyleId,
        audioTimestampMs: audioTimestampMs,
        isFromAi: isFromAi,
        isExamCritical: isExamCritical,
        anchorX: anchorX,
        anchorY: anchorY,
        targetSlotId: targetSlotId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        'text': text,
        'colorValue': colorValue,
        'fontSize': fontSize,
        'handwritingStyleId': handwritingStyleId,
        'audioTimestampMs': audioTimestampMs,
        'isFromAi': isFromAi,
        'isExamCritical': isExamCritical,
        'anchorX': anchorX,
        'anchorY': anchorY,
        'targetSlotId': targetSlotId,
      };

  factory TextAnnotation.fromJson(Map<String, dynamic> json) => TextAnnotation(
        id: json['id'] as String,
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        text: json['text'] as String,
        colorValue: (json['colorValue'] as num).toInt(),
        fontSize: (json['fontSize'] as num).toDouble(),
        handwritingStyleId:
            json['handwritingStyleId'] as String? ?? 'my_handwriting',
        audioTimestampMs: (json['audioTimestampMs'] as num?)?.toInt(),
        isFromAi: json['isFromAi'] as bool? ?? false,
        isExamCritical: json['isExamCritical'] as bool? ?? false,
        anchorX: (json['anchorX'] as num?)?.toDouble(),
        anchorY: (json['anchorY'] as num?)?.toDouble(),
        targetSlotId: json['targetSlotId'] as String?,
      );
}

class BoardSnapshot {
  const BoardSnapshot({
    required this.id,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.caption,
    required this.extractedFormula,
    this.imageBase64,
    this.audioTimestampMs,
  });

  final String id;
  final double x;
  final double y;
  final double width;
  final double height;
  final String caption;
  final String extractedFormula;
  final String? imageBase64;
  final int? audioTimestampMs;

  BoardSnapshot copyWith({double? x, double? y}) => BoardSnapshot(
        id: id,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width,
        height: height,
        caption: caption,
        extractedFormula: extractedFormula,
        imageBase64: imageBase64,
        audioTimestampMs: audioTimestampMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'caption': caption,
        'extractedFormula': extractedFormula,
        'imageBase64': imageBase64,
        'audioTimestampMs': audioTimestampMs,
      };

  factory BoardSnapshot.fromJson(Map<String, dynamic> json) => BoardSnapshot(
        id: json['id'] as String,
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        width: (json['width'] as num).toDouble(),
        height: (json['height'] as num).toDouble(),
        caption: json['caption'] as String,
        extractedFormula: json['extractedFormula'] as String,
        imageBase64: json['imageBase64'] as String?,
        audioTimestampMs: (json['audioTimestampMs'] as num?)?.toInt(),
      );
}

class GhostInkSuggestion {
  const GhostInkSuggestion({
    required this.id,
    required this.decisionType,
    required this.text,
    required this.rationale,
    required this.x,
    required this.y,
    this.anchorX,
    this.anchorY,
    this.targetSlotId,
    required this.audioTimestampMs,
    required this.confidence,
    required this.status,
    required this.isExamCritical,
    required this.handwritingStyleId,
    required this.createdAtMs,
  });

  final String id;
  final CopilotDecisionType decisionType;
  final String text;
  final String rationale;
  final double x;
  final double y;
  final double? anchorX;
  final double? anchorY;
  final String? targetSlotId;
  final int audioTimestampMs;
  final double confidence;
  final GhostInkStatus status;
  final bool isExamCritical;
  final String handwritingStyleId;
  final int createdAtMs;

  bool get isInlineSlotSnap => targetSlotId != null;

  GhostInkSuggestion copyWith({
    double? x,
    double? y,
    GhostInkStatus? status,
    String? handwritingStyleId,
  }) =>
      GhostInkSuggestion(
        id: id,
        decisionType: decisionType,
        text: text,
        rationale: rationale,
        x: x ?? this.x,
        y: y ?? this.y,
        anchorX: anchorX,
        anchorY: anchorY,
        targetSlotId: targetSlotId,
        audioTimestampMs: audioTimestampMs,
        confidence: confidence,
        status: status ?? this.status,
        isExamCritical: isExamCritical,
        handwritingStyleId: handwritingStyleId ?? this.handwritingStyleId,
        createdAtMs: createdAtMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'decisionType': decisionType.name,
        'text': text,
        'rationale': rationale,
        'x': x,
        'y': y,
        'anchorX': anchorX,
        'anchorY': anchorY,
        'targetSlotId': targetSlotId,
        'audioTimestampMs': audioTimestampMs,
        'confidence': confidence,
        'status': status.name,
        'isExamCritical': isExamCritical,
        'handwritingStyleId': handwritingStyleId,
        'createdAtMs': createdAtMs,
      };

  factory GhostInkSuggestion.fromJson(Map<String, dynamic> json) =>
      GhostInkSuggestion(
        id: json['id'] as String,
        decisionType: CopilotDecisionType.values.firstWhere(
          (e) => e.name == json['decisionType'],
          orElse: () => CopilotDecisionType.annotateSlide,
        ),
        text: json['text'] as String,
        rationale: json['rationale'] as String,
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        anchorX: (json['anchorX'] as num?)?.toDouble(),
        anchorY: (json['anchorY'] as num?)?.toDouble(),
        targetSlotId: json['targetSlotId'] as String?,
        audioTimestampMs: (json['audioTimestampMs'] as num).toInt(),
        confidence: (json['confidence'] as num).toDouble(),
        status: GhostInkStatus.values.firstWhere(
          (e) => e.name == json['status'],
          orElse: () => GhostInkStatus.pending,
        ),
        isExamCritical: json['isExamCritical'] as bool? ?? false,
        handwritingStyleId:
            json['handwritingStyleId'] as String? ?? 'my_handwriting',
        createdAtMs: (json['createdAtMs'] as num).toInt(),
      );
}

class TranscriptSegment {
  const TranscriptSegment({
    required this.id,
    required this.timestampMs,
    required this.text,
    required this.pageIndex,
    required this.decisionType,
    this.decisionSummary = '',
    this.wasExamHint = false,
  });

  final String id;
  final int timestampMs;
  final String text;
  final int pageIndex;
  final CopilotDecisionType decisionType;
  final String decisionSummary;
  final bool wasExamHint;

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestampMs': timestampMs,
        'text': text,
        'pageIndex': pageIndex,
        'decisionType': decisionType.name,
        'decisionSummary': decisionSummary,
        'wasExamHint': wasExamHint,
      };

  factory TranscriptSegment.fromJson(Map<String, dynamic> json) =>
      TranscriptSegment(
        id: json['id'] as String,
        timestampMs: (json['timestampMs'] as num).toInt(),
        text: json['text'] as String,
        pageIndex: (json['pageIndex'] as num).toInt(),
        decisionType: CopilotDecisionType.values.firstWhere(
          (e) => e.name == json['decisionType'],
          orElse: () => CopilotDecisionType.wait,
        ),
        decisionSummary: json['decisionSummary'] as String? ?? '',
        wasExamHint: json['wasExamHint'] as bool? ?? false,
      );
}

class SlideContent {
  const SlideContent({
    required this.slideNumber,
    required this.courseCode,
    required this.title,
    required this.subtitle,
    required this.bullets,
    this.formula,
    this.diagramHint,
    this.pdfRasterBase64,
    this.blankSlots = const [],
    this.isBlankSolutionSlide = false,
  });

  final int slideNumber;
  final String courseCode;
  final String title;
  final String subtitle;
  final List<String> bullets;
  final String? formula;
  final String? diagramHint;
  final String? pdfRasterBase64;
  final List<SlideBlankSlot> blankSlots;
  final bool isBlankSolutionSlide;

  String get fullContextText => [
        title,
        subtitle,
        ...bullets,
        if (formula != null) '수식: $formula',
        if (blankSlots.isNotEmpty)
          '빈칸 슬롯: ${blankSlots.map((s) => s.label).join(", ")}',
      ].join('\n');

  Map<String, dynamic> toJson() => {
        'slideNumber': slideNumber,
        'courseCode': courseCode,
        'title': title,
        'subtitle': subtitle,
        'bullets': bullets,
        'formula': formula,
        'diagramHint': diagramHint,
        'pdfRasterBase64': pdfRasterBase64,
        'blankSlots': blankSlots.map((e) => e.toJson()).toList(),
        'isBlankSolutionSlide': isBlankSolutionSlide,
      };

  factory SlideContent.fromJson(Map<String, dynamic> json) => SlideContent(
        slideNumber: (json['slideNumber'] as num).toInt(),
        courseCode: json['courseCode'] as String? ?? '',
        title: json['title'] as String? ?? '',
        subtitle: json['subtitle'] as String? ?? '',
        bullets: (json['bullets'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
        formula: json['formula'] as String?,
        diagramHint: json['diagramHint'] as String?,
        pdfRasterBase64: json['pdfRasterBase64'] as String?,
        blankSlots: (json['blankSlots'] as List<dynamic>? ?? const [])
            .map((e) => SlideBlankSlot.fromJson(e as Map<String, dynamic>))
            .toList(),
        isBlankSolutionSlide: json['isBlankSolutionSlide'] as bool? ?? false,
      );
}

class NotePage {
  const NotePage({
    required this.id,
    required this.index,
    required this.template,
    this.slideContent,
    this.strokes = const [],
    this.shapes = const [],
    this.textAnnotations = const [],
    this.boardSnapshots = const [],
    this.images = const [],
    this.ghostSuggestions = const [],
    this.paperTheme,
    this.pencilKitDataBase64,
    this.cornellMarginEnabled = false,
    this.bookmarked = false,
  });

  final String id;
  final int index;
  final PaperTemplate template;
  final SlideContent? slideContent;
  final List<InkStroke> strokes;
  final List<ShapeAnnotation> shapes;
  final List<TextAnnotation> textAnnotations;
  final List<BoardSnapshot> boardSnapshots;
  final List<CanvasImageItem> images;
  final List<GhostInkSuggestion> ghostSuggestions;
  final PaperThemeConfig? paperTheme;
  /// Serialized native Apple `PKDrawing.dataRepresentation()` (Base64) on iPadOS.
  final String? pencilKitDataBase64;
  final bool cornellMarginEnabled;
  final bool bookmarked;

  NotePage copyWith({
    int? index,
    PaperTemplate? template,
    SlideContent? slideContent,
    List<InkStroke>? strokes,
    List<ShapeAnnotation>? shapes,
    List<TextAnnotation>? textAnnotations,
    List<BoardSnapshot>? boardSnapshots,
    List<CanvasImageItem>? images,
    List<GhostInkSuggestion>? ghostSuggestions,
    PaperThemeConfig? paperTheme,
    bool clearPaperTheme = false,
    String? pencilKitDataBase64,
    bool? cornellMarginEnabled,
    bool? bookmarked,
  }) =>
      NotePage(
        id: id,
        index: index ?? this.index,
        template: template ?? this.template,
        slideContent: slideContent ?? this.slideContent,
        strokes: strokes ?? this.strokes,
        shapes: shapes ?? this.shapes,
        textAnnotations: textAnnotations ?? this.textAnnotations,
        boardSnapshots: boardSnapshots ?? this.boardSnapshots,
        images: images ?? this.images,
        ghostSuggestions: ghostSuggestions ?? this.ghostSuggestions,
        paperTheme: clearPaperTheme ? null : (paperTheme ?? this.paperTheme),
        pencilKitDataBase64: pencilKitDataBase64 ?? this.pencilKitDataBase64,
        cornellMarginEnabled:
            cornellMarginEnabled ?? this.cornellMarginEnabled,
        bookmarked: bookmarked ?? this.bookmarked,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'index': index,
        'template': template.name,
        'slideContent': slideContent?.toJson(),
        'strokes': strokes.map((e) => e.toJson()).toList(),
        'shapes': shapes.map((e) => e.toJson()).toList(),
        'textAnnotations': textAnnotations.map((e) => e.toJson()).toList(),
        'boardSnapshots': boardSnapshots.map((e) => e.toJson()).toList(),
        if (images.isNotEmpty) 'images': images.map((e) => e.toJson()).toList(),
        'ghostSuggestions': ghostSuggestions.map((e) => e.toJson()).toList(),
        if (paperTheme != null) 'paperTheme': paperTheme!.toJson(),
        if (pencilKitDataBase64 != null && pencilKitDataBase64!.isNotEmpty)
          'pencilKitDataBase64': pencilKitDataBase64,
        'cornellMarginEnabled': cornellMarginEnabled,
        'bookmarked': bookmarked,
      };

  factory NotePage.fromJson(Map<String, dynamic> json) => NotePage(
        id: json['id'] as String,
        index: (json['index'] as num).toInt(),
        template: PaperTemplate.values.firstWhere(
          (e) => e.name == json['template'],
          orElse: () => PaperTemplate.lectureSlide,
        ),
        slideContent: json['slideContent'] != null
            ? SlideContent.fromJson(
                json['slideContent'] as Map<String, dynamic>)
            : null,
        strokes: (json['strokes'] as List<dynamic>? ?? const [])
            .map((e) => InkStroke.fromJson(e as Map<String, dynamic>))
            .toList(),
        shapes: (json['shapes'] as List<dynamic>? ?? const [])
            .map((e) => ShapeAnnotation.fromJson(e as Map<String, dynamic>))
            .toList(),
        textAnnotations: (json['textAnnotations'] as List<dynamic>? ?? const [])
            .map((e) => TextAnnotation.fromJson(e as Map<String, dynamic>))
            .toList(),
        boardSnapshots: (json['boardSnapshots'] as List<dynamic>? ?? const [])
            .map((e) => BoardSnapshot.fromJson(e as Map<String, dynamic>))
            .toList(),
        images: (json['images'] as List<dynamic>? ?? const [])
            .map((e) => CanvasImageItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        ghostSuggestions:
            (json['ghostSuggestions'] as List<dynamic>? ?? const [])
                .map((e) =>
                    GhostInkSuggestion.fromJson(e as Map<String, dynamic>))
                .toList(),
        paperTheme: json['paperTheme'] != null
            ? PaperThemeConfig.fromJson(
                json['paperTheme'] as Map<String, dynamic>)
            : null,
        pencilKitDataBase64: json['pencilKitDataBase64'] as String?,
        cornellMarginEnabled: json['cornellMarginEnabled'] as bool? ?? false,
        bookmarked: json['bookmarked'] as bool? ?? false,
      );
}

class Notebook {
  const Notebook({
    required this.id,
    required this.folderId,
    required this.title,
    required this.subject,
    required this.updatedAtMs,
    required this.pages,
    this.transcripts = const [],
    this.versions = const [],
    this.hasImportedPdf = false,
    this.pdfFileName,
    this.totalRecordedMs = 0,
    this.favorite = false,
  });

  final String id;
  final String folderId;
  final String title;
  final String subject;
  final int updatedAtMs;
  final List<NotePage> pages;
  final List<TranscriptSegment> transcripts;
  final List<NotebookVersionEntry> versions;
  final bool hasImportedPdf;
  final String? pdfFileName;
  final int totalRecordedMs;
  final bool favorite;

  int get examHighlightCount {
    var count = 0;
    for (final p in pages) {
      count += p.textAnnotations.where((t) => t.isExamCritical).length;
      count += p.ghostSuggestions
          .where((g) => g.isExamCritical && g.status == GhostInkStatus.pending)
          .length;
    }
    return count;
  }

  int get totalBlankSlotsCount {
    var count = 0;
    for (final p in pages) {
      count += p.slideContent?.blankSlots.length ?? 0;
    }
    return count;
  }

  Notebook copyWith({
    String? folderId,
    String? title,
    String? subject,
    int? updatedAtMs,
    List<NotePage>? pages,
    List<TranscriptSegment>? transcripts,
    List<NotebookVersionEntry>? versions,
    bool? hasImportedPdf,
    String? pdfFileName,
    int? totalRecordedMs,
    bool? favorite,
  }) =>
      Notebook(
        id: id,
        folderId: folderId ?? this.folderId,
        title: title ?? this.title,
        subject: subject ?? this.subject,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
        pages: pages ?? this.pages,
        transcripts: transcripts ?? this.transcripts,
        versions: versions ?? this.versions,
        hasImportedPdf: hasImportedPdf ?? this.hasImportedPdf,
        pdfFileName: pdfFileName ?? this.pdfFileName,
        totalRecordedMs: totalRecordedMs ?? this.totalRecordedMs,
        favorite: favorite ?? this.favorite,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'folderId': folderId,
        'title': title,
        'subject': subject,
        'updatedAtMs': updatedAtMs,
        'pages': pages.map((e) => e.toJson()).toList(),
        'transcripts': transcripts.map((e) => e.toJson()).toList(),
        'versions': versions.map((e) => e.toJson()).toList(),
        'hasImportedPdf': hasImportedPdf,
        'pdfFileName': pdfFileName,
        'totalRecordedMs': totalRecordedMs,
        'favorite': favorite,
      };

  factory Notebook.fromJson(Map<String, dynamic> json) => Notebook(
        id: json['id'] as String,
        folderId: json['folderId'] as String,
        title: json['title'] as String,
        subject: json['subject'] as String? ?? '일반',
        updatedAtMs: (json['updatedAtMs'] as num).toInt(),
        pages: (json['pages'] as List<dynamic>)
            .map((e) => NotePage.fromJson(e as Map<String, dynamic>))
            .toList(),
        transcripts: (json['transcripts'] as List<dynamic>? ?? const [])
            .map((e) => TranscriptSegment.fromJson(e as Map<String, dynamic>))
            .toList(),
        versions: (json['versions'] as List<dynamic>? ?? const [])
            .map(
                (e) => NotebookVersionEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
        hasImportedPdf: json['hasImportedPdf'] as bool? ?? false,
        pdfFileName: json['pdfFileName'] as String?,
        totalRecordedMs: (json['totalRecordedMs'] as num?)?.toInt() ?? 0,
        favorite: json['favorite'] as bool? ?? false,
      );
}

class NoteFolder {
  const NoteFolder({
    required this.id,
    required this.name,
    required this.colorValue,
  });

  final String id;
  final String name;
  final int colorValue;

  Color get color => Color(colorValue);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'colorValue': colorValue,
      };

  factory NoteFolder.fromJson(Map<String, dynamic> json) => NoteFolder(
        id: json['id'] as String,
        name: json['name'] as String,
        colorValue: (json['colorValue'] as num).toInt(),
      );
}

class HandwritingCalibration {
  const HandwritingCalibration({
    this.slantDegrees = -3.5,
    this.strokeWeight = 1.0,
    this.letterSpacing = 0.4,
    this.naturalJitter = 0.25,
    this.neatnessFactor = 0.65,
    this.isCalibrated = false,
    this.sampleStrokeCount = 0,
    this.harvestedStrokeCount = 0,
    this.rejectedSloppyCount = 0,
    this.seedStepsCompleted = 0,
    this.learnedPatterns = const ['p = p_a + p_v', 'ω', 'φ', '→', '★'],
  });

  final double slantDegrees;
  final double strokeWeight;
  final double letterSpacing;
  final double naturalJitter;

  /// 0.0 = raw authentic user handwriting, 1.0 = neatest well-rested user handwriting
  final double neatnessFactor;
  final bool isCalibrated;
  final int sampleStrokeCount;
  final int harvestedStrokeCount;
  final int rejectedSloppyCount;
  final int seedStepsCompleted;
  final List<String> learnedPatterns;

  /// Dynamic sync percentage reflecting Cold-Start 90s seed + Continuous Passive Learning.
  int get syncPercent {
    final base = 52;
    final seedBonus = (seedStepsCompleted.clamp(0, 3) * 8); // up to +24%
    final sampleBonus = (sampleStrokeCount * 0.4).round().clamp(0, 8);
    final continuousBonus = (harvestedStrokeCount * 0.6).round().clamp(0, 14);
    return (base + seedBonus + sampleBonus + continuousBonus).clamp(52, 98);
  }

  HandwritingCalibration copyWith({
    double? slantDegrees,
    double? strokeWeight,
    double? letterSpacing,
    double? naturalJitter,
    double? neatnessFactor,
    bool? isCalibrated,
    int? sampleStrokeCount,
    int? harvestedStrokeCount,
    int? rejectedSloppyCount,
    int? seedStepsCompleted,
    List<String>? learnedPatterns,
  }) =>
      HandwritingCalibration(
        slantDegrees: slantDegrees ?? this.slantDegrees,
        strokeWeight: strokeWeight ?? this.strokeWeight,
        letterSpacing: letterSpacing ?? this.letterSpacing,
        naturalJitter: naturalJitter ?? this.naturalJitter,
        neatnessFactor: neatnessFactor ?? this.neatnessFactor,
        isCalibrated: isCalibrated ?? this.isCalibrated,
        sampleStrokeCount: sampleStrokeCount ?? this.sampleStrokeCount,
        harvestedStrokeCount:
            harvestedStrokeCount ?? this.harvestedStrokeCount,
        rejectedSloppyCount: rejectedSloppyCount ?? this.rejectedSloppyCount,
        seedStepsCompleted: seedStepsCompleted ?? this.seedStepsCompleted,
        learnedPatterns: learnedPatterns ?? this.learnedPatterns,
      );

  Map<String, dynamic> toJson() => {
        'slantDegrees': slantDegrees,
        'strokeWeight': strokeWeight,
        'letterSpacing': letterSpacing,
        'naturalJitter': naturalJitter,
        'neatnessFactor': neatnessFactor,
        'isCalibrated': isCalibrated,
        'sampleStrokeCount': sampleStrokeCount,
        'harvestedStrokeCount': harvestedStrokeCount,
        'rejectedSloppyCount': rejectedSloppyCount,
        'seedStepsCompleted': seedStepsCompleted,
        'learnedPatterns': learnedPatterns,
      };

  factory HandwritingCalibration.fromJson(Map<String, dynamic> json) =>
      HandwritingCalibration(
        slantDegrees: (json['slantDegrees'] as num?)?.toDouble() ?? -3.5,
        strokeWeight: (json['strokeWeight'] as num?)?.toDouble() ?? 1.0,
        letterSpacing: (json['letterSpacing'] as num?)?.toDouble() ?? 0.4,
        naturalJitter: (json['naturalJitter'] as num?)?.toDouble() ?? 0.25,
        neatnessFactor: (json['neatnessFactor'] as num?)?.toDouble() ?? 0.65,
        isCalibrated: json['isCalibrated'] as bool? ?? false,
        sampleStrokeCount: (json['sampleStrokeCount'] as num?)?.toInt() ?? 0,
        harvestedStrokeCount:
            (json['harvestedStrokeCount'] as num?)?.toInt() ?? 0,
        rejectedSloppyCount:
            (json['rejectedSloppyCount'] as num?)?.toInt() ?? 0,
        seedStepsCompleted:
            (json['seedStepsCompleted'] as num?)?.toInt() ?? 0,
        learnedPatterns: (json['learnedPatterns'] as List<dynamic>? ??
                const ['p = p_a + p_v', 'ω', 'φ', '→', '★'])
            .map((e) => e.toString())
            .toList(),
      );
}

/// Pen feel and stabilizer tuning parameters.
class InkFeelSettings {
  const InkFeelSettings({
    this.stabilizer = 0.0,
    this.pressureSensitivity = 0.55,
    this.tipTaper = true,
    this.highlighterStraighten = false,
    this.tiltShading = true,
    this.hapticFeedback = true,
    this.shapeAutoSnap = false,
    this.twoFingerUndo = false,
  });

  /// Adaptive stabilizer (`0.0` = raw exact handwriting, `1.0` = heavy calligraphy smoothing).
  final double stabilizer;
  /// Stylus pressure dynamic modulation (`0.0` = uniform, `1.0` = dramatic thick-thin feel).
  final double pressureSensitivity;
  /// Organic entry & lift-off tip taper.
  final bool tipTaper;
  /// Optional auto-straightening for near-horizontal highlighter strokes (OFF by default).
  final bool highlighterStraighten;
  /// Stylus sideways tilt broadens 2B pencil into graphite shading.
  final bool tiltShading;
  /// Subtle haptic confirmation on actions.
  final bool hapticFeedback;
  /// Optional Hold-to-Snap geometric auto-correction (OFF by default so letters never warp).
  final bool shapeAutoSnap;
  /// Optional 2-finger tap Undo / 3-finger tap Redo (OFF by default to prevent palm Undo).
  final bool twoFingerUndo;

  InkFeelSettings copyWith({
    double? stabilizer,
    double? pressureSensitivity,
    bool? tipTaper,
    bool? highlighterStraighten,
    bool? tiltShading,
    bool? hapticFeedback,
    bool? shapeAutoSnap,
    bool? twoFingerUndo,
  }) =>
      InkFeelSettings(
        stabilizer: stabilizer ?? this.stabilizer,
        pressureSensitivity: pressureSensitivity ?? this.pressureSensitivity,
        tipTaper: tipTaper ?? this.tipTaper,
        highlighterStraighten:
            highlighterStraighten ?? this.highlighterStraighten,
        tiltShading: tiltShading ?? this.tiltShading,
        hapticFeedback: hapticFeedback ?? this.hapticFeedback,
        shapeAutoSnap: shapeAutoSnap ?? this.shapeAutoSnap,
        twoFingerUndo: twoFingerUndo ?? this.twoFingerUndo,
      );

  Map<String, dynamic> toJson() => {
        'stabilizer': stabilizer,
        'pressureSensitivity': pressureSensitivity,
        'tipTaper': tipTaper,
        'highlighterStraighten': highlighterStraighten,
        'tiltShading': tiltShading,
        'hapticFeedback': hapticFeedback,
        'shapeAutoSnap': shapeAutoSnap,
        'twoFingerUndo': twoFingerUndo,
      };

  factory InkFeelSettings.fromJson(Map<String, dynamic> json) => InkFeelSettings(
        stabilizer: (json['stabilizer'] as num?)?.toDouble() ?? 0.0,
        pressureSensitivity:
            (json['pressureSensitivity'] as num?)?.toDouble() ?? 0.55,
        tipTaper: json['tipTaper'] as bool? ?? true,
        highlighterStraighten: json['highlighterStraighten'] as bool? ?? false,
        tiltShading: json['tiltShading'] as bool? ?? true,
        hapticFeedback: json['hapticFeedback'] as bool? ?? true,
        shapeAutoSnap: json['shapeAutoSnap'] as bool? ?? false,
        twoFingerUndo: json['twoFingerUndo'] as bool? ?? false,
      );

  @override
  bool operator ==(Object other) =>
      other is InkFeelSettings &&
      other.stabilizer == stabilizer &&
      other.pressureSensitivity == pressureSensitivity &&
      other.tipTaper == tipTaper &&
      other.highlighterStraighten == highlighterStraighten &&
      other.tiltShading == tiltShading &&
      other.hapticFeedback == hapticFeedback &&
      other.shapeAutoSnap == shapeAutoSnap &&
      other.twoFingerUndo == twoFingerUndo;

  @override
  int get hashCode => Object.hash(
        stabilizer,
        pressureSensitivity,
        tipTaper,
        highlighterStraighten,
        tiltShading,
        hapticFeedback,
        shapeAutoSnap,
        twoFingerUndo,
      );
}

class AppSettingsState {
  const AppSettingsState({
    this.aiThirdPartyOptIn = false,
    this.aiOptInTimestampMs,
    this.aiProviderName = '전남대 타임리 AI (Timely API · GPT/Gemini/Claude)',
    this.aiBackendProvider = 'timely_openai',
    this.aiBaseUrl = 'https://hello.timelyai.io/api/v2/chat/direct/openai/v1',
    this.aiModelName = 'gpt-4o-mini',
    this.lectureRecordingLegalAck = false,
    this.darkTheme = false,
    this.leftHandedToolbar = false,
    this.stylusOnlyPalmRejection = false,
    this.continuousScroll = true,
    this.showTabletPreviewBar = false,
    this.selectedHandwritingId = 'my_handwriting',
    this.geminiApiKey = '',
    this.parserBackendUrl = '',
    this.calibration = const HandwritingCalibration(),
    this.inkFeel = const InkFeelSettings(),
    this.plan = SubscriptionPlan.free,
    this.usedAiMinutesThisMonth = 18,
    this.usedBoardScansThisMonth = 2,
    this.autoRenewEnabled = true,
    this.reportedAiIds = const [],
    this.customColors = const [],
    this.customPaperThemes = const [],
  });

  final bool aiThirdPartyOptIn;
  final int? aiOptInTimestampMs;
  final String aiProviderName;
  /// Backend AI routing preset: `timely_openai` | `timely_google` | `timely_anthropic` | `openai_direct` | `google_direct`.
  final String aiBackendProvider;
  final String aiBaseUrl;
  final String aiModelName;
  final bool lectureRecordingLegalAck;
  final bool darkTheme;
  final bool leftHandedToolbar;
  final bool stylusOnlyPalmRejection;
  final bool continuousScroll;
  final bool showTabletPreviewBar;
  final String selectedHandwritingId;
  /// Unified user AI API key (Timely AI key / Gemini key / OpenAI key; stored locally only).
  final String geminiApiKey;
  final String parserBackendUrl;
  final HandwritingCalibration calibration;
  final InkFeelSettings inkFeel;
  final SubscriptionPlan plan;
  final int usedAiMinutesThisMonth;
  final int usedBoardScansThisMonth;
  final bool autoRenewEnabled;
  final List<String> reportedAiIds;
  final List<int> customColors;
  final List<PaperThemeConfig> customPaperThemes;

  String get aiApiKey => geminiApiKey;

  bool get hasRemainingAiQuota =>
      usedAiMinutesThisMonth < plan.monthlyAiMinutesCap;

  AppSettingsState copyWith({
    bool? aiThirdPartyOptIn,
    int? aiOptInTimestampMs,
    String? aiProviderName,
    String? aiBackendProvider,
    String? aiBaseUrl,
    String? aiModelName,
    bool? lectureRecordingLegalAck,
    bool? darkTheme,
    bool? leftHandedToolbar,
    bool? stylusOnlyPalmRejection,
    bool? continuousScroll,
    bool? showTabletPreviewBar,
    String? selectedHandwritingId,
    String? geminiApiKey,
    String? parserBackendUrl,
    HandwritingCalibration? calibration,
    InkFeelSettings? inkFeel,
    SubscriptionPlan? plan,
    int? usedAiMinutesThisMonth,
    int? usedBoardScansThisMonth,
    bool? autoRenewEnabled,
    List<String>? reportedAiIds,
    List<int>? customColors,
    List<PaperThemeConfig>? customPaperThemes,
  }) =>
      AppSettingsState(
        aiThirdPartyOptIn: aiThirdPartyOptIn ?? this.aiThirdPartyOptIn,
        aiOptInTimestampMs: aiOptInTimestampMs ?? this.aiOptInTimestampMs,
        aiProviderName: aiProviderName ?? this.aiProviderName,
        aiBackendProvider: aiBackendProvider ?? this.aiBackendProvider,
        aiBaseUrl: aiBaseUrl ?? this.aiBaseUrl,
        aiModelName: aiModelName ?? this.aiModelName,
        lectureRecordingLegalAck:
            lectureRecordingLegalAck ?? this.lectureRecordingLegalAck,
        darkTheme: darkTheme ?? this.darkTheme,
        leftHandedToolbar: leftHandedToolbar ?? this.leftHandedToolbar,
        stylusOnlyPalmRejection:
            stylusOnlyPalmRejection ?? this.stylusOnlyPalmRejection,
        continuousScroll: continuousScroll ?? this.continuousScroll,
        showTabletPreviewBar:
            showTabletPreviewBar ?? this.showTabletPreviewBar,
        selectedHandwritingId:
            selectedHandwritingId ?? this.selectedHandwritingId,
        geminiApiKey: geminiApiKey ?? this.geminiApiKey,
        parserBackendUrl: parserBackendUrl ?? this.parserBackendUrl,
        calibration: calibration ?? this.calibration,
        inkFeel: inkFeel ?? this.inkFeel,
        plan: plan ?? this.plan,
        usedAiMinutesThisMonth:
            usedAiMinutesThisMonth ?? this.usedAiMinutesThisMonth,
        usedBoardScansThisMonth:
            usedBoardScansThisMonth ?? this.usedBoardScansThisMonth,
        autoRenewEnabled: autoRenewEnabled ?? this.autoRenewEnabled,
        reportedAiIds: reportedAiIds ?? this.reportedAiIds,
        customColors: customColors ?? this.customColors,
        customPaperThemes: customPaperThemes ?? this.customPaperThemes,
      );

  Map<String, dynamic> toJson() => {
        'aiThirdPartyOptIn': aiThirdPartyOptIn,
        'aiOptInTimestampMs': aiOptInTimestampMs,
        'aiProviderName': aiProviderName,
        'aiBackendProvider': aiBackendProvider,
        'aiBaseUrl': aiBaseUrl,
        'aiModelName': aiModelName,
        'lectureRecordingLegalAck': lectureRecordingLegalAck,
        'darkTheme': darkTheme,
        'leftHandedToolbar': leftHandedToolbar,
        'stylusOnlyPalmRejection': stylusOnlyPalmRejection,
        'continuousScroll': continuousScroll,
        'showTabletPreviewBar': showTabletPreviewBar,
        'selectedHandwritingId': selectedHandwritingId,
        'geminiApiKey': geminiApiKey,
        'parserBackendUrl': parserBackendUrl,
        'calibration': calibration.toJson(),
        'inkFeel': inkFeel.toJson(),
        'plan': plan.name,
        'usedAiMinutesThisMonth': usedAiMinutesThisMonth,
        'usedBoardScansThisMonth': usedBoardScansThisMonth,
        'autoRenewEnabled': autoRenewEnabled,
        'reportedAiIds': reportedAiIds,
        if (customColors.isNotEmpty) 'customColors': customColors,
        if (customPaperThemes.isNotEmpty)
          'customPaperThemes':
              customPaperThemes.map((e) => e.toJson()).toList(),
      };

  factory AppSettingsState.fromJson(Map<String, dynamic> json) =>
      AppSettingsState(
        aiThirdPartyOptIn: json['aiThirdPartyOptIn'] as bool? ?? false,
        aiOptInTimestampMs: (json['aiOptInTimestampMs'] as num?)?.toInt(),
        aiProviderName: json['aiProviderName'] as String? ??
            '전남대 타임리 AI (Timely API · GPT/Gemini/Claude)',
        aiBackendProvider:
            json['aiBackendProvider'] as String? ?? 'timely_openai',
        aiBaseUrl: json['aiBaseUrl'] as String? ??
            'https://hello.timelyai.io/api/v2/chat/direct/openai/v1',
        aiModelName: json['aiModelName'] as String? ?? 'gpt-4o-mini',
        lectureRecordingLegalAck:
            json['lectureRecordingLegalAck'] as bool? ?? false,
        darkTheme: json['darkTheme'] as bool? ?? false,
        leftHandedToolbar: json['leftHandedToolbar'] as bool? ?? false,
        stylusOnlyPalmRejection:
            json['stylusOnlyPalmRejection'] as bool? ?? false,
        continuousScroll: json['continuousScroll'] as bool? ?? true,
        showTabletPreviewBar: json['showTabletPreviewBar'] as bool? ?? false,
        selectedHandwritingId:
            json['selectedHandwritingId'] as String? ?? 'my_handwriting',
        geminiApiKey: json['geminiApiKey'] as String? ?? '',
        parserBackendUrl:
            json['parserBackendUrl'] as String? ?? '',
        calibration: json['calibration'] != null
            ? HandwritingCalibration.fromJson(
                json['calibration'] as Map<String, dynamic>)
            : const HandwritingCalibration(),
        inkFeel: json['inkFeel'] != null
            ? InkFeelSettings.fromJson(json['inkFeel'] as Map<String, dynamic>)
            : const InkFeelSettings(),
        plan: SubscriptionPlan.values.firstWhere(
          (e) => e.name == json['plan'],
          orElse: () => SubscriptionPlan.free,
        ),
        usedAiMinutesThisMonth:
            (json['usedAiMinutesThisMonth'] as num?)?.toInt() ?? 18,
        usedBoardScansThisMonth:
            (json['usedBoardScansThisMonth'] as num?)?.toInt() ?? 2,
        autoRenewEnabled: json['autoRenewEnabled'] as bool? ?? true,
        reportedAiIds: (json['reportedAiIds'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
        customColors: (json['customColors'] as List<dynamic>? ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        customPaperThemes:
            (json['customPaperThemes'] as List<dynamic>? ?? const [])
                .map((e) =>
                    PaperThemeConfig.fromJson(e as Map<String, dynamic>))
                .toList(),
      );
}
