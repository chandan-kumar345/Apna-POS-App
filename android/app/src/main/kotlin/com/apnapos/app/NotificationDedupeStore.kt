package com.apnapos.app

import android.content.Context
import android.content.Intent
import android.os.Bundle
import com.google.firebase.messaging.RemoteMessage

/**
 * Process-wide synchronous notification deduplicator shared across Android's
 * BroadcastReceiver, MessagingService, MainActivity UI FlutterEngine, and
 * FlutterSharedPreferences (eliminating isolate wake/SharedPreferences race conditions).
 */
internal object NotificationDedupeStore {
    private const val PREFS_NAME = "FlutterSharedPreferences"
    private const val PREF_PREFIX = "flutter.notif_dedupe_"
    private const val PREF_MSG_PREFIX = "flutter.notif_dedupe_msg_for_"
    private val nonAlnumRegex = Regex("[^a-z0-9]")

    private val recentTimestamps = LinkedHashMap<String, Long>()
    private val recentChatBodyMsgIds = LinkedHashMap<String, String>()

    private fun bodyFingerprint(raw: String, maxLen: Int): String {
        val trimmed = raw.trim().lowercase(java.util.Locale.ROOT)
        if (trimmed.isEmpty()) return ""
        val alnum = trimmed.replace(nonAlnumRegex, "")
        if (alnum.isNotEmpty()) {
            return alnum.take(maxLen)
        }
        var hash = 5381L
        for (i in 0 until trimmed.length) {
            hash = ((hash * 33L) + trimmed[i].code.toLong()) and 0xffffffffL
        }
        return "u${hash.toString(16)}"
    }

    fun hasNotificationBlock(extras: Bundle?, remoteMessage: RemoteMessage): Boolean {
        if (remoteMessage.notification != null) return true
        if (extras == null) return false
        return extras.getString("gcm.n.e") == "1" ||
            extras.getString("gcm.notification.e") == "1" ||
            extras.containsKey("gcm.n.title") ||
            extras.containsKey("gcm.n.body") ||
            extras.containsKey("gcm.notification.title") ||
            extras.containsKey("gcm.notification.body")
    }

    @Synchronized
    fun checkAndReserve(
        context: Context,
        keyWindowsMs: Map<String, Long>,
        chatBodyKeys: Set<String>,
        messageId: String,
    ): Boolean {
        if (keyWindowsMs.isEmpty()) return false
        val nowMs = System.currentTimeMillis()
        val cleanMsgId = messageId.trim().lowercase()
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

        fun shouldIgnoreChatBodyMatch(key: String, recordedMsgId: String?): Boolean {
            return chatBodyKeys.contains(key) &&
                cleanMsgId.isNotEmpty() &&
                !recordedMsgId.isNullOrEmpty() &&
                recordedMsgId != cleanMsgId
        }

        for ((key, windowMs) in keyWindowsMs) {
            val inMemLast = recentTimestamps[key]
            if (inMemLast != null && nowMs - inMemLast in 0 until windowMs) {
                if (!shouldIgnoreChatBodyMatch(key, recentChatBodyMsgIds[key])) {
                    return true
                }
            }
            val prefLast = try {
                prefs.getLong("$PREF_PREFIX$key", -1L)
            } catch (_: Exception) {
                try {
                    prefs.getInt("$PREF_PREFIX$key", -1).toLong()
                } catch (_: Exception) {
                    -1L
                }
            }
            if (prefLast > 0L && nowMs - prefLast in 0 until windowMs) {
                val priorMsgId = if (chatBodyKeys.contains(key)) {
                    prefs.getString("$PREF_MSG_PREFIX$key", null)
                } else {
                    null
                }
                if (!shouldIgnoreChatBodyMatch(key, priorMsgId)) {
                    recentTimestamps[key] = prefLast
                    if (priorMsgId != null) recentChatBodyMsgIds[key] = priorMsgId
                    return true
                }
            }
        }

        val editor = prefs.edit()
        for (key in keyWindowsMs.keys) {
            recentTimestamps[key] = nowMs
            editor.putLong("$PREF_PREFIX$key", nowMs)
            if (chatBodyKeys.contains(key)) {
                recentChatBodyMsgIds[key] = cleanMsgId
                editor.putString("$PREF_MSG_PREFIX$key", cleanMsgId)
            }
        }
        editor.apply()

        if (recentTimestamps.size > 250) {
            val expired = recentTimestamps.entries
                .filter { nowMs - it.value !in 0 until 3_600_000L }
                .map { it.key }
            expired.forEach { recentTimestamps.remove(it) }
            while (recentTimestamps.size > 250) {
                val oldest = recentTimestamps.entries.minByOrNull { it.value }?.key ?: break
                recentTimestamps.remove(oldest)
            }
            recentChatBodyMsgIds.keys.retainAll(recentTimestamps.keys)
        }
        return false
    }

    /**
     * Synchronously records dedupe keys for a background FCM push that Android OS
     * is about to display natively, so an active Socket.IO isolate drops its twin.
     */
    @Synchronized
    fun recordBackgroundOsNotification(context: Context, intent: Intent) {
        val extras = intent.extras ?: return
        val remoteMessage = RemoteMessage(extras)
        if (!hasNotificationBlock(extras, remoteMessage)) return

        val normalized = IncomingOrderAlertDispatcher.normalize(remoteMessage.data)
        if (OrderAlertPolicy.isIncoming(normalized) || OrderAlertPolicy.isHandled(normalized)) return

        val rawType = (normalized["type"] ?: "").lowercase().replace(Regex("[-_\\s]"), "")
        val entityType = (normalized["entityType"] ?: "").lowercase().replace(Regex("[-_\\s]"), "")
        val tag = (normalized["notificationTag"] ?: extras.getString("gcm.n.tag") ?: "").trim()
        val isChat = rawType.contains("whatsappmessage") ||
            rawType.contains("chatmessage") ||
            entityType == "whatsappchat" ||
            tag.lowercase().startsWith("chat_")

        val notifId = listOf(normalized["notificationId"], normalized["notifId"], normalized["notification_id"], normalized["_id"], normalized["id"])
            .firstOrNull { !it.isNullOrBlank() && it != "null" && it != "undefined" }
            ?.trim()
            ?.lowercase()
            .orEmpty()
        val domainMsgId = listOf(normalized["messageId"], normalized["msgId"])
            .firstOrNull { !it.isNullOrBlank() && it != "null" && it != "undefined" }
            ?.trim()
            ?.lowercase()
            .orEmpty()
        val wamid = listOf(normalized["wamid"], normalized["whatsappMessageId"])
            .firstOrNull { !it.isNullOrBlank() && it != "null" && it != "undefined" }
            ?.trim()
            ?.lowercase()
            .orEmpty()
        val chatId = listOf(normalized["chatId"], normalized["conversationId"])
            .firstOrNull { !it.isNullOrBlank() && it != "null" && it != "undefined" }
            ?.trim()
            ?.lowercase()
            .orEmpty()
        val entityId = listOf(normalized["entityId"], chatId, notifId)
            .firstOrNull { !it.isNullOrBlank() && it != "null" && it != "undefined" }
            ?.trim()
            ?.lowercase()
            .orEmpty()
        val chatIdentity = wamid.ifEmpty { domainMsgId }

        val title = (remoteMessage.notification?.title
            ?: extras.getString("gcm.n.title")
            ?: normalized["title"]
            ?: "").trim()
        val bodies = linkedSetOf<String>().apply {
            listOf(
                remoteMessage.notification?.body,
                extras.getString("gcm.n.body"),
                normalized["message"],
                normalized["body"],
            ).forEach { candidate ->
                val clean = candidate?.trim().orEmpty()
                if (clean.isNotEmpty()) add(clean)
            }
        }

        val nowMs = System.currentTimeMillis()
        val keys = linkedSetOf<String>()
        val chatBodyKeys = linkedSetOf<String>()

        if (notifId.isNotEmpty()) keys.add("notif_doc_$notifId")
        if (domainMsgId.isNotEmpty()) keys.add("msg_$domainMsgId")
        if (wamid.isNotEmpty()) keys.add("wamid_$wamid")
        remoteMessage.messageId?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }?.let {
            keys.add("fcm_$it")
        }

        if (!isChat) {
            if (entityId.isNotEmpty()) keys.add("entity_$entityId")
            if (tag.isNotEmpty()) keys.add("tag_${tag.lowercase()}")
        }

        val tPart = bodyFingerprint(title, 25)
        for (rawBody in bodies) {
            val bPart35 = bodyFingerprint(rawBody, 35)
            if (tPart.isNotEmpty()) {
                if (!isChat || (chatIdentity.isEmpty() && entityId.isEmpty())) {
                    keys.add("content_${tPart}_$bPart35")
                }
            }
            val bPart = bodyFingerprint(rawBody, 30)
            if (bPart.isNotEmpty()) {
                if (entityId.isNotEmpty()) {
                    val k = "body_${entityId}_$bPart"
                    keys.add(k)
                    if (isChat) chatBodyKeys.add(k)
                }
                if (tag.isNotEmpty()) {
                    val k = "body_${tag.lowercase()}_$bPart"
                    keys.add(k)
                    if (isChat) chatBodyKeys.add(k)
                }
                if (chatId.isNotEmpty()) {
                    val k = "body_${chatId}_$bPart"
                    keys.add(k)
                    if (isChat) chatBodyKeys.add(k)
                }
            }
        }

        if (keys.isEmpty()) return

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val editor = prefs.edit()
        for (key in keys) {
            recentTimestamps[key] = nowMs
            editor.putLong("$PREF_PREFIX$key", nowMs)
            if (chatBodyKeys.contains(key)) {
                recentChatBodyMsgIds[key] = chatIdentity
                editor.putString("$PREF_MSG_PREFIX$key", chatIdentity)
            }
        }
        editor.apply()
    }
}
