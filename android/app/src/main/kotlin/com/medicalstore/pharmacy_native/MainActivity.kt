package com.medicalstore.pharmacy_native

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.pm.PackageManager
import android.os.Build.VERSION_CODES
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.Executors

/**
 * جسر الطباعة مع أندرويد: بلوتوث (SPP) و USB host.
 *
 * الأذونات بتتطلب وقت الاستخدام (وقت الطباعة) مش عند التثبيت.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "pharmacy_native/printer"
    private val sppUuid: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    private val io = Executors.newSingleThreadExecutor()
    private val REQ_NOTIFICATIONS = 2002

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        intent?.getStringExtra("alert_payload")?.let { pendingAlertPayload = it }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pharmacy_native/updater")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "downloadAndInstall" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrEmpty()) {
                            result.error("bad_args", "لينك التنزيل ناقص", null)
                        } else {
                            startApkDownload(url, result)
                        }
                    }
                    "canInstallPackages" -> result.success(canInstallPackages())
                    "openInstallSettings" -> {
                        openInstallSettings()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "bluetooth.list" -> listBluetooth(result)
                    "bluetooth.write" -> {
                        val address = call.argument<String>("address")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (address == null || bytes == null) {
                            result.error("bad_args", "العنوان أو البيانات ناقصة", null)
                        } else {
                            writeBluetooth(address, bytes, result)
                        }
                    }
                    "system.print" -> {
                        val text = call.argument<String>("text")
                        if (text.isNullOrEmpty()) {
                            result.error("bad_args", "مفيش نص للطباعة", null)
                        } else {
                            printViaSystem(text, result)
                        }
                    }
                    "usb.list" -> listUsb(result)
                    "usb.write" -> {
                        val deviceId = call.argument<Int>("deviceId")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (deviceId == null || bytes == null) {
                            result.error("bad_args", "الجهاز أو البيانات ناقصة", null)
                        } else {
                            writeUsb(deviceId, bytes, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        val notificationsChannelInstance = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, notificationsChannel)
        notificationsMethodChannel = notificationsChannelInstance
        notificationsChannelInstance
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "notify.permission" -> result.success(ensureNotificationPermission())
                    "notify.show" -> {
                        val title = call.argument<String>("title") ?: "نظام الصيدلية"
                        val body = call.argument<String>("body") ?: ""
                        val id = call.argument<Int>("id") ?: 1
                        val payload = call.argument<String>("payload") ?: ""
                        showNotification(title, body, id, payload)
                        result.success(true)
                    }
                    // الضغط على الإشعار بيوصل هنا لو التطبيق كان مقفول.
                    "notify.initial" -> {
                        val payload = pendingAlertPayload
                        pendingAlertPayload = null
                        result.success(payload)
                    }
                    "notify.cancelAll" -> {
                        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                        manager.cancelAll()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private val notificationsChannel = "pharmacy_native/notifications"
    private val channelId = "pharmacy_alerts"
    private var pendingAlertPayload: String? = null
    private var notificationsMethodChannel: MethodChannel? = null

    /** بيطلب إذن الإشعارات (أندرويد ١٣+) ويرجّع الحالة النهائية. */
    private fun ensureNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < 33) return true
        val granted = ContextCompat.checkSelfPermission(this, "android.permission.POST_NOTIFICATIONS") ==
            PackageManager.PERMISSION_GRANTED
        if (!granted) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf("android.permission.POST_NOTIFICATIONS"),
                REQ_NOTIFICATIONS
            )
        }
        return granted
    }

    /// الضغط على إشعار بيفتح التطبيق على نفس الشاشة (payload = نوع التنبيه + الصنف).
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val payload = intent.getStringExtra("alert_payload")
        if (!payload.isNullOrEmpty()) {
            notificationsMethodChannel?.invokeMethod("notify.tapped", payload)
        }
    }

    @Suppress("DEPRECATION")
    private fun showNotification(title: String, body: String, id: Int, payload: String = "") {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= VERSION_CODES.O) {
            val channel = NotificationChannel(channelId, "تنبيهات الصيدلية", NotificationManager.IMPORTANCE_DEFAULT)
            channel.description = "نواقص، صلاحيات، فروق عهدة، ومزامنة"
            manager.createNotificationChannel(channel)
        }
        val builder = if (Build.VERSION.SDK_INT >= VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            Notification.Builder(this)
        }
        val launch = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("alert_payload", payload)
        }
        val pending = PendingIntent.getActivity(
            this,
            id,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        builder.setContentTitle(title)
            .setContentText(body)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentIntent(pending)
            .setAutoCancel(true)
        try {
            manager.notify(id, builder.build())
        } catch (e: SecurityException) {
            // الإذن مش ممنوح — التنبيه لسه بيظهر جوه التطبيق
        }
    }

    private fun hasBluetoothPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun requestBluetoothPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
                REQ_BLUETOOTH
            )
        }
    }

    /**
     * طباعة من نظام أندرويد نفسه: بنحمّل نص الإيصال في WebView مخفي وبناخد
     * PrintDocumentAdapter بتاعه، فبتفتح نافذة الطباعة (أو الطابعة الافتراضية).
     */
    private fun printViaSystem(text: String, result: MethodChannel.Result) {
        runOnUiThread {
            try {
                val printManager = getSystemService(Context.PRINT_SERVICE) as android.print.PrintManager
                val webView = android.webkit.WebView(this)
                val html = "<html><head><meta charset=\"utf-8\">" +
                    "<style>body{font-family:monospace;font-size:12px;white-space:pre-wrap;direction:rtl;padding:8px}</style>" +
                    "</head><body>" + android.text.TextUtils.htmlEncode(text) + "</body></html>"
                webView.webViewClient = object : android.webkit.WebViewClient() {
                    override fun onPageFinished(view: android.webkit.WebView, url: String) {
                        try {
                            val adapter = view.createPrintDocumentAdapter("PharmacyReceipt")
                            val attrs = android.print.PrintAttributes.Builder().build()
                            printManager.print("PharmacyReceipt", adapter, attrs)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("system_print", e.message ?: "فشلت الطباعة", null)
                        }
                    }
                }
                webView.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null)
            } catch (e: Exception) {
                result.error("system_print", e.message ?: "فشلت الطباعة", null)
            }
        }
    }

    private fun listBluetooth(result: MethodChannel.Result) {
        val adapter = (getSystemService(Context.BLUETOOTH_SERVICE) as? android.bluetooth.BluetoothManager)?.adapter
        if (adapter == null) {
            result.error("no_bluetooth", "الجهاز ده مفيهوش بلوتوث", null)
            return
        }
        if (!hasBluetoothPermission()) {
            requestBluetoothPermission()
            result.error("permission_denied", "محتاج إذن البلوتوث — وافق عليه وحاول تاني", null)
            return
        }
        try {
            val devices = adapter.bondedDevices ?: emptySet<BluetoothDevice>()
            val rows = devices.map { d ->
                mapOf(
                    "name" to (d.name ?: "طابعة بلوتوث"),
                    "address" to d.address
                )
            }
            result.success(rows)
        } catch (e: SecurityException) {
            result.error("permission_denied", "محتاج إذن البلوتوث", null)
        } catch (e: Exception) {
            result.error("bluetooth_error", e.message ?: "خطأ بلوتوث", null)
        }
    }

    private fun writeBluetooth(address: String, bytes: ByteArray, result: MethodChannel.Result) {
        if (!hasBluetoothPermission()) {
            requestBluetoothPermission()
            result.error("permission_denied", "محتاج إذن البلوتوث — وافق عليه وحاول تاني", null)
            return
        }
        io.execute {
            var socket: BluetoothSocket? = null
            try {
                val adapter = (getSystemService(Context.BLUETOOTH_SERVICE) as? android.bluetooth.BluetoothManager)?.adapter
                val device = adapter?.getRemoteDevice(address)
                if (device == null) {
                    runOnUiThread { result.error("not_found", "الطابعة مش متاحة", null) }
                    return@execute
                }
                socket = device.createRfcommSocketToServiceRecord(sppUuid)
                adapter.cancelDiscovery()
                socket.connect()
                val out: OutputStream = socket.outputStream
                out.write(bytes)
                out.flush()
                runOnUiThread { result.success(true) }
            } catch (e: Exception) {
                runOnUiThread { result.error("bluetooth_write", e.message ?: "فشلت الطباعة", null) }
            } finally {
                try { socket?.close() } catch (_: Exception) {}
            }
        }
    }

    private fun listUsb(result: MethodChannel.Result) {
        val manager = getSystemService(Context.USB_SERVICE) as? UsbManager
        if (manager == null) {
            result.error("no_usb", "USB غير متاح", null)
            return
        }
        val rows = manager.deviceList.values.map { d ->
            mapOf(
                "name" to (d.productName ?: d.deviceName),
                "deviceId" to d.deviceId.toString()
            )
        }
        result.success(rows)
    }

    private fun writeUsb(deviceId: Int, bytes: ByteArray, result: MethodChannel.Result) {
        val manager = getSystemService(Context.USB_SERVICE) as? UsbManager
        if (manager == null) {
            result.error("no_usb", "USB غير متاح", null)
            return
        }
        val device: UsbDevice? = manager.deviceList.values.firstOrNull { it.deviceId == deviceId }
        if (device == null) {
            result.error("not_found", "الطابعة مش موصولة", null)
            return
        }
        if (!manager.hasPermission(device)) {
            result.error("permission_denied", "وافق على إذن USB للطابعة وحاول تاني", null)
            return
        }
        io.execute {
            var connection: android.hardware.usb.UsbDeviceConnection? = null
            try {
                val iface = (0 until device.interfaceCount)
                    .map { device.getInterface(it) }
                    .firstOrNull { it.interfaceClass == UsbConstants.USB_CLASS_PRINTER }
                    ?: device.getInterface(0)
                val endpoint = (0 until iface.endpointCount)
                    .map { iface.getEndpoint(it) }
                    .firstOrNull { it.direction == UsbConstants.USB_DIR_OUT }
                if (endpoint == null) {
                    runOnUiThread { result.error("no_endpoint", "الطابعة مفيهاش منفذ كتابة", null) }
                    return@execute
                }
                connection = manager.openDevice(device)
                if (connection == null) {
                    runOnUiThread { result.error("usb_open", "مقدرتش أفتح الطابعة", null) }
                    return@execute
                }
                connection.claimInterface(iface, true)
                val sent = connection.bulkTransfer(endpoint, bytes, bytes.size, 5000)
                if (sent < 0) {
                    runOnUiThread { result.error("usb_write", "الطابعة رفضت البيانات", null) }
                } else {
                    runOnUiThread { result.success(true) }
                }
            } catch (e: Exception) {
                runOnUiThread { result.error("usb_write", e.message ?: "فشلت الطباعة", null) }
            } finally {
                try { connection?.close() } catch (_: Exception) {}
            }
        }
    }

    // ===== تحديث التطبيق داخل التطبيق =====
    private var downloadId: Long = -1
    private var pendingInstallPath: String? = null

    private fun canInstallPackages(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    private fun openInstallSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                startActivity(
                    Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES)
                        .setData(android.net.Uri.parse("package:$packageName"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            } catch (_: Exception) {
            }
        }
    }

    private fun startApkDownload(url: String, result: MethodChannel.Result) {
        try {
            val request = android.app.DownloadManager.Request(android.net.Uri.parse(url))
            request.setTitle("تحديث نظام الصيدلية")
            request.setDescription("بيتنزل التحديث…")
            request.setNotificationVisibility(
                android.app.DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED
            )
            request.setDestinationInExternalFilesDir(this, null, "pharmacy_update.apk")
            val manager = getSystemService(Context.DOWNLOAD_SERVICE) as android.app.DownloadManager
            downloadId = manager.enqueue(request)
            result.success("بيتنزل التحديث… هيطلب منك تسمح بالتثبيت أول مرة")
        } catch (e: Exception) {
            result.error("download_failed", e.message ?: "فشل التنزيل", null)
        }
    }

    /// فتح مثبّت الأندرويد لملف الـAPK اللي اتنزّل.
    private fun installApk(path: String) {
        try {
            val file = java.io.File(path)
            if (!file.exists()) return
            val uri = androidx.core.content.FileProvider.getUriForFile(
                this, "$packageName.fileprovider", file
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(intent)
        } catch (_: Exception) {
        }
    }

    override fun onResume() {
        super.onResume()
        // لو التنزيل خلص، بنفتح المثبّت.
        if (downloadId != -1L) {
            val manager = getSystemService(Context.DOWNLOAD_SERVICE) as android.app.DownloadManager
            val cursor = manager.query(android.app.DownloadManager.Query().setFilterById(downloadId))
            cursor.use {
                if (it.moveToFirst()) {
                    val status = it.getInt(it.getColumnIndexOrThrow(android.app.DownloadManager.COLUMN_STATUS))
                    if (status == android.app.DownloadManager.STATUS_SUCCESSFUL) {
                        val localUri = it.getString(
                            it.getColumnIndexOrThrow(android.app.DownloadManager.COLUMN_LOCAL_URI)
                        )
                        downloadId = -1L
                        localUri?.let { u ->
                            val path = android.net.Uri.parse(u).path
                            if (path != null) {
                                pendingInstallPath = path
                                installApk(path)
                            }
                        }
                    } else if (status == android.app.DownloadManager.STATUS_FAILED) {
                        downloadId = -1L
                    }
                }
            }
        }
    }

    companion object {
        private const val REQ_BLUETOOTH = 4101
    }
}
