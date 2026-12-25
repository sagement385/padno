import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/note_models.dart';
import 'ink_renderer.dart';

/// Controller for driving a live native Apple `PKCanvasView` (PencilKit) on iPadOS/iOS.
class NativePencilKitController {
  MethodChannel? _channel;
  bool canUndo = false;
  bool canRedo = false;
  int strokeCount = 0;

  void _attach(MethodChannel channel) {
    _channel = channel;
  }

  void _detach(MethodChannel channel) {
    if (_channel == channel) {
      _channel = null;
    }
  }

  bool get isAttached => _channel != null;

  Future<bool> undo() async {
    final ch = _channel;
    if (ch == null) return false;
    try {
      final res = await ch.invokeMethod<bool>('undo');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> redo() async {
    final ch = _channel;
    if (ch == null) return false;
    try {
      final res = await ch.invokeMethod<bool>('redo');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> clear() async {
    final ch = _channel;
    if (ch == null) return;
    try {
      await ch.invokeMethod<void>('clear');
    } catch (_) {}
  }

  Future<String?> exportPngBase64() async {
    final ch = _channel;
    if (ch == null) return null;
    try {
      final res = await ch.invokeMethod<String>('exportPng');
      return (res != null && res.isNotEmpty) ? res : null;
    } catch (_) {
      return null;
    }
  }
}

/// True iPadOS hardware Apple `PencilKit` (`PKCanvasView`) overlay.
///
/// Renders directly via iPad Metal GPU at 120Hz ProMotion + 240Hz predictive Apple Pencil
/// sampling (~9ms latency) with native palm rejection and per-page `PKDrawing` persistence.
class NativePencilKitCanvas extends StatefulWidget {
  const NativePencilKitCanvas({
    super.key,
    required this.pageId,
    required this.initialDataBase64,
    required this.activeTool,
    required this.activeColor,
    required this.activeOpacity,
    required this.strokeWidth,
    required this.darkPaper,
    required this.pencilOnly,
    required this.interactive,
    this.controller,
    required this.onDrawingChanged,
  });

  /// Returns true only on real iOS/iPadOS native builds (never on Web, Android, or Windows).
  static bool get isSupportedOnCurrentPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Tools natively executed at 120Hz by Apple PencilKit (`PKInkingTool`/`PKEraserTool`/`PKLassoTool`).
  static bool toolUsesNativePencilKit(DrawingTool tool) {
    return tool.isPenLike || tool.isEraser || tool == DrawingTool.lasso;
  }

  final String pageId;
  final String? initialDataBase64;
  final DrawingTool activeTool;
  final Color activeColor;
  final double activeOpacity;
  final double strokeWidth;
  final bool darkPaper;
  final bool pencilOnly;
  final bool interactive;
  final NativePencilKitController? controller;
  final void Function(String dataBase64, bool canUndo, bool canRedo, int strokeCount)
      onDrawingChanged;

  @override
  State<NativePencilKitCanvas> createState() => _NativePencilKitCanvasState();
}

class _NativePencilKitCanvasState extends State<NativePencilKitCanvas> {
  MethodChannel? _channel;
  String? _lastSyncedData;

  Map<String, dynamic> _configPayload() {
    final adaptedColor = SmoothInkRenderer.adaptColorForPaper(
      widget.activeColor,
      darkPaper: widget.darkPaper,
    );
    return {
      'tool': widget.activeTool.name,
      'colorArgb': adaptedColor.toARGB32(),
      'opacity': widget.activeOpacity.clamp(0.08, 1.0),
      'strokeWidth': widget.strokeWidth,
      'pencilOnly': widget.pencilOnly,
      'interactive': widget.interactive &&
          NativePencilKitCanvas.toolUsesNativePencilKit(widget.activeTool),
    };
  }

  @override
  void didUpdateWidget(covariant NativePencilKitCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller && _channel != null) {
      oldWidget.controller?._detach(_channel!);
      widget.controller?._attach(_channel!);
    }
    if (_channel != null) {
      if (oldWidget.activeTool != widget.activeTool ||
          oldWidget.activeColor != widget.activeColor ||
          oldWidget.activeOpacity != widget.activeOpacity ||
          oldWidget.strokeWidth != widget.strokeWidth ||
          oldWidget.darkPaper != widget.darkPaper ||
          oldWidget.pencilOnly != widget.pencilOnly ||
          oldWidget.interactive != widget.interactive) {
        _channel!.invokeMethod<void>('updateConfig', _configPayload());
      }
      final nextData = widget.initialDataBase64 ?? '';
      if (oldWidget.pageId != widget.pageId ||
          (nextData != (oldWidget.initialDataBase64 ?? '') &&
              nextData != _lastSyncedData)) {
        _lastSyncedData = nextData;
        _channel!.invokeMethod<void>('loadDrawing', {'dataBase64': nextData});
      }
    }
  }

  @override
  void dispose() {
    final ch = _channel;
    if (ch != null) {
      ch.setMethodCallHandler(null);
      widget.controller?._detach(ch);
    }
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    final ch = MethodChannel('padno/pencilkit_canvas_$viewId');
    _channel = ch;
    _lastSyncedData = widget.initialDataBase64 ?? '';
    widget.controller?._attach(ch);
    ch.setMethodCallHandler((call) async {
      if (call.method == 'onDrawingChanged' && call.arguments is Map) {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final b64 = args['dataBase64'] as String? ?? '';
        final canUndo = args['canUndo'] as bool? ?? false;
        final canRedo = args['canRedo'] as bool? ?? false;
        final count = (args['strokeCount'] as num?)?.toInt() ?? 0;
        _lastSyncedData = b64;
        widget.controller?.canUndo = canUndo;
        widget.controller?.canRedo = canRedo;
        widget.controller?.strokeCount = count;
        if (mounted) {
          widget.onDrawingChanged(b64, canUndo, canRedo, count);
        }
      }
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!NativePencilKitCanvas.isSupportedOnCurrentPlatform) {
      return const SizedBox.shrink();
    }
    final creationParams = {
      ..._configPayload(),
      'initialDataBase64': widget.initialDataBase64 ?? '',
    };
    return IgnorePointer(
      ignoring: !widget.interactive ||
          !NativePencilKitCanvas.toolUsesNativePencilKit(widget.activeTool),
      child: UiKitView(
        viewType: 'padno/pencilkit_canvas',
        layoutDirection: TextDirection.ltr,
        creationParams: creationParams,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: _onPlatformViewCreated,
      ),
    );
  }
}
