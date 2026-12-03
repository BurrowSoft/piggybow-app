import Flutter
import UIKit

/// The Home Screen quick action, "Add a spend" (a long press on the app's
/// icon; Info.plist's UIApplicationShortcutItems), handed to Flutter as
/// Android's launcher shortcut is (lib/core/launch_actions.dart): the Add
/// sheet on Spent, with no amount. It waits in LaunchAction until Flutter
/// takes it (AddSpendIntent.swift).
class SceneDelegate: FlutterSceneDelegate {
  /// A cold start from the quick action: the item comes with the scene.
  /// Asked first, then Flutter's own start.
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    if connectionOptions.shortcutItem?.type == LaunchAction.addSpendShortcutType {
      LaunchAction.ask(LaunchAction.addSpend, amount: nil)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  /// The app already running. Ours is answered here, once, and not passed
  /// on: Flutter's delegate hands an item to its plugins, and with none to
  /// take it, nobody would call the completion handler. Any other item
  /// goes to Flutter's delegate.
  override func windowScene(
    _ windowScene: UIWindowScene,
    performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) {
    guard shortcutItem.type == LaunchAction.addSpendShortcutType else {
      super.windowScene(
        windowScene, performActionFor: shortcutItem, completionHandler: completionHandler)
      return
    }
    LaunchAction.ask(LaunchAction.addSpend, amount: nil)
    completionHandler(true)
  }
}
