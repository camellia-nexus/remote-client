package com.camellia.remote

import android.content.Context
import android.net.wifi.WifiManager
import android.util.Log

internal class LanMulticastLock(private val context: Context, private val tag: String) {
    private var lock: WifiManager.MulticastLock? = null

    @Synchronized
    fun setEnabled(enabled: Boolean) {
        if (enabled && lock == null) {
            val wifi = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            try {
                lock = wifi?.createMulticastLock(tag)?.apply { acquire() }
            } catch (error: SecurityException) {
                Log.w(tag, "Wi-Fi multicast unavailable", error)
            }
        } else if (!enabled) {
            lock?.release()
            lock = null
        }
    }
}
