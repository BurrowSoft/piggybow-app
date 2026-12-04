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
}
