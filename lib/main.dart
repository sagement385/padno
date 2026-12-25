import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'config/app_config.dart';
import 'models/note_models.dart';
import 'screens/handwriting_calibration_screen.dart';
import 'screens/library_screen.dart';
import 'screens/note_editor_screen.dart';
import 'screens/paywall_screen.dart';
import 'screens/settings_compliance_screen.dart';
import 'services/billing_service.dart';
import 'services/fast_ink_bridge.dart';
import 'services/storage_service.dart';
import 'theme/skynote_theme.dart';
import 'widgets/ink_renderer.dart';
import 'widgets/note_canvas.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SkyNoteApp());
}

class SkyNoteApp extends StatefulWidget {
  const SkyNoteApp({super.key});

  @override
  State<SkyNoteApp> createState() => _SkyNoteAppState();
}

class _SkyNoteAppState extends State<SkyNoteApp> {
  final SkyNoteRepository _repo = SkyNoteRepository();
  final SkyNoteBillingService _billing = SkyNoteBillingService();
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  bool _loading = true;
  List<NoteFolder> _folders = const [];
  List<Notebook> _notebooks = const [];
  AppSettingsState _settings = const AppSettingsState();
  Timer? _saveNotebooksDebounce;
  List<Notebook>? _pendingNotebooksToSave;
  Timer? _saveSettingsDebounce;
  AppSettingsState? _pendingSettingsToSave;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final folders = await _repo.loadFolders();
    final notebooks = await _repo.loadNotebooks();
    final settings = await _repo.loadSettings();

    if (PadnoConfig.enablePaidSubscriptions) {
      await _billing.initialize(
        onVerifiedPurchase: (plan) {
          _updateSettings(_settings.copyWith(plan: plan));
        },
      );
    }

    if (!mounted) return;
    setState(() {
      _folders = folders;
      _notebooks = notebooks;
      _settings = settings;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _saveNotebooksDebounce?.cancel();
    if (_pendingNotebooksToSave != null) {
      _repo.saveNotebooks(_pendingNotebooksToSave!);
      _pendingNotebooksToSave = null;
    }
    _saveSettingsDebounce?.cancel();
    if (_pendingSettingsToSave != null) {
      _repo.saveSettings(_pendingSettingsToSave!);
      _pendingSettingsToSave = null;
    }
    _billing.dispose();
    super.dispose();
  }

  void _updateSettings(
    AppSettingsState next, {
    bool silentWhileEditing = false,
  }) {
    _settings = next;
    if (!silentWhileEditing) {
      setState(() {});
      _repo.saveSettings(next);
      return;
    }
    // Debounce calibration/toggle writes while editing so strokes never trigger root rebuilds
    _pendingSettingsToSave = next;
    _saveSettingsDebounce?.cancel();
    _saveSettingsDebounce = Timer(const Duration(milliseconds: 900), () {
      final toSave = _pendingSettingsToSave;
      _pendingSettingsToSave = null;
      if (toSave != null) {
        _repo.saveSettings(toSave);
      }
    });
  }

  void _upsertNotebook(Notebook nb, {bool silentWhileEditing = false}) {
    final exists = _notebooks.any((e) => e.id == nb.id);
    final updated = exists
        ? _notebooks.map((e) => e.id == nb.id ? nb : e).toList()
        : [nb, ..._notebooks];
    _notebooks = updated;
    if (!silentWhileEditing) {
      setState(() {});
    }
    // Debounce JSON serialization + localStorage writes so rapid handwriting strokes
    // never stall iPad Safari's main thread after every character lift!
    _pendingNotebooksToSave = updated;
    _saveNotebooksDebounce?.cancel();
    _saveNotebooksDebounce = Timer(const Duration(milliseconds: 850), () {
      final toSave = _pendingNotebooksToSave;
      _pendingNotebooksToSave = null;
      if (toSave != null) {
        _repo.saveNotebooks(toSave);
      }
    });
  }

  void _deleteNotebook(String id) {
    final updated = _notebooks.where((e) => e.id != id).toList();
    setState(() => _notebooks = updated);
    _repo.saveNotebooks(updated);
  }

  void _addFolder(NoteFolder folder) {
    final updated = [..._folders, folder];
    setState(() => _folders = updated);
    _repo.saveFolders(updated);
  }

  Future<void> _purgeAllData() async {
    _saveNotebooksDebounce?.cancel();
    _pendingNotebooksToSave = null;
    _saveSettingsDebounce?.cancel();
    _pendingSettingsToSave = null;
    FastInkBridge.clearOverlay();
    SmoothInkRenderer.clearCaches();
    SkyNotePageSurface.clearDecodedImageCache();
    await _repo.purgeAllLocalData();
    await _bootstrap();
  }

  void _openPaywall() {
    _navKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => PaywallScreen(
          settings: _settings,
          billingService: _billing,
          onPlanActivated: (plan) =>
              _updateSettings(_settings.copyWith(plan: plan)),
        ),
      ),
    );
  }

  void _openSettings() {
    _navKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsComplianceScreen(
          settings: _settings,
          onSettingsChanged: _updateSettings,
          onOpenPaywall: _openPaywall,
          onPurgeAllData: _purgeAllData,
        ),
      ),
    );
  }

  void _openHandwriting() {
    _navKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => HandwritingCalibrationScreen(
          selectedPresetId: _settings.selectedHandwritingId,
          calibration: _settings.calibration,
          onSaved: (presetId, cal) => _updateSettings(
            _settings.copyWith(
              selectedHandwritingId: presetId,
              calibration: cal,
            ),
          ),
        ),
      ),
    );
  }

  void _openNotebook(Notebook nb) {
    _navKey.currentState
        ?.push(
          MaterialPageRoute<void>(
            builder: (_) => NoteEditorScreen(
              notebook: nb,
              settings: _settings,
              onNotebookUpdated: (updated) =>
                  _upsertNotebook(updated, silentWhileEditing: true),
              onSettingsUpdated: (updated) =>
                  _updateSettings(updated, silentWhileEditing: true),
              onOpenPaywall: _openPaywall,
              onOpenSettings: _openSettings,
            ),
          ),
        )
        .then((_) {
      // Refresh Library cards & flush any debounced save cleanly when leaving editor
      if (_pendingNotebooksToSave != null) {
        _saveNotebooksDebounce?.cancel();
        _repo.saveNotebooks(_pendingNotebooksToSave!);
        _pendingNotebooksToSave = null;
      }
      if (_pendingSettingsToSave != null) {
        _saveSettingsDebounce?.cancel();
        _repo.saveSettings(_pendingSettingsToSave!);
        _pendingSettingsToSave = null;
      }
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: PadnoConfig.appName,
      debugShowCheckedModeBanner: false,
      navigatorKey: _navKey,
      theme: SkyNoteTheme.light(),
      darkTheme: SkyNoteTheme.dark(),
      themeMode: _settings.darkTheme ? ThemeMode.dark : ThemeMode.light,
      home: _loading
          ? const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            )
          : LibraryScreen(
              folders: _folders,
              notebooks: _notebooks,
              settings: _settings,
              onOpenNotebook: _openNotebook,
              onNotebookCreated: _upsertNotebook,
              onNotebookDeleted: _deleteNotebook,
              onNotebookFavoriteToggled: (nb) =>
                  _upsertNotebook(nb.copyWith(favorite: !nb.favorite)),
              onFolderCreated: _addFolder,
              onOpenPaywall: _openPaywall,
              onOpenSettings: _openSettings,
              onOpenHandwriting: _openHandwriting,
            ),
    );
  }
}
