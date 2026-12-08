package com.burrowsoft.piggybow

import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Backup format v2's key on Android (BackupKey.kt), against the vectors in
 * test/contracts/pbkdf2_vectors.json, made by a third implementation
 * (tool/pbkdf2_vectors.mjs: Node.js, OpenSSL). The Dart side reads the same
 * file (test/backup/backup_pbkdf2_test.dart).
 */
class Pbkdf2Test {
    private val fixture = File("../../test/contracts/pbkdf2_vectors.json")

    private fun bytes(hex: String) = ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }

    @Test
    fun everyVectorGivesItsKey() {
        assertTrue("the fixture is there: ${fixture.absolutePath}", fixture.isFile)
        val vectors = JSONObject(fixture.readText()).getJSONArray("vectors")
        assertTrue("at least 5 vectors, not ${vectors.length()}", vectors.length() >= 5)
        for (i in 0 until vectors.length()) {
            val v = vectors.getJSONObject(i)
            val key = Pbkdf2.hmacSha256(
                bytes(v.getString("password_nfc_utf8_hex")),
                bytes(v.getString("salt_hex")),
                v.getInt("iterations"),
            )
            assertEquals(v.getString("name"), Pbkdf2.KEY_BYTES, key.size)
            assertArrayEquals(v.getString("name"), bytes(v.getString("key_hex")), key)
        }
    }

    private val password = ByteArray(1) { 0x61 }
    private val salt = ByteArray(16)

    @Test
    fun theBoundsAreRefusedOneStepOutside() {
        for ((what, request) in listOf(
            "599,999 rounds" to Pbkdf2Bounds.request(password, salt, 599_999),
            "2,000,001 rounds" to Pbkdf2Bounds.request(password, salt, 2_000_001),
            "2,000,001 rounds as a Long" to Pbkdf2Bounds.request(password, salt, 2_000_001L),
            "a 15-byte salt" to Pbkdf2Bounds.request(password, ByteArray(15), 600_000),
            "a 65-byte salt" to Pbkdf2Bounds.request(password, ByteArray(65), 600_000),
            "an empty password" to Pbkdf2Bounds.request(ByteArray(0), salt, 600_000),
            "a 4,097-byte password" to Pbkdf2Bounds.request(ByteArray(4097), salt, 600_000),
            "no rounds" to Pbkdf2Bounds.request(password, salt, null),
            "rounds as text" to Pbkdf2Bounds.request(password, salt, "600000"),
            "no salt" to Pbkdf2Bounds.request(password, null, 600_000),
            "no password" to Pbkdf2Bounds.request(null, salt, 600_000),
        )) {
            assertNull(what, request)
        }
    }

    @Test
    fun theBoundsThemselvesAreTaken() {
        for ((what, request) in listOf(
            "600,000 rounds" to Pbkdf2Bounds.request(password, salt, 600_000),
            "2,000,000 rounds" to Pbkdf2Bounds.request(password, salt, 2_000_000),
            "2,000,000 rounds as a Long" to Pbkdf2Bounds.request(password, salt, 2_000_000L),
            "a 16-byte salt" to Pbkdf2Bounds.request(password, ByteArray(16), 600_000),
            "a 64-byte salt" to Pbkdf2Bounds.request(password, ByteArray(64), 600_000),
            "a 1-byte password" to Pbkdf2Bounds.request(ByteArray(1), salt, 600_000),
            "a 4,096-byte password" to Pbkdf2Bounds.request(ByteArray(4096), salt, 600_000),
        )) {
            assertNotNull(what, request)
        }
        assertEquals(2_000_000, Pbkdf2Bounds.request(password, salt, 2_000_000L)!!.iterations)
    }

    private fun hex(b: ByteArray) = b.joinToString("") { "%02x".format(it.toInt() and 0xff) }

    // NIST's SHA-256 examples (FIPS 180-2 App. B, and the long message).
    @Test
    fun sha256GivesNistsDigests() {
        for ((message, digest) in listOf(
            "" to "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            "abc" to "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq" to
                "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
            "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu" to
                "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1",
            "a".repeat(1_000_000) to "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0",
        )) {
            assertEquals("${message.length} bytes", digest, hex(Sha256.digest(message.toByteArray(Charsets.US_ASCII))))
        }
    }

    // A second oracle, in this test only: the platform's own SHA-256, at every
    // length across the padding's edges (55, 56, 64 bytes...).
    @Test
    fun sha256AgreesWithThePlatformAtEveryLengthTo300() {
        for (n in 0..300) {
            val message = ByteArray(n) { ((it * 31 + n) and 0xff).toByte() }
            val platform = java.security.MessageDigest.getInstance("SHA-256").digest(message)
            assertArrayEquals("$n bytes", platform, Sha256.digest(message))
        }
    }

    // The way this key was made before (the platform's HMAC, round by round),
    // here only as a reference: the same key for every seeded case.
    private fun macReference(password: ByteArray, salt: ByteArray, iterations: Int): ByteArray {
        val mac = javax.crypto.Mac.getInstance("HmacSHA256")
        mac.init(javax.crypto.spec.SecretKeySpec(password, "HmacSHA256"))
        mac.update(salt)
        mac.update(byteArrayOf(0, 0, 0, 1))
        val u = mac.doFinal()
        val t = u.copyOf()
        for (i in 1 until iterations) {
            mac.update(u)
            mac.doFinal(u, 0)
            for (j in t.indices) t[j] = (t[j].toInt() xor u[j].toInt()).toByte()
        }
        return t
    }

    @Test
    fun pbkdf2AgreesWithThePlatformsHmacOn50SeededCases() {
        val random = java.util.Random(20261207)
        for (case in 0 until 50) {
            val password = ByteArray(1 + random.nextInt(200)).also(random::nextBytes)
            val salt = ByteArray(16 + random.nextInt(49)).also(random::nextBytes)
            val iterations = 1 + random.nextInt(50)
            assertArrayEquals(
                "case $case: ${password.size}-byte password, ${salt.size}-byte salt, $iterations rounds",
                macReference(password, salt, iterations),
                Pbkdf2.hmacSha256(password, salt, iterations),
            )
        }
    }

    @Test
    fun onlyOne32ByteBlockIsMade() {
        for (length in listOf(0, 16, 31, 33, 64)) {
            val refused = runCatching { Pbkdf2.hmacSha256(password, salt, 1, length) }.exceptionOrNull()
            assertTrue("$length bytes", refused is IllegalArgumentException)
        }
        assertEquals(32, Pbkdf2.hmacSha256(password, salt, 1, 32).size)
    }
}
