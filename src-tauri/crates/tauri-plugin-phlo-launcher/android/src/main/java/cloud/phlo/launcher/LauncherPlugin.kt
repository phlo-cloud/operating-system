package cloud.phlo.launcher

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Base64
import android.webkit.WebView
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import app.tauri.annotation.Command
import app.tauri.annotation.InvokeArg
import app.tauri.annotation.TauriPlugin
import app.tauri.plugin.Invoke
import app.tauri.plugin.JSArray
import app.tauri.plugin.JSObject
import app.tauri.plugin.Plugin
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

@InvokeArg
class PackageNameArgs {
    var packageName: String = ""
}

@InvokeArg
class ApkPathArgs {
    var apkPath: String = ""
}

@TauriPlugin
class LauncherPlugin(private val activity: Activity) : Plugin(activity) {
    private val executor = Executors.newSingleThreadExecutor()
    private val iconCache = ConcurrentHashMap<String, String>()
    private var packageReceiver: BroadcastReceiver? = null

    override fun load(webView: WebView) {
        super.load(webView)
        registerPackageReceiver()
    }

    private fun registerPackageReceiver() {
        if (packageReceiver != null) {
            return
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_PACKAGE_ADDED)
            addAction(Intent.ACTION_PACKAGE_REMOVED)
            addAction(Intent.ACTION_PACKAGE_REPLACED)
            addAction(Intent.ACTION_PACKAGE_CHANGED)
            addDataScheme("package")
        }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val pkg = intent?.data?.schemeSpecificPart ?: return
                iconCache.keys.removeIf { it.startsWith("$pkg:") }
                val payload = JSObject().apply {
                    put("action", intent.action ?: "")
                    put("packageName", pkg)
                }
                trigger("packagesChanged", payload)
            }
        }
        ContextCompat.registerReceiver(
            activity.applicationContext,
            receiver,
            filter,
            ContextCompat.RECEIVER_EXPORTED
        )
        packageReceiver = receiver
    }

    @Command
    fun listInstalledApps(invoke: Invoke) {
        executor.execute {
            try {
                val pm = activity.packageManager
                val selfPackage = activity.packageName
                val launcherIntent = Intent(Intent.ACTION_MAIN).apply {
                    addCategory(Intent.CATEGORY_LAUNCHER)
                }
                val resolved = queryActivitiesCompat(pm, launcherIntent)
                val seen = HashSet<String>()
                val entries = ArrayList<Pair<String, JSObject>>()

                for (info in resolved) {
                    val activityInfo = info.activityInfo ?: continue
                    val pkg = activityInfo.packageName ?: continue
                    if (pkg == selfPackage || !seen.add(pkg)) {
                        continue
                    }

                    val label = info.loadLabel(pm)?.toString()?.trim().takeUnless { it.isNullOrEmpty() }
                        ?: pkg
                    val pkgInfo = getPackageInfoCompat(pm, pkg)
                    val versionName = pkgInfo?.versionName
                    val versionCode = pkgInfo?.let { extractVersionCode(it) } ?: 0L
                    val lastUpdateTime = pkgInfo?.lastUpdateTime ?: 0L
                    val iconUrl = getCachedIconDataUrl(pkg, lastUpdateTime) {
                        runCatching { info.loadIcon(pm) }.getOrNull()
                    }

                    val item = JSObject().apply {
                        put("packageName", pkg)
                        put("label", label)
                        put("versionName", versionName)
                        put("versionCode", versionCode)
                        put("lastUpdateTimeMs", lastUpdateTime)
                        put("iconDataUrl", iconUrl)
                    }
                    entries.add(label.lowercase() to item)
                }

                entries.sortBy { it.first }
                val appsArray = JSArray()
                for ((_, obj) in entries) {
                    appsArray.put(obj)
                }

                val response = JSObject().apply {
                    put("apps", appsArray)
                }
                invoke.resolve(response)
            } catch (err: Exception) {
                invoke.reject("Failed to list installed apps: ${err.message}")
            }
        }
    }

    @Command
    fun launchApp(invoke: Invoke) {
        val args = invoke.parseArgs(PackageNameArgs::class.java)
        if (args.packageName.isBlank()) {
            invoke.reject("packageName is required")
            return
        }

        val pm = activity.packageManager
        val launchIntent = pm.getLaunchIntentForPackage(args.packageName)
        if (launchIntent == null) {
            invoke.reject("No launchable activity found for ${args.packageName}")
            return
        }

        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            activity.startActivity(launchIntent)
            invoke.resolve(JSObject())
        } catch (err: Exception) {
            invoke.reject("Failed to launch ${args.packageName}: ${err.message}")
        }
    }

    @Command
    fun inspectApk(invoke: Invoke) {
        executor.execute {
            val args = invoke.parseArgs(ApkPathArgs::class.java)
            if (args.apkPath.isBlank()) {
                invoke.reject("apkPath is required")
                return@execute
            }

            val file = File(args.apkPath)
            if (!file.exists()) {
                invoke.reject("APK file not found: ${args.apkPath}")
                return@execute
            }

            try {
                val pm = activity.packageManager
                val archiveInfo = getPackageArchiveInfoCompat(pm, file.absolutePath)
                if (archiveInfo == null) {
                    invoke.reject("Could not parse Android APK metadata from ${file.name}")
                    return@execute
                }

                val appInfo = archiveInfo.applicationInfo
                val label = if (appInfo != null) {
                    appInfo.sourceDir = file.absolutePath
                    appInfo.publicSourceDir = file.absolutePath
                    pm.getApplicationLabel(appInfo).toString().trim()
                        .ifEmpty { archiveInfo.packageName }
                } else {
                    archiveInfo.packageName
                }

                val response = JSObject().apply {
                    put("packageName", archiveInfo.packageName)
                    put("label", label)
                    put("versionName", archiveInfo.versionName)
                    put("versionCode", extractVersionCode(archiveInfo))
                }
                invoke.resolve(response)
            } catch (err: Exception) {
                invoke.reject("Failed to inspect APK: ${err.message}")
            }
        }
    }

    @Command
    fun installApk(invoke: Invoke) {
        val args = invoke.parseArgs(ApkPathArgs::class.java)
        if (args.apkPath.isBlank()) {
            invoke.reject("apkPath is required")
            return
        }

        val file = File(args.apkPath)
        if (!file.exists()) {
            invoke.reject("APK file not found: ${args.apkPath}")
            return
        }

        try {
            val pm = activity.packageManager
            if (!pm.canRequestPackageInstalls()) {
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${activity.packageName}")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                activity.startActivity(permIntent)

                val response = JSObject().apply {
                    put("status", "permission_required")
                    put(
                        "message",
                        "Enable 'Allow from this source' for Phlo OS, then return and tap Install again."
                    )
                }
                invoke.resolve(response)
                return
            }

            val authority = "${activity.packageName}.fileprovider"
            val contentUri = FileProvider.getUriForFile(activity, authority, file)
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(installIntent)

            val response = JSObject().apply {
                put("status", "installer_launched")
                put("message", "Android package installer opened. Confirm to complete installation.")
            }
            invoke.resolve(response)
        } catch (err: Exception) {
            invoke.reject("Failed to start APK installer: ${err.message}")
        }
    }

    @Command
    fun getPackageInfo(invoke: Invoke) {
        executor.execute {
            val args = invoke.parseArgs(PackageNameArgs::class.java)
            if (args.packageName.isBlank()) {
                invoke.reject("packageName is required")
                return@execute
            }

            val pm = activity.packageManager
            val info = getPackageInfoCompat(pm, args.packageName)
            if (info == null) {
                val response = JSObject().apply {
                    put("installed", false)
                    put("packageName", args.packageName)
                    put("label", null)
                    put("versionName", null)
                    put("versionCode", null)
                    put("lastUpdateTimeMs", null)
                    put("iconDataUrl", null)
                }
                invoke.resolve(response)
                return@execute
            }

            val appInfo = info.applicationInfo
            val label = appInfo?.let { pm.getApplicationLabel(it).toString() } ?: args.packageName
            val lastUpdateTime = info.lastUpdateTime
            val iconUrl = getCachedIconDataUrl(args.packageName, lastUpdateTime) {
                appInfo?.let { runCatching { pm.getApplicationIcon(it) }.getOrNull() }
            }

            val response = JSObject().apply {
                put("installed", true)
                put("packageName", args.packageName)
                put("label", label)
                put("versionName", info.versionName)
                put("versionCode", extractVersionCode(info))
                put("lastUpdateTimeMs", lastUpdateTime)
                put("iconDataUrl", iconUrl)
            }
            invoke.resolve(response)
        }
    }

    @Command
    fun getLauncherStatus(invoke: Invoke) {
        try {
            val pm = activity.packageManager
            val homeIntent = Intent(Intent.ACTION_MAIN).apply {
                addCategory(Intent.CATEGORY_HOME)
            }
            val resolved = resolveActivityCompat(pm, homeIntent)
            val defaultHomePackage = resolved?.activityInfo?.packageName
            val isDefaultHome = defaultHomePackage == activity.packageName
            val canInstall = pm.canRequestPackageInstalls()
            val abis = Build.SUPPORTED_ABIS ?: emptyArray()
            val primaryAbi = abis.firstOrNull() ?: "arm64-v8a"
            val abiArray = JSArray()
            for (abi in abis) {
                abiArray.put(abi)
            }

            val response = JSObject().apply {
                put("isAndroid", true)
                put("isDefaultHome", isDefaultHome)
                put("canRequestPackageInstalls", canInstall)
                put("primaryAbi", primaryAbi)
                put("supportedAbis", abiArray)
            }
            invoke.resolve(response)
        } catch (err: Exception) {
            invoke.reject("Failed to query launcher status: ${err.message}")
        }
    }

    @Command
    fun openHomeSettings(invoke: Invoke) {
        try {
            val intent = Intent(Settings.ACTION_HOME_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            invoke.resolve(JSObject())
        } catch (_: Exception) {
            try {
                val fallback = Intent(Settings.ACTION_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                activity.startActivity(fallback)
                invoke.resolve(JSObject())
            } catch (err: Exception) {
                invoke.reject("Failed to open home settings: ${err.message}")
            }
        }
    }

    @Command
    fun openInstallPermissionSettings(invoke: Invoke) {
        try {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${activity.packageName}")
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            invoke.resolve(JSObject())
        } catch (err: Exception) {
            invoke.reject("Failed to open install permission settings: ${err.message}")
        }
    }

    @Command
    fun openAppInfo(invoke: Invoke) {
        val args = invoke.parseArgs(PackageNameArgs::class.java)
        if (args.packageName.isBlank()) {
            invoke.reject("packageName is required")
            return
        }
        try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:${args.packageName}")
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            invoke.resolve(JSObject())
        } catch (err: Exception) {
            invoke.reject("Failed to open app info: ${err.message}")
        }
    }

    @Command
    fun uninstallApp(invoke: Invoke) {
        val args = invoke.parseArgs(PackageNameArgs::class.java)
        if (args.packageName.isBlank()) {
            invoke.reject("packageName is required")
            return
        }
        try {
            val intent = Intent(
                Intent.ACTION_DELETE,
                Uri.parse("package:${args.packageName}")
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            invoke.resolve(JSObject())
        } catch (err: Exception) {
            invoke.reject("Failed to start uninstall for ${args.packageName}: ${err.message}")
        }
    }

    private fun getCachedIconDataUrl(
        pkg: String,
        lastUpdateTime: Long,
        loader: () -> Drawable?
    ): String? {
        val key = "$pkg:$lastUpdateTime"
        iconCache[key]?.let { return it }
        val drawable = loader() ?: return null
        val encoded = encodeDrawableToDataUrl(drawable) ?: return null
        iconCache[key] = encoded
        return encoded
    }

    private fun encodeDrawableToDataUrl(drawable: Drawable): String? {
        return try {
            val sizePx = 96
            val bitmap = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            drawable.setBounds(0, 0, sizePx, sizePx)
            drawable.draw(canvas)
            val stream = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 90, stream)
            bitmap.recycle()
            val base64 = Base64.encodeToString(stream.toByteArray(), Base64.NO_WRAP)
            "data:image/png;base64,$base64"
        } catch (_: Exception) {
            null
        }
    }

    private fun extractVersionCode(info: PackageInfo): Long {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
    }

    private fun queryActivitiesCompat(pm: PackageManager, intent: Intent): List<ResolveInfo> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(0L))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(intent, 0)
        }
    }

    private fun resolveActivityCompat(pm: PackageManager, intent: Intent): ResolveInfo? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.resolveActivity(
                intent,
                PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong())
            )
        } else {
            @Suppress("DEPRECATION")
            pm.resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY)
        }
    }

    private fun getPackageInfoCompat(pm: PackageManager, packageName: String): PackageInfo? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0L))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(packageName, 0)
            }
        } catch (_: PackageManager.NameNotFoundException) {
            null
        }
    }

    private fun getPackageArchiveInfoCompat(pm: PackageManager, path: String): PackageInfo? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageArchiveInfo(path, PackageManager.PackageInfoFlags.of(0L))
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageArchiveInfo(path, 0)
        }
    }
}
