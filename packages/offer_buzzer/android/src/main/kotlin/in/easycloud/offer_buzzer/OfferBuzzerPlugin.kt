package `in`.easycloud.offer_buzzer

import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class OfferBuzzerPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var appContext: Context? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(
            binding.binaryMessenger,
            "in.easycloud.sheetal_partner/offer_buzzer",
        ).also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        appContext = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val context = appContext
        if (context == null) {
            result.error("no_context", "Offer buzzer is not attached", null)
            return
        }
        when (call.method) {
            "start" -> {
                startService(context)
                result.success(null)
            }
            "stop" -> {
                stopService(context)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun startService(context: Context) {
        val intent = Intent(context, StoreBuzzerService::class.java).setAction(
            StoreBuzzerService.ACTION_START,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent)
        } else {
            context.startService(intent)
        }
    }

    private fun stopService(context: Context) {
        context.stopService(Intent(context, StoreBuzzerService::class.java))
    }
}
