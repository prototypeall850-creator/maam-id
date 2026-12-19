package com.ldjx.accountmanager

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor

class MaamVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.ldjx.accountmanager.action.VPN_START"
        const val ACTION_STOP = "com.ldjx.accountmanager.action.VPN_STOP"

        const val EXTRA_IPV4_ADDRESS = "ipv4Address"
        const val EXTRA_IPV4_PREFIX = "ipv4Prefix"
        const val EXTRA_IPV6_ADDRESS = "ipv6Address"
        const val EXTRA_IPV6_PREFIX = "ipv6Prefix"
        const val EXTRA_DNS_SERVER = "dnsServer"
        const val EXTRA_MTU = "mtu"
        const val EXTRA_SESSION_NAME = "sessionName"
        const val EXTRA_DISALLOWED_APPS = "disallowedApps"

        private const val CHANNEL_ID = "maam_vpn"
        private const val NOTIFICATION_ID = 4201

        @Volatile
        var pendingStartCallback: ((Int?, String?) -> Unit)? = null

        @Volatile
        var pendingStopCallback: (() -> Unit)? = null

        @Volatile
        var establishedFd: Int = -1
            private set

        fun buildStartIntent(context: Context): Intent =
            Intent(context, MaamVpnService::class.java).setAction(ACTION_START)

        fun buildStopIntent(context: Context): Intent =
            Intent(context, MaamVpnService::class.java).setAction(ACTION_STOP)
    }

    private var tunInterface: ParcelFileDescriptor? = null
    private var channelReady = false

    override fun onCreate() {
        super.onCreate()
        ensureNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopVpnInternal()
                return START_NOT_STICKY
            }
            else -> {
                startForegroundCompat()
                var errorMessage: String? = null
                val fd = try {
                    establishTun(intent).also { establishedFd = it }
                } catch (t: Throwable) {
                    errorMessage = t.message ?: "VPN start failed"
                    establishedFd = -1
                    closeTun()
                    -1
                }
                val callback = pendingStartCallback
                pendingStartCallback = null
                callback?.invoke(if (fd > 0) fd else null, errorMessage)
                if (fd <= 0) {
                    stopForegroundCompat()
                    stopSelf()
                }
            }
        }
        return START_STICKY
    }

    override fun onRevoke() {
        stopVpnInternal()
        super.onRevoke()
    }

    override fun onDestroy() {
        closeTun()
        super.onDestroy()
    }

    private fun establishTun(intent: Intent?): Int {
        closeTun()
        val ipv4Address = intent?.getStringExtra(EXTRA_IPV4_ADDRESS)?.takeIf { it.isNotBlank() } ?: "172.19.0.1"
        val ipv4Prefix = intent?.getIntExtra(EXTRA_IPV4_PREFIX, 30) ?: 30
        val ipv6Address = intent?.getStringExtra(EXTRA_IPV6_ADDRESS)?.takeIf { it.isNotBlank() }
        val ipv6Prefix = intent?.getIntExtra(EXTRA_IPV6_PREFIX, 126) ?: 126
        val dnsServer = intent?.getStringExtra(EXTRA_DNS_SERVER)?.takeIf { it.isNotBlank() } ?: "172.19.0.2"
        val mtu = intent?.getIntExtra(EXTRA_MTU, 9000) ?: 9000
        val sessionName = intent?.getStringExtra(EXTRA_SESSION_NAME)?.takeIf { it.isNotBlank() } ?: "MAAM VPN"
        val disallowedApps = intent?.getStringArrayExtra(EXTRA_DISALLOWED_APPS) ?: emptyArray()

        val builder = Builder()
            .setSession(sessionName)
            .setMtu(mtu)
            .addAddress(ipv4Address, ipv4Prefix)
            .addRoute("0.0.0.0", 0)
            .addDnsServer(dnsServer)
        if (!ipv6Address.isNullOrBlank()) {
            builder.addAddress(ipv6Address, ipv6Prefix)
            builder.addRoute("::", 0)
        }
        try {
            builder.addDisallowedApplication(packageName)
        } catch (_: Throwable) {
        }
        for (app in disallowedApps) {
            if (app.isBlank()) continue
            try {
                builder.addDisallowedApplication(app)
            } catch (_: Throwable) {
            }
        }
        val pfd = builder.establish()
            ?: throw IllegalStateException("VPN permission not granted or establish() failed")
        tunInterface = pfd
        return pfd.fd
    }

    private fun closeTun() {
        establishedFd = -1
        try {
            tunInterface?.close()
        } catch (_: Throwable) {
        }
        tunInterface = null
    }

    private fun stopVpnInternal() {
        closeTun()
        val startCallback = pendingStartCallback
        pendingStartCallback = null
        startCallback?.invoke(null, "VPN stopped")
        stopForegroundCompat()
        stopSelf()
        val stopCallback = pendingStopCallback
        pendingStopCallback = null
        stopCallback?.invoke()
    }

    private fun ensureNotificationChannel() {
        if (channelReady || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            channelReady = true
            return
        }
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(CHANNEL_ID, "MAAM VPN", NotificationManager.IMPORTANCE_LOW)
        channel.description = "VPN connection status"
        manager.createNotificationChannel(channel)
        channelReady = true
    }

    @Suppress("DEPRECATION")
    private fun buildNotification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        return builder
            .setContentTitle("MAAM VPN")
            .setContentText("VPN is active")
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setOngoing(true)
            .build()
    }

    private fun startForegroundCompat() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }
}
