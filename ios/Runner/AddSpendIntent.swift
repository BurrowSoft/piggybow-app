import AppIntents
import Foundation

/// Siri's "Add a spend in Piggybow" (iOS 16+): Siri asks "How much?", then
/// the app opens on the Add sheet, Spent, with the amount said filled in.
/// Nothing is saved by voice: the person checks the sheet and taps Save.
/// Nothing leaves the phone through it: the amount goes to Flutter as said
/// (text), and Dart reads it in the journal's currency, never as a float
/// (lib/core/launch_actions.dart, lib/features/shell/home_shell.dart). An
/// answer that isn't an amount opens the sheet empty.
@available(iOS 16.0, *)
struct AddSpendIntent: AppIntent {
  static var title: LocalizedStringResource = "Add a spend"

  // The app opens to run it, after Siri's question.
  static var openAppWhenRun: Bool = true

  // The phone unlocked first; the app's own lock, if on, comes after.
  static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

  @Parameter(title: "Amount", requestValueDialog: IntentDialog("How much?"))
  var amount: String

  @MainActor
  func perform() async throws -> some IntentResult {
    LaunchAction.ask(LaunchAction.voiceAddSpend, amount: amount)
    return .result()
  }
}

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

/// The action waiting for Flutter, as MainActivity.kt keeps Android's: taken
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
  static let addSpendShortcutType = "com.burrowsoft.piggybow.addSpend"

  static var pending: String?
  static var amount: String?

  /// Set by AppDelegate once its channel is up: tells Flutter one is waiting.
  static var onAsk: (() -> Void)?

  static func ask(_ action: String, amount: String?) {
    pending = action
    self.amount = amount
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
}
