import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../config/app_config.dart';
import '../models/note_models.dart';
import '../services/timely_ai_service.dart';
import '../theme/skynote_theme.dart';
import '../widgets/compliance_modals.dart';

class SettingsComplianceScreen extends StatefulWidget {
  const SettingsComplianceScreen({
    super.key,
    required this.settings,
    required this.onSettingsChanged,
    required this.onOpenPaywall,
    required this.onPurgeAllData,
  });

  final AppSettingsState settings;
  final ValueChanged<AppSettingsState> onSettingsChanged;
  final VoidCallback onOpenPaywall;
  final Future<void> Function() onPurgeAllData;

  @override
  State<SettingsComplianceScreen> createState() =>
      _SettingsComplianceScreenState();
}

class _SettingsComplianceScreenState extends State<SettingsComplianceScreen> {
  late final TextEditingController _apiKeyCtrl =
      TextEditingController(text: widget.settings.geminiApiKey);
  late final TextEditingController _baseUrlCtrl =
      TextEditingController(text: widget.settings.aiBaseUrl);
  late final TextEditingController _modelCtrl =
      TextEditingController(text: widget.settings.aiModelName);
  late final TextEditingController _backendCtrl =
      TextEditingController(text: widget.settings.parserBackendUrl);
  late String _providerId = widget.settings.aiBackendProvider;
  bool _obscureKey = true;
  bool _testingConnection = false;
  TimelyServerStatus? _serverStatus;
  TimelyPingResult? _lastPing;

  @override
  void initState() {
    super.initState();
    if (kIsWeb || widget.settings.parserBackendUrl.trim().isNotEmpty) {
      _refreshServerStatus();
    }
  }

  Future<void> _refreshServerStatus() async {
    final st = await TimelyAiService.fetchServerStatus(
      widget.settings.parserBackendUrl,
    );
    if (mounted) setState(() => _serverStatus = st);
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _backendCtrl.dispose();
    super.dispose();
  }

  void _selectProviderPreset(TimelyProviderPreset preset) {
    setState(() {
      _providerId = preset.id;
      _baseUrlCtrl.text = preset.baseUrl;
      _modelCtrl.text = preset.defaultModel;
    });
    _saveAiConfig(silent: true);
  }

  void _saveAiConfig({bool silent = false}) {
    final preset = TimelyProviderPreset.byId(_providerId);
    final hasToken = _apiKeyCtrl.text.trim().isNotEmpty;
    final updated = widget.settings.copyWith(
      aiBackendProvider: _providerId,
      aiProviderName: '${preset.label} (${_modelCtrl.text.trim()})',
      aiBaseUrl: _baseUrlCtrl.text.trim().isEmpty
          ? preset.baseUrl
          : _baseUrlCtrl.text.trim(),
      aiModelName: _modelCtrl.text.trim().isEmpty
          ? preset.defaultModel
          : _modelCtrl.text.trim(),
      geminiApiKey: _apiKeyCtrl.text.trim(),
      parserBackendUrl: _backendCtrl.text.trim(),
      aiThirdPartyOptIn: hasToken ? true : widget.settings.aiThirdPartyOptIn,
    );
    widget.onSettingsChanged(updated);
    if (!silent && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('타임리 AI 토큰 및 설정을 기기에 저장했습니다.')),
      );
    }
  }

  Future<void> _runLiveConnectionTest() async {
    _saveAiConfig(silent: true);
    setState(() {
      _testingConnection = true;
      _lastPing = null;
    });
    final testSettings = widget.settings.copyWith(
      aiBackendProvider: _providerId,
      aiBaseUrl: _baseUrlCtrl.text.trim(),
      aiModelName: _modelCtrl.text.trim(),
      geminiApiKey: _apiKeyCtrl.text.trim(),
      parserBackendUrl: _backendCtrl.text.trim(),
    );
    final res = await TimelyAiService.testConnection(testSettings);
    if (mounted) {
      setState(() {
        _testingConnection = false;
        _lastPing = res;
      });
    }
  }

  Future<void> _confirmPurge() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.delete_forever_rounded,
                color: SkyNoteColors.recordingRed),
            SizedBox(width: 8),
            Text('모든 로컬 데이터 초기화'),
          ],
        ),
        content: const Text(
          '기기에 저장된 모든 노트, PDF, 첨부 사진, AI 토큰 및 설정을 영구 삭제합니다.\n\n'
          '삭제된 데이터는 복구할 수 없습니다. 계속하시겠습니까?',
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
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await widget.onPurgeAllData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('모든 로컬 데이터를 삭제하고 초기화했습니다.')),
      );
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final hasKeyConfigured = (_serverStatus?.configuredOnServer ?? false) ||
        _apiKeyCtrl.text.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '설정',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _sectionHeader('타임리 AI 토큰 연결'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              '타임리 AI (전남대) · 외부 AI 토큰',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: (hasKeyConfigured
                                      ? SkyNoteColors.successEmerald
                                      : Colors.grey)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              hasKeyConfigured ? '토큰 입력됨' : '미설정',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: hasKeyConfigured
                                    ? SkyNoteColors.successEmerald
                                    : Colors.grey,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        '타임리 스페이스 → 설정 → 연동 키 관리에서 발급받은 토큰을 입력해 주세요. (기기 로컬에만 보관)',
                        style: TextStyle(fontSize: 11.5, color: Colors.grey),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: TimelyProviderPreset.presets.map((p) {
                          final selected = _providerId == p.id;
                          return ChoiceChip(
                            label: Text(
                              p.label,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            selected: selected,
                            onSelected: (_) => _selectProviderPreset(p),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _apiKeyCtrl,
                        obscureText: _obscureKey,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: '타임리 API 토큰 (키)',
                          hintText: '발급받은 API 토큰 붙여넣기',
                          isDense: true,
                          border: const OutlineInputBorder(),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_apiKeyCtrl.text.isNotEmpty)
                                IconButton(
                                  tooltip: '토큰 지우기',
                                  icon: const Icon(Icons.clear_rounded, size: 18),
                                  onPressed: () {
                                    setState(() => _apiKeyCtrl.clear());
                                    _saveAiConfig(silent: true);
                                  },
                                ),
                              IconButton(
                                icon: Icon(
                                  _obscureKey
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                                onPressed: () =>
                                    setState(() => _obscureKey = !_obscureKey),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: SkyNoteColors.ghostIndigo,
                            ),
                            onPressed: () {
                              _saveAiConfig();
                              _refreshServerStatus();
                            },
                            icon: const Icon(Icons.save_outlined, size: 16),
                            label: const Text('토큰 저장'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: _testingConnection
                                ? null
                                : _runLiveConnectionTest,
                            icon: _testingConnection
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.bolt_rounded, size: 16),
                            label: const Text('연결 테스트'),
                          ),
                        ],
                      ),
                      if (_lastPing != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: (_lastPing!.ok
                                    ? SkyNoteColors.successEmerald
                                    : SkyNoteColors.examAmber)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _lastPing!.message,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: _lastPing!.ok
                                  ? SkyNoteColors.successEmerald
                                  : SkyNoteColors.examAmber,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('외부 AI 데이터 전송 동의'),
                        subtitle: Text(
                          s.aiThirdPartyOptIn
                              ? '허용됨 · 언제든 끌 수 있습니다'
                              : '꺼짐 · 오프라인 모드로 동작 중',
                        ),
                        value: s.aiThirdPartyOptIn,
                        onChanged: (v) async {
                          if (v) {
                            final approved = await showAiDataConsentModal(
                              context,
                              providerName: s.aiProviderName,
                            );
                            if (approved == true) {
                              widget.onSettingsChanged(
                                s.copyWith(
                                  aiThirdPartyOptIn: true,
                                  aiOptInTimestampMs:
                                      DateTime.now().millisecondsSinceEpoch,
                                ),
                              );
                            }
                          } else {
                            widget.onSettingsChanged(
                              s.copyWith(aiThirdPartyOptIn: false),
                            );
                          }
                        },
                      ),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text(
                          '고급 설정 (Base URL · 모델명 · 프록시)',
                          style: TextStyle(fontSize: 12.5, color: Colors.grey),
                        ),
                        children: [
                          Row(
                            children: [
                              Expanded(
                                flex: 6,
                                child: TextField(
                                  controller: _baseUrlCtrl,
                                  style: const TextStyle(fontSize: 12),
                                  decoration: const InputDecoration(
                                    labelText: 'API Base URL (HTTPS)',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 4,
                                child: TextField(
                                  controller: _modelCtrl,
                                  style: const TextStyle(fontSize: 12),
                                  decoration: const InputDecoration(
                                    labelText: '모델명',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(
                              spacing: 5,
                              runSpacing: 5,
                              children: TimelyProviderPreset.byId(_providerId)
                                  .sampleModels
                                  .map(
                                    (m) => ActionChip(
                                      label: Text(
                                        m,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        setState(() => _modelCtrl.text = m);
                                        _saveAiConfig(silent: true);
                                      },
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _backendCtrl,
                            style: const TextStyle(fontSize: 12),
                            decoration: const InputDecoration(
                              labelText: '프록시 서버 URL (선택)',
                              hintText: '비워두면 타임리 HTTPS 직접 연결 사용',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              _sectionHeader('화면 · 필기'),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('다크 모드'),
                      subtitle: const Text('어두운 배경과 눈이 편한 야간 종이 톤'),
                      value: s.darkTheme,
                      onChanged: (v) =>
                          widget.onSettingsChanged(s.copyWith(darkTheme: v)),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('애플펜슬 전용 모드'),
                      subtitle: const Text('펜으로만 필기하고 손가락으로 스크롤'),
                      value: s.stylusOnlyPalmRejection,
                      onChanged: (v) => widget.onSettingsChanged(
                        s.copyWith(stylusOnlyPalmRejection: v),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('연속 세로 스크롤'),
                      subtitle: const Text('여러 페이지를 위아래로 이어서 보기'),
                      value: s.continuousScroll,
                      onChanged: (v) => widget.onSettingsChanged(
                        s.copyWith(continuousScroll: v),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('왼손잡이 우측 도구 막대'),
                      subtitle: const Text('필기 도구 막대를 화면 오른쪽에 배치'),
                      value: s.leftHandedToolbar,
                      onChanged: (v) => widget.onSettingsChanged(
                        s.copyWith(leftHandedToolbar: v),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              _sectionHeader('약관 및 정보'),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: const Text('서비스 이용약관'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showLegalDocumentSheet(
                        context,
                        title: '서비스 이용약관',
                        body: kTermsOfServiceText,
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: const Text('개인정보처리방침'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showLegalDocumentSheet(
                        context,
                        title: '개인정보처리방침',
                        body: kPrivacyPolicyText,
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.mail_outline_rounded),
                      title: const Text('고객지원 문의'),
                      subtitle: const Text(PadnoConfig.supportEmail),
                      trailing: const Icon(Icons.copy_rounded, size: 18),
                      onTap: () {
                        Clipboard.setData(
                          const ClipboardData(text: PadnoConfig.supportEmail),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('고객지원 이메일 주소를 복사했습니다.'),
                          ),
                        );
                      },
                    ),
                    if (PadnoConfig.enablePaidSubscriptions) ...[
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(
                          Icons.workspace_premium_rounded,
                          color: SkyNoteColors.ghostIndigo,
                        ),
                        title: Text('구독 관리 (${s.plan.title})'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: widget.onOpenPaywall,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),

              _sectionHeader('데이터 관리'),
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.delete_forever_rounded,
                    color: SkyNoteColors.recordingRed,
                  ),
                  title: const Text(
                    '모든 로컬 데이터 초기화',
                    style: TextStyle(
                      color: SkyNoteColors.recordingRed,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: const Text('기기 내 노트, 사진, API 토큰 및 설정 영구 삭제'),
                  onTap: _confirmPurge,
                ),
              ),
              const SizedBox(height: 16),
              const Center(
                child: Text(
                  '${PadnoConfig.appName} 1.0.0',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: SkyNoteColors.ghostIndigo,
        ),
      ),
    );
  }
}
