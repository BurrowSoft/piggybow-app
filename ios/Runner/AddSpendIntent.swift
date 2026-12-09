import AppIntents
import Foundation

/// Siri's "Add a spend in Piggybow" (iOS 16+): Siri asks "How much?" with
/// the app still in the background, then the app opens on the Add sheet,
/// Spent, with the amount said filled in. Nothing is saved by voice: the
/// person checks the sheet and taps Save. Nothing leaves the phone through
/// it: the amount goes to Flutter as said (text), and Dart reads it in the
/// journal's currency, never as a float (lib/core/launch_actions.dart,
/// lib/features/shell/home_shell.dart). An answer that isn't an amount
/// opens the sheet empty.
///
/// The app opens only once the amount is known, so nothing of it shows
/// while Siri asks (with the app lock on, an empty cover did). iOS may ask
/// first whether to continue in Piggybow: its own words, not the app's.
/// Before iOS 16.4 there's no way to open it from here: the Add waits, and
/// the sheet shows the next time the app opens.
@available(iOS 16.0, *)
struct AddSpendIntent: AppIntent {
  static var title: LocalizedStringResource = "Add a spend"

  // Siri's question first, with the app in the background; perform() then
  // brings it to the front.
  static var openAppWhenRun: Bool = false

  // iOS 26 and later: in the background, then to the front from perform().
  @available(iOS 26.0, *)
  static var supportedModes: IntentModes {
    [.background, .foreground(.dynamic)]
  }

  // The phone unlocked first; the app's own lock, if on, comes after.
  static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

  @Parameter(title: "Amount", requestValueDialog: IntentDialog("How much?"))
  var amount: String

  @MainActor
  func perform() async throws -> some IntentResult {
    if #available(iOS 26.0, *) {
      try await continueInForeground(alwaysConfirm: false)
      LaunchAction.ask(LaunchAction.voiceAddSpend, amount: amount)
      return .result()
    }
    let said = amount
    if #available(iOS 16.4, *) {
      // Handed over once the app is in front; nothing if the person
      // doesn't continue.
      throw needsToContinueInForegroundError {
        LaunchAction.ask(LaunchAction.voiceAddSpend, amount: said)
      }
    }
    // Before 16.4: it waits in LaunchAction for the next open.
    LaunchAction.ask(LaunchAction.voiceAddSpend, amount: said)
    return .result()
  }
}

/// iOS 16.4 to 18: how perform() brings the app to the front.
@available(iOS 16.4, *)
extension AddSpendIntent: ForegroundContinuableIntent {}

/// The phrases Siri knows, each with the app's name (AppShortcuts.strings
/// has them in each language).
@available(iOS 16.0, *)
struct PiggybowShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: AddSpendIntent(),
      phrases: [
        "Add a spend in \(.applicationName)",
        "Add a spend to \(.applicationName)",
        "New spend in \(.applicationName)",
      ],
      shortTitle: "Add a spend",
      systemImageName: "plus.circle"
    )
  }
}

/// The action waiting for Flutter, as PiggybowActivity.kt keeps Android's: taken
/// once with takeLaunchAction, its amount with takeLaunchAmount
/// (AppDelegate.swift). An action asked while Flutter runs is announced at
/// once; one asked before it starts waits for Flutter's first take.
enum LaunchAction {
  static let voiceAddSpend = "voiceAddSpend"

  /// The Home Screen quick action's "Add a spend" (SceneDelegate.swift), as
  /// Android's launcher shortcut: the Add sheet on Spent, with no amount.
  static let addSpend = "addSpend"

  /// The quick action's type, as Info.plist's UIApplicationShortcutItems
  /// names it.
  static let addSpendShortcutType = "addSpend"

  static var pending: String?
  static var amount: String?

  /// When it was asked, in milliseconds since 1970 on the phone's clock.
  /// Flutter answers Siri's Add only while it's fresh (voiceAddFreshFor in
  /// lib/core/launch_actions.dart): one left waiting (the app not opened
  /// from Siri, then opened much later) opens nothing.
  static var askedAt: Int64?

  /// Set by AppDelegate once its channel is up: tells Flutter one is waiting.
  static var onAsk: (() -> Void)?

  static func ask(_ action: String, amount: String?) {
    pending = action
    self.amount = amount
    askedAt = Int64(Date().timeIntervalSince1970 * 1000)
    onAsk?()
  }

  /// The action, once.
  static func take() -> String? {
    let action = pending
    pending = nil
    return action
  }

  /// Its amount, once.
  static func takeAmount() -> String? {
    let said = amount
    amount = nil
    return said
  }

  /// When it was asked, once.
  static func takeAskedAt() -> Int64? {
    let at = askedAt
    askedAt = nil
    return at
  }
}
