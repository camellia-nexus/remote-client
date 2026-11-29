package com.camellia.remote

/**
 * Handle events from flutter
 * Request MediaProjection permission
 *
 * Inspired by [droidVNC-NG] https://github.com/bk138/droidVNC-NG
 */

import ffi.FFI

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.content.ClipboardManager
import android.net.Uri
import android.os.Bundle
import android.os.Build
import android.os.IBinder
import android.util.Log
import android.view.WindowManager
import android.media.MediaCodecInfo
import android.media.MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface
import android.media.MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420SemiPlanar
import android.media.MediaCodecList
import android.media.MediaFormat
import android.util.DisplayMetrics
import androidx.annotation.RequiresApi
import org.json.JSONArray
import org.json.JSONObject
import com.hjq.permissions.XXPermissions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread


class MainActivity : FlutterActivity() {
    companion object {
        var flutterMethodChannel: MethodChannel? = null
        private const val LOCAL_NETWORK_PERMISSION = "android.permission.ACCESS_LOCAL_NETWORK"
        private const val REQUEST_LOCAL_NETWORK_PERMISSION = 2003
        @Volatile
        private var _rdClipboardManager: RdClipboardManager? = null
        val rdClipboardManager: RdClipboardManager?
            get() = _rdClipboardManager

        @Synchronized
        fun getOrCreateRdClipboardManager(context: Context): RdClipboardManager {
            var manager = _rdClipboardManager
            if (manager == null) {
                val clipService = context.applicationContext.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                if (clipService != null) {
                    manager = RdClipboardManager(clipService)
                    _rdClipboardManager = manager
                    try {
                        FFI.setClipboardManager(manager)
                    } catch (e: Throwable) {
                        Log.e("MainActivity", "Failed to register RdClipboardManager with JNI", e)
                    }
                } else {
                    throw IllegalStateException("ClipboardService not available")
                }
            }
            return manager
        }

        @Synchronized
        fun cleanupClipboardManager() {
            try {
                _rdClipboardManager?.cleanup()
            } catch (e: Throwable) {
                Log.e("MainActivity", "Failed to cleanup RdClipboardManager", e)
            }
            _rdClipboardManager = null
            try {
                FFI.cleanupClipboardManager()
            } catch (e: Throwable) {
                Log.e("MainActivity", "Failed to cleanup JNI clipboard manager", e)
            }
        }
    }

    private val channelTag = "mChannel"
    private val logTag = "mMainActivity"
    private var mainService: MainService? = null

    private var isAudioStart = false
    private val audioRecordHandle = AudioRecordHandle(this, { false }, { isAudioStart })
    private var isBound = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (MainService.isReady) {
            bindMainService()
        }
        flutterMethodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            channelTag
        )
        initFlutterChannel(flutterMethodChannel!!)
        thread {
            try {
                setCodecInfo()
            } catch (e: Exception) {
                Log.e("MainActivity", "Failed to setCodecInfo: ${e.message}", e)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        flutterMethodChannel?.setMethodCallHandler(null)
        flutterMethodChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onResume() {
        super.onResume()
        val inputPer = InputService.isOpen
        activity.runOnUiThread {
            flutterMethodChannel?.invokeMethod(
                "on_state_changed",
                mapOf("name" to "input", "value" to inputPer.toString())
            )
        }
    }

    private fun requestMediaProjection() {
        val intent = Intent(this, PermissionRequestTransparentActivity::class.java).apply {
            action = ACT_REQUEST_MEDIA_PROJECTION
        }
        startActivityForResult(intent, REQ_INVOKE_PERMISSION_ACTIVITY_MEDIA_PROJECTION)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_INVOKE_PERMISSION_ACTIVITY_MEDIA_PROJECTION && resultCode == RES_FAILED) {
            flutterMethodChannel?.invokeMethod("on_media_projection_canceled", null)
        } else if (requestCode == REQ_OPEN_DOCUMENT_TREE) {
            if (resultCode == RESULT_OK && data?.data != null) {
                val uri = data.data!!
                val takeFlags: Int = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                try {
                    contentResolver.takePersistableUriPermission(uri, takeFlags)
                } catch (e: Exception) {
                    Log.e(logTag, "Failed to take persistable URI permission: ${e.message}", e)
                }
                val payload = mapOf(
                    "uri" to uri.toString(),
                    "name" to (uri.lastPathSegment ?: "Shared Folder"),
                    "result" to true
                )
                flutterMethodChannel?.invokeMethod("on_saf_root_granted", payload)
            } else {
                val payload = mapOf(
                    "result" to false
                )
                flutterMethodChannel?.invokeMethod("on_saf_root_granted", payload)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            getOrCreateRdClipboardManager(this)
        } catch (e: Exception) {
            Log.e(logTag, "Failed to initialize RdClipboardManager in onCreate", e)
        }
    }

    private val localNetworkPermissionWaiters = mutableListOf<MethodChannel.Result>()
    private val lanDiscoveryLock by lazy { LanMulticastLock(this, "LanDiscovery") }
    private val lanDiscoveryHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private val finishLanDiscovery = Runnable { lanDiscoveryLock.setEnabled(false) }

    private fun beginLanDiscovery() {
        lanDiscoveryLock.setEnabled(true)
        lanDiscoveryHandler.removeCallbacks(finishLanDiscovery)
        // The Rust browse window is three seconds. Allow time for FFI dispatch.
        lanDiscoveryHandler.postDelayed(finishLanDiscovery, 4_000L)
    }

    private fun requestLocalNetworkPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 37 || applicationInfo.targetSdkVersion < 37 ||
            checkSelfPermission(LOCAL_NETWORK_PERMISSION) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }

        localNetworkPermissionWaiters.add(result)
        if (localNetworkPermissionWaiters.size == 1) {
            try {
                requestPermissions(arrayOf(LOCAL_NETWORK_PERMISSION), REQUEST_LOCAL_NETWORK_PERMISSION)
            } catch (error: Exception) {
                Log.w(logTag, "Unable to request local network permission", error)
                completeLocalNetworkPermission(false)
            }
        }
    }

    private fun completeLocalNetworkPermission(granted: Boolean) {
        val waiters = localNetworkPermissionWaiters.toList()
        localNetworkPermissionWaiters.clear()
        waiters.forEach { it.success(granted) }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_LOCAL_NETWORK_PERMISSION) {
            completeLocalNetworkPermission(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        }
    }

    override fun onDestroy() {
        completeLocalNetworkPermission(false)
        lanDiscoveryHandler.removeCallbacks(finishLanDiscovery)
        lanDiscoveryLock.setEnabled(false)
        Log.e(logTag, "onDestroy")
        audioRecordHandle.destroy()
        unbindMainService()
        flutterMethodChannel?.setMethodCallHandler(null)
        flutterMethodChannel = null
        if (!MainService.isReady) {
            cleanupClipboardManager()
        }
        super.onDestroy()
    }

    private val serviceConnection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
            Log.d(logTag, "onServiceConnected")
            val binder = service as MainService.LocalBinder
            mainService = binder.getService()
            isBound = true
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            Log.d(logTag, "onServiceDisconnected")
            mainService = null
            isBound = false
        }
    }

    private fun bindMainService() {
        if (!isBound) {
            Intent(activity, MainService::class.java).also {
                try {
                    isBound = bindService(it, serviceConnection, Context.BIND_AUTO_CREATE)
                } catch (e: Exception) {
                    Log.e(logTag, "Failed to bind MainService: ${e.message}", e)
                    isBound = false
                }
            }
        }
    }

    private fun unbindMainService() {
        if (isBound) {
            try {
                unbindService(serviceConnection)
            } catch (e: Exception) {
                Log.w(logTag, "Failed to unbind MainService: ${e.message}")
            }
            isBound = false
            mainService = null
        }
    }

    private fun initFlutterChannel(flutterMethodChannel: MethodChannel) {
        flutterMethodChannel.setMethodCallHandler { call, result ->
            // make sure result will be invoked, otherwise flutter will await forever
            try {
                when (call.method) {
                    "request_local_network_permission" -> requestLocalNetworkPermission(result)
                    "begin_lan_discovery" -> {
                        beginLanDiscovery()
                        result.success(null)
                    }
                    "init_service" -> {
                        bindMainService()
                        if (MainService.isReady) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        requestMediaProjection()
                        result.success(true)
                    }
                    "start_capture" -> {
                        mainService?.let {
                            result.success(it.startCapture())
                    } ?: let {
                        result.success(false)
                    }
                }
                "stop_service" -> {
                    Log.d(logTag, "Stop service")
                    val service = mainService
                    if (service != null) {
                        service.destroy()
                        result.success(true)
                    } else {
                        FFI.stopServer()
                        stopService(Intent(this, MainService::class.java))
                        result.success(true)
                    }
                }
                "check_permission" -> {
                    if (call.arguments is String) {
                        result.success(XXPermissions.isGranted(context, call.arguments as String))
                    } else {
                        result.success(false)
                    }
                }
                "request_permission" -> {
                    if (call.arguments is String) {
                        requestPermission(context, call.arguments as String)
                        result.success(true)
                    } else if (call.arguments is Map<*, *>) {
                        val map = call.arguments as Map<*, *>
                        val type = map["type"] as? String ?: ""
                        val reqId = map["request_id"] as? String
                        if (type.isNotEmpty()) {
                            requestPermission(context, type, reqId)
                            result.success(true)
                        } else {
                            result.error("invalid_argument", "Permission type is empty", null)
                        }
                    } else {
                        result.error("invalid_argument", "Expected String or Map argument", null)
                    }
                }
                "saf_open_document_tree" -> {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                        flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                    }
                    startActivityForResult(intent, REQ_OPEN_DOCUMENT_TREE)
                    result.success(true)
                }
                "saf_list_persisted_roots" -> {
                    val list = contentResolver.persistedUriPermissions.map {
                        mapOf(
                            "uri" to it.uri.toString(),
                            "is_read" to it.isReadPermission,
                            "is_write" to it.isWritePermission,
                            "persisted_time" to it.persistedTime
                        )
                    }
                    result.success(list)
                }
                "saf_revoke_persisted_root" -> {
                    val uriStr = call.arguments as? String
                    if (uriStr != null) {
                        try {
                            val uri = Uri.parse(uriStr)
                            val releaseFlags: Int = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                            contentResolver.releasePersistableUriPermission(uri, releaseFlags)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("saf_error", "Failed to release URI permission: ${e.message}", null)
                        }
                    } else {
                        result.error("invalid_argument", "Expected URI string", null)
                    }
                }
                "saf_revoke_all_roots" -> {
                    val releaseFlags: Int = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    var count = 0
                    for (p in contentResolver.persistedUriPermissions) {
                        try {
                            contentResolver.releasePersistableUriPermission(p.uri, releaseFlags)
                            count++
                        } catch (e: Exception) {
                            Log.w(logTag, "Failed releasing URI: ${p.uri}", e)
                        }
                    }
                    result.success(count)
                }
                START_ACTION -> {
                    if (call.arguments is String) {
                        startAction(context, call.arguments as String)
                        result.success(true)
                    } else {
                        result.error("invalid_argument", "Expected String argument", null)
                    }
                }
                "check_video_permission" -> {
                    mainService?.let {
                        result.success(it.checkMediaPermission())
                    } ?: let {
                        result.success(false)
                    }
                }
                "check_service" -> {
                    Companion.flutterMethodChannel?.invokeMethod(
                        "on_state_changed",
                        mapOf("name" to "input", "value" to InputService.isOpen.toString())
                    )
                    Companion.flutterMethodChannel?.invokeMethod(
                        "on_state_changed",
                        mapOf("name" to "media", "value" to MainService.isReady.toString())
                    )
                    result.success(true)
                }
                "stop_input" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        InputService.ctx?.disableSelf()
                    } else {
                        InputService.ctx = null
                        Companion.flutterMethodChannel?.invokeMethod(
                            "on_state_changed",
                            mapOf("name" to "input", "value" to InputService.isOpen.toString())
                        )
                    }
                    result.success(true)
                }
                "cancel_notification" -> {
                    if (call.arguments is Int) {
                        val id = call.arguments as Int
                        mainService?.cancelNotification(id)
                        result.success(true)
                    } else {
                        result.error("invalid_argument", "Expected Int notification ID", null)
                    }
                }
                "enable_soft_keyboard" -> {
                    val enabled = (call.arguments as? Boolean)
                        ?: (call.argument<Boolean>("enabled"))
                    if (enabled == null) {
                        result.error("invalid_argument", "Expected Boolean argument", null)
                    } else {
                        if (enabled) {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM)
                        } else {
                            window.addFlags(WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM)
                        }
                        result.success(true)
                    }
                }
                "try_sync_clipboard" -> {
                    try {
                        getOrCreateRdClipboardManager(this).syncClipboard(true)
                    } catch (e: Exception) {
                        Log.w(logTag, "try_sync_clipboard failed: $e")
                    }
                    result.success(true)
                }
                GET_START_ON_BOOT_OPT -> {
                    val prefs = getSharedPreferences(KEY_SHARED_PREFERENCES, MODE_PRIVATE)
                    result.success(prefs.getBoolean(KEY_START_ON_BOOT_OPT, false))
                }
                SET_START_ON_BOOT_OPT -> {
                    if (call.arguments is Boolean) {
                        val prefs = getSharedPreferences(KEY_SHARED_PREFERENCES, MODE_PRIVATE)
                        val edit = prefs.edit()
                        edit.putBoolean(KEY_START_ON_BOOT_OPT, call.arguments as Boolean)
                        edit.apply()
                        result.success(true)
                    } else {
                        result.error("invalid_argument", "Expected Boolean argument", null)
                    }
                }
                SYNC_APP_DIR_CONFIG_PATH -> {
                    if (call.arguments is String) {
                        val prefs = getSharedPreferences(KEY_SHARED_PREFERENCES, MODE_PRIVATE)
                        val edit = prefs.edit()
                        edit.putString(KEY_APP_DIR_CONFIG_PATH, call.arguments as String)
                        edit.apply()
                        result.success(true)
                    } else {
                        result.error("invalid_argument", "Expected String argument", null)
                    }
                }
                GET_VALUE -> {
                    if (call.arguments is String) {
                        if (call.arguments == KEY_IS_SUPPORT_VOICE_CALL) {
                            result.success(isSupportVoiceCall())
                        } else {
                            result.error("-1", "No such key", null)
                        }
                    } else {
                        result.error("invalid_argument", "Expected String argument", null)
                    }
                }
                "on_voice_call_started" -> {
                    val res = onVoiceCallStarted()
                    result.success(res)
                }
                "on_voice_call_closed" -> {
                    val res = onVoiceCallClosed()
                    result.success(res)
                }
                else -> {
                    result.error("-1", "No such method", null)
                }
            }
        } catch (e: Exception) {
            Log.e(logTag, "Unhandled exception in method call ${call.method}: ${e.message}", e)
            result.error("internal_error", e.message, null)
        }
    }
    }

    private fun setCodecInfo() {
        val codecList = MediaCodecList(MediaCodecList.REGULAR_CODECS)
        val codecs = codecList.codecInfos
        val codecArray = JSONArray()

        val windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val wh = getScreenSize(windowManager)
        var w = wh.first
        var h = wh.second
        val align = 64
        w = (w + align - 1) / align * align
        h = (h + align - 1) / align * align
        codecs.forEach { codec ->
            val codecObject = JSONObject()
            codecObject.put("name", codec.name)
            codecObject.put("is_encoder", codec.isEncoder)
            var hw: Boolean? = null;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                hw = codec.isHardwareAccelerated
            } else {
                // https://chromium.googlesource.com/external/webrtc/+/HEAD/sdk/android/src/java/org/webrtc/MediaCodecUtils.java#29
                // https://chromium.googlesource.com/external/webrtc/+/master/sdk/android/api/org/webrtc/HardwareVideoEncoderFactory.java#229
                if (listOf("OMX.google.", "OMX.SEC.", "c2.android").any { codec.name.startsWith(it, true) }) {
                    hw = false
                } else if (listOf("c2.qti", "OMX.qcom.video", "OMX.Exynos", "OMX.hisi", "OMX.MTK", "OMX.Intel", "OMX.Nvidia").any { codec.name.startsWith(it, true) }) {
                    hw = true
                }
            }
            if (hw != true) {
                return@forEach
            }
            codecObject.put("hw", hw)
            var mime_type = ""
            codec.supportedTypes.forEach { type ->
                if (listOf("video/avc", "video/hevc").contains(type)) { // "video/x-vnd.on2.vp8", "video/x-vnd.on2.vp9", "video/av01"
                    mime_type = type;
                }
            }
            if (mime_type.isNotEmpty()) {
                codecObject.put("mime_type", mime_type)
                val caps = codec.getCapabilitiesForType(mime_type)
                val videoCapabilities = caps.videoCapabilities ?: return@forEach
                if (codec.isEncoder) {
                    // Encoder's max_height and max_width are interchangeable
                    if (!videoCapabilities.isSizeSupported(w,h) && !videoCapabilities.isSizeSupported(h,w)) {
                        return@forEach
                    }
                }
                codecObject.put("min_width", videoCapabilities.supportedWidths.lower)
                codecObject.put("max_width", videoCapabilities.supportedWidths.upper)
                codecObject.put("min_height", videoCapabilities.supportedHeights.lower)
                codecObject.put("max_height", videoCapabilities.supportedHeights.upper)
                val surface = caps.colorFormats.contains(COLOR_FormatSurface);
                codecObject.put("surface", surface)
                val nv12 = caps.colorFormats.contains(COLOR_FormatYUV420SemiPlanar)
                codecObject.put("nv12", nv12)
                if (!(nv12 || surface)) {
                    return@forEach
                }
                codecObject.put("min_bitrate", videoCapabilities.bitrateRange.lower / 1000)
                codecObject.put("max_bitrate", videoCapabilities.bitrateRange.upper / 1000)
                if (!codec.isEncoder) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        codecObject.put("low_latency", caps.isFeatureSupported(MediaCodecInfo.CodecCapabilities.FEATURE_LowLatency))
                    }
                }
                if (!codec.isEncoder) {
                    return@forEach
                }
                codecArray.put(codecObject)
            }
        }
        val result = JSONObject()
        result.put("version", Build.VERSION.SDK_INT)
        result.put("w", w)
        result.put("h", h)
        result.put("codecs", codecArray)
        FFI.setCodecInfo(result.toString())
    }

    private fun onVoiceCallStarted(): Boolean {
        var ok = false
        mainService?.let {
            ok = it.onVoiceCallStarted()
        } ?: let {
            isAudioStart = true
            ok = audioRecordHandle.onVoiceCallStarted(null)
        }
        if (!ok) {
            // Rarely happens, So we just add log and msgbox here.
            Log.e(logTag, "onVoiceCallStarted fail")
            flutterMethodChannel?.invokeMethod("msgbox", mapOf(
                "type" to "custom-nook-nocancel-hasclose-error",
                "title" to "Voice call",
                "text" to "Failed to start voice call."))
        } else {
            Log.d(logTag, "onVoiceCallStarted success")
        }
        return ok
    }

    private fun onVoiceCallClosed(): Boolean {
        var ok = false
        mainService?.let {
            ok = it.onVoiceCallClosed()
        } ?: let {
            isAudioStart = false
            ok = audioRecordHandle.onVoiceCallClosed(null)
        }
        if (!ok) {
            // Rarely happens, So we just add log and msgbox here.
            Log.e(logTag, "onVoiceCallClosed fail")
            flutterMethodChannel?.invokeMethod("msgbox", mapOf(
                "type" to "custom-nook-nocancel-hasclose-error",
                "title" to "Voice call",
                "text" to "Failed to stop voice call."))
        } else {
            Log.d(logTag, "onVoiceCallClosed success")
        }
        return ok
    }

    override fun onStop() {
        super.onStop()
        val disableFloatingWindow = FFI.getLocalOption("disable-floating-window") == "Y"
        if (!disableFloatingWindow && MainService.isReady) {
            try {
                startService(Intent(this, FloatingWindowService::class.java))
            } catch (e: Exception) {
                Log.w(logTag, "startService FloatingWindowService failed: $e")
            }
        }
    }

    override fun onStart() {
        super.onStart()
        stopService(Intent(this, FloatingWindowService::class.java))
    }
}
