package com.wenkbaby.deepseek_harness_r.notify

import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationChannelGroup
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import com.wenkbaby.deepseek_harness_r.MainActivity
import com.wenkbaby.deepseek_harness_r.R
import java.security.SecureRandom

/**
 * 对话系统通知：一轮结束 / 审批 / 提问。照抄 dsh-go ChatNotifier.kt，去掉
 * 宠物静音（ResultSilence）、主题色（ThemeAccent）、l10n（AppStrings）依赖。
 *
 * Flutter 决定「是否通知」（设置/前后台/正在看的会话），这里只管通道、分组、
 * 锁屏脱敏、点击跳转。身份：一个会话一组，tag=`dshr-chat|<group>`，id 由 key
 * 派生（turn / eventId），新一轮覆盖旧轮、重投递原地更新；≥2 条时静默摘要。
 */
class ChatNotifier(private val app: Context) {

    /** 一条通知，由 Flutter 描述。 */
    data class Post(
        val group: String,
        val key: String,
        /** 审批 / 提问走高优先级 heads-up 通道。 */
        val attention: Boolean,
        val title: String,
        val text: String,
        /** 锁屏文案：不含会话标题、不含正文。 */
        val publicText: String,
        val sessionId: String,
        /** 主机标识（HostProfile.id），点击回跳用。 */
        val host: String,
        val kind: String,
        val eventId: String?,
        val canApprove: Boolean = false,
        val fullText: String? = null,
    )

    private val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private val keyguard = app.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager

    /** 通知能否显示（分通道）。先创建通道。 */
    fun status(): Map<String, Any> {
        ensureChannels()
        val groupBlocked = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
            nm.getNotificationChannelGroup(GROUP_ID)?.isBlocked == true
        fun open(id: String) = !groupBlocked &&
            (nm.getNotificationChannel(id)?.importance ?: NotificationManager.IMPORTANCE_DEFAULT) !=
            NotificationManager.IMPORTANCE_NONE
        return mapOf(
            "enabled" to nm.areNotificationsEnabled(),
            "done" to open(CHANNEL_DONE),
            "attention" to open(CHANNEL_ATTENTION),
        )
    }

    fun show(post: Post) = show(post, System.currentTimeMillis())

    private fun show(post: Post, postedAt: Long) {
        ensureChannels()
        val tag = tagOf(post.group)
        val id = idOf(post.key)
        val channel = if (post.attention) CHANNEL_ATTENTION else CHANNEL_DONE
        val locked = keyguard.isKeyguardLocked
        val public = Notification.Builder(app, channel)
            .setSmallIcon(R.drawable.ic_stat_chat)
            .setColor(ACCENT)
            .setContentTitle(NotifyText.APP_NAME)
            .setContentText(post.publicText)
            .build()
        val (title, text) = if (locked) NotifyText.APP_NAME to post.publicText else post.title to post.text
        val builder = Notification.Builder(app, channel)
            .setSmallIcon(R.drawable.ic_stat_chat)
            .setColor(ACCENT)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(if (locked) text else post.fullText ?: text))
            .setWhen(postedAt)
            .setShowWhen(true)
            .setAutoCancel(true)
            // 更新（重投递、解锁 reveal）不重复响铃。
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(public)
            .setGroup(tag)
            .setContentIntent(openIntent(post, tag, id))
        if (post.attention) builder.setCategory(Notification.CATEGORY_REMINDER)
        // 审批按钮，顺序与审批卡片一致；锁屏上不给按钮。
        if (post.canApprove) actions[tag to id] = ActionEntry(post, postedAt) else actions.remove(tag to id)
        if (post.canApprove && !locked) {
            for ((label, decision) in listOf(NotifyText.DECLINE to "rejected", NotifyText.ALLOW_ONCE to "allowed-once")) {
                val action = Notification.Action.Builder(null, label, actionIntent(post, decision))
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) action.setAuthenticationRequired(true)
                builder.addAction(action.build())
            }
        }
        nm.notify(tag, id, builder.build())
        synchronized(deferred) {
            if (locked) deferred[tag to id] = post to postedAt else deferred.remove(tag to id)
        }
        if (locked) watchUnlock()
        summaries[tag] = (if (locked) NotifyText.APP_NAME else post.title) to channel
        updateSummary(tag, children(tag, exclude = id) + 1)
    }

    fun cancel(group: String, key: String) {
        val tag = tagOf(group)
        val id = idOf(key)
        if (actions[tag to id]?.decision != null) return // 按钮自己答的：结果通知已替换它
        actions.remove(tag to id)
        nm.cancel(tag, id)
        synchronized(deferred) { deferred.remove(tag to id) }
        updateSummary(tag, children(tag, exclude = id))
    }

    fun cancelGroup(group: String) {
        val tag = tagOf(group)
        for (n in nm.activeNotifications) if (n.tag == tag) nm.cancel(tag, n.id)
        actions.keys.removeAll { it.first == tag }
        nm.cancel(tag, SUMMARY_ID)
        summaries.remove(tag)
        synchronized(deferred) { deferred.keys.removeAll { it.first == tag } }
    }

    /** 解锁后给锁屏期间发的通知恢复真实内容（静默）。 */
    private fun reveal() {
        val pending = synchronized(deferred) { deferred.values.toList().also { deferred.clear() } }
        if (pending.isEmpty()) return
        val active = nm.activeNotifications.map { it.tag to it.id }.toSet()
        for ((post, postedAt) in pending) {
            if ((tagOf(post.group) to idOf(post.key)) in active) show(post, postedAt)
        }
    }

    private fun watchUnlock() {
        if (unlockReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) =
                ChatNotifier(context.applicationContext).reveal()
        }
        unlockReceiver = receiver
        val filter = IntentFilter(Intent.ACTION_USER_PRESENT)
        if (Build.VERSION.SDK_INT >= 33) {
            // USER_PRESENT 是 protected broadcast，只有系统能发，导出安全。
            app.applicationContext.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
        } else {
            app.applicationContext.registerReceiver(receiver, filter)
        }
    }

    fun cancelAll() {
        for (n in nm.activeNotifications) if (n.tag?.startsWith(TAG_PREFIX) == true) nm.cancel(n.tag, n.id)
        summaries.clear()
        actions.clear()
        synchronized(deferred) { deferred.clear() }
    }

    /** 系统通知设置页（或没有该页的 ROM 上的应用详情页）。 */
    fun settingsIntent(channel: String?): Intent {
        val id = when (channel) {
            "done" -> CHANNEL_DONE
            "attention" -> CHANNEL_ATTENTION
            else -> null
        }
        val intent = if (id != null && nm.areNotificationsEnabled()) {
            ensureChannels()
            Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_CHANNEL_ID, id)
        } else {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
        }
        return intent.putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName)
    }

    fun detailsIntent(): Intent =
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", app.packageName, null))

    /**
     * 若 [intent] 来自我们的通知，返回点击载荷并把它从 intent 清掉（旋转重挂不重复路由）。
     */
    fun takeTap(intent: Intent?): Map<String, Any?>? {
        if (intent?.action != ACTION_OPEN) return null
        val ok = intent.getStringExtra(EXTRA_TOKEN) == token()
        val tap = mapOf(
            "sessionId" to intent.getStringExtra(EXTRA_SESSION),
            "host" to intent.getStringExtra(EXTRA_HOST),
            "kind" to intent.getStringExtra(EXTRA_KIND),
            "eventId" to intent.getStringExtra(EXTRA_EVENT),
        )
        intent.action = null
        intent.replaceExtras(Bundle())
        return if (ok && !(tap["sessionId"] as String?).isNullOrEmpty()) tap else null
    }

    fun ensureChannels() {
        if (nm.getNotificationChannel(CHANNEL_DONE) != null && nm.getNotificationChannel(CHANNEL_ATTENTION) != null) return
        // 通道重要度创建后不可提升：旧的 IMPORTANCE_DEFAULT 通道删掉，heads-up 用新 id。
        nm.deleteNotificationChannel(LEGACY_CHANNEL_DONE)
        nm.createNotificationChannelGroup(NotificationChannelGroup(GROUP_ID, NotifyText.GROUP_CHATS))
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_DONE, NotifyText.CHANNEL_DONE, NotificationManager.IMPORTANCE_HIGH).apply {
                description = NotifyText.CHANNEL_DONE_DESC
                group = GROUP_ID
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            },
        )
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_ATTENTION, NotifyText.CHANNEL_ATTENTION, NotificationManager.IMPORTANCE_HIGH).apply {
                description = NotifyText.CHANNEL_ATTENTION_DESC
                group = GROUP_ID
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            },
        )
    }

    private fun children(tag: String, exclude: Int): Int =
        nm.activeNotifications.count { it.tag == tag && it.id != SUMMARY_ID && it.id != exclude }

    /** 刷新 / 移除分组摘要。 */
    private fun updateSummary(tag: String, count: Int) {
        val (title, channel) = summaries[tag] ?: (null to CHANNEL_DONE)
        if (count < 2 || title == null) {
            nm.cancel(tag, SUMMARY_ID)
            if (count == 0) summaries.remove(tag)
            return
        }
        val public = Notification.Builder(app, channel)
            .setSmallIcon(R.drawable.ic_stat_chat)
            .setColor(ACCENT)
            .setContentTitle(NotifyText.APP_NAME)
            .setContentText(NotifyText.reminderCount(count))
            .build()
        val summary = Notification.Builder(app, channel)
            .setSmallIcon(R.drawable.ic_stat_chat)
            .setColor(ACCENT)
            .setContentTitle(title)
            .setContentText(NotifyText.reminderCountSummary(count))
            .setGroup(tag)
            .setGroupSummary(true)
            .setGroupAlertBehavior(Notification.GROUP_ALERT_CHILDREN)
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(public)
            .build()
        nm.notify(tag, SUMMARY_ID, summary)
    }

    private fun openIntent(post: Post, tag: String, id: Int): PendingIntent =
        sessionIntent(post.sessionId, post.host, post.kind, post.eventId, 31 * tag.hashCode() + id)

    /** 点击打开会话的 PendingIntent（extras 不参与去重，必须每条独立 requestCode）。 */
    fun sessionIntent(
        sessionId: String,
        host: String,
        kind: String,
        eventId: String?,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(app, MainActivity::class.java)
            .setAction(ACTION_OPEN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(EXTRA_TOKEN, token())
            .putExtra(EXTRA_SESSION, sessionId)
            .putExtra(EXTRA_HOST, host)
            .putExtra(EXTRA_KIND, kind)
            .putExtra(EXTRA_EVENT, eventId)
        return PendingIntent.getActivity(
            app,
            requestCode,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    private fun actionIntent(post: Post, decision: String): PendingIntent {
        val intent = Intent(app, NotifyActionReceiver::class.java)
            // 唯一性靠 URI，不靠 requestCode/extras。
            .setData(
                Uri.Builder().scheme("dsh-notify").authority("action")
                    .appendPath(post.group).appendPath(post.key).appendPath(decision).build(),
            )
            .putExtra("group", post.group)
            .putExtra("key", post.key)
            .putExtra("decision", decision)
        return PendingIntent.getBroadcast(
            app,
            0,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    /** 审批按钮被点：交给 Flutter 应答，Flutter 用 finishAction 回报。 */
    fun receiveAction(intent: Intent) {
        val group = intent.getStringExtra("group") ?: return
        val key = intent.getStringExtra("key") ?: return
        val decision = intent.getStringExtra("decision") ?: return
        val identity = tagOf(group) to idOf(key)
        val entry = actions[identity] ?: return actionStatus(identity, null, NotifyText.ACTION_FAILED)
        if (entry.decision != null) return
        if (keyguard.isKeyguardLocked) {
            show(entry.post, entry.postedAt) // 锁屏时先重发无按钮版
            return
        }
        entry.decision = decision
        actionStatus(identity, entry.post, NotifyText.ACTION_PROCESSING)
        val sent = NotifyPlugin.dispatchAction(
            mapOf(
                "host" to entry.post.host,
                "group" to group,
                "key" to key,
                "eventId" to entry.post.eventId,
                "decision" to decision,
            ),
        )
        if (!sent) return finishAction(group, key, "failed")
        Handler(Looper.getMainLooper()).postDelayed(
            { if (actions[identity] === entry) finishAction(group, key, "failed") },
            20_000,
        )
    }

    /** Flutter 对按钮的回报：handled / gone / failed。 */
    fun finishAction(group: String, key: String, result: String) {
        val identity = tagOf(group) to idOf(key)
        val entry = actions[identity]?.takeIf { it.decision != null } ?: return
        actions.remove(identity)
        val text = when (result) {
            "handled" -> if (entry.decision == "allowed-once") NotifyText.ACTION_ALLOWED else NotifyText.ACTION_DECLINED
            "gone" -> NotifyText.ACTION_EXPIRED
            else -> NotifyText.ACTION_FAILED
        }
        actionStatus(identity, entry.post, text, expire = result == "handled")
    }

    /** 把审批通知替换成一条简短、静默的状态通知。 */
    private fun actionStatus(
        identity: Pair<String, Int>,
        post: Post?,
        text: String,
        expire: Boolean = false,
    ) {
        ensureChannels()
        val builder = Notification.Builder(app, CHANNEL_ATTENTION)
            .setSmallIcon(R.drawable.ic_stat_chat)
            .setColor(ACCENT)
            .setContentTitle(post?.title ?: NotifyText.APP_NAME)
            .setContentText(text)
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setGroup(identity.first)
        if (post != null) builder.setContentIntent(openIntent(post, identity.first, identity.second))
        if (expire) builder.setTimeoutAfter(1_000)
        nm.notify(identity.first, identity.second, builder.build())
    }

    /** 每安装一个随机 token，证明 intent 来自我们自己的 PendingIntent。 */
    private fun token(): String = synchronized(tokenLock) {
        val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        prefs.getString(PREF_TOKEN, null)?.let { return@synchronized it }
        val bytes = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val fresh = bytes.joinToString("") { "%02x".format(it) }
        prefs.edit().putString(PREF_TOKEN, fresh).apply()
        fresh
    }

    companion object {
        const val CHANNEL_DONE = "dshr-chat-done-2"
        private const val LEGACY_CHANNEL_DONE = "dshr-chat-done"
        const val CHANNEL_ATTENTION = "dshr-chat-attention"
        private const val GROUP_ID = "dshr-chat"
        private const val TAG_PREFIX = "dshr-chat|"
        private const val SUMMARY_ID = 0
        private const val ACCENT = 0xFF4B67B4.toInt()

        private class ActionEntry(val post: Post, val postedAt: Long) {
            var decision: String? = null
        }

        /** 本进程的审批通知，按 (tag,id)。仅主线程访问。 */
        private val actions = HashMap<Pair<String, Int>, ActionEntry>()

        const val ACTION_OPEN = "com.wenkbaby.dshr2.OPEN_SESSION"
        private const val EXTRA_TOKEN = "dshr.notify.token"
        private const val EXTRA_SESSION = "dshr.notify.session"
        private const val EXTRA_HOST = "dshr.notify.host"
        private const val EXTRA_KIND = "dshr.notify.kind"
        private const val EXTRA_EVENT = "dshr.notify.event"
        private const val PREFS = "dshr_notify"
        private const val PREF_TOKEN = "tap_token"

        // 多个 ChatNotifier 实例并存，token 锁必须是 companion 级。
        private val tokenLock = Any()

        /** 每组的摘要标题与通道（最新子通知覆盖）。进程级。 */
        private val summaries = HashMap<String, Pair<String, String>>()

        /** 锁屏期间发的通知：(tag,id) → 原文与时间。 */
        private val deferred = HashMap<Pair<String, Int>, Pair<Post, Long>>()

        @Volatile
        private var unlockReceiver: BroadcastReceiver? = null

        fun tagOf(group: String) = TAG_PREFIX + group

        fun idOf(key: String): Int {
            val h = key.hashCode()
            return if (h == SUMMARY_ID) 1 else h // 0 留给摘要
        }
    }
}
