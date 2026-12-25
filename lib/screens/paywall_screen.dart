import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import '../models/note_models.dart';
import '../services/billing_service.dart';
import '../theme/skynote_theme.dart';
import '../widgets/compliance_modals.dart';

class PaywallScreen extends StatefulWidget {
  const PaywallScreen({
    super.key,
    required this.settings,
    required this.billingService,
    required this.onPlanActivated,
  });

  final AppSettingsState settings;
  final SkyNoteBillingService billingService;
  final ValueChanged<SubscriptionPlan> onPlanActivated;

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<PaywallScreen> {
  SubscriptionPlan _selectedPlan = SubscriptionPlan.proYearly;
  bool _busy = false;

  // Interactive unit economics simulator controls
  bool _smallBiz15 = true;
  bool _onDeviceStt = true;
  double _avgLectureHours = 28;

  final _krw = NumberFormat('#,###', 'ko_KR');

  Future<void> _handleSubscribe() async {
    setState(() => _busy = true);
    final launchedStore =
        await widget.billingService.purchasePlan(_selectedPlan);
    if (!mounted) return;
    setState(() => _busy = false);

    if (launchedStore) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('스토어 결제 시트를 열었습니다.')),
      );
      return;
    }

    // Transparent sandbox simulation when running on local emulator/web without live store account
    final confirmSandbox = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('인앱결제 샌드박스 테스트'),
        content: Text(
          '현재 기기(에뮬레이터/웹)에는 App Store 또는 Google Play 결제 상품이 아직 연결되지 않았습니다.\n\n'
          '출시 시에는 StoreKit 2 / Google Play Billing (${_selectedPlan == SubscriptionPlan.proYearly ? SkyNoteBillingService.yearlyProductId : SkyNoteBillingService.monthlyProductId})으로 결제됩니다.\n\n'
          '지금 테스트용으로 ${_selectedPlan.title} (${_selectedPlan.priceLabel}) 상태를 활성화해 보시겠습니까?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SkyNoteColors.ghostIndigo,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('샌드박스 Pro 활성화'),
          ),
        ],
      ),
    );
    if (confirmSandbox == true && mounted) {
      widget.onPlanActivated(_selectedPlan);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${_selectedPlan.title} 플랜이 테스트 활성화되었습니다.'),
        ),
      );
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleRestore() async {
    setState(() => _busy = true);
    final ok = await widget.billingService.restorePurchases();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '스토어 구매 복원 요청을 완료했습니다.'
              : '스토어 결제 환경이 연결되지 않아 복원할 내역이 없습니다. (App Store 3.1.2 구매 복원 연동 완료)',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final econ = SkyNoteBillingService.estimateMonthlyEconomics(
      plan: _selectedPlan,
      smallBusiness15PercentFee: _smallBiz15,
      avgMonthlyLectureHours: _avgLectureHours.round(),
      useOnDeviceStt: _onDeviceStt,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'SkyNote Pro 구독',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : _handleRestore,
            child: const Text('구매 복원'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 20),
            children: [
              // Hero Banner
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF312E81), Color(0xFF4F46E5)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        '실시간 AI 필기 코파일럿 · iPad & Galaxy Tab',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '강의 흐름을 놓치지 않는 나만의 실시간 Ghost Ink 노트',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '현재 플랜: ${widget.settings.plan.title}  ·  이번 달 AI 사용량 ${widget.settings.usedAiMinutesThisMonth}분 / ${widget.settings.plan.monthlyAiMinutesCap}분',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Plan Selector Cards (App Store 3.1.2 transparent pricing)
              Row(
                children: [
                  Expanded(
                    child: _planCard(
                      plan: SubscriptionPlan.proMonthly,
                      title: '월간 Pro',
                      price: '₩5,000',
                      period: '/ 월 (부가세 포함)',
                      badge: '언제든 해지 가능',
                      subtitle: '시험 기간만 가볍게 시작',
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _planCard(
                      plan: SubscriptionPlan.proYearly,
                      title: '연간 Pro',
                      price: '₩50,000',
                      period: '/ 년 (월 ₩4,167)',
                      badge: '17% 할인 · 추천',
                      subtitle: '두 학기 내내 10개월 가격으로 이용',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Transparent Fair Usage Cap & Feature Comparison (No misleading "Unlimited" claim)
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '플랜별 기능 및 월간 공정 사용 한도(Fair Usage) 투명 안내',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _compareRow('PDF 열람 · 펜/형광펜/올가미/로컬 녹음', '무제한', '무제한'),
                      _compareRow('실시간 AI 코파일럿 (Ghost Ink)', '월 2시간', '월 35시간'),
                      _compareRow('칠판 판서 AI 수식/도표 스캔', '월 10회', '월 100회'),
                      _compareRow('내 필기체 캘리브레이션 & 프리셋 5종', '기본 2종', '전체 지원'),
                      _compareRow('중간/기말 시험 강조 ★ 모아보기 · PDF 내보내기', '기본', '전체 지원'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Primary Subscribe CTA
              SizedBox(
                height: 48,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: SkyNoteColors.ghostIndigo,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _busy ? null : _handleSubscribe,
                  child: Text(
                    _busy
                        ? '스토어 연결 중...'
                        : '${_selectedPlan.title} 시작하기 (${_selectedPlan.priceLabel})',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Mandatory Apple 3.1.2 & Korea E-Commerce Act Auto-Renewal & Cancellation Disclosure
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.black.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '자동 갱신 · 해지 · 청약철회 안내 (App Store 3.1.2 / 전자상거래법)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '• 결제는 Apple ID 또는 Google Play 계정으로 청구되며, 현재 구독 기간 종료 24시간 전까지 해지하지 않으면 동일 금액(월 5,000원 또는 연 50,000원)으로 자동 갱신됩니다.\n'
                      '• 기기의 [설정 > 구독 관리] 또는 Google Play [정기 결제]에서 언제든 간편하게 해지할 수 있습니다.\n'
                      '• 결제 후 7일 이내에 Pro AI 기능을 미사용한 경우 스토어 정책에 따라 청약철회(전액 환불)를 요청할 수 있습니다.',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.5,
                        color: isDark
                            ? Colors.white70
                            : SkyNoteColors.inkSecondaryLight,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      children: [
                        TextButton(
                          onPressed: () => showLegalDocumentSheet(
                            context,
                            title: '서비스 이용약관',
                            body: kTermsOfServiceText,
                          ),
                          child: const Text('이용약관 (EULA)'),
                        ),
                        TextButton(
                          onPressed: () => showLegalDocumentSheet(
                            context,
                            title: '개인정보처리방침 및 국외 이전 고지',
                            body: kPrivacyPolicyText,
                          ),
                          child: const Text('개인정보처리방침'),
                        ),
                        TextButton(
                          onPressed: _handleRestore,
                          child: const Text('구매 복원'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Pricing & Unit Economics Simulator (for tuning 5,000 / 50,000 KRW later)
              Card(
                child: ExpansionTile(
                  leading: const Icon(
                    Icons.analytics_outlined,
                    color: SkyNoteColors.ghostIndigo,
                  ),
                  title: const Text(
                    '수익성 · AI 원가 시뮬레이터 (요금 조정 참고용)',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '예상 유저당 월 공헌이익: ₩${_krw.format(econ.contributionMarginKrw)} (마진 ${econ.marginPercent.toStringAsFixed(1)}%)',
                    style: TextStyle(
                      fontSize: 12,
                      color: econ.contributionMarginKrw >= 0
                          ? SkyNoteColors.successEmerald
                          : SkyNoteColors.recordingRed,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                      child: Column(
                        children: [
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('중소 개발자 스토어 수수료 15% 적용 (미적용 시 30%)'),
                            value: _smallBiz15,
                            onChanged: (v) => setState(() => _smallBiz15 = v),
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('On-Device STT 사용 (원가 0원 · 미사용 시 클라우드 STT 과금)'),
                            value: _onDeviceStt,
                            onChanged: (v) => setState(() => _onDeviceStt = v),
                          ),
                          Row(
                            children: [
                              Text(
                                '월 평균 강의 AI 사용: ${_avgLectureHours.round()}시간',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              Expanded(
                                child: Slider(
                                  value: _avgLectureHours,
                                  min: 5,
                                  max: 50,
                                  divisions: 9,
                                  onChanged: (v) =>
                                      setState(() => _avgLectureHours = v),
                                ),
                              ),
                            ],
                          ),
                          const Divider(),
                          _metricRow('월 환산 구독료 (VAT 포함)', '₩${_krw.format(econ.grossPriceKrw)}'),
                          _metricRow('부가세(10%) 제외 순매출', '₩${_krw.format(econ.netAfterVatKrw)}'),
                          _metricRow('스토어 수수료 (${_smallBiz15 ? '15%' : '30%'})', '-₩${_krw.format(econ.storeFeeKrw)}'),
                          _metricRow('개발자 실수령액', '₩${_krw.format(econ.developerNetKrw)}'),
                          _metricRow('예상 월 AI API 원가', '-₩${_krw.format(econ.estimatedAiCostKrw)}'),
                          _metricRow(
                            '유저당 월 공헌이익',
                            '₩${_krw.format(econ.contributionMarginKrw)} (${econ.marginPercent.toStringAsFixed(1)}%)',
                            highlight: true,
                            positive: econ.contributionMarginKrw >= 0,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _planCard({
    required SubscriptionPlan plan,
    required String title,
    required String price,
    required String period,
    required String badge,
    required String subtitle,
  }) {
    final selected = _selectedPlan == plan;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => setState(() => _selectedPlan = plan),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: selected
              ? (isDark
                  ? SkyNoteColors.ghostSurfaceDark
                  : SkyNoteColors.ghostSurfaceLight)
              : Theme.of(context).cardTheme.color,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? SkyNoteColors.ghostIndigo
                : Colors.grey.withValues(alpha: 0.28),
            width: selected ? 2.2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: selected
                        ? SkyNoteColors.ghostIndigo
                        : Colors.grey.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : null,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  price,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  period,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 12.5, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _compareRow(String feature, String freeVal, String proVal) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(flex: 5, child: Text(feature, style: const TextStyle(fontSize: 13))),
          Expanded(
            flex: 2,
            child: Text(
              freeVal,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: Colors.grey),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              proVal,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: SkyNoteColors.ghostIndigo,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricRow(
    String label,
    String value, {
    bool highlight = false,
    bool positive = true,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: highlight ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
              color: highlight
                  ? (positive
                      ? SkyNoteColors.successEmerald
                      : SkyNoteColors.recordingRed)
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
