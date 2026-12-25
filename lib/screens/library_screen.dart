import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../config/app_config.dart';
import '../models/note_models.dart';
import '../services/pdf_service.dart';
import '../theme/skynote_theme.dart';
import '../widgets/padno_brand_mark.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.folders,
    required this.notebooks,
    required this.settings,
    required this.onOpenNotebook,
    required this.onNotebookCreated,
    required this.onNotebookDeleted,
    required this.onNotebookFavoriteToggled,
    required this.onFolderCreated,
    required this.onOpenPaywall,
    required this.onOpenSettings,
    required this.onOpenHandwriting,
  });

  final List<NoteFolder> folders;
  final List<Notebook> notebooks;
  final AppSettingsState settings;
  final ValueChanged<Notebook> onOpenNotebook;
  final ValueChanged<Notebook> onNotebookCreated;
  final ValueChanged<String> onNotebookDeleted;
  final ValueChanged<Notebook> onNotebookFavoriteToggled;
  final ValueChanged<NoteFolder> onFolderCreated;
  final VoidCallback onOpenPaywall;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenHandwriting;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  static const _uuid = Uuid();
  final SkyNotePdfService _pdfService = SkyNotePdfService();

  String? _selectedFolderId; // null = All, '__fav__' = Favorites
  String _searchQuery = '';
  bool _importingPdf = false;
  int _importingPdfPages = 0;

  List<Notebook> get _filteredNotebooks {
    return widget.notebooks.where((nb) {
      if (_selectedFolderId == '__fav__' && !nb.favorite) return false;
      if (_selectedFolderId != null &&
          _selectedFolderId != '__fav__' &&
          nb.folderId != _selectedFolderId) {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        return nb.title.toLowerCase().contains(q) ||
            nb.subject.toLowerCase().contains(q);
      }
      return true;
    }).toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
  }

  Future<void> _handleImportPdf() async {
    setState(() {
      _importingPdf = true;
      _importingPdfPages = 0;
    });
    try {
      final imported = await _pdfService.importPdfAsPages(
        backendUrl: widget.settings.parserBackendUrl,
        onPageProgress: (count) {
          if (mounted) setState(() => _importingPdfPages = count);
        },
      );
      if (!mounted) return;
      if (imported == null) {
        setState(() => _importingPdf = false);
        return;
      }
      final folderId = (_selectedFolderId != null &&
              _selectedFolderId != '__fav__')
          ? _selectedFolderId!
          : (widget.folders.isNotEmpty
              ? widget.folders.first.id
              : 'folder_me');

      final notebook = Notebook(
        id: _uuid.v4(),
        folderId: folderId,
        title: imported.fileName.replaceAll('.pdf', ''),
        subject: imported.totalBlankSlots > 0
            ? 'PDF · 빈칸 ${imported.totalBlankSlots}개'
            : 'PDF 강의안',
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        pages: imported.pages,
        hasImportedPdf: true,
        pdfFileName: imported.fileName,
      );
      widget.onNotebookCreated(notebook);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${imported.fileName} 불러오기 완료 (${imported.pages.length}페이지 · 빈칸 ${imported.totalBlankSlots}개)',
          ),
        ),
      );
      widget.onOpenNotebook(notebook);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PDF 파일을 불러오지 못했습니다. 파일 형식을 확인해 주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _importingPdf = false);
    }
  }

  Future<void> _showCreateNotebookDialog() async {
    final titleCtrl = TextEditingController();
    final subjectCtrl = TextEditingController(text: '전공 강의');
    var template = PaperTemplate.cornell;
    var folderId = (_selectedFolderId != null && _selectedFolderId != '__fav__')
        ? _selectedFolderId!
        : widget.folders.first.id;

    final created = await showDialog<Notebook>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('새 노트 만들기'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: titleCtrl,
                    autofocus: false,
                    decoration: const InputDecoration(
                      labelText: '노트 제목',
                      hintText: '예: 운영체제 4주차 프로세스 스케줄링',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: subjectCtrl,
                    decoration: const InputDecoration(
                      labelText: '과목 / 태그',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '용지 서식',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      PaperTemplate.cornell,
                      PaperTemplate.ruled,
                      PaperTemplate.grid,
                      PaperTemplate.dotGrid,
                      PaperTemplate.isometric,
                      PaperTemplate.mangaManuscript,
                      PaperTemplate.blank,
                    ]
                        .map(
                          (t) => ChoiceChip(
                            label: Text(t.label),
                            selected: template == t,
                            onSelected: (_) => setLocal(() => template = t),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: folderId,
                    decoration: const InputDecoration(
                      labelText: '폴더',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: widget.folders
                        .map(
                          (f) => DropdownMenuItem(
                            value: f.id,
                            child: Text(f.name),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setLocal(() => folderId = v);
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('취소'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: SkyNoteColors.ghostIndigo,
              ),
              onPressed: () {
                final title = titleCtrl.text.trim().isEmpty
                    ? '새 강의 노트'
                    : titleCtrl.text.trim();
                Navigator.of(ctx).pop(
                  Notebook(
                    id: _uuid.v4(),
                    folderId: folderId,
                    title: title,
                    subject: subjectCtrl.text.trim().isEmpty
                        ? '일반'
                        : subjectCtrl.text.trim(),
                    updatedAtMs: DateTime.now().millisecondsSinceEpoch,
                    pages: [
                      NotePage(
                        id: _uuid.v4(),
                        index: 0,
                        template: template,
                        cornellMarginEnabled: template == PaperTemplate.cornell,
                      ),
                    ],
                  ),
                );
              },
              child: const Text('생성하고 열기'),
            ),
          ],
        ),
      ),
    );

    titleCtrl.dispose();
    subjectCtrl.dispose();
    if (created != null) {
      widget.onNotebookCreated(created);
      widget.onOpenNotebook(created);
    }
  }

  Future<void> _showCreateFolderDialog() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('새 과목 폴더'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '예: 2026 1학기 의학/공학',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('추가'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null && name.isNotEmpty) {
      widget.onFolderCreated(
        NoteFolder(
          id: _uuid.v4(),
          name: name,
          colorValue: SkyNoteColors.ghostIndigo.toARGB32(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final metrics = TabletLayoutMetrics.fromSize(MediaQuery.sizeOf(context));
    final isDark = widget.settings.darkTheme;
    final compact = metrics.tier == LayoutTier.compact;

    return Scaffold(
      drawer: compact
          ? Drawer(child: _buildSidebar(isDark, closeDrawerOnSelect: true))
          : null,
      body: Row(
        children: [
          if (!compact)
            SizedBox(
              width: metrics.libraryRailWidth,
              child: _buildSidebar(isDark, closeDrawerOnSelect: false),
            ),
          if (!compact) const VerticalDivider(width: 1),
          Expanded(
            child: Column(
              children: [
                _buildTopBar(compact, metrics),
                const Divider(height: 1),
                Expanded(child: _buildNotebookGrid(metrics)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar(bool isDark, {required bool closeDrawerOnSelect}) {
    final s = widget.settings;
    final usageRatio =
        (s.usedAiMinutesThisMonth / s.plan.monthlyAiMinutesCap).clamp(0.0, 1.0);

    void selectFolder(String? id) {
      setState(() => _selectedFolderId = id);
      if (closeDrawerOnSelect) Navigator.of(context).pop();
    }

    return Material(
      color: isDark ? SkyNoteColors.surfaceDark : SkyNoteColors.surfaceLight,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Brand Header
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 18, 14, 14),
              child: Row(
                children: [
                  PadnoBrandMark(size: 36),
                  SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PadnoConfig.appName,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.3,
                        ),
                      ),
                      Text(
                        PadnoConfig.appTagline,
                        style: TextStyle(fontSize: 10.5, color: Colors.grey),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Core Views
            _navTile(
              icon: Icons.library_books_outlined,
              label: '전체 노트',
              count: widget.notebooks.length,
              selected: _selectedFolderId == null,
              onTap: () => selectFolder(null),
            ),
            _navTile(
              icon: Icons.star_outline_rounded,
              label: '즐겨찾기',
              count: widget.notebooks.where((n) => n.favorite).length,
              selected: _selectedFolderId == '__fav__',
              onTap: () => selectFolder('__fav__'),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
              child: Row(
                children: [
                  const Text(
                    '과목 폴더',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '새 폴더 추가',
                    icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                    onPressed: _showCreateFolderDialog,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: widget.folders.map((f) {
                  final count = widget.notebooks
                      .where((n) => n.folderId == f.id)
                      .length;
                  return _navTile(
                    icon: Icons.folder_rounded,
                    iconColor: f.color,
                    label: f.name,
                    count: count,
                    selected: _selectedFolderId == f.id,
                    onTap: () => selectFolder(f.id),
                  );
                }).toList(),
              ),
            ),

            // Subscription card (hidden during Free 1st Release)
            if (PadnoConfig.enablePaidSubscriptions)
              Padding(
                padding: const EdgeInsets.all(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: widget.onOpenPaywall,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? SkyNoteColors.ghostSurfaceDark
                          : SkyNoteColors.ghostSurfaceLight,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: SkyNoteColors.ghostIndigo.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.workspace_premium_rounded,
                              size: 16,
                              color: SkyNoteColors.ghostIndigo,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              s.plan.title,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: SkyNoteColors.ghostIndigo,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              s.plan.isPro ? '활성' : '월 ₩5,000',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: usageRatio,
                          minHeight: 5,
                          borderRadius: BorderRadius.circular(4),
                          color: SkyNoteColors.ghostIndigo,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'AI 사용량 ${s.usedAiMinutesThisMonth}분 / ${s.plan.monthlyAiMinutesCap}분',
                          style: const TextStyle(fontSize: 10.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const Divider(height: 1),
            ListTile(
              dense: true,
              leading: const Icon(Icons.draw_outlined, size: 19),
              title: const Text('내 필기체', style: TextStyle(fontSize: 13)),
              onTap: widget.onOpenHandwriting,
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.settings_outlined, size: 19),
              title: const Text('설정', style: TextStyle(fontSize: 13)),
              onTap: widget.onOpenSettings,
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  Widget _navTile({
    required IconData icon,
    Color? iconColor,
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        selected: selected,
        selectedTileColor: SkyNoteColors.ghostIndigo.withValues(alpha: 0.12),
        leading: Icon(
          icon,
          size: 19,
          color: iconColor ?? (selected ? SkyNoteColors.ghostIndigo : null),
        ),
        title: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        trailing: Text(
          '$count',
          style: const TextStyle(fontSize: 11.5, color: Colors.grey),
        ),
        onTap: onTap,
      ),
    );
  }

  Widget _buildTopBar(bool compact, TabletLayoutMetrics metrics) {
    final isDark = widget.settings.darkTheme;
    return Container(
      height: 62,
      color: isDark ? SkyNoteColors.surfaceDark : SkyNoteColors.surfaceLight,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          if (compact)
            Builder(
              builder: (ctx) => IconButton(
                icon: const Icon(Icons.menu_rounded),
                onPressed: () => Scaffold.of(ctx).openDrawer(),
              ),
            ),
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: TextField(
                style: const TextStyle(fontSize: 13.5),
                decoration: InputDecoration(
                  hintText: '강의안 제목, 과목명 검색...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 19),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onChanged: (v) => setState(() => _searchQuery = v),
              ),
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: _importingPdf ? null : _handleImportPdf,
            icon: _importingPdf
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: Text(
              _importingPdf
                  ? (_importingPdfPages > 0
                      ? '변환 중 (${_importingPdfPages}p)...'
                      : 'PDF 불러오는 중...')
                  : (compact ? 'PDF' : 'PDF 강의안 가져오기'),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: SkyNoteColors.ghostIndigo,
            ),
            onPressed: _showCreateNotebookDialog,
            icon: const Icon(Icons.add_rounded, size: 19),
            label: Text(compact ? '새 노트' : '새 노트 만들기'),
          ),
        ],
      ),
    );
  }

  Widget _buildNotebookGrid(TabletLayoutMetrics metrics) {
    final list = _filteredNotebooks;
    final dateFmt = DateFormat('MM/dd HH:mm');

    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.menu_book_outlined,
              size: 48,
              color: Colors.grey.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 12),
            const Text('표시할 강의 노트가 없습니다.'),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _showCreateNotebookDialog,
              icon: const Icon(Icons.add_rounded),
              label: const Text('첫 강의 노트 만들기'),
            ),
          ],
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(20),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: metrics.libraryGridColumns,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
        childAspectRatio: metrics.isWide16x10 ? 1.02 : 0.94,
      ),
      itemCount: list.length,
      itemBuilder: (_, idx) {
        final nb = list[idx];
        final firstSlide = nb.pages.first.slideContent;
        final examCount = nb.examHighlightCount;

        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => widget.onOpenNotebook(nb),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Mini Paper / Slide Cover Preview
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: widget.settings.darkTheme
                          ? SkyNoteColors.paperDark
                          : SkyNoteColors.paperLight,
                      border: Border(
                        bottom: BorderSide(
                          color: Colors.grey.withValues(alpha: 0.14),
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: SkyNoteColors.ghostIndigo
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                nb.hasImportedPdf ? 'PDF 강의안' : '노트',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: SkyNoteColors.ghostIndigo,
                                ),
                              ),
                            ),
                            if (examCount > 0) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: SkyNoteColors.examSurfaceLight,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '★ $examCount',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: SkyNoteColors.examAmber,
                                  ),
                                ),
                              ),
                            ],
                            const Spacer(),
                            InkWell(
                              onTap: () =>
                                  widget.onNotebookFavoriteToggled(nb),
                              child: Icon(
                                nb.favorite
                                    ? Icons.star_rounded
                                    : Icons.star_border_rounded,
                                size: 18,
                                color: nb.favorite
                                    ? SkyNoteColors.examAmber
                                    : Colors.grey,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          firstSlide?.title ?? nb.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (firstSlide != null && firstSlide.bullets.isNotEmpty)
                          Expanded(
                            child: Text(
                              '• ${firstSlide.bullets.first}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.grey,
                                height: 1.35,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                // Card Footer Metadata
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              nb.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${nb.subject} · ${nb.pages.length}p · ${dateFmt.format(DateTime.fromMillisecondsSinceEpoch(nb.updatedAtMs))}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        iconSize: 18,
                        onSelected: (v) {
                          if (v == 'delete') widget.onNotebookDeleted(nb.id);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'delete',
                            child: Text('노트 삭제'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
