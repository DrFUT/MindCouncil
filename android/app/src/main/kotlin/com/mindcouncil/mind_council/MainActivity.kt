package com.mindcouncil.mind_council

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

/**
 * v0.3.0 更新器原生桥。
 *
 * 职责只有三件事：
 * 1. 如实读出「本机已安装 App」和「下载到的 APK」的包名/版本/签名指纹；
 * 2. 检查与引导「安装未知应用」权限；
 * 3. 用 PackageInstaller 会话把 APK 交给系统安装程序。
 *
 * 刻意不做的事：
 * * 不绕过系统安装确认界面（非特权应用也绕不过）；
 * * 不落任何密钥、不上传任何数据；
 * * 不在原生层做「信任判断」，校验结论全部由 Dart 层基于这里的原始事实计算，
 *   这样校验逻辑可测、可审。
 */
class MainActivity : FlutterActivity() {

    private val channelName = "mind_council/updater"
    private var channel: MethodChannel? = null
    private var installReceiver: BroadcastReceiver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel = methodChannel
        methodChannel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "getInstalledInfo" -> result.success(installedInfo())
                    "inspectApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("bad_args", "缺少 APK 路径", null)
                        } else {
                            result.success(inspectApk(path))
                        }
                    }
                    "canRequestPackageInstalls" -> result.success(canInstallPackages())
                    "openUnknownSourcesSettings" -> {
                        openUnknownSourcesSettings()
                        result.success(null)
                    }
                    "startInstall" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("bad_args", "缺少 APK 路径", null)
                        } else {
                            startInstall(path)
                            result.success(null)
                        }
                    }
                    "getUpdatesDirectory" -> result.success(updatesDirectory().absolutePath)
                    else -> result.notImplemented()
                }
            } catch (e: SecurityException) {
                result.error("permission_denied", e.message ?: "缺少安装权限", null)
            } catch (e: Exception) {
                result.error("native_error", e.message ?: e.toString(), null)
            }
        }
    }

    override fun onDestroy() {
        installReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: IllegalArgumentException) {
                // 已注销，忽略。
            }
        }
        installReceiver = null
        channel = null
        super.onDestroy()
    }

    // ---------------------------------------------------------------- 版本信息

    private fun installedInfo(): Map<String, Any> {
        val flags = signingFlags()
        val info: PackageInfo = if (Build.VERSION.SDK_INT >= 33) {
            packageManager.getPackageInfo(
                packageName,
                PackageManager.PackageInfoFlags.of(flags.toLong())
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, flags)
        }
        return mapOf(
            "versionCode" to versionCodeOf(info),
            "versionName" to (info.versionName ?: ""),
            "sdkInt" to Build.VERSION.SDK_INT,
            "signingCertificateSha256" to certSha256Of(info),
            "canRequestPackageInstalls" to canInstallPackages()
        )
    }

    /**
     * 用系统解析器读 APK。这里读到的是「文件里真实写着什么」，
     * 不是清单声称什么——两者必须一致才允许安装。
     */
    private fun inspectApk(path: String): Map<String, Any> {
        val file = File(path)
        if (!file.exists() || file.length() <= 0L) {
            throw IllegalStateException("安装包不存在或为空")
        }
        val flags = signingFlags()
        val info: PackageInfo? = if (Build.VERSION.SDK_INT >= 33) {
            packageManager.getPackageArchiveInfo(
                path,
                PackageManager.PackageInfoFlags.of(flags.toLong())
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageArchiveInfo(path, flags)
        }
        if (info == null) {
            throw IllegalStateException("系统无法解析该安装包，可能已损坏")
        }
        val appInfo = info.applicationInfo
        if (appInfo != null) {
            // getPackageArchiveInfo 不填这两项时，签名读取在部分机型上会失败。
            appInfo.sourceDir = path
            appInfo.publicSourceDir = path
        }
        return mapOf(
            "packageName" to (info.packageName ?: ""),
            "versionCode" to versionCodeOf(info),
            "versionName" to (info.versionName ?: ""),
            "signingCertificateSha256" to certSha256Of(info)
        )
    }

    private fun signingFlags(): Int =
        if (Build.VERSION.SDK_INT >= 28) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            @Suppress("DEPRECATION")
            PackageManager.GET_SIGNATURES
        }

    @Suppress("DEPRECATION")
    private fun versionCodeOf(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun certSha256Of(info: PackageInfo): String {
        val signature = if (Build.VERSION.SDK_INT >= 28) {
            val signingInfo = info.signingInfo ?: return ""
            val signers = signingInfo.apkContentsSigners
            if (signers.isNullOrEmpty()) return "" else signers[0]
        } else {
            val signatures = info.signatures
            if (signatures.isNullOrEmpty()) return "" else signatures[0]
        }
        val digest = MessageDigest.getInstance("SHA-256").digest(signature.toByteArray())
        return digest.joinToString("") { "%02x".format(it) }
    }

    // ------------------------------------------------------------------ 权限

    private fun canInstallPackages(): Boolean =
        if (Build.VERSION.SDK_INT >= 26) packageManager.canRequestPackageInstalls() else true

    private fun openUnknownSourcesSettings() {
        val intents = mutableListOf<Intent>()
        if (Build.VERSION.SDK_INT >= 26) {
            intents.add(
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                )
            )
        }
        intents.add(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
        intents.add(Intent(Settings.ACTION_MANAGE_APPLICATIONS_SETTINGS))
        for (intent in intents) {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                startActivity(intent)
                return
            } catch (_: Exception) {
                // 该设备没有这个设置页，试下一个。
            }
        }
        throw IllegalStateException("无法打开系统设置页，请手动到系统设置中允许安装应用")
    }

    // ------------------------------------------------------------------ 安装

    /**
     * 通过 PackageInstaller 会话安装。系统仍会弹出安装确认界面——
     * 这是 Android 的硬约束，本应用没有任何办法跳过。
     */
    private fun startInstall(path: String) {
        val file = File(path)
        if (!file.exists() || file.length() <= 0L) {
            throw IllegalStateException("安装包不存在或为空")
        }
        if (!canInstallPackages()) {
            throw SecurityException("尚未允许本应用安装应用")
        }
        registerInstallReceiver()

        val installer = packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        if (Build.VERSION.SDK_INT >= 31) {
            params.setAppPackageName(packageName)
        }
        val sessionId = installer.createSession(params)
        installer.openSession(sessionId).use { session ->
            file.inputStream().use { input ->
                session.openWrite("base.apk", 0, file.length()).use { output ->
                    input.copyTo(output)
                    session.fsync(output)
                }
            }
            val done = Intent(ACTION_INSTALL_RESULT).setPackage(packageName)
            val flags = if (Build.VERSION.SDK_INT >= 31) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val pending = PendingIntent.getBroadcast(this, sessionId, done, flags)
            session.commit(pending.intentSender)
        }
        channel?.invokeMethod("installEvent", mapOf("status" to "started", "message" to ""))
    }

    private fun registerInstallReceiver() {
        if (installReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                val status = intent.getIntExtra(
                    PackageInstaller.EXTRA_STATUS,
                    PackageInstaller.STATUS_FAILURE
                )
                val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: ""
                when (status) {
                    PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                        emitInstallEvent("user_action", message)
                        val confirm = confirmIntent(intent)
                        if (confirm != null) {
                            confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            try {
                                startActivity(confirm)
                            } catch (e: Exception) {
                                emitInstallEvent("failure", e.message ?: "无法打开系统安装界面")
                            }
                        }
                    }
                    PackageInstaller.STATUS_SUCCESS -> emitInstallEvent("installed", message)
                    PackageInstaller.STATUS_FAILURE_ABORTED -> emitInstallEvent("aborted", message)
                    PackageInstaller.STATUS_FAILURE_BLOCKED -> emitInstallEvent("blocked", message)
                    PackageInstaller.STATUS_FAILURE_CONFLICT ->
                        emitInstallEvent("conflict", if (message.isEmpty()) "安装包与已安装版本签名冲突" else message)
                    PackageInstaller.STATUS_FAILURE_INCOMPATIBLE ->
                        emitInstallEvent("incompatible", message)
                    PackageInstaller.STATUS_FAILURE_STORAGE -> emitInstallEvent("storage", message)
                    else -> emitInstallEvent("failure", if (message.isEmpty()) "系统安装失败" else message)
                }
            }
        }
        val filter = IntentFilter(ACTION_INSTALL_RESULT)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(receiver, filter)
        }
        installReceiver = receiver
    }

    private fun confirmIntent(intent: Intent): Intent? =
        if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_INTENT)
        }

    private fun emitInstallEvent(status: String, message: String) {
        channel?.invokeMethod(
            "installEvent",
            mapOf("status" to status, "message" to message)
        )
    }

    // ------------------------------------------------------------------ 目录

    /** App 私有缓存目录下的 updates/：只有本应用可写，安装时由系统读取。 */
    private fun updatesDirectory(): File {
        val dir = File(cacheDir, "updates")
        if (!dir.exists()) dir.mkdirs()
        // 清掉上一轮遗留的半成品，避免磁盘被历史下载撑爆。
        dir.listFiles()?.forEach { file ->
            if (file.isFile && file.name.endsWith(".part")) file.delete()
        }
        return dir
    }

    private companion object {
        const val ACTION_INSTALL_RESULT = "com.mindcouncil.mind_council.INSTALL_RESULT"
    }
}
