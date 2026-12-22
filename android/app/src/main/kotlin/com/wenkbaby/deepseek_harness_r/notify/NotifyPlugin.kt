package com.wenkbaby.deepseek_harness_r.notify

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * 通知 Flutter 桥：MethodChannel `com.wenkbaby.dshr2/notify`（status/show/cancel/
 * cancelGroup/cancelAll/openSettings/actionResult）+ EventChannel `…/notify/taps`
 * 与 `…/notify/actions`。
 *
 * 与 dsh-go 的 NotifyPlugin 不同：这里不是 FlutterPlugin（本工程没有插件注册），
 * 由 MainActivity 在 configureFlutterEngine 里直接 attach。冷启动 / onNewIntent
 * 的点击由 [takeTap] 处理；Dart 还没 listen 时暂存 tap。
 */
class NotifyPlugin(
    private val appContext: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler, PluginRegistry.NewIntentListener {

    private val notifier = ChatNotifier(appContext)
    private val methods: MethodChannel
    private val taps: EventChannel
    private val actions: EventChannel
    private var actionSink: EventChannel.EventSink? = null
    private var tapSink: EventChannel.EventSink? = null
    private var pendingTap: Map<String, Any?>? = null

    init {
        instance = this
        methods = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
        taps = EventChannel(messenger, "$CHANNEL/taps").also { it.setStreamHandler(this) }
        actions = EventChannel(messenger, "$CHANNEL/actions").also {
            it.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    actionSink = events
                }

                override fun onCancel(arguments: Any?) {
                    actionSink = null
                }
            })
        }
    }

    /** 引擎销毁时解绑（换主机/热重启避免重复注册）。 */
    fun detach() {
        methods.setMethodCallHandler(null)
        taps.setStreamHandler(null)
        actions.setStreamHandler(null)
        actionSink = null
        tapSink = null
        if (instance === this) instance = null
    }

    // ── Intent：冷启动 / 热启动 ─────────────────────────────────────────────

    /** 冷启动时从 launch intent 取点击（MainActivity.onCreate 调）。 */
    fun takeLaunchTap(intent: Intent?) {
        notifier.takeTap(intent)?.let(::deliver)
    }

    override fun onNewIntent(intent: Intent): Boolean {
        val tap = notifier.takeTap(intent) ?: return false
        deliver(tap)
        return true
    }

    private fun deliver(tap: Map<String, Any?>) {
        val sink = tapSink
        if (sink != null) sink.success(tap) else pendingTap = tap
    }

    // ── MethodChannel ──────────────────────────────────────────────────────

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(notifier.status())
            "show" -> {
                val group = call.argument<String>("group")
                val key = call.argument<String>("key")
                val sessionId = call.argument<String>("sessionId")
                if (group.isNullOrEmpty() || key.isNullOrEmpty() || sessionId.isNullOrEmpty()) {
                    return result.error("bad_args", "group, key and sessionId are required", null)
                }
                notifier.show(
                    ChatNotifier.Post(
                        group = group,
                        key = key,
                        attention = call.argument<Boolean>("attention") == true,
                        title = call.argument<String>("title") ?: NotifyText.APP_NAME,
                        text = call.argument<String>("text") ?: "",
                        publicText = call.argument<String>("publicText") ?: NotifyText.NEW_REMINDER,
                        sessionId = sessionId,
                        host = call.argument<String>("host") ?: "",
                        kind = call.argument<String>("kind") ?: "",
                        eventId = call.argument<String>("eventId"),
                        canApprove = call.argument<Boolean>("canApprove") == true,
                        fullText = call.argument<String>("fullText"),
                    ),
                )
                result.success(null)
            }
            "actionResult" -> {
                val group = call.argument<String>("group")
                val key = call.argument<String>("key")
                if (group != null && key != null) {
                    notifier.finishAction(group, key, call.argument<String>("result") ?: "failed")
                }
                result.success(null)
            }
            "cancel" -> {
                val group = call.argument<String>("group")
                val key = call.argument<String>("key")
                if (!group.isNullOrEmpty() && !key.isNullOrEmpty()) notifier.cancel(group, key)
                result.success(null)
            }
            "cancelGroup" -> {
                call.argument<String>("group")?.takeIf { it.isNotEmpty() }?.let(notifier::cancelGroup)
                result.success(null)
            }
            "cancelAll" -> {
                notifier.cancelAll()
                result.success(null)
            }
            "openSettings" -> result.success(openSettings(call.argument<String>("channel")))
            else -> result.notImplemented()
        }
    }

    /** 打开系统通知设置（无该页的 ROM 退回应用详情页）。 */
    private fun openSettings(channel: String?): Boolean {
        val intents = listOf(notifier.settingsIntent(channel), notifier.detailsIntent())
        for (intent in intents) {
            val started = runCatching {
                appContext.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }.isSuccess
            if (started) return true
        }
        return false
    }

    // ── EventChannel（taps）─────────────────────────────────────────────────

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        tapSink = events
        pendingTap?.let {
            pendingTap = null
            events.success(it)
        }
    }

    override fun onCancel(arguments: Any?) {
        tapSink = null
    }

    companion object {
        const val CHANNEL = "com.wenkbaby.dshr2/notify"

        @Volatile
        private var instance: NotifyPlugin? = null

        /** 审批按钮把决定交给 Flutter；没人 listen（引擎还没起）时返回 false。 */
        fun dispatchAction(action: Map<String, Any?>): Boolean {
            val target = instance?.actionSink ?: return false
            return runCatching { target.success(action) }.isSuccess
        }
    }
}
