import 'package:material_ui/material_ui.dart';
import '../config/app_config.dart';
import '../theme/skynote_theme.dart';

/// Mandatory active opt-in consent dialog before sending note context to a third-party AI API.
Future<bool?> showAiDataConsentModal(
  BuildContext context, {
  required String providerName,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Row(
        children: [
          Icon(Icons.verified_user_rounded, color: SkyNoteColors.ghostIndigo),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              '외부 AI 데이터 전송 동의',
              style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'AI 필기 보조 기능을 사용하려면 아래 항목이 암호화(HTTPS)되어 선택한 AI 제공사로 전송됩니다.',
                style: TextStyle(fontSize: 13.5, height: 1.5),
              ),
              const SizedBox(height: 12),
              _infoBox(
                ctx,
                title: '전송 받는 제공사',
                body: providerName,
              ),
              const SizedBox(height: 8),
              _infoBox(
                ctx,
                title: '전송 항목 및 목적',
                body:
                    '• 현재 페이지 텍스트 요약 및 선택된 필기 영역 이미지\n'
                    '• 기기 내 음성인식 텍스트 (음성 원본 파일은 서버로 업로드하지 않음)',
              ),
              const SizedBox(height: 8),
              _infoBox(
                ctx,
                title: '동의 거부 시 안내',
                body:
                    '동의하지 않아도 PDF 열람, 필기, 종이 테마, 자, 사진 삽입 등 모든 기본 노트 기능을 오프라인으로 사용할 수 있습니다.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('오프라인만 사용'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: SkyNoteColors.ghostIndigo,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('동의하고 계속'),
        ),
      ],
    ),
  );
}

/// Lecture recording participant & personal-study compliance confirmation dialog.
Future<bool?> showLectureRecordingLegalModal(BuildContext context) {
  var c1 = false;
  var c2 = false;
  var c3 = false;

  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.mic_none_rounded, color: SkyNoteColors.examAmber),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                '강의 녹음 전 확인',
                style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '적법한 개인 학습 녹음을 위해 아래 항목을 확인해 주세요. 녹음 중에는 화면에 빨간 표시가 유지됩니다.',
                  style: TextStyle(fontSize: 13.5, height: 1.45),
                ),
                const SizedBox(height: 10),
                CheckboxListTile(
                  value: c1,
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    '본인이 직접 수강 중인 강의이며, 타인 간 비공개 대화를 무단 녹음하지 않습니다.',
                    style: TextStyle(fontSize: 13),
                  ),
                  onChanged: (v) => setLocal(() => c1 = v ?? false),
                ),
                CheckboxListTile(
                  value: c2,
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    '녹음 및 요약 결과는 개인 복습 용도로만 사용하며 외부에 무단 공유하지 않습니다.',
                    style: TextStyle(fontSize: 13),
                  ),
                  onChanged: (v) => setLocal(() => c2 = v ?? false),
                ),
                CheckboxListTile(
                  value: c3,
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    '수업 규정 또는 강의자의 녹음 제한 안내가 없는 강의임을 확인했습니다.',
                    style: TextStyle(fontSize: 13),
                  ),
                  onChanged: (v) => setLocal(() => c3 = v ?? false),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SkyNoteColors.recordingRed,
            ),
            onPressed: (c1 && c2 && c3)
                ? () => Navigator.of(ctx).pop(true)
                : null,
            child: const Text('확인하고 시작'),
          ),
        ],
      ),
    ),
  );
}

/// Generative AI output reporting and immediate hiding dialog.
Future<String?> showReportAiContentDialog(
  BuildContext context, {
  required String excerpt,
}) {
  final reasons = [
    '사실과 다른 오류 내용',
    '강의 맥락과 무관하거나 부적절한 표현',
    '민감한 정보가 잘못 포함됨',
    '수식·전공 용어 오인식',
  ];
  var selected = reasons.first;

  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.flag_rounded, color: SkyNoteColors.recordingRed),
            SizedBox(width: 8),
            Text('AI 제안 신고 및 숨기기', style: TextStyle(fontSize: 17)),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(ctx)
                      .colorScheme
                      .surfaceContainerHighest
                      .withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  excerpt,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              const SizedBox(height: 12),
              ...reasons.map(
                (r) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    selected == r
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: selected == r
                        ? SkyNoteColors.ghostIndigo
                        : Colors.grey,
                    size: 20,
                  ),
                  title: Text(r, style: const TextStyle(fontSize: 13)),
                  onTap: () => setLocal(() => selected = r),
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
              backgroundColor: SkyNoteColors.recordingRed,
            ),
            onPressed: () => Navigator.of(ctx).pop(selected),
            child: const Text('신고 및 숨기기'),
          ),
        ],
      ),
    ),
  );
}

void showLegalDocumentSheet(
  BuildContext context, {
  required String title,
  required String body,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      builder: (_, controller) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            const Divider(),
            Expanded(
              child: SingleChildScrollView(
                controller: controller,
                child: Text(
                  body,
                  style: const TextStyle(fontSize: 13.5, height: 1.65),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _infoBox(
  BuildContext context, {
  required String title,
  required String body,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: isDark
          ? Colors.white.withValues(alpha: 0.05)
          : const Color(0xFFF6F7FB),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: SkyNoteColors.ghostIndigo,
          ),
        ),
        const SizedBox(height: 4),
        Text(body, style: const TextStyle(fontSize: 12.5, height: 1.48)),
      ],
    ),
  );
}

const String kTermsOfServiceText = '''
[${PadnoConfig.appName} 서비스 이용약관]

제1조 (목적)
본 약관은 ${PadnoConfig.appName}(이하 "앱")가 제공하는 태블릿 필기 노트, PDF 주석, 이미지 삽입, 종이 테마 및 선택적 AI 학습 보조 기능의 이용 조건을 규정합니다.

제2조 (이용 요금)
현재 배포되는 ${PadnoConfig.appName} 1.0 버전의 모든 기본 필기 및 학습 기능은 무료로 제공됩니다. 추후 유료 부가 기능이 도입되는 경우 사전에 명확히 안내합니다.

제3조 (저작권 및 사적 이용 준수)
1. 이용자는 본인이 직접 수강 중인 강의에 한하여 개인 학습·복습 목적으로만 강의안 주석 및 녹음 보조 기능을 사용할 수 있습니다.
2. 강의 자료, 녹음 내용, AI 보조 필기를 권리자의 허락 없이 외부 공유·게시·판매하는 행위는 금지되며 이에 따른 책임은 이용자에게 있습니다.
3. 강의자 또는 교육기관이 녹음을 제한한 수업에서는 녹음 기능을 사용하지 않아야 합니다.

제4조 (AI 참고 제안 안내)
선택적 AI 보조 기능이 생성하는 문구와 수식은 학습 참고용이며 오류가 있을 수 있습니다. 부적절하거나 부정확한 제안은 앱 내 신고/숨기기 버튼으로 즉시 숨길 수 있습니다.

제5조 (고객지원)
문의 이메일: ${PadnoConfig.supportEmail}
''';

const String kPrivacyPolicyText = '''
[${PadnoConfig.appName} 개인정보처리방침]

1. 기기 로컬 저장 (기본)
• 노트 필기 데이터, 가져온 PDF, 삽입 이미지, 필기체 설정 및 환경설정은 이용자의 기기 내부에만 저장됩니다.
• 별도의 회원가입이 필요 없으며, 광고 추적(IDFA)이나 제3자 분석 SDK를 사용하지 않습니다.

2. 선택적 외부 AI 전송 (사전 동의 시)
• 이용자가 설정에서 외부 AI 전송에 직접 동의하고 API 연결을 활성화한 경우에만 현재 페이지 텍스트 요약, 기기 내 음성인식 텍스트 또는 선택된 필기 영역 이미지가 HTTPS로 암호화되어 지정된 AI 제공사로 전송됩니다.
• 음성 원본 파일은 서버로 업로드하지 않습니다.
• 이용자는 언제든지 설정에서 AI 전송 동의를 철회할 수 있으며, 미동의 상태에서도 모든 기본 필기 기능을 정상 이용할 수 있습니다.

3. 데이터 파기
이용자는 앱 내 [설정 > 모든 로컬 데이터 초기화] 메뉴에서 기기 내 모든 노트, 사진, API 키 및 동의 이력을 즉시 영구 삭제할 수 있습니다.

4. 문의
개인정보 보호 문의: ${PadnoConfig.supportEmail}
''';
