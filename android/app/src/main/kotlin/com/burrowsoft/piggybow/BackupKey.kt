package com.burrowsoft.piggybow

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * PBKDF2-HMAC-SHA256 (RFC 8018), one 32-byte block: backup format v2's key
 * (lib/backup/backup_flow.dart's nativePbkdf2). Bytes in, bytes out: the
 * password is the UTF-8 of its NFC text, made in Dart, never a String here,
 * so an iPhone's CommonCrypto makes the same key from the same bytes. Not
 * a password-based key spec, whose chars-to-bytes differs between providers. No bounds:
 * [Pbkdf2Bounds] is checked before this is called.
 */
object Pbkdf2 {
    const val KEY_BYTES = 32

    fun hmacSha256(password: ByteArray, salt: ByteArray, iterations: Int): ByteArray {
        require(iterations >= 1) { "at least one round" }
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(password, "HmacSHA256"))
        // U1 = HMAC(P, S || INT_BE(1)); Ui = HMAC(P, U(i-1)); T = U1 ^ ... ^ Uc.
        val u = ByteArray(KEY_BYTES)
        mac.update(salt)
        mac.update(byteArrayOf(0, 0, 0, 1))
        mac.doFinal(u, 0)
        val t = u.copyOf()
        for (i in 1 until iterations) {
            // One array for every round's U: no allocation per round.
            mac.update(u)
            mac.doFinal(u, 0)
            for (j in 0 until KEY_BYTES) t[j] = (t[j].toInt() xor u[j].toInt()).toByte()
        }
        // Best effort: SecretKeySpec and the Mac keep copies of their own.
        u.fill(0)
        return t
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
