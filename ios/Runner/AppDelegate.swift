import Darwin
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let reminders = LocalReminders()
  private let documents = DocumentBridge()
  private var device: FlutterMethodChannel?
  private var nutrition: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = reminders
    NotificationCenter.default.addObserver(self, selector: #selector(timeChanged),
      name: UIApplication.significantTimeChangeNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(timeChanged),
      name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  @objc private func timeChanged() {
    nutrition?.invokeMethod("timeChanged", arguments: nil)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    let system = FlutterMethodChannel(name: "tamareeni/device", binaryMessenger: messenger)
    let food = FlutterMethodChannel(name: "tamareeni/nutrition", binaryMessenger: messenger)
    device = system
    nutrition = food
    reminders.changed = { [weak self] in self?.timeChanged() }
    system.setMethodCallHandler(handle)
    food.setMethodCallHandler(handle)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "pick", "export":
      documents.present(call.method, args, result)
    case "clock":
      result(Self.clock())
    case "gymStart", "gymState":
      result(["supported": true, "pinned": UIAccessibility.isGuidedAccessEnabled])
    case "gymStop":
      // Guided Access can only be ended by the user on a personal device.
      result(nil)
    case "reduceTransparency":
      result(UIAccessibility.isReduceTransparencyEnabled)
    case "zone":
      result(TimeZone.autoupdatingCurrent.identifier)
    case "notificationSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
      }
      result(nil)
    default:
      reminders.handle(call.method, args, result)
    }
  }

  // Continuous time includes sleep and is independent of clock corrections.
  private static func elapsed() -> Int64 {
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    return Int64(Double(mach_continuous_time()) * Double(timebase.numer)
      / Double(timebase.denom) / 1_000_000)
  }

  private static let boot = Int64(Date().timeIntervalSince1970 * 1000) - elapsed()
  private static func clock() -> [String: Int64] {
    ["wallMs": Int64(Date().timeIntervalSince1970 * 1000),
     "monoMs": elapsed(), "bootMs": boot]
  }
}
