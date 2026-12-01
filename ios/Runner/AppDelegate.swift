import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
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
    // Receipt photos (ReceiptPhotos in receipt_photos.dart): their folder is
    // never in the phone's own backup. The app marks it before the first
    // photo is written and at every start, as a restore can clear the mark;
    // a failure is an error, and the photo isn't written. Without a
    // registrar there's no channel, so no photo is ever written; anything
    // set up after this still runs.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PiggybowFiles") {
      let files = FlutterMethodChannel(
        name: "com.burrowsoft.piggybow/files", binaryMessenger: registrar.messenger())
      files.setMethodCallHandler { call, result in
        guard call.method == "excludeFromBackup", let path = call.arguments as? String else {
          result(FlutterMethodNotImplemented)
          return
        }
        var url = URL(fileURLWithPath: path, isDirectory: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
          try url.setResourceValues(values)
          result(nil)
        } catch {
          result(FlutterError(code: "exclude_failed", message: nil, details: nil))
        }
      }
    }
  }
}
