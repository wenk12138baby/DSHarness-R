package com.wenkbaby.deepseek_harness_r.notify

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** 通知上的审批按钮广播入口（不导出：只有我们自己的 PendingIntent 能触达）。 */
class NotifyActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        ChatNotifier(context.applicationContext).receiveAction(intent)
    }
}
