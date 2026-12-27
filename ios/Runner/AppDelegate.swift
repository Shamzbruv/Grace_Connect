import WidgetKit
import Flutter
import AVFoundation
import GoogleMaps
import UIKit
import UserNotifications
import native_geofence

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let appleServices = AppleServices()
  private var widgetChannel: FlutterMethodChannel?
  private var widgetReady = false
  private var pendingRoute: [String: String]?

  private func widgetRoute(_ url: URL) -> [String: String]? {
    guard url.scheme == "gracewidgets", url.host == "open",
          url.pathComponents.count == 2,
          ["scripture", "quote", "events", "quiz", "bible", "shortcuts"].contains(url.lastPathComponent)
    else { return nil }
    var payload = ["destination": url.lastPathComponent]
    if url.lastPathComponent == "quote",
       let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
       let id = UUID(uuidString: value) {
      payload["reference"] = id.uuidString.lowercased()
    }
    return payload
  }

  override func application(_ app: UIApplication, open url: URL,
      options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    guard let route = widgetRoute(url) else {
      return super.application(app, open: url, options: options)
    }
    if widgetReady {
      widgetChannel?.invokeMethod("open", arguments: route)
    } else {
      pendingRoute = route
    }
    return true
  }

  // The badge indicates new activity since the last visit, not an unread count.
  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)
    if #available(iOS 16.0, *) {
      UNUserNotificationCenter.current().setBadgeCount(0) { _ in }
    } else {
      application.applicationIconBadgeNumber = 0
    }
  }

  private let videoExporter = GraceVideoExporter()
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    #if DEBUG && targetEnvironment(simulator)
    // Only the isolated screenshot target asks for this channel. Never expose
    // this interface in a device build or allow arbitrary paths from Dart.
    if let scene = ProcessInfo.processInfo.environment["GC_SCENE"] ??
        UserDefaults.standard.string(forKey: "GraceReviewScene"),
       ["studio", "reading"].contains(scene),
       let controller = window?.rootViewController as? FlutterViewController {
      let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      func mark(_ state: String) {
        let file = directory.appendingPathComponent("grace-review-" + state)
        try? scene.write(to: file, atomically: true, encoding: .utf8)
        NSLog("GraceScene %@ %@", state, scene)
      }
      mark("native")
      FlutterMethodChannel(name: "love.graceconnect/simulator", binaryMessenger: controller.binaryMessenger)
        .setMethodCallHandler { call, result in
          switch call.method {
          case "scene": mark("started"); result(scene)
          case "ready": mark("ready"); result(nil)
          case "error": mark("error"); result(nil)
          default: result(FlutterMethodNotImplemented)
          }
        }
    }
    #endif
    UNUserNotificationCenter.current().delegate = self
    // Region events can launch a headless Flutter engine while the app is
    // closed. Register its plugins before native_geofence is initialized.
    NativeGeofencePlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    if let apiKey = Bundle.main.object(forInfoDictionaryKey: "GoogleMapsApiKey") as? String,
       !apiKey.isEmpty,
       !apiKey.hasPrefix("$(") {
      GMSServices.provideAPIKey(apiKey)
    }
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      appleServices.register(controller.binaryMessenger)
      if let url = launchOptions?[.url] as? URL { pendingRoute = widgetRoute(url) }
      let group = "group." + (Bundle.main.bundleIdentifier ?? "") + ".widgets"
      widgetChannel = FlutterMethodChannel(name: "love.graceconnect/home_widget", binaryMessenger: controller.binaryMessenger)
      widgetChannel?.setMethodCallHandler { [weak self] call, result in
        guard let owner = self else { result(nil); return }
        if call.method == "initialDestination" {
          owner.widgetReady = true
          result(owner.pendingRoute)
          owner.pendingRoute = nil
          return
        }
        guard let values = call.arguments as? [String: Any],
              FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil,
              let store = UserDefaults(suiteName: group) else {
          if call.method == "configureQuoteWidget" { result(nil) }
          else { result(FlutterError(code: "widget_group", message: "Missing App Group", details: nil)) }
          return
        }
        switch call.method {
        case "configureQuoteWidget":
          guard let base = values["apiUrl"] as? String, let url = URL(string: base),
                url.scheme == "https", url.host?.hasSuffix(".supabase.co") == true,
                let key = values["apiKey"] as? String, key.hasPrefix("sb_publishable_")
          else { result(nil); return }
          if store.string(forKey: "url") != base || store.string(forKey: "key") != key {
            store.set(base, forKey: "url")
            store.set(key, forKey: "key")
            WidgetCenter.shared.reloadTimelines(ofKind: "Grace.quote")
          }
        case "style":
          store.set(values["skin"], forKey: "skin")
          store.set(values["scale"], forKey: "scale")
          WidgetCenter.shared.reloadAllTimelines()
        default: result(FlutterMethodNotImplemented); return
        }
        result(nil)
      }
      FlutterMethodChannel(name: "love.graceconnect/media_export", binaryMessenger: controller.binaryMessenger)
        .setMethodCallHandler { [weak self] call, result in
          switch call.method {
          case "watermark":
            let input = (call.arguments as? [String: Any])?["input"] as? String
            self?.videoExporter.export(input: input, result: result)
          case "cancel": self?.videoExporter.cancel(); result(nil)
          default: result(FlutterMethodNotImplemented)
          }
        }
    }
    // Hand this private URL to Dart once. Leave auth and other deep links to Flutter.
    var forwarded = launchOptions
    if pendingRoute != nil { forwarded?.removeValue(forKey: .url) }
    return super.application(application, didFinishLaunchingWithOptions: forwarded)
  }
}

// AVFoundation renders the watermark into the exported MP4 itself. Signed
// source URLs never leave Flutter and no external video-processing service is used.
private final class GraceVideoExporter {
  private var session: AVAssetExportSession?
  private var pending: FlutterResult?
  private var output: URL?
  private var generation = UUID()

  func export(input: String?, result: @escaping FlutterResult) {
    guard pending == nil else {
      result(FlutterError(code: "busy", message: "A video is already being prepared.", details: nil)); return
    }
    guard let input = input else {
      result(FlutterError(code: "invalid_input", message: "Missing video.", details: nil)); return
    }
    let source = URL(fileURLWithPath: input).standardizedFileURL.resolvingSymlinksInPath()
    let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("grace_exports").standardizedFileURL.resolvingSymlinksInPath()
    guard source.deletingLastPathComponent() == cache, FileManager.default.fileExists(atPath: source.path) else {
      result(FlutterError(code: "invalid_input", message: "Invalid export input.", details: nil)); return
    }
    let asset = AVURLAsset(url: source)
    let requestID = UUID()
    generation = requestID
    pending = result
    asset.loadValuesAsynchronously(forKeys: ["tracks", "duration"]) { [weak self] in
      DispatchQueue.main.async {
        guard let self = self, self.pending != nil, self.generation == requestID else { return }
        var error: NSError?
        guard asset.statusOfValue(forKey: "tracks", error: &error) == .loaded,
              let track = asset.tracks(withMediaType: .video).first else {
          self.fail("This video could not be read."); return
        }
        let transform = track.preferredTransform
        let transformed = CGRect(origin: .zero, size: track.naturalSize).applying(transform)
        let size = CGSize(width: abs(transformed.width), height: abs(transformed.height))
        guard size.width > 0, size.height > 0 else { self.fail("Invalid video size."); return }
        let composition = AVMutableVideoComposition()
        composition.renderSize = size
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(min(60, max(24, Int(track.nominalFrameRate.rounded())))))
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: asset.duration)
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layerInstruction.setTransform(transform.concatenating(CGAffineTransform(translationX: -transformed.minX, y: -transformed.minY)), at: .zero)
        instruction.layerInstructions = [layerInstruction]
        composition.instructions = [instruction]
        let videoLayer = CALayer()
        videoLayer.frame = CGRect(origin: .zero, size: size)
        let parent = CALayer()
        parent.frame = videoLayer.frame
        parent.addSublayer(videoLayer)
        let fontSize = max(14, min(size.width, size.height) * 0.032)
        let label = CATextLayer()
        label.string = NSAttributedString(string: " Grace Connect ", attributes: [
          .font: UIFont.boldSystemFont(ofSize: fontSize), .foregroundColor: UIColor.white])
        label.contentsScale = 2
        label.backgroundColor = UIColor.black.withAlphaComponent(0.6).cgColor
        label.cornerRadius = fontSize * 0.15
        label.frame = CGRect(x: size.width * 0.03, y: size.height * 0.03,
          width: fontSize * 8.8, height: fontSize * 1.5)
        parent.addSublayer(label)
        composition.animationTool = AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: videoLayer, in: parent)
        let target = source.deletingPathExtension().appendingPathExtension("watermarked.mp4")
        try? FileManager.default.removeItem(at: target)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
          self.fail("Video export is unavailable."); return
        }
        self.output = target
        self.session = exporter
        exporter.outputURL = target
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true
        exporter.videoComposition = composition
        exporter.exportAsynchronously { [weak self] in
          DispatchQueue.main.async {
            guard let self = self, self.session === exporter else { return }
            if exporter.status == .completed {
              let reply = self.pending
              self.pending = nil; self.session = nil; self.output = nil
              reply?(target.path)
            } else { self.fail("This video could not be prepared. Please try again.") }
          }
        }
      }
    }
  }

  private func fail(_ message: String) {
    generation = UUID()
    let reply = pending
    pending = nil
    session?.cancelExport(); session = nil
    if let output = output { try? FileManager.default.removeItem(at: output) }
    output = nil
    reply?(FlutterError(code: "export_failed", message: message, details: nil))
  }
  func cancel() { fail("Video preparation cancelled.") }
}
