import 'dart:convert';
import '../models/note_models.dart';
import 'web_kv_store.dart';

class SkyNoteRepository {
  static const _foldersKey = 'skynote_folders_v2';
  static const _notebooksKey = 'skynote_notebooks_v2';
  static const _settingsKey = 'skynote_settings_v2';

  Future<List<NoteFolder>> loadFolders() async {
    final raw = await PlatformKvStore.getString(_foldersKey);
    if (raw == null || raw.isEmpty) {
      final seed = _defaultFolders();
      await saveFolders(seed);
      return seed;
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => NoteFolder.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return _defaultFolders();
    }
  }

  Future<void> saveFolders(List<NoteFolder> folders) async {
    await PlatformKvStore.setString(
      _foldersKey,
      jsonEncode(folders.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<Notebook>> loadNotebooks() async {
    final raw = await PlatformKvStore.getString(_notebooksKey);
    if (raw == null || raw.isEmpty) {
      final seed = _defaultNotebooks();
      await saveNotebooks(seed);
      return seed;
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => Notebook.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return _defaultNotebooks();
    }
  }

  Future<void> saveNotebooks(List<Notebook> notebooks) async {
    await PlatformKvStore.setString(
      _notebooksKey,
      jsonEncode(notebooks.map((e) => e.toJson()).toList()),
    );
  }

  Future<AppSettingsState> loadSettings() async {
    final raw = await PlatformKvStore.getString(_settingsKey);
    if (raw == null || raw.isEmpty) {
      return const AppSettingsState();
    }
    try {
      return AppSettingsState.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return const AppSettingsState();
    }
  }

  Future<void> saveSettings(AppSettingsState settings) async {
    await PlatformKvStore.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  /// App Store 5.1.1(v) & 개인정보보호법 파기 의무:
  Future<void> purgeAllLocalData() async {
    await PlatformKvStore.remove(_foldersKey);
    await PlatformKvStore.remove(_notebooksKey);
    await PlatformKvStore.remove(_settingsKey);
  }

  List<NoteFolder> _defaultFolders() => const [
        NoteFolder(id: 'folder_me', name: '기계공학 · 응용열역학', colorValue: 0xFF4F46E5),
        NoteFolder(id: 'folder_cs', name: '컴퓨터공학 · AI', colorValue: 0xFF0EA5E9),
        NoteFolder(id: 'folder_law', name: '법학 · 인문사회', colorValue: 0xFF0F766E),
      ];

  List<Notebook> _defaultNotebooks() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      // Featured Real Professor Lecture Deck modeled directly from user's uploaded 63-page PDF!
      Notebook(
        id: 'nb_thermo_ch14',
        folderId: 'folder_me',
        title: '12th week Applied Thermodynamics — Ch.14 Psychrometric Applications',
        subject: 'ME304 응용열역학',
        updatedAtMs: now - 1200000,
        hasImportedPdf: true,
        pdfFileName: 'Ch14_Psychrometric_Applications.pdf',
        totalRecordedMs: 740000,
        favorite: true,
        versions: [
          NotebookVersionEntry(
            id: 'ver_1',
            savedAtMs: now - 3600000,
            label: '강의안 PDF 원본 업로드 (빈칸 슬롯 14개 감지)',
            strokeCount: 0,
            noteCount: 0,
          ),
          NotebookVersionEntry(
            id: 'ver_2',
            savedAtMs: now - 1200000,
            label: '12주차 수업 실시간 AI 필기 반영본',
            strokeCount: 3,
            noteCount: 2,
          ),
        ],
        transcripts: const [
          TranscriptSegment(
            id: 'tr_th_1',
            timestampMs: 92000,
            text: '습공기(Moist Air)는 건조공기와 수증기의 혼합물입니다. HVAC 과정에서는 수증기 유량만 변하고 건조공기 질량유량 ṁ_a는 항상 일정하므로 모든 비상태량을 건공기 단위질량당으로 정의합니다.',
            pageIndex: 1,
            decisionType: CopilotDecisionType.fillBlank,
            decisionSummary: 'p.9 밑줄 빈칸 3곳 감지 → Ghost Ink 인라인 자동 기입 제안',
          ),
          TranscriptSegment(
            id: 'tr_th_2',
            timestampMs: 215000,
            text: '절대습도 ω 유도식에서 분자량 비 M_v / M_a = 18.015 / 28.97 = 0.622 이고, Dalton 법칙 p_a = p - p_v 대입하면 ω = 0.622 p_v / (p - p_v). 이 식은 기말고사 필수 암기 공식입니다!',
            pageIndex: 2,
            decisionType: CopilotDecisionType.flagExam,
            decisionSummary: '수식 유도 빈 공간 + 기말고사 언급 포착 → ★ 공식 Ghost Ink 배치',
            wasExamHint: true,
          ),
        ],
        pages: [
          // Page 1 (Slide 5 & 6 merged essence: Moist Air Partial Pressure & T-v Saturation Dome)
          NotePage(
            id: 'pg_th_1',
            index: 0,
            template: PaperTemplate.lectureSlide,
            cornellMarginEnabled: false,
            bookmarked: true,
            slideContent: const SlideContent(
              slideNumber: 5,
              courseCode: 'Ch.14 · Psychrometrics',
              title: 'Moist Air — Dalton Model & Relative Humidity (φ)',
              subtitle: 'Partial pressures p_a, p_v and superheated water vapor on T-v diagram',
              bullets: [
                '4. The mixture pressure is the sum of partial pressures of dry air & water vapor:',
                '5. Typical water vapor state in moist air is superheated at (p_v, T).',
                '6. When p_v corresponds to p_g(T), the mixture is saturated (φ = 100%).',
                '7. Relative humidity φ is the ratio of p_v to p_g at the same temperature T:',
              ],
              diagramHint: 'tv_dome',
              blankSlots: [
                SlideBlankSlot(
                  id: 'slot_dalton_sum',
                  label: 'Dalton 전압 공식 빈칸',
                  kind: BlankSlotKind.equationGap,
                  x: 64,
                  y: 184,
                  width: 380,
                  height: 42,
                  expectedHandwriting: 'p = p_a + p_v   (p_v ≪ p_a)',
                  keywords: ['dalton', '전압', '분압', 'mixture pressure', 'p_a', 'p_v'],
                ),
                SlideBlankSlot(
                  id: 'slot_phi_eq',
                  label: '상대습도 φ 공식 빈칸',
                  kind: BlankSlotKind.equationGap,
                  x: 64,
                  y: 446,
                  width: 390,
                  height: 60,
                  expectedHandwriting: 'φ = p_v / p_g(T)   (0% ≤ φ ≤ 100%)',
                  keywords: ['relative humidity', '상대습도', 'phi', '포화', 'saturated'],
                ),
              ],
            ),
            textAnnotations: const [
              TextAnnotation(
                id: 'ta_th_1',
                x: 66,
                y: 182,
                text: 'p = p_a + p_v   (건공기 + 수증기 분압 합)',
                colorValue: 0xFF1D4ED8,
                fontSize: 16.0,
                handwritingStyleId: 'my_handwriting',
                audioTimestampMs: 42000,
                isFromAi: true,
                targetSlotId: 'slot_dalton_sum',
              ),
            ],
            ghostSuggestions: [
              GhostInkSuggestion(
                id: 'ghost_th_phi',
                decisionType: CopilotDecisionType.fillBlank,
                text: 'φ = p_v / p_g(T)  (0 ≤ φ ≤ 100%)\n※ p_v = p_g 이면 포화(Saturated) 상태!',
                rationale: '강의안 7번 하단 수식 빈 공간 자동 감지 → 인라인 Ghost Ink 스냅',
                x: 64,
                y: 446,
                targetSlotId: 'slot_phi_eq',
                audioTimestampMs: 84000,
                confidence: 0.97,
                status: GhostInkStatus.pending,
                isExamCritical: false,
                handwritingStyleId: 'my_handwriting',
                createdAtMs: now - 1100000,
              ),
            ],
          ),

          // Page 2 (Exact replica of Slide 9 — Fill-in-the-Blank Underlines with clean non-overlapping slot zones!)
          NotePage(
            id: 'pg_th_2',
            index: 1,
            template: PaperTemplate.lectureSlide,
            cornellMarginEnabled: false,
            bookmarked: true,
            slideContent: const SlideContent(
              slideNumber: 9,
              courseCode: 'Ch.14 · Fill-in-the-Blank',
              title: 'Moist Air Properties (빈칸 채우기 강의안)',
              subtitle: 'Moist air ( ___________________________________ )',
              bullets: [
                'In typical HVAC processes, ________________ is added or removed from ______________, e.g., humidification, dehumidification',
                'Only the mass flow rate of ______________ changes; the mass flow rate of _________ is constant',
                'Specific moist air properties are given per unit mass of ______________.',
                'Two assumptions:  Dalton\'s law (p = p_a + p_v)  &  Air and water vapor are a mixture of ____________________.',
              ],
              blankSlots: [
                SlideBlankSlot(
                  id: 'slot_p9_hvac',
                  label: 'HVAC 유량 불변 빈칸',
                  kind: BlankSlotKind.underlineBlank,
                  x: 56,
                  y: 410,
                  width: 450,
                  height: 44,
                  expectedHandwriting: 'water vapor (ṁ_v) 변화 / dry air (ṁ_a) 일정!',
                  keywords: ['hvac', 'mass flow', '질량유량', '일정', '건조공기'],
                ),
                SlideBlankSlot(
                  id: 'slot_p9_unit',
                  label: '단위 질량 기준 빈칸',
                  kind: BlankSlotKind.underlineBlank,
                  x: 540,
                  y: 410,
                  width: 390,
                  height: 44,
                  expectedHandwriting: '기준 단위: per unit mass of dry air (kg_a)',
                  keywords: ['per unit mass', '단위질량', '건공기'],
                ),
                SlideBlankSlot(
                  id: 'slot_p9_ideal',
                  label: '이상기체 가정 빈칸',
                  kind: BlankSlotKind.underlineBlank,
                  x: 540,
                  y: 492,
                  width: 390,
                  height: 44,
                  expectedHandwriting: 'ideal gases (이상기체 혼합물)',
                  keywords: ['ideal gas', '이상기체', '가정', 'assumption'],
                ),
              ],
            ),
            ghostSuggestions: [
              GhostInkSuggestion(
                id: 'ghost_th_p9_hvac',
                decisionType: CopilotDecisionType.fillBlank,
                text: 'water vapor (ṁ_v) 변화 / dry air (ṁ_a) 일정!\n→ 모든 비상태량 기준: per kg of dry air',
                rationale: 'p.9 밑줄 빈칸과 교수님 HVAC 유량 설명 자동 매칭',
                x: 56,
                y: 416,
                targetSlotId: 'slot_p9_hvac',
                audioTimestampMs: 92000,
                confidence: 0.96,
                status: GhostInkStatus.pending,
                isExamCritical: false,
                handwritingStyleId: 'my_handwriting',
                createdAtMs: now - 1050000,
              ),
            ],
          ),

          // Page 3 (Slide 12 & 13: Humidity Ratio ω Derivation Blank Gaps)
          NotePage(
            id: 'pg_th_3',
            index: 2,
            template: PaperTemplate.lectureSlide,
            cornellMarginEnabled: false,
            slideContent: const SlideContent(
              slideNumber: 12,
              courseCode: 'Ch.14 · Equation Derivation',
              title: 'Humidity Ratio (ω) — 수식 유도 및 기준식',
              subtitle: 'ω = m_v / m_a = (M_v / M_a)·(p_v / p_a),   where M_v / M_a = 0.622',
              bullets: [
                'Dalton\'s Law 대입 (p_a = p − p_v) → 절대습도 ω 최종 공식 유도:',
                '» Mass basis (혼합물 총 질량유량 표현):',
                '» Energy basis (건공기 단위질량당 혼합물 엔탈피 h = H / m_a):',
              ],
              formula: 'ω = m_v / m_a = 0.622 · p_v / (p − p_v)',
              blankSlots: [
                SlideBlankSlot(
                  id: 'slot_omega_mass',
                  label: 'Mass basis 유도 빈 공간',
                  kind: BlankSlotKind.equationGap,
                  x: 560,
                  y: 442,
                  width: 390,
                  height: 76,
                  expectedHandwriting: 'ṁ = ṁ_a + ṁ_v = ṁ_a (1 + ω)   [kg_mix / s]',
                  keywords: ['mass basis', '질량', '1 + w', 'omega'],
                ),
                SlideBlankSlot(
                  id: 'slot_omega_energy',
                  label: 'Energy basis 엔탈피 빈 공간',
                  kind: BlankSlotKind.equationGap,
                  x: 54,
                  y: 442,
                  width: 480,
                  height: 82,
                  expectedHandwriting: 'h = H / m_a = h_a + ω·h_v ≈ c_p,a·T + ω·h_g(T)  [kJ/kg_a]',
                  keywords: ['energy basis', '엔탈피', 'enthalpy', 'h_a', 'h_v', 'h_g'],
                ),
              ],
            ),
            ghostSuggestions: [
              GhostInkSuggestion(
                id: 'ghost_th_exam_omega',
                decisionType: CopilotDecisionType.flagExam,
                text: '★ 기말 필수 유도!\nh = h_a + ω·h_v ≈ h_a(T) + ω·h_g(T)  [kJ/kg_a]\n※ 수증기 h_v는 해당 온도 포화증기 h_g(T) 근사!',
                rationale: 'Energy basis 빈 공간 + "기말고사 필수 암기" 발화 감지',
                x: 54,
                y: 442,
                targetSlotId: 'slot_omega_energy',
                audioTimestampMs: 215000,
                confidence: 0.98,
                status: GhostInkStatus.pending,
                isExamCritical: true,
                handwritingStyleId: 'my_handwriting',
                createdAtMs: now - 900000,
              ),
            ],
          ),

          // Page 4 (Slide 42 & 44: Psychrometric Chart — matches user's uploaded reference screenshot!)
          const NotePage(
            id: 'pg_th_4',
            index: 3,
            template: PaperTemplate.lectureSlide,
            cornellMarginEnabled: false,
            slideContent: SlideContent(
              slideNumber: 42,
              courseCode: 'Ch.14 · Psychrometric Chart',
              title: 'Psychrometric Chart — Wet-bulb (T_wb) & Reading States',
              subtitle: 'Lines of constant wet-bulb temperature are approximately lines of constant mixture enthalpy',
              bullets: [
                'Example (p.44): T_db = 30°C, T_wb = 25°C (Barometric pressure = 1 atm)',
                'Determine: (1) Relative humidity φ, (2) Humidity ratio ω, (3) Mixture enthalpy h [kJ/kg_a]',
              ],
              diagramHint: 'psychrometric_chart',
              blankSlots: [
                SlideBlankSlot(
                  id: 'slot_chart_read',
                  label: '습공기선도 판독 결과 빈칸',
                  kind: BlankSlotKind.diagramCallout,
                  x: 610,
                  y: 230,
                  width: 340,
                  height: 140,
                  expectedHandwriting: '선도 판독 (30°C, 25°C 교점):\n• φ ≈ 67%\n• ω ≈ 0.018 kg_v/kg_a\n• h ≈ 76.2 kJ/kg_a',
                  keywords: ['선도', 'chart', '30', '25', 'wet-bulb', '습구온도', '판독'],
                ),
              ],
            ),
          ),

          // Page 5 (Slide 15-19: Heating Moist Air in a Duct — Blank Worked Example Solution Slide!)
          const NotePage(
            id: 'pg_th_5',
            index: 4,
            template: PaperTemplate.lectureSlide,
            cornellMarginEnabled: false,
            slideContent: SlideContent(
              slideNumber: 19,
              courseCode: 'Ch.14 · Worked Example',
              title: 'Heating Moist Air in a Duct (예제 풀이 판서 슬라이드)',
              subtitle: 'Given: T_1 = 10°C, φ_1 = 80% → Heated to T_2 = 30°C at p = 1 bar (가습/제습 없음)',
              bullets: [
                '(a) Humidity ratio ω_2 = ω_1 = ?   (Table A-2: p_g1 at 10°C = 0.01228 bar)',
                '(b) Rate of heat transfer Q̇_cv / ṁ_a [kJ / kg of dry air] = ?',
              ],
              diagramHint: 'duct_heating',
              isBlankSolutionSlide: true,
              blankSlots: [
                SlideBlankSlot(
                  id: 'slot_duct_sol',
                  label: '예제 단계별 풀이 빈 공간',
                  kind: BlankSlotKind.workedExample,
                  x: 56,
                  y: 375,
                  width: 880,
                  height: 250,
                  expectedHandwriting:
                      '(a) p_v1 = φ_1·p_g1 = 0.8 × 0.01228 = 0.00982 bar\n'
                      '    ω_2 = ω_1 = 0.622 × 0.00982 / (1 − 0.00982) = 0.00617 kg_v/kg_a\n'
                      '(b) Q̇_cv/ṁ_a = (h_a2 − h_a1) + ω(h_g2 − h_g1) ≈ 1.005(30−10) + 0.00617(2556.3−2519.8) = 20.3 kJ/kg_a',
                  keywords: ['duct', '예제', '풀이', '10', '30', '열전달', 'heat transfer'],
                ),
              ],
            ),
          ),

          // Page 6 (Slide 46-49: Dehumidification Control Volume & Cooling Tower)
          const NotePage(
            id: 'pg_th_6',
            index: 5,
            template: PaperTemplate.lectureSlide,
            cornellMarginEnabled: false,
            slideContent: SlideContent(
              slideNumber: 48,
              courseCode: 'Ch.14 · HVAC Applications',
              title: 'Dehumidification — Mass & Energy Rate Balances',
              subtitle: 'Cooling coil cools moist air below dew point: condensate exits at state 3 (T_3 = T_2)',
              bullets: [
                'Mass balance: ṁ_a1 = ṁ_a2 = ṁ_a,   ṁ_v1 = ṁ_v2 + ṁ_w',
                'Condensate per unit mass of dry air (Eq. 1):',
                'Energy rate balance Q̇_cv / ṁ_a (Eq. 2 — heat leaves moist air → negative value):',
              ],
              diagramHint: 'dehumidifier_cv',
              blankSlots: [
                SlideBlankSlot(
                  id: 'slot_dehum_eq1',
                  label: '응축수 Eq. (1) 빈 공간',
                  kind: BlankSlotKind.equationGap,
                  x: 68,
                  y: 345,
                  width: 440,
                  height: 58,
                  expectedHandwriting: 'ṁ_w / ṁ_a = ω_1 − ω_2   (1)',
                  keywords: ['응축수', 'condensate', '제습', 'dehumidification', 'eq 1'],
                ),
                SlideBlankSlot(
                  id: 'slot_dehum_eq2',
                  label: '냉각열량 Eq. (2) 빈 공간',
                  kind: BlankSlotKind.equationGap,
                  x: 68,
                  y: 472,
                  width: 520,
                  height: 70,
                  expectedHandwriting: 'Q̇_cv/ṁ_a = (h_a2 − h_a1) + ω_2·h_g2 − ω_1·h_g1 + (ω_1 − ω_2)·h_f(T_2)   (2)',
                  keywords: ['energy', '냉각', '열량', 'cooling coil', 'negative', 'eq 2'],
                ),
              ],
            ),
          ),
        ],
      ),

      // Second sample notebook: ML Gradient Descent
      Notebook(
        id: 'nb_ml_05',
        folderId: 'folder_cs',
        title: '머신러닝 개론 — 05. 경사하강법과 최적화',
        subject: 'CS302 머신러닝',
        updatedAtMs: now - 86400000,
        hasImportedPdf: true,
        pdfFileName: 'CS302_Week05_Gradient_Descent.pdf',
        totalRecordedMs: 420000,
        pages: const [
          NotePage(
            id: 'pg_ml_1',
            index: 0,
            template: PaperTemplate.lectureSlide,
            cornellMarginEnabled: true,
            slideContent: SlideContent(
              slideNumber: 1,
              courseCode: 'CS302 · Week 05',
              title: 'Gradient Descent & Learning Rate (경사하강법)',
              subtitle: '1차 미분(Gradient)을 이용한 손실함수 J(θ)의 반복적 최소화',
              bullets: [
                '매 스텝마다 현재 파라미터 θ에서 기울기(∇J)의 반대 방향으로 이동',
                '학습률(Learning Rate, α)이 너무 작으면 수렴 속도가 극도로 느려짐',
                '학습률 α가 너무 크면 최솟값을 지나쳐 진동(Overshooting)하거나 발산',
                'Non-convex 손실 지형: Local Minimum과 Saddle Point(안장점) 구분 필수',
              ],
              formula: 'θ_(t+1) = θ_t − α · ∇_θ J(θ_t)',
              diagramHint: 'loss_curve',
            ),
          ),
        ],
      ),

      // Third sample notebook: Civil Law
      Notebook(
        id: 'nb_law_03',
        folderId: 'folder_law',
        title: '민법총칙 — 제3강 법률행위와 의사표시의 하자',
        subject: 'LAW101 민법총칙',
        updatedAtMs: now - 172800000,
        hasImportedPdf: true,
        pdfFileName: 'LAW101_Week03_CivilLaw.pdf',
        pages: const [
          NotePage(
            id: 'pg_law_1',
            index: 0,
            template: PaperTemplate.lectureSlide,
            cornellMarginEnabled: true,
            slideContent: SlideContent(
              slideNumber: 1,
              courseCode: 'LAW101 · Week 03',
              title: '비진의표시(107조) · 통정허위표시(108조) · 착오(109조)',
              subtitle: '원칙적 효력과 선의의 제3자 대항 불가 규정 비교',
              bullets: [
                '민법 제107조(진의 아닌 의사표시): 원칙 유효, 상대방이 알았거나 알 수 있었으면 무효',
                '민법 제108조(통정허위표시): 당사자 간 무효, 선의의 제3자에게 대항 불가',
                '민법 제109조(착오): 법률행위 내용의 중요 부분 착오 + 중과실 없을 때 취소 가능',
              ],
              formula: '선의의 제3자 보호: 107조·108조·109조·110조 공통',
            ),
          ),
        ],
      ),
    ];
  }
}
