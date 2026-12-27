import Flutter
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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "IncomingShares") {
      IncomingShares.register(with: registrar)
    }
  }
}

/// Hands shared splits to Flutter: a `.tracksplit` file opened from
/// AirDrop, Files or a chat, or a `trackersplit:` link from a QR code.
/// Each is kept until Dart takes it ("take"), and Dart is told when one
/// arrives ("available"), so nothing is lost on a cold start.
class IncomingShares: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
  private static let maxBytes = 16 * 1024 * 1024  // maxSharedFileBytes

  private let channel: FlutterMethodChannel
  private var pending: [Any] = []

  init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "tracker/incoming", binaryMessenger: registrar.messenger())
    let instance = IncomingShares(channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.addApplicationDelegate(instance)
    registrar.addSceneDelegate(instance)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "take":
      result(pending)
      pending.removeAll()
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // Scenes (the app uses them): launch and while running.
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let contexts = connectionOptions?.urlContexts, !contexts.isEmpty else { return false }
    return receive(contexts.map { $0.url })
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    return receive(URLContexts.map { $0.url })
  }

  // Without scenes.
  func application(
    _ app: UIApplication, open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    return receive([url])
  }

  private func receive(_ urls: [URL]) -> Bool {
    var handled = false
    for url in urls where url.isFileURL || url.scheme == "trackersplit" {
      // Null for a file that can't be read: Dart says so.
      pending.append(read(url).map { FlutterStandardTypedData(bytes: $0) } ?? NSNull())
      handled = true
    }
    if handled { channel.invokeMethod("available", arguments: nil) }
    return handled
  }

  private func read(_ url: URL) -> Data? {
    if url.scheme == "trackersplit" { return Data(url.absoluteString.utf8) }
    let scoped = url.startAccessingSecurityScopedResource()
    defer {
      if scoped { url.stopAccessingSecurityScopedResource() }
      // The copy iOS made for the app (AirDrop, Open in) is no longer needed.
      if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
    }
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
    // Past the limit is enough for Dart to say it is too big.
    return Data(data.prefix(IncomingShares.maxBytes + 1))
  }
}
