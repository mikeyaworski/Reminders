package com.remindersapp.reminders

import android.util.Base64
import java.security.GeneralSecurityException
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/**
 * The encryption of reminders, with what Android has built in. Every platform
 * does the same; docs/security.md describes it. Keys and encrypted data are Base64.
 */
object Crypto {
    private const val ITERATIONS = 600_000
    private const val NONCE = 12
    private const val TAG = 16

    private fun encode(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.NO_WRAP)
    private fun decode(text: String) = Base64.decode(text, Base64.NO_WRAP)
    private fun random(size: Int) = ByteArray(size).also { SecureRandom().nextBytes(it) }

    fun derive(username: String, password: String): Map<String, String> {
        val spec = PBEKeySpec(password.toCharArray(), "reminders:$username".toByteArray(), ITERATIONS, 256)
        val master = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
        return listOf("login", "wrap").associateWith {
            val mac = Mac.getInstance("HmacSHA256")
            mac.init(SecretKeySpec(master, "HmacSHA256"))
            encode(mac.doFinal(it.toByteArray()))
        }
    }

    private fun cipher(mode: Int, key: String, nonce: ByteArray) =
        Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(mode, SecretKeySpec(decode(key), "AES"), GCMParameterSpec(TAG * 8, nonce))
        }

    private fun encrypt(key: String, bytes: ByteArray): String {
        val nonce = random(NONCE)
        return encode(nonce + cipher(Cipher.ENCRYPT_MODE, key, nonce).doFinal(bytes))
    }

    /** Null if the key is wrong or the data was changed. */
    private fun decrypt(key: String, sealed: String): ByteArray? = try {
        val all = decode(sealed)
        cipher(Cipher.DECRYPT_MODE, key, all.copyOf(NONCE)).doFinal(all, NONCE, all.size - NONCE)
    } catch (_: GeneralSecurityException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    }

    fun newKey() = encode(random(32))
    fun seal(key: String, text: String) = encrypt(key, text.toByteArray())
    fun open(key: String, sealed: String) = decrypt(key, sealed)?.decodeToString()
    fun wrap(wrapKey: String, key: String) = encrypt(wrapKey, decode(key))
    fun unwrap(wrapKey: String, wrapped: String) = decrypt(wrapKey, wrapped)?.let { encode(it) }
}
