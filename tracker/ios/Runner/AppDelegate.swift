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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DeviceDates") {
      DeviceDates.register(with: registrar)
    }
  }
}

/// Hands shared splits to Flutter: a `.tracksplit` file opened from
/// AirDrop, Files or a chat, or a `trackersplit:` link from a QR code.
/// Each is kept until Dart takes it ("take"), and Dart is told when one
/// arrives ("available"), so nothing is lost on a cold start.
class IncomingShares: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
  private static let maxBytes = 12 * 1024 * 1024  // maxSharedFileBytes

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
    for url in urls where url.isFileURL || IncomingShares.isLink(url) {
      // Two of the largest files at most: more would run out of memory.
      let waiting = pending.reduce(0) {
        $0 + (($1 as? FlutterStandardTypedData)?.data.count ?? 0)
      }
      let data = read(url).flatMap {
        waiting + $0.count <= 2 * (IncomingShares.maxBytes + 1) ? $0 : nil
      }
      // Null for a file that can't be read: Dart says so.
      pending.append(data.map { FlutterStandardTypedData(bytes: $0) } ?? NSNull())
      handled = true
    }
    if handled { channel.invokeMethod("available", arguments: nil) }
    return handled
  }

  /// iOS opens the app for the scheme in any case.
  private static func isLink(_ url: URL) -> Bool {
    return url.scheme?.lowercased() == "trackersplit"
  }

  private func read(_ url: URL) -> Data? {
    if IncomingShares.isLink(url) { return Data(url.absoluteString.utf8) }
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

/// Tells Flutter how the phone writes dates and times ("read"), and when that
/// changed while the app was open ("changed"). iOS has no API for the 24-hour
/// switch or the Date Format under Language & Region: both only show in the
/// patterns made for `Locale.current` itself.
class DeviceDates: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel

  init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "tracker/dates", binaryMessenger: registrar.messenger())
    let instance = DeviceDates(channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
    NotificationCenter.default.addObserver(
      instance, selector: #selector(localeChanged),
      name: NSLocale.currentLocaleDidChangeNotification, object: nil)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "read":
      var format: [String: Any] = [:]
      format["hour24"] = DeviceDates.hour24()
      format["monthFirst"] = DeviceDates.monthFirst()
      result(format)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  @objc private func localeChanged() {
    DispatchQueue.main.async { [weak self] in
      self?.channel.invokeMethod("changed", arguments: nil)
    }
  }

  private static func hour24() -> Bool? {
    guard
      let pattern = DateFormatter.dateFormat(
        fromTemplate: "j", options: 0, locale: Locale.current)
    else { return nil }
    return fields(of: pattern).contains { $0 == "H" || $0 == "k" }
  }

  private static func monthFirst() -> Bool? {
    let formatter = DateFormatter()
    formatter.locale = Locale.current
    formatter.dateStyle = .short
    formatter.timeStyle = .none
    let pattern = fields(of: formatter.dateFormat ?? "")
    guard
      let month = pattern.firstIndex(where: { $0 == "M" || $0 == "L" }),
      let day = pattern.firstIndex(of: "d")
    else { return nil }
    return month < day
  }

  /// [pattern] without the words it quotes, whose letters are not fields.
  private static func fields(of pattern: String) -> [Character] {
    var quoted = false
    return pattern.filter { character in
      if character == "'" { quoted.toggle() }
      return !quoted
    }.map { $0 }
  }
}
