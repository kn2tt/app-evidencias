package com.example.app_evidencias

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val navigationChannel =
        "com.example.app_evidencias/navigation"

    override fun configureFlutterEngine(
        flutterEngine: FlutterEngine
    ) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            navigationChannel
        ).setMethodCallHandler { call, result ->

            when (call.method) {
                "moveTaskToBack" -> {
                    result.success(moveTaskToBack(true))
                }

                else -> {
                    result.notImplemented()
                }
            }
        }
    }
}
