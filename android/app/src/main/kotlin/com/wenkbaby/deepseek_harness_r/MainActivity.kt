package com.wenkbaby.deepseek_harness_r

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import com.wenkbaby.deepseek_harness_r.notify.NotifyPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val LOG_CHANNEL = "com.wenkbaby.dshr2/log"
        private const val EXPORT_METHOD = "exportLogToDownloads"

        private const val PERM_CHANNEL = "com.wenkbaby.dshr2/permission"
        private const val REQ_NOTIFICATIONS = 4301
        private const val REQ_STORAGE = 4302
        private const val REQ_FILE_PICKER = 4303
    }

    /** 待回传的权限请求（照 dsh-Go FilesPlugin.kt:195 的 pendingResult 模式）。 */
    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingPermCode: Int = -1

    /** 文件选择器的回调（setOnShowFileSelector 走这里）。 */
    private var pendingFilePickerResult: MethodChannel.Result? = null

    /** 通知桥（0.2.4）：冷启动 / onNewIntent 的点击转发给它。 */
    private var notifyPlugin: NotifyPlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 通知通道（0.2.4）：必须在引擎就绪后创建，MethodChannel 挂在 binaryMessenger。
        notifyPlugin?.detach()
        val plugin = NotifyPlugin(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        notifyPlugin = plugin
        // 冷启动：launch intent 可能带通知点击（Dart 还没 listen，plugin 会暂存）。
        plugin.takeLaunchTap(intent)

        // ── 日志导出通道（原有，不动语义）─────────────────────────────────
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOG_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == EXPORT_METHOD) {
                    val fileName = call.argument<String>("fileName")
                    val content = call.argument<String>("content")
                    if (fileName == null || content == null) {
                        result.error("INVALID_ARGS", "fileName/content missing", null)
                        return@setMethodCallHandler
                    }
                    result.success(writeToDownloads(fileName, content))
                } else {
                    result.notImplemented()
                }
            }

        // ── 权限 / 后台 / 文件选择器通道（0.2.0）───────────────────────────
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PERM_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "check" -> result.success(checkPermission(call.argument<String>("permission") ?: ""))
                    "request" -> requestPermission(call.argument<String>("permission") ?: "", result)
                    "isBatteryOptimizationIgnored" -> result.success(isIgnoringBatteryOptimizations())
                    "openBatterySettings" -> {
                        openBatterySettings()
                        result.success(true)
                    }
                    "openAppSettings" -> {
                        openAppSettings()
                        result.success(true)
                    }
                    "startKeepAlive" -> {
                        DshrKeepAliveService.start(this)
                        result.success(true)
                    }
                    "stopKeepAlive" -> {
                        DshrKeepAliveService.stop(this)
                        result.success(true)
                    }
                    "isKeepAliveRunning" -> result.success(DshrKeepAliveService.isRunning(this))
                    "copyContentToCache" -> result.success(
                        copyContentToCache(call.argument<String>("uri") ?: "")
                    )
                    "pickFiles" -> pickFiles(
                        call.argument<String>("mime") ?: "*/*",
                        call.argument<Boolean>("multiple") == true,
                        result,
                    )
                    else -> result.notImplemented()
                }
            }
    }

    // ── 权限三态 ────────────────────────────────────────────────────────────

    /** 返回 "granted" / "denied"（已拒绝但可再请求）/ "never_ask"（永久拒绝）。 */
    private fun checkPermission(name: String): String {
        val permission = when (name) {
            "notification" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                Manifest.permission.POST_NOTIFICATIONS
            } else return "granted" // 13 以下无需通知权限
            "storage" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                Manifest.permission.READ_MEDIA_IMAGES
            } else Manifest.permission.READ_EXTERNAL_STORAGE
            else -> return "unknown"
        }
        val granted = checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
        if (granted) return "granted"
        // 请求过（SharedPreferences 标志）且系统不再给 rationale = 永久拒绝（红点）；
        // 否则为未请求 / 可再请求（橙点）。
        val requested = getSharedPreferences("dshr_perms", Context.MODE_PRIVATE)
            .getBoolean("asked_$name", false)
        val canRationale = shouldShowRequestPermissionRationale(permission)
        return if (requested && !canRationale) "never_ask" else "denied"
    }

    private fun requestPermission(name: String, result: MethodChannel.Result) {
        val (permission, code) = when (name) {
            "notification" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                Manifest.permission.POST_NOTIFICATIONS to REQ_NOTIFICATIONS
            } else {
                result.success("granted")
                return
            }
            "storage" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                Manifest.permission.READ_MEDIA_IMAGES to REQ_STORAGE
            } else Manifest.permission.READ_EXTERNAL_STORAGE to REQ_STORAGE
            else -> {
                result.error("UNKNOWN_PERMISSION", name, null)
                return
            }
        }
        if (pendingPermResult != null) {
            result.error("PENDING", "permission request already pending", null)
            return
        }
        pendingPermResult = result
        pendingPermCode = code
        getSharedPreferences("dshr_perms", Context.MODE_PRIVATE)
            .edit().putBoolean("asked_$name", true).apply()
        try {
            requestPermissions(arrayOf(permission), code)
        } catch (e: Exception) {
            pendingPermResult = null
            result.error("REQUEST_FAILED", e.message, null)
        }
    }

    /** 0.2.4：通知点击（热启动，singleTop）转给通知桥。 */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (notifyPlugin?.onNewIntent(intent) == true) return
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        // 文件选择器走 startActivityForResult → onActivityResult，不经过这里。
        if (requestCode != pendingPermCode) return
        val result = pendingPermResult ?: return
        pendingPermResult = null
        pendingPermCode = -1
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        // 拒绝一律回报 "denied"（橙点），用户可再次点开关重试；若是永久拒绝，
        // 系统不再弹框，UI 侧检测到重复 denied 会引导去系统设置。
        result.success(if (granted) "granted" else "denied")
    }

    // ── 省电 / 系统设置跳转 ────────────────────────────────────────────────

    private fun isIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    private fun openBatterySettings() {
        try {
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:$packageName")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (e: Exception) {
            // 某些 ROM 不支持该 action：退到应用详情页。
            openAppSettings()
        }
    }

    private fun openAppSettings() {
        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.parse("package:$packageName")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }

    // ── 文件选择器：系统默认 ACTION_GET_CONTENT ────────────────────────────

    private fun pickFiles(mime: String, multiple: Boolean, result: MethodChannel.Result) {
        if (pendingFilePickerResult != null) {
            result.error("PENDING", "file picker already pending", null)
            return
        }
        // 真机 0.2.0：官方 <input type=file> 可能给出空 mime，空 type 的
        // ACTION_GET_CONTENT 在系统里无应用可处理（"没有应用可执行此操作"）。
        // 双重兜底：原生侧也强制非空（不信任 Dart 传来的值）。
        val safeMime = mime.trim().ifEmpty { "*/*" }
        // ACTION_OPEN_DOCUMENT（Android 4.4+ 官方文档选择器）比 GET_CONTENT
        // 更可靠，且系统一定自带实现（Files/相册），不会出现无应用可处理。
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            type = safeMime
            addCategory(Intent.CATEGORY_OPENABLE)
            if (multiple) putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            // 让选择器授予持久读权限，复制 content 到 cache 更稳。
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        // 不用 resolveActivity 预检：targetSdk ≥ 30 有包可见性过滤，即使
        // Manifest 声明了 <queries>，不同 ROM 上仍可能误判 null（真机实测
        // forceQueryable 不含 documentsui）。ACTION_OPEN_DOCUMENT 是系统文档
        // 选择器，直接启动即可；启动失败由 catch 的 ActivityNotFoundException 兜底。
        // 也不用 createChooser：它会在 Android 11+ 额外枚举应用，反而更易 RESULT_CANCELED。
        pendingFilePickerResult = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_FILE_PICKER)
        } catch (e: Exception) {
            pendingFilePickerResult = null
            result.error("PICK_FAILED", e.message, null)
        }
    }

    @Deprecated("Deprecated but needed for startActivityForResult with older API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_FILE_PICKER) return
        val result = pendingFilePickerResult ?: return
        if (resultCode != Activity.RESULT_OK || data == null) {
            pendingFilePickerResult = null
            result.success(emptyList<String>())
            return
        }
        val uris = mutableListOf<Uri>()
        data.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri)
        } ?: data.data?.let { uris.add(it) }
        // 13+ 读 content URI 可能需要授权；简化为直接复制（多数选择器 grants 临时读权限）。
        deliverPickedFiles(uris, result)
        pendingFilePickerResult = null
    }

    /** content:// → App 私有 cache 的 file:// 路径（WebView 关了 content 访问，只能给 file）。 */
    private fun deliverPickedFiles(uris: List<Uri>, result: MethodChannel.Result?) {
        val paths = uris.mapNotNull { copyContentToCache(it.toString()) }
        result?.success(paths)
    }

    private fun copyContentToCache(uriString: String): String? {
        return try {
            val uri = Uri.parse(uriString)
            val name = android.provider.OpenableColumns.DISPLAY_NAME
            val displayName = contentResolver.query(uri, null, null, null, null)?.use { c ->
                val idx = c.getColumnIndex(name)
                if (idx >= 0 && c.moveToFirst()) c.getString(idx) else null
            } ?: "picked_${System.currentTimeMillis()}"
            val safeName = displayName.replace(Regex("[^A-Za-z0-9._-]"), "_").take(120)
            val target = java.io.File(cacheDir, "picker_${System.currentTimeMillis()}_$safeName")
            contentResolver.openInputStream(uri)?.use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            } ?: return null
            // webview_flutter_android 的 WebChromeClientProxyApi.java:102 用
            // Uri.parse(value) 把这里返回的字符串转成 Uri 交给 filePathCallback；
            // 必须是 file:///... 绝对 URI，裸路径会得到 scheme=null 导致上传空文件。
            android.net.Uri.fromFile(target).toString()
        } catch (e: Exception) {
            null
        }
    }

    // ── 日志导出（原有）─────────────────────────────────────────────────────

    private fun writeToDownloads(fileName: String, content: String): String? {
        return try {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, "text/plain")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/DSHR")
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
            }
            val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return null
            contentResolver.openOutputStream(uri)?.use { stream ->
                stream.write(content.toByteArray(Charsets.UTF_8))
                stream.flush()
            } ?: return null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
            } else {
                MediaScannerConnection.scanFile(
                    this,
                    arrayOf("${Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)}/DSHR/$fileName"),
                    arrayOf("text/plain"),
                    null,
                )
            }
            "Download/DSHR/$fileName"
        } catch (e: Exception) {
            null
        }
    }
}
