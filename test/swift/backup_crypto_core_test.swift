// BackupCryptoCore.swift (ios/Runner) checked on its own, on the macOS CI
// runner, against the same files as Dart and Kotlin:
// - test/contracts/pbkdf2_vectors.json: every PBKDF2-HMAC-SHA256 vector
//   (Node.js/OpenSSL's; two are RFC 7914's), 2,000,000 rounds included;
// - test/contracts/aes_gcm_vectors.json: the GCM specification's published
//   AES-256 cases and Node's, sealed and opened, a changed tag refused;
// - test/fixtures/backup/v2.piggybow: a version 2 file Dart sealed
//   (backup_native_test.dart pins it), opened here from its password.
// Plus the bounds, one step outside and the bounds themselves, and a file
// sealed and opened through sealFile and openFile.
//
// Test-only (it reads JSON; the app's Swift never does). Compiled with the
// app's file in place, never a copy:
//   swiftc -parse-as-library ios/Runner/BackupCryptoCore.swift \
//     test/swift/backup_crypto_core_test.swift -o <out> && <out>
// run from the repository's root. Exits 1 on the first failure.

import CryptoKit
import Foundation

@main
struct BackupCryptoCoreTest {
  static var checks = 0

  static func main() {
    do {
      try pbkdf2Vectors()
      try gcmVectors()
      try boundsChecks()
      try fixture()
      try fileRoundTrip()
      print("BackupCryptoCore: \(checks) checks passed")
    } catch {
      print("FAILED: \(error)")
      exit(1)
    }
  }

  struct Failure: Error, CustomStringConvertible {
    let description: String
  }

  static func expect(_ ok: Bool, _ what: String) throws {
    guard ok else { throw Failure(description: what) }
    checks += 1
  }

  static func hex(_ s: String) -> Data {
    var out = Data()
    var i = s.startIndex
    while i < s.endIndex {
      let j = s.index(i, offsetBy: 2)
      out.append(UInt8(s[i..<j], radix: 16)!)
      i = j
    }
    return out
  }

  static func bytes(_ key: SymmetricKey) -> Data {
    key.withUnsafeBytes { Data($0) }
  }

  static func vectors(_ path: String) throws -> [[String: Any]] {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    return json["vectors"] as! [[String: Any]]
  }

  static func pbkdf2Vectors() throws {
    let all = try vectors("test/contracts/pbkdf2_vectors.json")
    try expect(all.count >= 5, "at least five PBKDF2 vectors")
    for v in all {
      let name = v["name"] as! String
      let key = try BackupCryptoCore.pbkdf2(
        password: hex(v["password_nfc_utf8_hex"] as! String),
        salt: hex(v["salt_hex"] as! String),
        rounds: v["iterations"] as! Int)
      try expect(bytes(key) == hex(v["key_hex"] as! String), "PBKDF2: \(name)")
    }
  }

  static func gcmVectors() throws {
    let all = try vectors("test/contracts/aes_gcm_vectors.json")
    try expect(
      all.filter { ($0["name"] as! String).contains("(published)") }.count >= 4,
      "the GCM specification's published cases")
    for v in all {
      let name = v["name"] as! String
      let key = SymmetricKey(data: hex(v["key_hex"] as! String))
      let nonce = hex(v["nonce_hex"] as! String)
      let aad = hex(v["aad_hex"] as! String)
      let plain = hex(v["plaintext_hex"] as! String)
      let sealed = try BackupCryptoCore.seal(plain, key: key, nonce: nonce, aad: aad)
      try expect(sealed.ciphertext == hex(v["ciphertext_hex"] as! String), "GCM ciphertext: \(name)")
      try expect(sealed.tag == hex(v["tag_hex"] as! String), "GCM tag: \(name)")
      let box = sealed.ciphertext + sealed.tag
      try expect(
        try BackupCryptoCore.open(box, key: key, nonce: nonce, aad: aad) == plain, "GCM opens: \(name)")
      var changed = box
      changed[changed.count - 1] ^= 1
      do {
        _ = try BackupCryptoCore.open(changed, key: key, nonce: nonce, aad: aad)
        try expect(false, "a changed tag opened: \(name)")
      } catch BackupCryptoError.wontOpen {
        checks += 1
      }
    }
    do {
      _ = try BackupCryptoCore.open(Data(count: 15), key: SymmetricKey(size: .bits256), nonce: Data(count: 12), aad: Data())
      try expect(false, "a payload shorter than its tag")
    } catch BackupCryptoError.notABackup {
      checks += 1
    }
  }

  static func boundsChecks() throws {
    let pw = Data([0x61])
    let salt = Data(count: 16)
    let nonce = Data(count: 12)
    func refused(_ what: String, _ p: Data, _ s: Data, _ c: Int, _ n: Data) throws {
      do {
        try BackupCryptoCore.check(password: p, salt: s, iterations: c, nonce: n)
        try expect(false, "taken: \(what)")
      } catch BackupCryptoError.bounds {
        checks += 1
      }
    }
    try refused("599,999 rounds", pw, salt, 599_999, nonce)
    try refused("2,000,001 rounds", pw, salt, 2_000_001, nonce)
    try refused("a 15-byte salt", pw, Data(count: 15), 600_000, nonce)
    try refused("a 65-byte salt", pw, Data(count: 65), 600_000, nonce)
    try refused("an empty password", Data(), salt, 600_000, nonce)
    try refused("a 4,097-byte password", Data(count: 4097), salt, 600_000, nonce)
    try refused("an 11-byte nonce", pw, salt, 600_000, Data(count: 11))
    for (p, s, c) in [
      (pw, salt, 600_000), (pw, salt, 2_000_000), (pw, Data(count: 64), 600_000),
      (Data(count: 4096), salt, 600_000),
    ] {
      try BackupCryptoCore.check(password: p, salt: s, iterations: c, nonce: nonce)
      checks += 1
    }
  }

  /// The version 2 file Dart sealed, from the vector whose rounds version 2
  /// writes: its password, its salt, Dart's nonce; the header as written is
  /// the associated data.
  static func fixture() throws {
    let text = try String(contentsOfFile: "test/fixtures/backup/v2.piggybow", encoding: .utf8)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let marker = ",\"payload\":\""
    guard let at = text.range(of: marker) else { throw Failure(description: "the fixture's layout") }
    let aad = Data((String(text[..<at.lowerBound]) + "}").utf8)
    let file = try JSONSerialization.jsonObject(with: Data(text.utf8)) as! [String: Any]
    let kdf = file["kdf"] as! [String: Any]
    let cipher = file["cipher"] as! [String: Any]
    let salt = Data(base64Encoded: kdf["salt"] as! String)!
    let nonce = Data(base64Encoded: cipher["nonce"] as! String)!
    let rounds = kdf["iterations"] as! Int
    try expect(file["version"] as? Int == 2 && rounds == 600_000, "the fixture is version 2 at 600,000")
    let payload = Data(base64Encoded: file["payload"] as! String)!
    let password = Data("correct horse battery staple".utf8)
    let key = try BackupCryptoCore.pbkdf2(password: password, salt: salt, rounds: rounds)
    let plain = try BackupCryptoCore.open(payload, key: key, nonce: nonce, aad: aad)
    try expect(plain.count > 2 && plain[0] == 0x1f && plain[1] == 0x8b, "the fixture opens to gzip")
    let wrong = try BackupCryptoCore.pbkdf2(password: Data("correct horse battery stapl".utf8), salt: salt, rounds: rounds)
    do {
      _ = try BackupCryptoCore.open(payload, key: wrong, nonce: nonce, aad: aad)
      try expect(false, "the fixture opened with another password")
    } catch BackupCryptoError.wontOpen {
      checks += 1
    }
  }

  static func fileRoundTrip() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let plain = folder.appendingPathComponent("plain")
    let box = folder.appendingPathComponent("box")
    let back = folder.appendingPathComponent("back")
    let content = Data((0..<100_000).map { UInt8($0 % 251) })
    try content.write(to: plain)
    for f in [box, back] {
      FileManager.default.createFile(atPath: f.path, contents: Data("left over".utf8))
    }
    let password = Data("correct horse battery staple".utf8)
    let salt = Data(count: 16)
    let nonce = Data(count: 12)
    let aad = Data("{\"header\":1}".utf8)
    try BackupCryptoCore.sealFile(
      password: password, salt: salt, iterations: 600_000, nonce: nonce, aad: aad,
      input: plain, output: box)
    try expect(try Data(contentsOf: box).count == content.count + 16, "sealFile: the ciphertext and the tag")
    try BackupCryptoCore.openFile(
      password: password, salt: salt, iterations: 600_000, nonce: nonce, aad: aad,
      input: box, output: back)
    try expect(try Data(contentsOf: back) == content, "openFile gives back what sealFile sealed")
    do {
      try BackupCryptoCore.openFile(
        password: password, salt: salt, iterations: 600_000, nonce: nonce, aad: Data("{}".utf8),
        input: box, output: back)
      try expect(false, "another header opened it")
    } catch BackupCryptoError.wontOpen {
      checks += 1
    }
  }
}
