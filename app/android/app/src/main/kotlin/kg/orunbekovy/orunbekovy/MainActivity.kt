package kg.orunbekovy.orunbekovy

import android.annotation.SuppressLint
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Окно приложения + канал «power»: экономия батареи и автозапуск.
 * Нужен, чтобы геолокация и уведомления работали всегда, даже когда приложение закрыто:
 * без этого Android (особенно Xiaomi, Huawei, Honor, OPPO, vivo, Samsung) усыпляет службу.
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orunbekovy/power")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "batteryUnrestricted" -> result.success(batteryUnrestricted())
                    "askBatteryUnrestricted" -> result.success(askBatteryUnrestricted())
                    "openAutostart" -> result.success(openAutostart())
                    "openAppSettings" -> result.success(openAppDetails())
                    "manufacturer" -> result.success(Build.MANUFACTURER ?: "")
                    else -> result.notImplemented()
                }
            }
    }

    /** Приложению разрешено работать без ограничений батареи */
    private fun batteryUnrestricted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    /** Системный вопрос «Разрешить работу в фоне без ограничений?» */
    @SuppressLint("BatteryLife")
    private fun askBatteryUnrestricted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return tryStart(
            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                .setData(Uri.parse("package:$packageName"))
        ) || tryStart(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) ||
            openAppDetails()
    }

    /** Экран автозапуска у оболочек, которые сами закрывают приложения в фоне */
    private fun openAutostart(): Boolean {
        val screens = listOf(
            // Xiaomi, Redmi, POCO
            "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
            // Huawei
            "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            "com.huawei.systemmanager" to "com.huawei.systemmanager.optimize.process.ProtectActivity",
            // Honor
            "com.hihonor.systemmanager" to "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            // OPPO, realme, OnePlus
            "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.startupapp.StartupAppListActivity",
            "com.oplus.battery" to "com.oplus.startupapp.view.StartupAppListActivity",
            // vivo, iQOO
            "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
            "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager",
            // Samsung: «Батарея» → «Приложения без ограничений»
            "com.samsung.android.lool" to "com.samsung.android.sm.battery.ui.BatteryActivity",
            // Asus
            "com.asus.mobilemanager" to "com.asus.mobilemanager.autostart.AutoStartActivity",
        )
        for ((pkg, cls) in screens) {
            if (tryStart(Intent().setComponent(ComponentName(pkg, cls)))) return true
        }
        return openAppDetails()
    }

    /** Настройки приложения: разрешения, батарея, уведомления */
    private fun openAppDetails(): Boolean = tryStart(
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
            .setData(Uri.parse("package:$packageName"))
    )

    private fun tryStart(i: Intent): Boolean = try {
        startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (e: Exception) {
        false
    }
}
