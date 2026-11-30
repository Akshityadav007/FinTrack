package com.fintrack.app

import android.content.ComponentName
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.os.Build
import android.util.Base64
import android.util.Log
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONArray
import org.json.JSONObject

class TransactionNotificationListener : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val packageName = sbn.packageName ?: return
        if (packageName == applicationContext.packageName || packageName.startsWith("android.")) return
        rememberSource(packageName)
        if (packageName !in monitored(applicationContext)) return
        val extras = sbn.notification.extras
        val title = extras.getCharSequence("android.title")?.toString()?.trim().orEmpty()
        val text = extras.getCharSequence("android.text")?.toString()?.trim().orEmpty()
        val body = listOf(title, text).filter { it.isNotBlank() }.joinToString(" — ")
        if (body.isBlank() || isNotFinancial(body)) return
        try {
            enqueue(applicationContext, JSONObject().apply {
                put("id", "$packageName:${sbn.key}:${sbn.postTime}")
                put("packageName", packageName)
                put("text", body.take(1200))
                put("postedAt", sbn.postTime)
            })
        } catch (error: Exception) {
            Log.w("FinTrackNotice", "Could not protect a selected notification event", error)
        }
    }

    private fun isNotFinancial(text: String): Boolean {
        val lower = text.lowercase()
        return lower.contains("otp") || lower.contains("one time password") ||
            lower.contains("declined") || lower.contains("failed") || lower.contains("unsuccessful")
    }

    companion object {
        private const val PREFS = "fintrack_notification_state"
        private const val QUEUE = "encrypted_queue"
        private const val SOURCES = "seen_sources"
        private const val ALLOWLIST = "monitored_packages"
        private const val KEY_ALIAS = "fintrack.notification.queue.aes.v1"
        private const val MAX_AGE_MS = 14L * 24 * 60 * 60 * 1000
        private const val MAX_EVENTS = 100

        fun isEnabled(context: Context): Boolean {
            val component = ComponentName(context, TransactionNotificationListener::class.java)
            val names = SettingsSecureEnabled(context)
            return names.contains(component.flattenToString()) || names.contains(component.flattenToShortString())
        }

        private fun SettingsSecureEnabled(context: Context): Set<String> {
            val raw = android.provider.Settings.Secure.getString(
                context.contentResolver, "enabled_notification_listeners"
            ) ?: return emptySet()
            return raw.split(":").toSet()
        }

        fun sources(context: Context): List<Map<String, String>> = seen(context).map { packageName ->
            val label = try {
                val info = context.packageManager.getApplicationInfo(packageName, 0)
                context.packageManager.getApplicationLabel(info).toString()
            } catch (_: Exception) { packageName }
            mapOf("packageName" to packageName, "label" to label)
        }

        fun monitored(context: Context): List<String> =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getStringSet(ALLOWLIST, emptySet())?.toList()?.sorted() ?: emptyList()

        fun setMonitored(context: Context, packages: List<String>) {
            val known = seen(context).toSet()
            val selected = packages.filter { it in known && it.isNotBlank() }.toSet()
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putStringSet(ALLOWLIST, selected).apply()
        }

        fun drain(context: Context): List<Map<String, Any>> {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val now = System.currentTimeMillis()
            val encrypted = JSONArray(prefs.getString(QUEUE, "[]"))
            val retained = JSONArray()
            val events = mutableListOf<Map<String, Any>>()
            for (index in 0 until encrypted.length()) {
                val item = encrypted.optJSONObject(index) ?: continue
                if (now - item.optLong("createdAt") > MAX_AGE_MS) continue
                retained.put(item)
                try {
                    val payload = decrypt(item.getString("sealed"))
                    events.add(mapOf(
                        "id" to payload.getString("id"),
                        "packageName" to payload.getString("packageName"),
                        "text" to payload.getString("text"),
                        "postedAt" to payload.getLong("postedAt"),
                    ))
                } catch (error: Exception) {
                    Log.w("FinTrackNotice", "Discarding an unreadable queued event", error)
                }
            }
            prefs.edit().putString(QUEUE, retained.toString()).apply()
            return events
        }

        fun acknowledge(context: Context, ids: List<String>) {
            if (ids.isEmpty()) return
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val current = JSONArray(prefs.getString(QUEUE, "[]"))
            val remove = ids.toSet()
            val keep = JSONArray()
            for (index in 0 until current.length()) {
                val item = current.optJSONObject(index) ?: continue
                try {
                    val payload = decrypt(item.getString("sealed"))
                    if (payload.optString("id") !in remove) keep.put(item)
                } catch (_: Exception) { }
            }
            prefs.edit().putString(QUEUE, keep.toString()).apply()
        }

        private fun rememberSource(packageName: String) {
            val prefs = applicationContextProvider?.getSharedPreferences(PREFS, Context.MODE_PRIVATE) ?: return
            val set = prefs.getStringSet(SOURCES, emptySet()).orEmpty().toMutableSet()
            if (set.add(packageName)) prefs.edit().putStringSet(SOURCES, set).apply()
        }

        // The service installs this context before invoking the static queue methods.
        private var applicationContextProvider: Context? = null

        private fun seen(context: Context): List<String> = context
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getStringSet(SOURCES, emptySet())?.toList()?.sorted() ?: emptyList()

        private fun enqueue(context: Context, payload: JSONObject) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val current = JSONArray(prefs.getString(QUEUE, "[]"))
            val retained = JSONArray()
            val now = System.currentTimeMillis()
            for (index in 0 until current.length()) {
                val item = current.optJSONObject(index) ?: continue
                if (now - item.optLong("createdAt") <= MAX_AGE_MS) retained.put(item)
            }
            while (retained.length() >= MAX_EVENTS) retained.remove(0)
            retained.put(JSONObject().apply {
                put("createdAt", now)
                put("sealed", encrypt(payload))
            })
            prefs.edit().putString(QUEUE, retained.toString()).apply()
        }

        private fun key(): SecretKey {
            val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            (store.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
            val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            generator.init(KeyGenParameterSpec.Builder(
                KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true).build())
            return generator.generateKey()
        }

        private fun encrypt(payload: JSONObject): String {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key())
            val sealed = cipher.doFinal(payload.toString().toByteArray(StandardCharsets.UTF_8))
            return Base64.encodeToString(cipher.iv + sealed, Base64.NO_WRAP)
        }

        private fun decrypt(value: String): JSONObject {
            val bytes = Base64.decode(value, Base64.NO_WRAP)
            val iv = bytes.copyOfRange(0, 12)
            val sealed = bytes.copyOfRange(12, bytes.size)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, iv))
            return JSONObject(String(cipher.doFinal(sealed), StandardCharsets.UTF_8))
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        applicationContextProvider = applicationContext
    }
}
