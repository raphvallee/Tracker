import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Before the launch ends, or the tap that opened the app is lost.
    UNUserNotificationCenter.current().delegate = RestAlerts.shared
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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "RestAlerts") {
      RestAlerts.register(with: registrar)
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

/// Says that a rest is over while the app is out of sight. Dart decides when
/// (`rest_alerts.dart`), and takes it back once the app is in sight. iOS keeps
/// the notification and shows it by itself: the app does not run then. It is
/// made on the phone and goes nowhere.
class RestAlerts: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate,
  UNUserNotificationCenterDelegate
{
  static let shared = RestAlerts()

  private static let id = "rest"

  private let center = UNUserNotificationCenter.current()
  private var channel: FlutterMethodChannel?

  /// Kept until Dart takes it: a tap can open the app.
  private var opened = false

  /// Counts what Dart asked for, so that an answer iOS gives later than the
  /// next request is dropped.
  private var request = 0

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "tracker/rest", binaryMessenger: registrar.messenger())
    shared.channel = channel
    registrar.addMethodCallDelegate(shared, channel: channel)
    registrar.addSceneDelegate(shared)
    NotificationCenter.default.addObserver(
      shared, selector: #selector(stayAwake),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "schedule":
      guard let wait = call.arguments as? NSNumber else { return result(false) }
      schedule(after: wait.doubleValue / 1000, result: result)
    case "clear":
      clear()
      result(nil)
    case "access":
      access(result)
    case "ask":
      // iOS shows its question once, and later only repeats the answer.
      center.requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
        self?.access(result)
      }
    case "settings":
      var page = UIApplication.openSettingsURLString
      if #available(iOS 16.0, *) { page = UIApplication.openNotificationSettingsURLString }
      if let url = URL(string: page) { UIApplication.shared.open(url) }
      result(nil)
    case "takeOpened":
      result(opened)
      opened = false
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func schedule(after wait: TimeInterval, result: @escaping FlutterResult) {
    clear()
    waiting = true
    let mine = request
    status { [weak self] status in
      guard let self = self, mine == self.request, status == .authorized else {
        return result(false)
      }
      let content = UNMutableNotificationContent()
      content.body = "Rest is over"
      content.sound = .default
      let trigger = UNTimeIntervalNotificationTrigger(
        timeInterval: max(0.1, wait), repeats: false)
      self.center.add(
        UNNotificationRequest(identifier: RestAlerts.id, content: content, trigger: trigger)
      ) { error in
        DispatchQueue.main.async {
          // Taken back while iOS was adding it, and nothing new asked for.
          if mine != self.request, !self.waiting { self.remove() }
          result(error == nil && mine == self.request)
        }
      }
    }
  }

  /// Whether Dart wants one now.
  private var waiting = false

  private func clear() {
    request += 1
    waiting = false
    remove()
  }

  private func remove() {
    center.removePendingNotificationRequests(withIdentifiers: [RestAlerts.id])
    center.removeDeliveredNotifications(withIdentifiers: [RestAlerts.id])
  }

  private func status(_ done: @escaping (UNAuthorizationStatus) -> Void) {
    center.getNotificationSettings { settings in
      DispatchQueue.main.async { done(settings.authorizationStatus) }
    }
  }

  /// The name of a `RestAlertAccess`.
  private func access(_ result: @escaping FlutterResult) {
    status { status in
      switch status {
      case .notDetermined: result("unasked")
      case .authorized: result("allowed")
      default: result("refused")
      }
    }
  }

  /// iOS may stop the app as soon as it is out of sight, before it has the
  /// notification: ask for the two seconds that takes at most.
  @objc private func stayAwake() {
    let app = UIApplication.shared
    var task = UIBackgroundTaskIdentifier.invalid
    let end = {
      guard task != .invalid else { return }
      app.endBackgroundTask(task)
      task = .invalid
    }
    task = app.beginBackgroundTask(withName: "rest", expirationHandler: end)
    DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: end)
  }

  // With the app in sight it buzzes by itself.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    open(response)
    completionHandler()
  }

  // A tap that opens the app can come with its scene instead.
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let response = connectionOptions?.notificationResponse else { return false }
    open(response)
    return true
  }

  private func open(_ response: UNNotificationResponse) {
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
    opened = true
    channel?.invokeMethod("opened", arguments: nil)
  }
}
