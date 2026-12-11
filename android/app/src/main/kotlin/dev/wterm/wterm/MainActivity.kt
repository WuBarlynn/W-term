package dev.wterm.wterm

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.activity.result.contract.ActivityResultContracts
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.documentfile.provider.DocumentFile
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.io.ByteArrayOutputStream
import java.nio.charset.StandardCharsets
import java.util.UUID
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterFragmentActivity() {
    private val preferences by lazy {
        getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)
    }
    private var pending: MethodChannel.Result? = null
    private var prompt: BiometricPrompt? = null
    private var pendingFolder: MethodChannel.Result? = null
    @Volatile private var folderImportCancelled = false
    private val folderPicker =
        registerForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
            val result = pendingFolder ?: return@registerForActivityResult
            pendingFolder = null
            if (uri == null) {
                result.success(null)
            } else {
                importFolder(uri, result)
            }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pruneImports()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, CHANNEL).setMethodCallHandler {
            call,
            result,
            ->
            when (call.method) {
                "buildVersion" -> result.success(buildVersion())
                "availableType" -> result.success(availableType())
                "openTerminalWindow" -> result.success(false)
                "quickUnlockEnabled" -> result.success(quickUnlockEnabled())
                "quickUnlockDisable" -> {
                    disableQuickUnlock()
                    result.success(null)
                }
                "quickUnlockEnroll" -> {
                    val password = call.argument<String>("password")
                    if (password.isNullOrEmpty()) {
                        result.error("quick_unlock_failed", "快速解锁凭证为空", null)
                    } else {
                        enroll(password, result)
                    }
                }
                "quickUnlockRead" -> read(result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, UPDATER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "installApk" -> installApk(call.argument<String>("path"), result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, FOLDERS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> pickFolder(result)
                "cancel" -> {
                    folderImportCancelled = true
                    result.success(null)
                }
                "release" -> releaseFolder(call.arguments as? String, result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, IMAGE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "decodeToPng" -> decodePlatformImage(
                    call.argument<String>("path"),
                    result,
                )
                else -> result.notImplemented()
            }
        }
    }

    private fun decodePlatformImage(
        path: String?,
        result: MethodChannel.Result,
    ) {
        if (path.isNullOrBlank()) {
            result.error("image_decode_failed", "图片路径为空", null)
            return
        }
        Thread({
            try {
                val file = File(path)
                if (!file.isFile || file.length() <= 0 || file.length() > MAX_IMAGE_BYTES) {
                    throw FolderFailure("图片不可读或超过 50 MB")
                }
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(path, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
                    throw FolderFailure("当前平台无法解码该图片")
                }
                var sample = 1
                while (
                    bounds.outWidth / sample > MAX_IMAGE_DIMENSION ||
                    bounds.outHeight / sample > MAX_IMAGE_DIMENSION
                ) {
                    sample *= 2
                }
                val bitmap =
                    BitmapFactory.decodeFile(
                        path,
                        BitmapFactory.Options().apply { inSampleSize = sample },
                    ) ?: throw FolderFailure("当前平台无法解码该图片")
                val output = ByteArrayOutputStream()
                try {
                    if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) {
                        throw FolderFailure("无法转换为 PNG")
                    }
                } finally {
                    bitmap.recycle()
                }
                val bytes = output.toByteArray()
                runOnUiThread { result.success(bytes) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(
                        "image_decode_failed",
                        error.message ?: "当前平台无法解码该图片",
                        null,
                    )
                }
            }
        }, "wterm-image-decode").start()
    }

    private fun pickFolder(result: MethodChannel.Result) {
        if (pendingFolder != null) {
            result.error("folder_busy", "文件夹选择正在进行，请稍候", null)
            return
        }
        pendingFolder = result
        folderImportCancelled = false
        try {
            folderPicker.launch(null)
        } catch (error: Exception) {
            pendingFolder = null
            result.error(
                "folder_failed",
                "无法打开系统文件夹选择器：${error.message ?: "未知错误"}",
                null,
            )
        }
    }

    private fun importFolder(uri: Uri, result: MethodChannel.Result) {
        val imports = File(cacheDir, "imports")
        val root = File(imports, UUID.randomUUID().toString())
        Thread({
            try {
                if (folderImportCancelled) {
                    throw FolderFailure("文件夹导入已取消", "folder_cancelled")
                }
                val document =
                    DocumentFile.fromTreeUri(applicationContext, uri)
                        ?: throw FolderFailure("无法读取所选文件夹")
                if (!document.isDirectory) {
                    throw FolderFailure("请选择普通文件夹")
                }
                if (!root.mkdirs()) {
                    throw FolderFailure("无法创建临时文件夹，请检查设备存储空间")
                }
                val target = File(root, safeFileName(document.name ?: "folder"))
                if (!target.mkdirs()) {
                    throw FolderFailure("无法创建临时文件夹，请检查设备存储空间")
                }
                val budget = CopyBudget { folderImportCancelled }
                copyChildren(document, target, budget, 0)
                if (folderImportCancelled) {
                    throw FolderFailure("文件夹导入已取消", "folder_cancelled")
                }
                runOnUiThread {
                    if (isFinishing || isDestroyed) {
                        deleteTree(root)
                        result.error("folder_failed", "文件夹导入已取消，请重试", null)
                    } else {
                        result.success(
                            mapOf(
                                "path" to target.absolutePath,
                                "token" to target.absolutePath,
                            ),
                        )
                    }
                }
            } catch (error: FolderFailure) {
                deleteTree(root)
                runOnUiThread { result.error(error.code, error.message, null) }
            } catch (error: Exception) {
                deleteTree(root)
                runOnUiThread {
                    result.error(
                        "folder_failed",
                        "读取文件夹失败：${error.message ?: "未知错误"}",
                        null,
                    )
                }
            }
        }, "wterm-folder-import").start()
    }

    private fun copyChildren(
        directory: DocumentFile,
        target: File,
        budget: CopyBudget,
        depth: Int,
    ) {
        if (depth >= MAX_FOLDER_DEPTH) {
            throw FolderFailure("文件夹层级超过限制")
        }
        for (child in directory.listFiles()) {
            budget.enter()
            val name = safeFileName(child.name)
            if (child.isDirectory) {
                val next = uniqueChild(target, name)
                if (!next.mkdirs()) {
                    throw FolderFailure("无法创建临时文件夹，请检查设备存储空间")
                }
                copyChildren(child, next, budget, depth + 1)
            } else if (child.isFile) {
                if (target.usableSpace < MIN_FREE_BYTES) {
                    throw FolderFailure("设备存储空间不足，请清理后重试")
                }
                val file = uniqueChild(target, name)
                val input =
                    contentResolver.openInputStream(child.uri)
                        ?: throw FolderFailure("无法读取文件：$name")
                input.use { source ->
                    file.outputStream().use { destination ->
                        copyLimited(source, destination, budget)
                    }
                }
            } else {
                throw FolderFailure("不支持的文件类型：$name")
            }
        }
    }

    private fun copyLimited(
        input: InputStream,
        output: OutputStream,
        budget: CopyBudget,
    ) {
        val buffer = ByteArray(COPY_BUFFER_BYTES)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            budget.add(count.toLong())
            output.write(buffer, 0, count)
        }
    }

    private fun safeFileName(raw: String?): String {
        val cleaned =
            (raw ?: "item").map { character ->
                if (character == '/' ||
                    character == '\\' ||
                    character == '\u0000' ||
                    Character.isISOControl(character)
                ) {
                    '_'
                } else {
                    character
                }
            }.joinToString("").trim().trimEnd('.')
        val name = if (cleaned.isEmpty() || cleaned == "." || cleaned == "..") "item" else cleaned
        return if (name.length > MAX_NAME_LENGTH) name.take(MAX_NAME_LENGTH) else name
    }

    private fun uniqueChild(parent: File, name: String): File {
        val direct = File(parent, name)
        if (!direct.exists()) return direct
        val dot = name.lastIndexOf('.')
        val base = if (dot > 0) name.substring(0, dot) else name
        val extension = if (dot > 0) name.substring(dot) else ""
        for (index in 2..999) {
            val candidate = File(parent, "$base ($index)$extension")
            if (!candidate.exists()) return candidate
        }
        return File(parent, "$base-${UUID.randomUUID()}$extension")
    }

    private fun releaseFolder(token: String?, result: MethodChannel.Result) {
        if (token.isNullOrBlank()) {
            result.success(null)
            return
        }
        Thread({
            try {
                val file = File(token).canonicalFile
                val imports = File(cacheDir, "imports").canonicalFile
                if (file.path.startsWith(imports.path + File.separator)) {
                    deleteTree(file)
                }
            } catch (_: Exception) {
                // The transfer no longer needs this copy; cleanup can be best-effort.
            }
            runOnUiThread { result.success(null) }
        }, "wterm-folder-release").start()
    }

    private fun pruneImports() {
        Thread({
            val cutoff = System.currentTimeMillis() - IMPORT_RETENTION_MILLIS
            File(cacheDir, "imports").listFiles()?.forEach { child ->
                if (child.lastModified() < cutoff) deleteTree(child)
            }
        }, "wterm-folder-cleanup").start()
    }

    private fun deleteTree(file: File) {
        try {
            if (file.isDirectory) file.listFiles()?.forEach(::deleteTree)
        } catch (_: Exception) {
            // Ignore partial listings; delete what is reachable below.
        }
        try {
            file.delete()
        } catch (_: Exception) {
            // Best-effort cache cleanup.
        }
    }

    private fun installApk(
        path: String?,
        result: MethodChannel.Result,
    ) {
        if (path.isNullOrBlank()) {
            result.error("install_failed", "安装包路径为空", null)
            return
        }
        try {
            val file = File(path).canonicalFile
            val updates = File(cacheDir, "updates").canonicalFile
            if (!file.path.startsWith(updates.path + File.separator) ||
                !file.isFile ||
                !file.name.endsWith(".apk")
            ) {
                result.error("install_failed", "更新包路径无效", null)
                return
            }
            val archive =
                packageManager.getPackageArchiveInfo(file.path, 0)
                    ?: run {
                        result.error("install_failed", "无法读取更新包", null)
                        return
                    }
            if (archive.packageName != packageName) {
                result.error("install_failed", "更新包不属于 W Term", null)
                return
            }
            @Suppress("DEPRECATION")
            val archiveCode =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    archive.longVersionCode
                } else {
                    archive.versionCode.toLong()
                }
            @Suppress("DEPRECATION")
            val installed = packageManager.getPackageInfo(packageName, 0)
            val installedCode =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    installed.longVersionCode
                } else {
                    installed.versionCode.toLong()
                }
            if (archiveCode <= installedCode) {
                result.error("install_failed", "下载的 APK 不是更新版本", null)
                return
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:$packageName"),
                    ),
                )
                result.error(
                    "install_permission",
                    "请在系统设置中允许 W Term 安装未知应用，然后重新检查更新",
                    null,
                )
                return
            }
            val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_ACTIVITY_NEW_TASK,
                    ),
            )
            result.success(true)
        } catch (error: Exception) {
            result.error(
                "install_failed",
                "无法启动系统安装程序：${error.message ?: "未知错误"}",
                null,
            )
        }
    }

    override fun onDestroy() {
        val outstanding = pending
        pending = null
        prompt?.cancelAuthentication()
        prompt = null
        outstanding?.error("quick_unlock_failed", "生物识别已取消，请重试或使用主密码解锁", null)
        val outstandingFolder = pendingFolder
        pendingFolder = null
        outstandingFolder?.error("folder_failed", "文件夹选择已取消，请重试", null)
        super.onDestroy()
    }

    private fun buildVersion(): String {
        @Suppress("DEPRECATION")
        val info = packageManager.getPackageInfo(packageName, 0)
        val code =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                info.versionCode.toLong()
            }
        return "${info.versionName ?: "?"} ($code)"
    }

    private fun availableType(): String? {
        if (BiometricManager.from(this).canAuthenticate(
                BiometricManager.Authenticators.BIOMETRIC_WEAK,
            ) != BiometricManager.BIOMETRIC_SUCCESS
        ) {
            return null
        }
        val kinds =
            listOfNotNull(
                "指纹".takeIf { packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_FINGERPRINT) },
                "面部识别".takeIf { packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_FACE) },
                "虹膜识别".takeIf { packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_IRIS) },
            )
        return kinds.singleOrNull() ?: "生物识别"
    }

    private fun enroll(
        password: String,
        result: MethodChannel.Result,
    ) {
        authenticate(
            title = "启用 W Term 快速解锁",
            subtitle = "验证指纹或面部识别以保存主密码",
            result = result,
        ) {
            savePassword(password)
            null
        }
    }

    private fun read(result: MethodChannel.Result) {
        authenticate(
            title = "解锁 W Term 保险库",
            subtitle = "验证指纹或面部识别以读取主密码",
            result = result,
        ) {
            loadPassword()
        }
    }

    private fun authenticate(
        title: String,
        subtitle: String,
        result: MethodChannel.Result,
        onSuccess: () -> Any?,
    ) {
        if (pending != null) {
            result.error("quick_unlock_busy", "生物识别验证正在进行，请稍候", null)
            return
        }
        if (availableType() == null) {
            result.error(
                "quick_unlock_failed",
                "设备未设置可用的指纹或面部识别，请先在系统设置中录入；仍可使用主密码解锁",
                null,
            )
            return
        }
        pending = result
        val listener =
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
                    if (pending !== result) return
                    pending = null
                    prompt = null
                    try {
                        result.success(onSuccess())
                    } catch (error: QuickUnlockFailure) {
                        result.error("quick_unlock_failed", error.message, null)
                    } catch (_: Exception) {
                        result.error(
                            "quick_unlock_failed",
                            "快速解锁未完成，请重试或使用主密码解锁",
                            null,
                        )
                    }
                }

                override fun onAuthenticationError(
                    errorCode: Int,
                    errString: CharSequence,
                ) {
                    if (pending !== result) return
                    pending = null
                    prompt = null
                    result.error("quick_unlock_failed", promptError(errorCode), null)
                }
            }
        val info =
            BiometricPrompt.PromptInfo.Builder()
                .setTitle(title)
                .setSubtitle(subtitle)
                .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_WEAK)
                .setNegativeButtonText("使用主密码")
                .build()
        val activePrompt =
            BiometricPrompt(
                this,
                ContextCompat.getMainExecutor(this),
                listener,
            )
        prompt = activePrompt
        try {
            activePrompt.authenticate(info)
        } catch (_: Exception) {
            pending = null
            prompt = null
            result.error(
                "quick_unlock_failed",
                "当前设备无法启动生物识别，请使用主密码解锁",
                null,
            )
        }
    }

    private fun promptError(errorCode: Int): String =
        when (errorCode) {
            BiometricPrompt.ERROR_NEGATIVE_BUTTON,
            BiometricPrompt.ERROR_USER_CANCELED,
            BiometricPrompt.ERROR_CANCELED -> "已取消生物识别验证，仍可使用主密码解锁"
            BiometricPrompt.ERROR_LOCKOUT,
            BiometricPrompt.ERROR_LOCKOUT_PERMANENT -> "生物识别尝试次数过多，请稍后再试或使用主密码解锁"
            BiometricPrompt.ERROR_NO_BIOMETRICS -> "设备未录入指纹或面部识别，请先在系统设置中录入"
            BiometricPrompt.ERROR_HW_NOT_PRESENT,
            BiometricPrompt.ERROR_HW_UNAVAILABLE -> "当前设备暂时无法使用生物识别，请使用主密码解锁"
            else -> "生物识别未完成，请重试或使用主密码解锁"
        }

    private fun quickUnlockEnabled(): Boolean {
        if (!preferences.contains(KEY_CIPHERTEXT)) return false
        return try {
            secretKey(create = false) != null
        } catch (_: Exception) {
            false
        }
    }

    private fun savePassword(password: String) {
        val plaintext = password.toByteArray(StandardCharsets.UTF_8)
        if (plaintext.isEmpty() || plaintext.size > MAX_PASSWORD_BYTES) {
            throw QuickUnlockFailure("快速解锁凭证为空或过长")
        }
        val key =
            secretKey(create = true)
                ?: throw QuickUnlockFailure("无法建立 Android Keystore 保护，请使用主密码解锁")
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key)
        val payload = cipher.iv + cipher.doFinal(plaintext)
        val encoded = PREFIX + Base64.encodeToString(payload, Base64.NO_WRAP)
        if (!preferences.edit().putString(KEY_CIPHERTEXT, encoded).commit()) {
            throw QuickUnlockFailure("无法保存快速解锁凭证，请重试")
        }
    }

    private fun loadPassword(): String {
        val encoded =
            preferences.getString(KEY_CIPHERTEXT, null)
                ?: throw QuickUnlockFailure("请使用主密码解锁后重新启用快速解锁")
        val key =
            secretKey(create = false)
                ?: throw QuickUnlockFailure("快速解锁已失效，请使用主密码解锁并重新启用")
        if (!encoded.startsWith(PREFIX) || encoded.length > MAX_ENCODED_LENGTH) {
            disableQuickUnlock()
            throw QuickUnlockFailure("快速解锁记录无效，请使用主密码解锁并重新启用")
        }
        try {
            val payload = Base64.decode(encoded.substring(PREFIX.length), Base64.NO_WRAP)
            if (payload.size <= GCM_IV_BYTES || payload.size > MAX_PAYLOAD_BYTES) {
                throw IllegalArgumentException("invalid payload")
            }
            val iv = payload.copyOfRange(0, GCM_IV_BYTES)
            val ciphertext = payload.copyOfRange(GCM_IV_BYTES, payload.size)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
            val password = String(cipher.doFinal(ciphertext), StandardCharsets.UTF_8)
            if (password.isEmpty()) throw IllegalArgumentException("empty password")
            return password
        } catch (error: Exception) {
            disableQuickUnlock()
            throw QuickUnlockFailure("快速解锁记录无效，请使用主密码解锁并重新启用")
        }
    }

    private fun disableQuickUnlock() {
        preferences.edit().clear().commit()
        try {
            keyStore().deleteEntry(KEY_ALIAS)
        } catch (_: Exception) {
            // The ciphertext is gone, which is sufficient to disable the feature.
        }
    }

    private fun secretKey(create: Boolean): SecretKey? {
        val store = keyStore()
        (store.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        if (!create) return null
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val builder =
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setUserAuthenticationRequired(false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            builder.setUnlockedDeviceRequired(true)
        }
        generator.init(builder.build())
        return generator.generateKey()
    }

    private fun keyStore(): KeyStore =
        KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }

    private class QuickUnlockFailure(
        override val message: String,
    ) : Exception(message)

    private class FolderFailure(
        override val message: String,
        val code: String = "folder_failed",
    ) : Exception(message)

    private class CopyBudget(
        private val isCancelled: () -> Boolean,
    ) {
        private var entries = 0
        private var bytes = 0L

        fun enter() {
            checkCancelled()
            entries++
            if (entries > MAX_FOLDER_ENTRIES) {
                throw FolderFailure("文件夹项目超过限制（最多 $MAX_FOLDER_ENTRIES 项），请分批上传")
            }
        }

        fun add(count: Long) {
            checkCancelled()
            bytes += count
            if (bytes > MAX_FOLDER_BYTES) {
                throw FolderFailure(
                    "文件夹超过 ${MAX_FOLDER_BYTES / (1024L * 1024L * 1024L)} GB，请分批上传",
                )
            }
        }

        private fun checkCancelled() {
            if (isCancelled()) {
                throw FolderFailure("文件夹导入已取消", "folder_cancelled")
            }
        }
    }

    companion object {
        private const val CHANNEL = "dev.wterm/biometrics"
        private const val UPDATER_CHANNEL = "dev.wterm/updater"
        private const val FOLDERS_CHANNEL = "dev.wterm/folders"
        private const val IMAGE_CHANNEL = "dev.wterm/image"
        private const val MAX_IMAGE_BYTES = 50L * 1024L * 1024L
        private const val MAX_IMAGE_DIMENSION = 4096
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val KEY_ALIAS = "wterm-quick-unlock-v1"
        private const val PREFERENCES_NAME = "wterm-quick-unlock"
        private const val KEY_CIPHERTEXT = "ciphertext"
        private const val PREFIX = "v1:"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val GCM_IV_BYTES = 12
        private const val MAX_PASSWORD_BYTES = 65536
        private const val MAX_PAYLOAD_BYTES = MAX_PASSWORD_BYTES + 16
        private const val MAX_ENCODED_LENGTH = 4 * (MAX_PAYLOAD_BYTES + GCM_IV_BYTES) / 3 + PREFIX.length + 8
        private const val MAX_FOLDER_ENTRIES = 2000
        private const val MAX_FOLDER_DEPTH = 32
        private const val MAX_FOLDER_BYTES = 4L * 1024L * 1024L * 1024L
        private const val MIN_FREE_BYTES = 64L * 1024L * 1024L
        private const val COPY_BUFFER_BYTES = 64 * 1024
        private const val MAX_NAME_LENGTH = 120
        private const val IMPORT_RETENTION_MILLIS = 24L * 60L * 60L * 1000L
    }
}