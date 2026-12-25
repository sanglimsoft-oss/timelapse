package app.timelapse

import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.StatFs
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "timelapse/device")
            .setMethodCallHandler { call, result -> handle(call, result) }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(status())
            "keepAwake" -> {
                val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (call.argument<Boolean>("on") == true) {
                    window.addFlags(flag)
                } else {
                    window.clearFlags(flag)
                }
                result.success(null)
            }
            "dim" -> {
                val attributes = window.attributes
                attributes.screenBrightness =
                    if (call.argument<Boolean>("on") == true) 0.01f
                    else WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                window.attributes = attributes
                result.success(null)
            }
            "encode" -> background(result) {
                val size = VideoWriter.encode(
                    call.argument<List<String>>("frames")!!,
                    call.argument<String>("output")!!,
                    call.argument<Int>("width")!!,
                    call.argument<Int>("height")!!,
                    call.argument<Int>("shortSide")!!,
                    call.argument<Int>("fps")!!,
                    call.argument<Int>("bitrate")!!,
                )
                mapOf("width" to size.first, "height" to size.second)
            }
            "join" -> background(result) {
                VideoWriter.join(
                    call.argument<List<String>>("inputs")!!,
                    call.argument<String>("output")!!,
                )
                null
            }
            else -> result.notImplemented()
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Throwable) {
                main.post { result.error("video", e.toString(), null) }
            }
        }
    }

    private fun status(): Map<String, Any> {
        val battery = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val plugged = battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        var thermal = 0
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val power = getSystemService(POWER_SERVICE) as PowerManager
            thermal = when (power.currentThermalStatus) {
                PowerManager.THERMAL_STATUS_NONE -> 0
                PowerManager.THERMAL_STATUS_LIGHT,
                PowerManager.THERMAL_STATUS_MODERATE -> 1
                PowerManager.THERMAL_STATUS_SEVERE -> 2
                else -> 3
            }
        }
        return mapOf(
            "freeBytes" to StatFs(filesDir.path).availableBytes,
            "battery" to if (level < 0 || scale <= 0) 100 else level * 100 / scale,
            "charging" to (plugged != 0),
            "thermal" to thermal,
        )
    }
}
