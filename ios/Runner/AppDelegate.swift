import Flutter
import PencilKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PadnoPencilKitPlugin") {
      let factory = PadnoPencilKitViewFactory(messenger: registrar.messenger())
      registrar.register(factory, withId: "padno/pencilkit_canvas")
    }
  }
}

/// Factory creating native hardware-accelerated Apple `PKCanvasView` layers for each Padno page.
final class PadnoPencilKitViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return PadnoPencilKitPlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args,
      binaryMessenger: messenger
    )
  }
}

/// Transparent native iPadOS `PKCanvasView` running directly on Apple Metal (120Hz ProMotion,
/// 240Hz predictive Apple Pencil touch, hardware palm rejection, and per-page persistence).
final class PadnoPencilKitPlatformView: NSObject, FlutterPlatformView, PKCanvasViewDelegate {
  private let canvasView: PKCanvasView
  private let channel: FlutterMethodChannel
  private var isProgrammaticUpdate = false
  private var notifyWorkItem: DispatchWorkItem?
  private var undoStack: [Data] = []
  private var redoStack: [Data] = []
  private var lastCommittedData: Data = Data()

  init(
    frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?,
    binaryMessenger messenger: FlutterBinaryMessenger
  ) {
    self.canvasView = PKCanvasView(frame: frame)
    self.channel = FlutterMethodChannel(
      name: "padno/pencilkit_canvas_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    canvasView.backgroundColor = .clear
    canvasView.isOpaque = false
    canvasView.isScrollEnabled = false
    canvasView.bounces = false
    canvasView.bouncesZoom = false
    canvasView.minimumZoomScale = 1.0
    canvasView.maximumZoomScale = 1.0
    canvasView.showsHorizontalScrollIndicator = false
    canvasView.showsVerticalScrollIndicator = false
    // Prevent automatic dark-mode double-inversion; Padno adapts ink colors explicitly per paper theme.
    canvasView.overrideUserInterfaceStyle = .light
    canvasView.delegate = self

    if let params = args as? [String: Any] {
      applyConfig(params)
      if let b64 = params["initialDataBase64"] as? String, !b64.isEmpty {
        loadDrawingBase64(b64, resetHistory: true)
      } else {
        lastCommittedData = canvasView.drawing.dataRepresentation()
      }
    } else {
      lastCommittedData = canvasView.drawing.dataRepresentation()
    }

    channel.setMethodCallHandler { [weak self] call, result in
      self?.handleMethodCall(call, result: result)
    }
  }

  func view() -> UIView {
    return canvasView
  }

  private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "updateConfig":
      if let params = call.arguments as? [String: Any] {
        applyConfig(params)
      }
      result(true)

    case "loadDrawing":
      let b64 = (call.arguments as? [String: Any])?["dataBase64"] as? String ?? ""
      loadDrawingBase64(b64, resetHistory: false)
      result(true)

    case "undo":
      guard let previous = undoStack.popLast() else {
        result(false)
        return
      }
      redoStack.append(lastCommittedData)
      applyRawDrawingData(previous)
      notifyFlutterImmediately()
      result(true)

    case "redo":
      guard let next = redoStack.popLast() else {
        result(false)
        return
      }
      undoStack.append(lastCommittedData)
      applyRawDrawingData(next)
      notifyFlutterImmediately()
      result(true)

    case "clear":
      if !canvasView.drawing.strokes.isEmpty {
        pushUndoSnapshot(lastCommittedData)
        redoStack.removeAll()
        applyRawDrawingData(PKDrawing().dataRepresentation())
        notifyFlutterImmediately()
      }
      result(true)

    case "exportPng":
      let bounds = canvasView.bounds.isEmpty
        ? CGRect(x: 0, y: 0, width: 1000, height: 680)
        : canvasView.bounds
      let image = canvasView.drawing.image(from: bounds, scale: 2.0)
      result(image.pngData()?.base64EncodedString() ?? "")

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func applyConfig(_ params: [String: Any]) {
    let toolName = params["tool"] as? String ?? "fountainPen"
    let argb = (params["colorArgb"] as? NSNumber)?.uint32Value ?? 0xFF1E2430
    let opacity = CGFloat((params["opacity"] as? NSNumber)?.doubleValue ?? 1.0)
    let strokeWidth = CGFloat((params["strokeWidth"] as? NSNumber)?.doubleValue ?? 4.2)
    let pencilOnly = params["pencilOnly"] as? Bool ?? false
    let interactive = params["interactive"] as? Bool ?? true

    canvasView.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
    canvasView.isUserInteractionEnabled = interactive

    let r = CGFloat((argb >> 16) & 0xFF) / 255.0
    let g = CGFloat((argb >> 8) & 0xFF) / 255.0
    let b = CGFloat(argb & 0xFF) / 255.0
    let clampedAlpha = max(0.08, min(1.0, opacity))
    let uiColor = UIColor(red: r, green: g, blue: b, alpha: clampedAlpha)
    let width = max(1.0, min(48.0, strokeWidth))

    switch toolName {
    case "ballpointPen":
      if #available(iOS 17.0, *) {
        canvasView.tool = PKInkingTool(.monoline, color: uiColor, width: width)
      } else {
        canvasView.tool = PKInkingTool(.pen, color: uiColor, width: width)
      }
    case "pencil":
      canvasView.tool = PKInkingTool(.pencil, color: uiColor, width: width * 1.15)
    case "brushPen":
      if #available(iOS 17.0, *) {
        canvasView.tool = PKInkingTool(.fountainPen, color: uiColor, width: width * 1.45)
      } else {
        canvasView.tool = PKInkingTool(.pen, color: uiColor, width: width * 1.45)
      }
    case "highlighter":
      let hlColor = UIColor(
        red: r,
        green: g,
        blue: b,
        alpha: max(0.12, min(0.55, clampedAlpha * 0.42))
      )
      canvasView.tool = PKInkingTool(.marker, color: hlColor, width: max(8.0, width * 3.8))
    case "pixelEraser":
      canvasView.tool = PKEraserTool(.bitmap)
    case "strokeEraser":
      canvasView.tool = PKEraserTool(.vector)
    case "lasso":
      canvasView.tool = PKLassoTool()
    default:
      if #available(iOS 17.0, *) {
        canvasView.tool = PKInkingTool(.fountainPen, color: uiColor, width: width)
      } else {
        canvasView.tool = PKInkingTool(.pen, color: uiColor, width: width)
      }
    }
  }

  private func loadDrawingBase64(_ b64: String, resetHistory: Bool) {
    guard let data = Data(base64Encoded: b64) else {
      if b64.isEmpty {
        applyRawDrawingData(PKDrawing().dataRepresentation())
        if resetHistory {
          undoStack.removeAll()
          redoStack.removeAll()
        }
      }
      return
    }
    if data == lastCommittedData { return }
    applyRawDrawingData(data)
    if resetHistory {
      undoStack.removeAll()
      redoStack.removeAll()
    }
  }

  private func applyRawDrawingData(_ data: Data) {
    isProgrammaticUpdate = true
    defer { isProgrammaticUpdate = false }
    if let drawing = try? PKDrawing(data: data) {
      canvasView.drawing = drawing
      lastCommittedData = data
    } else {
      canvasView.drawing = PKDrawing()
      lastCommittedData = canvasView.drawing.dataRepresentation()
    }
  }

  private func pushUndoSnapshot(_ snapshot: Data) {
    undoStack.append(snapshot)
    if undoStack.count > 40 {
      undoStack.removeFirst(undoStack.count - 40)
    }
  }

  func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
    if isProgrammaticUpdate { return }
    let currentData = canvasView.drawing.dataRepresentation()
    if currentData == lastCommittedData { return }
    pushUndoSnapshot(lastCommittedData)
    redoStack.removeAll()
    lastCommittedData = currentData

    notifyWorkItem?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.notifyFlutterImmediately()
    }
    notifyWorkItem = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
  }

  private func notifyFlutterImmediately() {
    let payload: [String: Any] = [
      "dataBase64": lastCommittedData.base64EncodedString(),
      "canUndo": !undoStack.isEmpty,
      "canRedo": !redoStack.isEmpty,
      "strokeCount": canvasView.drawing.strokes.count,
    ]
    channel.invokeMethod("onDrawingChanged", arguments: payload)
  }
}
