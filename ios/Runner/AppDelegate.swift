import Flutter
import StoreKit
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  // The channel Dart's settings calls use (lib/core/device.dart,
  // lib/core/backup.dart), the same name as PiggybowActivity.kt's. A test pins
  // these names to Dart's.
  static let settingsChannel = "com.burrowsoft.piggybow/settings"
  static let openNotificationSettings = "openNotificationSettings"
  static let excludeFromBackup = "excludeFromBackup"
  // The app icon choice (feature 44, lib/features/app_icon/app_icon.dart): the
  // alternate icon sets, by the pig's name; happy is the primary icon (nil).
  static let appIcon = "appIcon"
  static let setAppIcon = "setAppIcon"
  static let alternateIcons = [
    "calm": "AppIcon-Calm", "delighted": "AppIcon-Delighted", "sleepy": "AppIcon-Sleepy",
  ]
  static let protectFile = "protectFile"

  // The Data Protection classes Dart may ask for a secret's file
  // (lib/core/file_secret_store.dart), by FileProtection's names.
  static let protectionTypes: [String: FileProtectionType] = [
    "complete": .complete,
    "completeUntilFirstUserAuthentication": .completeUntilFirstUserAuthentication,
  ]

  // Siri's "Add a spend" (AddSpendIntent.swift), handed to Flutter as
  // PiggybowActivity.kt hands the shortcut's (lib/core/launch_actions.dart).
  static let takeLaunchAction = "takeLaunchAction"
  static let takeLaunchAmount = "takeLaunchAmount"
  static let takeLaunchAskedAt = "takeLaunchAskedAt"
  static let launchAction = "launchAction"

  // The backup file on iPhone (BackupChannel.swift), kept for its picker's
  // delegate.
  private var backupChannel: BackupChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // flutter_local_notifications' iOS setup: without it a reminder doesn't
    // show while the app is open, and a tap on one doesn't reach the app.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // The store's rating prompt (lib/features/rating/rating_prompt.dart), at
    // a happy moment: StoreKit's own request, no plugin.
    let review = FlutterMethodChannel(
      name: "com.burrowsoft.piggybow/review",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    review.setMethodCallHandler { call, result in
      guard call.method == "requestReview" else {
        result(FlutterMethodNotImplemented)
        return
      }
      Task { @MainActor in
        AppDelegate.requestReview()
        result(nil)
      }
    }
    if let backup = engineBridge.pluginRegistry.registrar(forPlugin: "PiggybowBackup") {
      backupChannel = BackupChannel.register(with: backup.messenger())
    }
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PiggybowSettings")
    else { return }
    let channel = FlutterMethodChannel(
      name: AppDelegate.settingsChannel, binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case AppDelegate.openNotificationSettings:
        // Me → Open settings, after "Don't Allow": Piggybow's notification
        // settings (iOS 16+), else its page in Settings (iOS 15).
        let name: String
        if #available(iOS 16, *) {
          name = UIApplication.openNotificationSettingsURLString
        } else {
          name = UIApplication.openSettingsURLString
        }
        if let url = URL(string: name) {
          UIApplication.shared.open(url)
        }
        result(nil)
      case AppDelegate.excludeFromBackup:
        // The journal's folder, out of every backup:
        // set on the folder, so a file in it that's replaced stays out too.
        guard let path = call.arguments as? String else {
          result(FlutterError(code: "no-folder", message: nil, details: nil))
          return
        }
        var url = URL(fileURLWithPath: path, isDirectory: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
          try url.setResourceValues(values)
          result(true)
        } catch {
          result(FlutterError(code: "not-excluded", message: "\(error)", details: nil))
        }
      case AppDelegate.appIcon:
        // The icon on now: an alternate set's pig, or happy (the primary).
        let on = UIApplication.shared.alternateIconName
        result(AppDelegate.alternateIcons.first(where: { $0.value == on })?.key ?? "happy")
      case AppDelegate.setAppIcon:
        // Another icon, at once: the system shows its own alert, so the app
        // must be in front (Dart asks only then).
        guard let name = call.arguments as? String,
          name == "happy" || AppDelegate.alternateIcons[name] != nil
        else {
          result(FlutterError(code: "unknown-icon", message: nil, details: nil))
          return
        }
        guard UIApplication.shared.supportsAlternateIcons else {
          result(nil)
          return
        }
        UIApplication.shared.setAlternateIconName(
          name == "happy" ? nil : AppDelegate.alternateIcons[name]
        ) { _ in result(nil) }
      case AppDelegate.protectFile:
        // A secret's file: its Data Protection class set, then read back
        // from the file's own attributes; Dart writes the secret and puts
        // the file in place only when the answer is the class it asked for.
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String,
              let name = args["protection"] as? String,
              let wanted = AppDelegate.protectionTypes[name]
        else {
          result(FlutterError(code: "bad-arguments", message: nil, details: nil))
          return
        }
        do {
          try FileManager.default.setAttributes([.protectionKey: wanted], ofItemAtPath: path)
          let now = try FileManager.default.attributesOfItem(atPath: path)[.protectionKey]
            as? FileProtectionType
          result(AppDelegate.protectionTypes.first { $0.value == now }?.key)
        } catch {
          result(FlutterError(code: "not-protected", message: "\(error)", details: nil))
        }
      case AppDelegate.takeLaunchAction:
        result(LaunchAction.take())
      case AppDelegate.takeLaunchAmount:
        result(LaunchAction.takeAmount())
      case AppDelegate.takeLaunchAskedAt:
        result(LaunchAction.takeAskedAt())
      default:
        // androidSdk, updateWidget and the rest are Android's: Dart reads
        // "not implemented" as nothing to do (readAndroidSdk gives null).
        result(FlutterMethodNotImplemented)
      }
    }
    // Siri's Add while the app runs: Flutter takes it now. One asked before
    // Flutter started waits for its first take.
    LaunchAction.onAsk = {
      channel.invokeMethod(AppDelegate.launchAction, arguments: nil)
    }
  }

  // StoreKit decides whether its dialog shows (it keeps its own limit), and
  // never says whether it did. No scene in front: nothing is asked.
  @MainActor
  private static func requestReview() {
    guard
      let scene = UIApplication.shared.connectedScenes
        .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene
    else { return }
    if #available(iOS 16.0, *) {
      AppStore.requestReview(in: scene)
    } else {
      SKStoreReviewController.requestReview(in: scene)
    }
  }
}
