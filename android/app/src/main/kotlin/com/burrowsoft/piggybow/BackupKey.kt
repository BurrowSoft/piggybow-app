package com.burrowsoft.piggybow

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * SHA-256 (FIPS 180-4), for [Pbkdf2] only: plain Kotlin, so a round of
 * PBKDF2 is two compressions on arrays made once, not calls through the
 * platform's crypto provider (two per round, 1.2 million for a key, were
 * most of a backup's time). Pinned by NIST's vectors and the platform's
 * own SHA-256 in the unit tests (Pbkdf2Test.kt).
 */
object Sha256 {
    const val BLOCK_BYTES = 64
    const val DIGEST_BYTES = 32

    private val K = longArrayOf(
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ).let { k -> IntArray(64) { k[it].toInt() } }

    private val IV = longArrayOf(
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ).let { h -> IntArray(8) { h[it].toInt() } }

    /** A new state, at the start of a message. */
    fun initial(): IntArray = IV.copyOf()

    /**
     * One block, its 16 big-endian words in [block], into [state]. [w] is
     * the 64-word schedule, the caller's, so nothing is made here.
     */
    fun compress(state: IntArray, block: IntArray, w: IntArray) {
        for (i in 0 until 16) w[i] = block[i]
        for (i in 16 until 64) {
            val x = w[i - 15]
            val y = w[i - 2]
            val s0 = Integer.rotateRight(x, 7) xor Integer.rotateRight(x, 18) xor (x ushr 3)
            val s1 = Integer.rotateRight(y, 17) xor Integer.rotateRight(y, 19) xor (y ushr 10)
            w[i] = w[i - 16] + s0 + w[i - 7] + s1
        }
        var a = state[0]
        var b = state[1]
        var c = state[2]
        var d = state[3]
        var e = state[4]
        var f = state[5]
        var g = state[6]
        var h = state[7]
        for (i in 0 until 64) {
            val bigS1 = Integer.rotateRight(e, 6) xor Integer.rotateRight(e, 11) xor Integer.rotateRight(e, 25)
            val ch = (e and f) xor (e.inv() and g)
            val t1 = h + bigS1 + ch + K[i] + w[i]
            val bigS0 = Integer.rotateRight(a, 2) xor Integer.rotateRight(a, 13) xor Integer.rotateRight(a, 22)
            val maj = (a and b) xor (a and c) xor (b and c)
            val t2 = bigS0 + maj
            h = g
            g = f
            f = e
            e = d + t1
            d = c
            c = b
            b = a
            a = t1 + t2
        }
        state[0] += a
        state[1] += b
        state[2] += c
        state[3] += d
        state[4] += e
        state[5] += f
        state[6] += g
        state[7] += h
    }

    /** [bytes]' SHA-256. */
    fun digest(bytes: ByteArray): ByteArray = toBytes(finish(initial(), 0, bytes))

    /**
     * [state], which has taken [before] bytes already (whole blocks), given
     * [data] and the padding: the final state. The message's length goes in
     * as its bit count, the last two words of the last block.
     */
    fun finish(state: IntArray, before: Long, data: ByteArray): IntArray {
        val bits = (before + data.size) * 8
        val padded = ByteArray(((data.size + 8) / BLOCK_BYTES + 1) * BLOCK_BYTES)
        data.copyInto(padded)
        padded[data.size] = 0x80.toByte()
        for (i in 0 until 8) padded[padded.size - 1 - i] = (bits ushr (8 * i)).toByte()
        val block = IntArray(16)
        val w = IntArray(64)
        for (offset in padded.indices step BLOCK_BYTES) {
            words(padded, offset, block)
            compress(state, block, w)
        }
        padded.fill(0)
        block.fill(0)
        w.fill(0)
        return state
    }

    /** 16 big-endian words from [bytes] at [offset], into [out]. */
    fun words(bytes: ByteArray, offset: Int, out: IntArray) {
        for (i in 0 until 16) {
            val p = offset + 4 * i
            out[i] = (bytes[p].toInt() and 0xff shl 24) or
                (bytes[p + 1].toInt() and 0xff shl 16) or
                (bytes[p + 2].toInt() and 0xff shl 8) or
                (bytes[p + 3].toInt() and 0xff)
        }
    }

    /** The 8 words of [state], big-endian: a digest. */
    fun toBytes(state: IntArray): ByteArray = ByteArray(DIGEST_BYTES) { (state[it / 4] ushr (24 - 8 * (it % 4))).toByte() }
}

/**
 * PBKDF2-HMAC-SHA256 (RFC 8018, RFC 2104), one 32-byte block: backup format
 * v2's key (lib/backup/backup_flow.dart's nativePbkdf2). Bytes in, bytes
 * out: the password is the UTF-8 of its NFC text, made in Dart, never a
 * String here, so an iPhone's CommonCrypto makes the same key from the same
 * bytes. Not a password-based key spec, whose chars-to-bytes differs
 * between providers. No bounds: [Pbkdf2Bounds] is checked before this is
 * called.
 */
object Pbkdf2 {
    const val KEY_BYTES = 32

    fun hmacSha256(password: ByteArray, salt: ByteArray, iterations: Int, length: Int = KEY_BYTES): ByteArray {
        require(iterations >= 1) { "at least one round" }
        // Block 1 only (INT_BE(1) below): a version 2 key is one block.
        require(length == KEY_BYTES) { "one 32-byte block, never another length" }
        // HMAC's key: a password longer than SHA-256's block is hashed first;
        // one of 64 bytes or fewer is the key as it is, zeros after.
        val key = ByteArray(Sha256.BLOCK_BYTES)
        if (password.size > Sha256.BLOCK_BYTES) {
            val hashed = Sha256.digest(password)
            hashed.copyInto(key)
            hashed.fill(0)
        } else {
            password.copyInto(key)
        }
        // The inner and outer states after key ^ ipad and key ^ opad: made
        // once, then every HMAC below starts from a copy.
        val pad = ByteArray(Sha256.BLOCK_BYTES)
        val block = IntArray(16)
        val w = IntArray(64)
        val inner = Sha256.initial()
        val outer = Sha256.initial()
        for (i in pad.indices) pad[i] = (key[i].toInt() xor 0x36).toByte()
        Sha256.words(pad, 0, block)
        Sha256.compress(inner, block, w)
        for (i in pad.indices) pad[i] = (key[i].toInt() xor 0x5c).toByte()
        Sha256.words(pad, 0, block)
        Sha256.compress(outer, block, w)

        // U1 = HMAC(P, S || INT_BE(1)).
        val first = ByteArray(salt.size + 4)
        salt.copyInto(first)
        first[salt.size + 3] = 1
        val innerFirst = Sha256.toBytes(Sha256.finish(inner.copyOf(), Sha256.BLOCK_BYTES.toLong(), first))
        val u = Sha256.finish(outer.copyOf(), Sha256.BLOCK_BYTES.toLong(), innerFirst)
        val t = u.copyOf()

        // Ui = HMAC(P, U(i-1)); T = U1 ^ ... ^ Uc. Each HMAC's message is one
        // 32-byte digest after the 64-byte pad: one block each, its padding
        // fixed (0x80, zeros, 768 bits), its first 8 words the digest.
        block.fill(0)
        block[8] = Int.MIN_VALUE
        block[15] = (Sha256.BLOCK_BYTES + Sha256.DIGEST_BYTES) * 8
        val s = IntArray(8)
        for (round in 1 until iterations) {
            u.copyInto(block, 0, 0, 8)
            inner.copyInto(s)
            Sha256.compress(s, block, w)
            s.copyInto(block, 0, 0, 8)
            outer.copyInto(s)
            Sha256.compress(s, block, w)
            s.copyInto(u)
            for (j in 0 until 8) t[j] = t[j] xor u[j]
        }
        val out = Sha256.toBytes(t)
        // Best effort: the key and what's made from it, gone.
        for (a in listOf(key, pad, first, innerFirst)) a.fill(0)
        for (a in listOf(block, w, inner, outer, u, t, s)) a.fill(0)
        return out
    }
}

/** What a version 2 key may be made from (lib/backup/backup_file.dart's bounds). */
object Pbkdf2Bounds {
    const val MIN_ITERATIONS = 600_000
    const val MAX_ITERATIONS = 2_000_000
    const val MIN_SALT_BYTES = 16
    const val MAX_SALT_BYTES = 64
    const val MAX_PASSWORD_BYTES = 4096

    /** The request, if every bound holds; null otherwise, and no key is made. */
    fun request(password: ByteArray?, salt: ByteArray?, iterations: Any?): Pbkdf2Request? {
        // The channel sends an int as Int or Long, whichever holds it.
        val rounds = (iterations as? Number)?.toLong() ?: return null
        if (password == null || salt == null) return null
        if (password.size !in 1..MAX_PASSWORD_BYTES) return null
        if (salt.size !in MIN_SALT_BYTES..MAX_SALT_BYTES) return null
        if (rounds !in MIN_ITERATIONS.toLong()..MAX_ITERATIONS.toLong()) return null
        return Pbkdf2Request(password, salt, rounds.toInt())
    }
}

class Pbkdf2Request(val password: ByteArray, val salt: ByteArray, val iterations: Int)

/**
 * Makes version 2 keys off the main thread, one at a time, and answers on
 * it, exactly once. Its own thread and poster: the task holds no Activity.
 */
object BackupKeyMaker {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val busy = AtomicBoolean(false)

    fun make(password: ByteArray?, salt: ByteArray?, iterations: Any?, result: MethodChannel.Result) {
        val request = Pbkdf2Bounds.request(password, salt, iterations)
        if (request == null) {
            result.error("bounds", "outside the bounds of a version 2 key", null)
            return
        }
        if (!busy.compareAndSet(false, true)) {
            result.error("busy", "a key is already being made", null)
            return
        }
        worker.execute {
            var key: ByteArray? = null
            try {
                key = Pbkdf2.hmacSha256(request.password, request.salt, request.iterations)
            } catch (failure: Throwable) {
                // No key: answered below, as "kdf".
            } finally {
                request.password.fill(0)
                busy.set(false)
                val made = key
                main.post {
                    if (made != null) result.success(made) else result.error("kdf", "the key wasn't made", null)
                }
            }
        }
    }
}
