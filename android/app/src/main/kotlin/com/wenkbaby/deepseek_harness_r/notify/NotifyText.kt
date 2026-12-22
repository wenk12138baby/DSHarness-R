package com.wenkbaby.deepseek_harness_r.notify

/** 通知文案集中处（DS Harness R 目前只中文，无需 AppStrings 的 l10n 机制）。 */
object NotifyText {
    const val APP_NAME = "DS Harness R"

    const val GROUP_CHATS = "对话"
    const val CHANNEL_DONE = "一轮结束"
    const val CHANNEL_DONE_DESC = "会话完成、失败或停下时提醒"
    const val CHANNEL_ATTENTION = "等你确认"
    const val CHANNEL_ATTENTION_DESC = "需要审批或回答问题时提醒"

    const val NEW_REMINDER = "有新提醒"
    const val PUBLIC_DONE = "有一轮完成了"
    const val PUBLIC_FAILED = "有一轮出错了"
    const val PUBLIC_STOPPED = "有一轮停下了"
    const val PUBLIC_APPROVAL = "有一步等你确认"
    const val PUBLIC_QUESTION = "有个问题等你回答"

    const val DECLINE = "拒绝"
    const val ALLOW_ONCE = "允许本次"
    const val ACTION_PROCESSING = "正在处理…"
    const val ACTION_FAILED = "没能处理"
    const val ACTION_ALLOWED = "已允许"
    const val ACTION_DECLINED = "已拒绝"
    const val ACTION_EXPIRED = "已失效"

    fun reminderCount(count: Int): String = "有 $count 条提醒"
    fun reminderCountSummary(count: Int): String = "$count 条未读提醒"
}
