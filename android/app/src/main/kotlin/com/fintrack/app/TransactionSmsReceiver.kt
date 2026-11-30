package com.fintrack.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.util.Base64
import android.util.Log
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

class TransactionSmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        if (!context.getSharedPreferences("fintrack_sms_state", Context.MODE_PRIVATE).getBoolean("tracking_enabled", false)) return
        val messages = try { Telephony.Sms.Intents.getMessagesFromIntent(intent) } catch (e: Exception) {
            Log.w("FinTrackSms", "Could not parse incoming SMS broadcast", e)
            return
        }
        messages.forEach { sms ->
            val body = sms.messageBody?.trim().orEmpty()
            if (body.isBlank() || !looksFinancial(body)) return@forEach
            try {
                SmsQueue.enqueue(context, JSONObject().apply {
                    put("id", UUID.randomUUID().toString())
                    put("text", body.take(1200))
                    put("postedAt", sms.timestampMillis)
                })
            } catch (e: Exception) {
                Log.w("FinTrackSms", "Could not protect SMS transaction candidate", e)
            }
        }
    }

    private fun looksFinancial(text: String): Boolean {
        val lower = text.lowercase()
        if (listOf("otp", "one time password", "declined", "failed", "unsuccessful").any(lower::contains)) return false
        return Regex("(?:₹|rs\\.?\\s*|inr\\s*)[\\d,]+(?:\\.\\d{1,2})?", RegexOption.IGNORE_CASE).containsMatchIn(text) &&
            listOf("debited", "credited", "spent", "received", "paid", "purchase", "withdrawn").any(lower::contains)
    }
}

object SmsQueue {
    private const val PREFS = "fintrack_sms_state"
    private const val QUEUE = "encrypted_queue"
    private const val KEY_ALIAS = "fintrack.sms.queue.aes.v1"
    private const val MAX_AGE_MS = 14L * 24 * 60 * 60 * 1000
    private const val MAX_EVENTS = 100

    fun clear(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .remove(QUEUE)
            .apply()
    }

    fun enqueue(context: Context, payload: JSONObject) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val current = JSONArray(prefs.getString(QUEUE, "[]"))
        val kept = JSONArray()
        val now = System.currentTimeMillis()
        for (i in 0 until current.length()) {
            val item = current.optJSONObject(i) ?: continue
            if (now - item.optLong("createdAt") <= MAX_AGE_MS) kept.put(item)
        }
        while (kept.length() >= MAX_EVENTS) kept.remove(0)
        kept.put(JSONObject().put("createdAt", now).put("sealed", encrypt(payload)))
        prefs.edit().putString(QUEUE, kept.toString()).apply()
    }

    fun drain(context: Context): List<Map<String, Any>> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        val current = JSONArray(prefs.getString(QUEUE, "[]"))
        val retained = JSONArray()
        val result = mutableListOf<Map<String, Any>>()
        for (i in 0 until current.length()) {
            val item = current.optJSONObject(i) ?: continue
            if (now - item.optLong("createdAt") > MAX_AGE_MS) continue
            try {
                val payload = decrypt(item.getString("sealed"))
                retained.put(item)
                result.add(mapOf("id" to payload.getString("id"), "text" to payload.getString("text"), "postedAt" to payload.getLong("postedAt")))
            } catch (e: Exception) { Log.w("FinTrackSms", "Discarding unreadable encrypted candidate", e) }
        }
        prefs.edit().putString(QUEUE, retained.toString()).apply()
        return result
    }

    fun acknowledge(context: Context, ids: List<String>) {
        if (ids.isEmpty()) return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val current = JSONArray(prefs.getString(QUEUE, "[]"))
        val kept = JSONArray()
        for (i in 0 until current.length()) {
            val item = current.optJSONObject(i) ?: continue
            try { if (decrypt(item.getString("sealed")).optString("id") !in ids) kept.put(item) } catch (_: Exception) { }
        }
        prefs.edit().putString(QUEUE, kept.toString()).apply()
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true).build())
        return generator.generateKey()
    }

    private fun encrypt(payload: JSONObject): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        return Base64.encodeToString(cipher.iv + cipher.doFinal(payload.toString().toByteArray(StandardCharsets.UTF_8)), Base64.NO_WRAP)
    }

    private fun decrypt(value: String): JSONObject {
        val bytes = Base64.decode(value, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes.copyOfRange(0, 12)))
        return JSONObject(String(cipher.doFinal(bytes.copyOfRange(12, bytes.size)), StandardCharsets.UTF_8))
    }
}
