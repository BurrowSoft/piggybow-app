// Feature 40, the backup file's cryptography on iPhone: the phone's own,
// never Dart's. PBKDF2-HMAC-SHA256 (CommonCrypto) makes the AES-256-GCM key
// (CryptoKit) from the password's bytes, which Dart made once (the UTF-8 of
// its NFC text): taken as they are, never turned into a String or normalized
// again. Bytes, paths and numbers in; it never reads or writes JSON (the
// format is Dart's, lib/backup/backup_format.dart).
//
// Pure: no Flutter, so CI compiles this file on its own and checks it
// against the same vectors as Dart and Kotlin (test/contracts/).
//
// Files are read whole with a plain read, never mapped: a mapped file under
// NSFileProtectionComplete can fault fatally once the phone locks, where a
// read fails cleanly. Clearing the key's bytes is a best effort: CryptoKit
// keeps its own copy.

import CommonCrypto
import CryptoKit
import Foundation

enum BackupCryptoError: Error, Equatable {
  /// Outside version 2's bounds: rounds, salt, nonce or password.
  case bounds
  /// CommonCrypto didn't make the key.
  case kdf
  /// The key doesn't open it, or it was changed: one error for both.
  case wontOpen
  /// A payload shorter than its tag.
  case notABackup
  /// A file couldn't be read or written.
  case io
}

enum BackupCryptoCore {
  // Version 2's bounds, the same as Dart's (backup_format.dart) and Kotlin's
  // (BackupKey.kt); a test pins all three.
  static let minIterations = 600_000
  static let maxIterations = 2_000_000
  static let minSaltBytes = 16
  static let maxSaltBytes = 64
  static let maxPasswordBytes = 4096
  static let nonceBytes = 12
  static let tagBytes = 16
  static let keyBytes = 32

  /// Whether a key may be made from these: checked again here, after Dart.
  static func check(password: Data, salt: Data, iterations: Int, nonce: Data) throws {
    guard !password.isEmpty, password.count <= maxPasswordBytes,
      (minSaltBytes...maxSaltBytes).contains(salt.count),
      (minIterations...maxIterations).contains(iterations),
      nonce.count == nonceBytes
    else { throw BackupCryptoError.bounds }
  }

  /// PBKDF2-HMAC-SHA256 of [password] and [salt], [rounds] rounds, 32 bytes:
  /// the password's byte count from the Data itself. No bounds here (the
  /// vectors reach below them); any status but success throws, so a key
  /// CommonCrypto didn't make is never used.
  static func pbkdf2(password: Data, salt: Data, rounds: Int) throws -> SymmetricKey {
    guard rounds >= 1, rounds <= Int(UInt32.max) else { throw BackupCryptoError.bounds }
    var key = [UInt8](repeating: 0, count: keyBytes)
    defer {
      for i in key.indices { key[i] = 0 }
    }
    let status = password.withUnsafeBytes { (pw: UnsafeRawBufferPointer) -> Int32 in
      salt.withUnsafeBytes { (s: UnsafeRawBufferPointer) -> Int32 in
        CCKeyDerivationPBKDF(
          CCPBKDFAlgorithm(kCCPBKDF2),
          pw.baseAddress?.assumingMemoryBound(to: CChar.self), pw.count,
          s.baseAddress?.assumingMemoryBound(to: UInt8.self), s.count,
          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
          UInt32(rounds),
          &key, keyBytes)
      }
    }
    guard status == Int32(kCCSuccess) else { throw BackupCryptoError.kdf }
    return SymmetricKey(data: key)
  }

  /// [plain] sealed with [key]: the ciphertext, then the 16-byte tag.
  static func seal(_ plain: Data, key: SymmetricKey, nonce: Data, aad: Data) throws -> (
    ciphertext: Data, tag: Data
  ) {
    let box = try AES.GCM.seal(
      plain, using: key, nonce: AES.GCM.Nonce(data: nonce), authenticating: aad)
    return (box.ciphertext, box.tag)
  }

  /// [sealed] (the ciphertext, then the tag) opened with [key]: wontOpen
  /// when it doesn't, notABackup when it's shorter than the tag.
  static func open(_ sealed: Data, key: SymmetricKey, nonce: Data, aad: Data) throws -> Data {
    guard sealed.count >= tagBytes else { throw BackupCryptoError.notABackup }
    do {
      let box = try AES.GCM.SealedBox(
        nonce: AES.GCM.Nonce(data: nonce),
        ciphertext: sealed.prefix(sealed.count - tagBytes),
        tag: sealed.suffix(tagBytes))
      return try AES.GCM.open(box, using: key, authenticating: aad)
    } catch {
      throw BackupCryptoError.wontOpen
    }
  }

  /// The file at [input] (gzip of the backup's JSON) sealed into the file at
  /// [output], which already exists (made with its protection class) and is
  /// emptied and written, never made again.
  static func sealFile(
    password: Data, salt: Data, iterations: Int, nonce: Data, aad: Data,
    input: URL, output: URL
  ) throws {
    try check(password: password, salt: salt, iterations: iterations, nonce: nonce)
    let key = try pbkdf2(password: password, salt: salt, rounds: iterations)
    let plain = try read(input)
    let (ciphertext, tag) = try seal(plain, key: key, nonce: nonce, aad: aad)
    try write([ciphertext, tag], to: output)
  }

  /// The file at [input] (a backup's payload: the ciphertext, then the tag)
  /// opened into the file at [output] (as [sealFile] writes one).
  static func openFile(
    password: Data, salt: Data, iterations: Int, nonce: Data, aad: Data,
    input: URL, output: URL
  ) throws {
    try check(password: password, salt: salt, iterations: iterations, nonce: nonce)
    let sealed = try read(input)
    guard sealed.count >= tagBytes else { throw BackupCryptoError.notABackup }
    let key = try pbkdf2(password: password, salt: salt, rounds: iterations)
    let plain = try open(sealed, key: key, nonce: nonce, aad: aad)
    try write([plain], to: output)
  }

  /// The whole file, read into memory (not mapped).
  static func read(_ url: URL) throws -> Data {
    do {
      let handle = try FileHandle(forReadingFrom: url)
      defer { try? handle.close() }
      return try handle.readToEnd() ?? Data()
    } catch {
      throw BackupCryptoError.io
    }
  }

  /// [parts], one after another, into the file at [url], which must exist:
  /// emptied first, the same file kept.
  static func write(_ parts: [Data], to url: URL) throws {
    do {
      let handle = try FileHandle(forWritingTo: url)
      defer { try? handle.close() }
      try handle.truncate(atOffset: 0)
      for part in parts {
        try handle.write(contentsOf: part)
      }
      try handle.synchronize()
    } catch {
      throw BackupCryptoError.io
    }
  }
}
