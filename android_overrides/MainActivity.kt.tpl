@PACKAGE@

import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "ms_app/native"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                val path = call.argument<String>("path")
                when (call.method) {
                    "installApk" -> result.success(if (path == null) false else installApk(path))
                    "openFile" -> result.success(if (path == null) false else openFile(path))
                    "getRefreshRate" -> result.success(currentRefreshRate())
                    "setHighRefreshRate" -> result.success(setHighRefreshRate())
                    "setAutoRefreshRate" -> result.success(setAutoRefreshRate())
                    "getBaseApkPath" -> result.success(applicationInfo.sourceDir)
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun currentRefreshRate(): Double =
        windowManager.defaultDisplay.refreshRate.toDouble()

    /** 同分辨率下选择系统声明的最高刷新率：自动适配 90/120/144Hz 等设备。 */
    private fun setHighRefreshRate(): Double {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return currentRefreshRate()
        @Suppress("DEPRECATION")
        val display = windowManager.defaultDisplay
        val modes = display.supportedModes
        if (modes.isEmpty()) return currentRefreshRate()
        val activeId = window.attributes.preferredDisplayModeId
        val active = modes.firstOrNull { it.modeId == activeId }
            ?: modes.maxByOrNull { it.physicalWidth * it.physicalHeight }
        val candidates: List<android.view.Display.Mode> = if (active == null) modes.toList()
        else modes.filter {
            it.physicalWidth == active.physicalWidth && it.physicalHeight == active.physicalHeight
        }
        val best = (if (candidates.isEmpty()) modes.toList() else candidates)
            .maxByOrNull { it.refreshRate } ?: return currentRefreshRate()
        val attrs = window.attributes
        attrs.preferredDisplayModeId = best.modeId
        window.attributes = attrs
        return best.refreshRate.toDouble()
    }

    private fun setAutoRefreshRate(): Double {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val attrs = window.attributes
            attrs.preferredDisplayModeId = 0
            window.attributes = attrs
        }
        return currentRefreshRate()
    }

    private fun uriFor(path: String): Uri {
        val file = File(path)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        } else {
            Uri.fromFile(file)
        }
    }

    private fun installApk(path: String): Boolean = try {
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uriFor(path), "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(intent)
        true
    } catch (_: Exception) {
        false
    }

    private fun openFile(path: String): Boolean = try {
        val ext = path.substringAfterLast('.', "").lowercase()
        val mime = when (ext) {
            "mp3" -> "audio/mpeg"
            "flac" -> "audio/flac"
            "m4a", "mp4" -> "audio/mp4"
            "ogg" -> "audio/ogg"
            else -> "*/*"
        }
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uriFor(path), mime)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(intent)
        true
    } catch (_: Exception) {
        false
    }
}
