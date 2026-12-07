// Feature 40, the backup file on iPhone: Dart's backup channel
// (lib/backup/backup_native.dart, lib/backup/backup_flow.dart), the same
// name and methods as PiggybowActivity.kt's where both have one (a test pins
// the names to Dart's).
//
// - createWorkFile: a new empty file in the cache's backup-work folder, the
//   folder and the file NSFileProtectionComplete and the folder kept out of
//   device backups (set here, not left to the cache's own exclusion). Dart
//   writes into that same file; every work file is deleted after, and the
//   folder is swept at each start (lib/features/me/me_actions.dart).
// - sealFile and openFile: BackupCryptoCore's, on this channel's own queue,
//   one at a time, answered once on the main thread. Only paths in the work
//   folder are taken.
// - openBackupFile: the document picker. The file is read where it is
//   (security-scoped, never copied whole by the system first): its size
//   checked first, then at most maxBytes + 1 bytes copied into the work
//   folder 64 KB at a time, stopping as soon as its first bytes aren't
//   `starts`. The answers are PiggybowActivity.kt's.
//
// The sealed file Dart shares is written outside the work folder with the
// default protection class: a share target may read it after the phone
// locks. No network, no Keychain, no names or sizes logged.

import Flutter
import UIKit
import UniformTypeIdentifiers

final class BackupChannel: NSObject, UIDocumentPickerDelegate {
  static let name = "com.burrowsoft.piggybow/backup"
  static let createWorkFile = "createWorkFile"
  static let sealFile = "sealFile"
  static let openFile = "openFile"
  static let openBackupFile = "openBackupFile"
  static let workFolderName = "backup-work"

  private let queue = DispatchQueue(label: "piggybow-backup-crypto")
  // Main thread only.
  private var busy = false
  private var pendingPick: FlutterResult?
  private var pickLimit = 0
  private var pickStarts = Data()

  static func register(with messenger: FlutterBinaryMessenger) -> BackupChannel {
    let backup = BackupChannel()
    FlutterMethodChannel(name: name, binaryMessenger: messenger)
      .setMethodCallHandler { call, result in backup.handle(call, result: result) }
    return backup
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case BackupChannel.createWorkFile:
      do {
        result(try BackupChannel.newWorkFile().path)
      } catch {
        result(FlutterError(code: "io", message: nil, details: nil))
      }
    case BackupChannel.sealFile, BackupChannel.openFile:
      crypt(call, result: result)
    case BackupChannel.openBackupFile:
      pick(call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: the work folder

  /// The app's cache (path_provider's temporary directory on iOS).
  static func cacheFolder() throws -> URL {
    guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    else { throw BackupCryptoError.io }
    return caches
  }

  /// backup-work, made if it isn't there: NSFileProtectionComplete (so a
  /// file made in it again has it too) and out of device backups.
  static func workFolder() throws -> URL {
    var folder = try cacheFolder().appendingPathComponent(workFolderName, isDirectory: true)
    let complete: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.complete]
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: complete)
    try FileManager.default.setAttributes(complete, ofItemAtPath: folder.path)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try folder.setResourceValues(values)
    return folder
  }

  /// A new empty file in the work folder, NSFileProtectionComplete.
  static func newWorkFile() throws -> URL {
    let file = try workFolder().appendingPathComponent(UUID().uuidString)
    guard
      FileManager.default.createFile(
        atPath: file.path, contents: nil,
        attributes: [.protectionKey: FileProtectionType.complete])
    else { throw BackupCryptoError.io }
    return file
  }

  /// [path] as a file in the work folder, or nil for any other.
  static func inWorkFolder(_ path: Any?) -> URL? {
    guard let path = path as? String, let folder = try? workFolder() else { return nil }
    let file = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
    let root = folder.standardizedFileURL.resolvingSymlinksInPath()
    guard file.deletingLastPathComponent().path == root.path else { return nil }
    return file
  }

  // MARK: sealing and opening

  private func crypt(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
      let password = (args["password"] as? FlutterStandardTypedData)?.data,
      let salt = (args["salt"] as? FlutterStandardTypedData)?.data,
      let nonce = (args["nonce"] as? FlutterStandardTypedData)?.data,
      let aad = (args["aad"] as? FlutterStandardTypedData)?.data,
      let iterations = (args["iterations"] as? NSNumber)?.intValue,
      let input = BackupChannel.inWorkFolder(args["inPath"]),
      let output = BackupChannel.inWorkFolder(args["outPath"])
    else {
      result(FlutterError(code: "bounds", message: nil, details: nil))
      return
    }
    guard !busy else {
      result(FlutterError(code: "busy", message: nil, details: nil))
      return
    }
    busy = true
    let sealing = call.method == BackupChannel.sealFile
    queue.async {
      var answer: FlutterError?
      do {
        if sealing {
          try BackupCryptoCore.sealFile(
            password: password, salt: salt, iterations: iterations, nonce: nonce, aad: aad,
            input: input, output: output)
        } else {
          try BackupCryptoCore.openFile(
            password: password, salt: salt, iterations: iterations, nonce: nonce, aad: aad,
            input: input, output: output)
        }
      } catch let failure as BackupCryptoError {
        answer = FlutterError(code: BackupChannel.code(failure), message: nil, details: nil)
      } catch {
        answer = FlutterError(code: "io", message: nil, details: nil)
      }
      DispatchQueue.main.async {
        self.busy = false
        result(answer)
      }
    }
  }

  /// Dart's names for each failure (lib/backup/backup_native.dart).
  static func code(_ failure: BackupCryptoError) -> String {
    switch failure {
    case .bounds: return "bounds"
    case .kdf: return "kdf"
    case .wontOpen: return "wont-open"
    case .notABackup: return "not-a-backup"
    case .io: return "io"
    }
  }

  // MARK: the document picker

  private func pick(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard pendingPick == nil else {
      result(FlutterError(code: "busy", message: "a file is already being picked", details: nil))
      return
    }
    let args = call.arguments as? [String: Any]
    pickLimit = (args?["maxBytes"] as? NSNumber)?.intValue ?? 0
    pickStarts = Data(((args?["starts"] as? String) ?? "").utf8)
    guard let top = BackupChannel.topController() else {
      result(FlutterError(code: "unavailable", message: nil, details: nil))
      return
    }
    pendingPick = result
    // Any file: a .piggybow file has no registered type. Read where it is.
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
    picker.allowsMultipleSelection = false
    picker.delegate = self
    // No swipe away: only Cancel or a pick, each answering the call once
    // (a swipe would leave it waiting, and the next pick "busy").
    picker.isModalInPresentation = true
    top.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let result = pendingPick else { return }
    pendingPick = nil
    guard let url = urls.first else {
      result(nil)
      return
    }
    let limit = pickLimit
    let starts = pickStarts
    queue.async {
      let answer = BackupChannel.readPicked(url, limit: limit, starts: starts)
      DispatchQueue.main.async { result(answer) }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    guard let result = pendingPick else { return }
    pendingPick = nil
    result(nil)
  }

  /// PiggybowActivity.kt's readPicked: the file's name and a copy of it in
  /// the work folder, unless it's larger than [limit] (by its size when it's
  /// known, and while copying either way) or doesn't begin with [starts]. A
  /// copy that stops short is deleted.
  static func readPicked(_ url: URL, limit: Int, starts: Data) -> [String: Any] {
    let name = url.lastPathComponent
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var answer: [String: Any] = ["unreadable": true]
    var coordinated: NSError?
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinated) { at in
      answer = copyPicked(at, name: name, limit: limit, starts: starts)
    }
    return answer
  }

  private static func copyPicked(_ url: URL, name: String, limit: Int, starts: Data) -> [String: Any] {
    if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > limit {
      return ["name": name, "tooLarge": true]
    }
    guard let copy = try? newWorkFile() else { return ["name": name, "unreadable": true] }
    var whole = false
    defer { if !whole { try? FileManager.default.removeItem(at: copy) } }
    do {
      let input = try FileHandle(forReadingFrom: url)
      defer { try? input.close() }
      let output = try FileHandle(forWritingTo: copy)
      defer { try? output.close() }
      var total = 0
      var head = Data()
      while true {
        guard let chunk = try input.read(upToCount: 64 * 1024), !chunk.isEmpty else { break }
        total += chunk.count
        if total > limit { return ["name": name, "tooLarge": true] }
        if head.count < starts.count {
          head.append(chunk.prefix(starts.count - head.count))
          if head.count == starts.count && head != starts {
            return ["name": name, "notBackup": true]
          }
        }
        try output.write(contentsOf: chunk)
      }
      // Shorter than how every backup starts.
      if head.count < starts.count { return ["name": name, "notBackup": true] }
      whole = true
      return ["name": name, "path": copy.path]
    } catch {
      return ["name": name, "unreadable": true]
    }
  }

  private static func topController() -> UIViewController? {
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
}
