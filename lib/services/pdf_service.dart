import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:uuid/uuid.dart';
import '../models/note_models.dart';
import 'pdf_slot_analyzer.dart';

class ImportedPdfResult {
  const ImportedPdfResult({
    required this.fileName,
    required this.pages,
    this.totalBlankSlots = 0,
    this.glossary = const [],
    this.usedPyMuPdfBackend = false,
  });

  final String fileName;
  final List<NotePage> pages;
  final int totalBlankSlots;
  final List<String> glossary;
  final bool usedPyMuPdfBackend;
}

class SkyNotePdfService {
  static const _uuid = Uuid();
  final PdfSlotAnalyzerService _slotAnalyzer = PdfSlotAnalyzerService();

  /// Imports a local PDF file using an optional backend parser or 100% on-device/browser PDF.js rasterizer.
  /// Compresses rasterized pages to crisp JPEG so multi-page lecture decks load fast on iPad IndexedDB.
  Future<ImportedPdfResult?> importPdfAsPages({
    String backendUrl = '',
    void Function(int completedPages)? onPageProgress,
  }) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null) return null;

    final Uint8List bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;

    // 1. Try optional Python PyMuPDF vector parser backend when configured/available
    final backendRes = await _slotAnalyzer.tryParseWithPythonBackend(
      pdfBytes: bytes,
      fileName: file.name,
      backendUrl: backendUrl,
    );
    if (backendRes != null && backendRes.pages.isNotEmpty) {
      onPageProgress?.call(backendRes.pages.length);
      return ImportedPdfResult(
        fileName: file.name,
        pages: backendRes.pages,
        totalBlankSlots: backendRes.totalBlankSlots,
        glossary: backendRes.glossary,
        usedPyMuPdfBackend: true,
      );
    }

    // 2. 100% On-Device / Browser PDF.js Rasterizer (works standalone on iPad & GitHub Pages!)
    final pages = <NotePage>[];
    var pageIdx = 0;
    var detectedSlotsTotal = 0;

    try {
      await for (final raster in Printing.raster(bytes, dpi: 135)) {
        final pngBytes = await raster.toPng();
        // Compress to crisp JPEG (<= 1400px wide) so 30+ slide decks fit cleanly in iPad storage
        Uint8List optimizedBytes = pngBytes;
        try {
          final decoded = img.decodePng(pngBytes);
          if (decoded != null) {
            final resized = decoded.width > 1400
                ? img.copyResize(decoded, width: 1400)
                : decoded;
            optimizedBytes = Uint8List.fromList(img.encodeJpg(resized, quality: 86));
          }
        } catch (_) {}

        final b64 = base64Encode(optimizedBytes);
        final cvSlots = _slotAnalyzer.detectBlankSlotsOnDeviceFromPng(
          pngBytes: pngBytes,
          pageNumber: pageIdx + 1,
          slideTitle: '${file.name} p.${pageIdx + 1}',
        );
        detectedSlotsTotal += cvSlots.length;

        pages.add(
          NotePage(
            id: _uuid.v4(),
            index: pageIdx,
            template: PaperTemplate.lectureSlide,
            cornellMarginEnabled: false,
            slideContent: SlideContent(
              slideNumber: pageIdx + 1,
              courseCode: 'PDF 강의안',
              title: '${file.name} — p.${pageIdx + 1}',
              subtitle: cvSlots.isNotEmpty
                  ? '빈칸 ${cvSlots.length}개 감지됨'
                  : 'PDF 슬라이드',
              bullets: const [],
              pdfRasterBase64: b64,
              blankSlots: cvSlots,
              isBlankSolutionSlide:
                  cvSlots.any((s) => s.kind == BlankSlotKind.workedExample),
            ),
          ),
        );
        pageIdx++;
        onPageProgress?.call(pageIdx);
        if (pageIdx >= 60) break;
      }
    } catch (_) {
      pages.add(
        NotePage(
          id: _uuid.v4(),
          index: 0,
          template: PaperTemplate.lectureSlide,
          cornellMarginEnabled: false,
          slideContent: SlideContent(
            slideNumber: 1,
            courseCode: 'PDF 강의안',
            title: file.name,
            subtitle: 'PDF 렌더링에 실패했습니다 (암호화된 PDF인지 확인해 주세요)',
            bullets: const ['암호가 걸려 있지 않은 표준 PDF 파일을 선택해 주세요.'],
          ),
        ),
      );
    }

    if (pages.isEmpty) return null;
    return ImportedPdfResult(
      fileName: file.name,
      pages: pages,
      totalBlankSlots: detectedSlotsTotal,
      usedPyMuPdfBackend: false,
    );
  }

  /// Exports notebook to a standard PDF file using 100% bundled offline fonts.
  Future<Uint8List> buildExportPdfBytes(Notebook notebook) async {
    final doc = pw.Document(
      title: notebook.title,
      author: 'Padno',
    );

    final bodyFontData =
        await rootBundle.load('assets/fonts/GowunDodum-Regular.ttf');
    final handFontData =
        await rootBundle.load('assets/fonts/Gaegu-Regular.ttf');
    final fontRegular = pw.Font.ttf(bodyFontData);
    final fontBold = fontRegular;
    final handFont = pw.Font.ttf(handFontData);

    for (final page in notebook.pages) {
      Uint8List? rasterBg;
      if (page.slideContent?.pdfRasterBase64 != null) {
        try {
          rasterBg = base64Decode(page.slideContent!.pdfRasterBase64!);
        } catch (_) {}
      }

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.all(24),
          build: (context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      '${notebook.title}  |  Page ${page.index + 1}',
                      style: pw.TextStyle(
                        font: fontBold,
                        fontSize: 11,
                        color: PdfColors.grey800,
                      ),
                    ),
                    pw.Text(
                      notebook.subject,
                      style: pw.TextStyle(
                        font: fontRegular,
                        fontSize: 9,
                        color: PdfColors.indigo700,
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 8),
                pw.Expanded(
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      pw.Expanded(
                        flex: 7,
                        child: pw.Container(
                          padding: const pw.EdgeInsets.all(14),
                          decoration: pw.BoxDecoration(
                            color: PdfColor.fromInt(0xFFFAF9F6),
                            border: pw.Border.all(color: PdfColors.grey300),
                            borderRadius: pw.BorderRadius.circular(8),
                          ),
                          child: rasterBg != null
                              ? pw.Image(
                                  pw.MemoryImage(rasterBg),
                                  fit: pw.BoxFit.contain,
                                )
                              : _buildSlideSummaryPdf(
                                  page,
                                  fontRegular,
                                  fontBold,
                                ),
                        ),
                      ),
                      pw.SizedBox(width: 12),
                      pw.Expanded(
                        flex: 3,
                        child: pw.Container(
                          padding: const pw.EdgeInsets.all(12),
                          decoration: pw.BoxDecoration(
                            color: PdfColor.fromInt(0xFFF5F6FF),
                            border: pw.Border.all(color: PdfColors.indigo100),
                            borderRadius: pw.BorderRadius.circular(8),
                          ),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                '필기 & AI 확정 노트 (${page.strokes.length}획)',
                                style: pw.TextStyle(
                                  font: fontBold,
                                  fontSize: 10,
                                  color: PdfColors.indigo900,
                                ),
                              ),
                              pw.Divider(color: PdfColors.indigo200),
                              if (page.textAnnotations.isEmpty &&
                                  page.boardSnapshots.isEmpty)
                                pw.Text(
                                  '확정된 텍스트/AI 필기가 없습니다.',
                                  style: pw.TextStyle(
                                    font: fontRegular,
                                    fontSize: 9,
                                    color: PdfColors.grey600,
                                  ),
                                ),
                              ...page.textAnnotations.map(
                                (ann) => pw.Container(
                                  margin: const pw.EdgeInsets.only(bottom: 8),
                                  padding: const pw.EdgeInsets.all(6),
                                  decoration: pw.BoxDecoration(
                                    color: ann.isExamCritical
                                        ? PdfColor.fromInt(0xFFFEF3C7)
                                        : PdfColors.white,
                                    borderRadius: pw.BorderRadius.circular(4),
                                  ),
                                  child: pw.Text(
                                    ann.text,
                                    style: pw.TextStyle(
                                      font: handFont,
                                      fontSize: 11,
                                      color: PdfColor.fromInt(ann.colorValue),
                                    ),
                                  ),
                                ),
                              ),
                              ...page.boardSnapshots.map(
                                (snap) => pw.Container(
                                  margin: const pw.EdgeInsets.only(bottom: 8),
                                  padding: const pw.EdgeInsets.all(6),
                                  decoration: pw.BoxDecoration(
                                    color: PdfColors.white,
                                    border:
                                        pw.Border.all(color: PdfColors.teal200),
                                    borderRadius: pw.BorderRadius.circular(4),
                                  ),
                                  child: pw.Column(
                                    crossAxisAlignment:
                                        pw.CrossAxisAlignment.start,
                                    children: [
                                      pw.Text(
                                        '[판서] ${snap.caption}',
                                        style: pw.TextStyle(
                                          font: fontBold,
                                          fontSize: 8.5,
                                          color: PdfColors.teal800,
                                        ),
                                      ),
                                      pw.Text(
                                        snap.extractedFormula,
                                        style: pw.TextStyle(
                                          font: fontRegular,
                                          fontSize: 8.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 6),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      '※ 저작권법 제30조(사적 이용 복제) 안내: 본 내보내기 문서는 개인 학습·복습 전용이며 무단 배포·공유를 금지합니다.',
                      style: pw.TextStyle(
                        font: fontRegular,
                        fontSize: 7.5,
                        color: PdfColors.grey600,
                      ),
                    ),
                    pw.Text(
                      'Exported by Padno',
                      style: pw.TextStyle(
                        font: fontRegular,
                        fontSize: 7.5,
                        color: PdfColors.grey500,
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      );
    }

    return doc.save();
  }

  Future<void> exportAndSharePdf(Notebook notebook) async {
    final bytes = await buildExportPdfBytes(notebook);
    await Printing.sharePdf(
      bytes: bytes,
      filename: '${notebook.title.replaceAll(RegExp(r'[^a-zA-Z0-9가-힣_\-]'), '_')}_Padno.pdf',
    );
  }

  pw.Widget _buildSlideSummaryPdf(
    NotePage page,
    pw.Font regular,
    pw.Font bold,
  ) {
    final slide = page.slideContent;
    if (slide == null) {
      return pw.Center(
        child: pw.Text(
          '${page.template.label} 페이지 (사용자 필기 ${page.strokes.length}획)',
          style: pw.TextStyle(font: regular, fontSize: 12),
        ),
      );
    }
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          slide.courseCode,
          style: pw.TextStyle(
            font: bold,
            fontSize: 9,
            color: PdfColors.indigo700,
          ),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          slide.title,
          style: pw.TextStyle(font: bold, fontSize: 15),
        ),
        pw.SizedBox(height: 3),
        pw.Text(
          slide.subtitle,
          style: pw.TextStyle(
            font: regular,
            fontSize: 10,
            color: PdfColors.grey700,
          ),
        ),
        pw.SizedBox(height: 12),
        ...slide.bullets.map(
          (b) => pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 6),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('• ', style: pw.TextStyle(font: bold, fontSize: 10)),
                pw.Expanded(
                  child: pw.Text(
                    b,
                    style: pw.TextStyle(font: regular, fontSize: 10),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (slide.formula != null) ...[
          pw.SizedBox(height: 10),
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Text(
              slide.formula!,
              style: pw.TextStyle(font: bold, fontSize: 11),
            ),
          ),
        ],
      ],
    );
  }
}
