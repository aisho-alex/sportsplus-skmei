package com.sportplus.sportplus

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import java.util.ArrayDeque
import java.util.UUID

@SuppressLint("MissingPermission")
class WatchConnectionRuntime private constructor(context: Context) {
    private val appContext = context.applicationContext
    val store = WatchNativeStore(appContext)

    private val worker = HandlerThread("watch-ble").apply { start() }
    private val handler = Handler(worker.looper)
    private val bluetoothManager = appContext.getSystemService(BluetoothManager::class.java)
    private val adapter: BluetoothAdapter? get() = bluetoothManager.adapter

    @Volatile
    private var service: WatchConnectionService? = null

    @Volatile
    private var connectionEvent: Map<String, Any?> = mapOf(
        "type" to "connectionState",
        "state" to "disconnected",
    )

    private var gatt: BluetoothGatt? = null
    private var writeCharacteristic: BluetoothGattCharacteristic? = null
    private var notifyCharacteristic: BluetoothGattCharacteristic? = null
    private var currentDevice: NativeWatchDevice? = null
    private var currentState = "disconnected"
    private var messagePush = false
    private var echoCompatibility = false
    private var session = 0
    private var userDisconnected = false
    private var reconnectScheduled = false
    private var initialConnectTimeout: Runnable? = null

    private var handshakeOpcode: Int? = null
    private var handshakeAttempt = 0
    private var handshakeTimeout: Runnable? = null
    private var rxBuffer = ByteArray(0)

    private val writes = ArrayDeque<PendingWrite>()
    private var writeInFlight = false

    private var scanner: BluetoothLeScanner? = null
    private var isScanning = false
    private var scanStopTimeout: Runnable? = null

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            handler.post {
                if (!isScanning) return@post
                try {
                    val name = result.scanRecord?.deviceName ?: result.device.name ?: return@post
                    if (name.isBlank()) return@post
                    WatchEvents.post(
                        mapOf(
                            "type" to "deviceFound",
                            "device" to mapOf(
                                "id" to result.device.address,
                                "name" to name,
                                "rssi" to result.rssi,
                            ),
                        ),
                    )
                } catch (error: SecurityException) {
                    stopScanLocked()
                    postError("Нет разрешения Bluetooth на чтение устройства: ${error.message}")
                }
            }
        }

        override fun onScanFailed(errorCode: Int) {
            handler.post {
                isScanning = false
                WatchEvents.post(mapOf("type" to "scanState", "isScanning" to false))
                postError("Не удалось запустить сканирование BLE: код $errorCode")
            }
        }
    }

    private val bluetoothReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != BluetoothAdapter.ACTION_STATE_CHANGED) return
            val state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)
            handler.post {
                when (state) {
                    BluetoothAdapter.STATE_ON -> {
                        if (currentState == "reconnecting" && gatt == null) {
                            val device = currentDevice
                            if (device != null) openGattLocked(device, direct = false)
                        }
                    }
                    BluetoothAdapter.STATE_OFF,
                    BluetoothAdapter.STATE_TURNING_OFF -> {
                        if (currentDevice != null && !userDisconnected) {
                            recoverLocked("Bluetooth выключен")
                        }
                    }
                }
            }
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(
            callbackGatt: BluetoothGatt,
            status: Int,
            newState: Int,
        ) {
            handler.post {
                if (callbackGatt !== gatt) return@post
                initialConnectTimeout?.let { handler.removeCallbacks(it) }
                initialConnectTimeout = null
                if (status == BluetoothGatt.GATT_SUCCESS &&
                    newState == BluetoothProfile.STATE_CONNECTED
                ) {
                    reconnectScheduled = false
                    if (!callbackGatt.discoverServices()) {
                        recoverLocked("Не удалось запустить обнаружение сервисов")
                    }
                } else {
                    recoverLocked("Соединение разорвано (GATT $status)")
                }
            }
        }

        override fun onServicesDiscovered(callbackGatt: BluetoothGatt, status: Int) {
            handler.post {
                if (callbackGatt !== gatt) return@post
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    recoverLocked("Ошибка обнаружения сервисов: $status")
                    return@post
                }
                val service = callbackGatt.getService(UUID.fromString(WatchProtocol.SERVICE_UUID))
                val write = service?.getCharacteristic(UUID.fromString(WatchProtocol.WRITE_UUID))
                val notify = service?.getCharacteristic(UUID.fromString(WatchProtocol.NOTIFY_UUID))
                if (write == null || notify == null) {
                    recoverLocked("Сервисы Sports+ временно недоступны; повтор подключения")
                    return@post
                }
                writeCharacteristic = write
                notifyCharacteristic = notify
                if (!callbackGatt.setCharacteristicNotification(notify, true)) {
                    recoverLocked("Не удалось включить уведомления FFF7")
                    return@post
                }
                val descriptor = notify.getDescriptor(UUID.fromString(WatchProtocol.CCCD_UUID))
                if (descriptor == null) {
                    recoverLocked("У FFF7 отсутствует CCCD")
                    return@post
                }
                val started = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    callbackGatt.writeDescriptor(
                        descriptor,
                        BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE,
                    ) == BluetoothStatusCodes.SUCCESS
                } else {
                    @Suppress("DEPRECATION")
                    descriptor.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    @Suppress("DEPRECATION")
                    callbackGatt.writeDescriptor(descriptor)
                }
                if (!started) recoverLocked("Не удалось записать CCCD")
            }
        }

        override fun onDescriptorWrite(
            callbackGatt: BluetoothGatt,
            descriptor: BluetoothGattDescriptor,
            status: Int,
        ) {
            handler.post {
                if (callbackGatt !== gatt) return@post
                if (descriptor.characteristic.uuid != notifyCharacteristic?.uuid) return@post
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    recoverLocked("Ошибка подписки FFF7: $status")
                } else {
                    sendHandshakeLocked(0x01, attempt = 1)
                }
            }
        }

        override fun onCharacteristicChanged(
            callbackGatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray,
        ) {
            if (characteristic.uuid != notifyCharacteristic?.uuid) return
            handler.post {
                if (callbackGatt === gatt) consumeRxLocked(value)
            }
        }

        @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
        override fun onCharacteristicChanged(
            callbackGatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
        ) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                val value = characteristic.value ?: return
                onCharacteristicChanged(callbackGatt, characteristic, value)
            }
        }

        override fun onCharacteristicWrite(
            callbackGatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int,
        ) {
            handler.post {
                if (callbackGatt !== gatt) return@post
                writeInFlight = false
                val completed = completedWrite
                completedWrite = null
                completed?.let { completeWrite(it, status == BluetoothGatt.GATT_SUCCESS, status) }
                if (status == BluetoothGatt.GATT_SUCCESS) {
                    pumpWritesLocked()
                } else {
                    recoverLocked("Ошибка записи GATT: $status")
                }
            }
        }
    }

    private var completedWrite: PendingWrite? = null

    init {
        val filter = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            appContext.registerReceiver(
                bluetoothReceiver,
                filter,
                Context.RECEIVER_NOT_EXPORTED,
            )
        } else {
            appContext.registerReceiver(bluetoothReceiver, filter)
        }
    }

    fun attachService(service: WatchConnectionService) {
        this.service = service
    }

    fun detachService(service: WatchConnectionService) {
        if (this.service === service) this.service = null
    }

    fun state(): Map<String, Any?> = connectionEvent

    fun connect(device: NativeWatchDevice, direct: Boolean) {
        store.saveDevice(device.id, device.name)
        handler.post {
            if (currentDevice?.id == device.id && currentState == "connected") {
                updateStateLocked("connected")
                return@post
            }
            userDisconnected = false
            closeGattLocked("Смена подключения")
            currentDevice = device
            messagePush = false
            echoCompatibility = false
            updateStateLocked(if (direct) "connecting" else "reconnecting")
            openGattLocked(device, direct)
        }
    }

    fun pauseForAssociation() {
        handler.post {
            closeGattLocked("Системная association")
            updateStateLocked("disconnected", "Ожидание системной association")
        }
    }

    fun disconnect() {
        store.disable()
        handler.post {
            userDisconnected = true
            closeGattLocked("Отключено пользователем")
            currentDevice = null
            updateStateLocked("disconnected", "Отключено пользователем")
        }
    }

    fun shutdown() {
        handler.post {
            closeGattLocked("Сервис остановлен")
            stopScanLocked()
            updateStateLocked(
                if (store.snapshot().desiredEnabled) "reconnecting" else "disconnected",
                "Сервис остановлен",
            )
        }
    }

    fun writeFrame(frame: ByteArray, callback: (Boolean, String?) -> Unit) {
        handler.post {
            if (currentState != "connected" || gatt == null) {
                WatchEvents.runOnMain { callback(false, "Часы не подключены") }
                return@post
            }
            if (!WatchProtocol.isValid(frame)) {
                WatchEvents.runOnMain { callback(false, "Некорректный 16-байтовый кадр") }
                return@post
            }
            enqueueWriteLocked(frame, session, callback = callback)
        }
    }

    fun disableOneTimeAlarm(slot: Int) {
        handler.post {
            val alarm = store.oneTimeAlarms()[slot] ?: return@post
            if (alarm.triggerAtMillis + ONE_TIME_DISABLE_DELAY_MS > System.currentTimeMillis()) {
                OneTimeAlarmScheduler.schedule(appContext, alarm)
                return@post
            }
            if (currentState != "connected" || gatt == null) return@post
            enqueueWriteLocked(alarm.disableFrame, session) { success, error ->
                if (!success) {
                    Log.w(TAG, "one-time alarm disable failed slot=$slot error=$error")
                    return@enqueueWriteLocked
                }
                OneTimeAlarmScheduler.cancel(appContext, slot)
                WatchEvents.post(mapOf("type" to "oneTimeAlarmChanged", "slot" to slot))
            }
        }
    }

    fun sendNotification(
        appId: Int,
        title: String,
        body: String,
        callback: (Boolean, String?) -> Unit,
    ) {
        handler.post {
            if (currentState != "connected" || gatt == null) {
                WatchEvents.runOnMain { callback(false, "no_connection") }
                return@post
            }
            val frames = WatchPushMessages.plan(
                appId,
                title,
                body,
                textEnabled = messagePush || echoCompatibility,
            )
            val activeSession = session
            var remaining = frames.size
            var completed = false
            frames.forEachIndexed { index, frame ->
                enqueueWriteLocked(
                    frame,
                    activeSession,
                    delayMs = if (index == 0) 0 else PUSH_FRAME_INTERVAL_MS,
                ) { success, error ->
                    if (completed) return@enqueueWriteLocked
                    if (!success) {
                        completed = true
                        callback(false, error)
                    } else {
                        remaining--
                        if (remaining == 0) {
                            completed = true
                            callback(true, null)
                        }
                    }
                }
            }
        }
    }

    fun startScan() {
        handler.post {
            stopScanLocked()
            try {
                val currentAdapter = adapter
                if (currentAdapter == null || !currentAdapter.isEnabled) {
                    postError("Bluetooth выключен")
                    return@post
                }
                scanner = currentAdapter.bluetoothLeScanner
                scanner?.startScan(scanCallback) ?: run {
                    postError("Сканер BLE недоступен")
                    return@post
                }
                isScanning = true
                WatchEvents.post(mapOf("type" to "scanState", "isScanning" to true))
                val timeout = Runnable { stopScanLocked() }
                scanStopTimeout = timeout
                handler.postDelayed(timeout, SCAN_TIMEOUT_MS)
            } catch (error: SecurityException) {
                stopScanLocked()
                postError("Нет разрешения Bluetooth: ${error.message}")
            }
        }
    }

    fun stopScan() {
        handler.post { stopScanLocked() }
    }

    private fun stopScanLocked() {
        scanStopTimeout?.let { handler.removeCallbacks(it) }
        scanStopTimeout = null
        if (isScanning) {
            try {
                scanner?.stopScan(scanCallback)
            } catch (_: SecurityException) {
            }
        }
        scanner = null
        if (isScanning) {
            isScanning = false
            WatchEvents.post(mapOf("type" to "scanState", "isScanning" to false))
        }
    }

    private fun openGattLocked(device: NativeWatchDevice, direct: Boolean) {
        val currentAdapter = adapter
        if (currentAdapter == null || !currentAdapter.isEnabled) {
            updateStateLocked("reconnecting", "Ожидание включения Bluetooth")
            return
        }
        try {
            val bluetoothDevice = currentAdapter.getRemoteDevice(device.id)
            val connectedGatt = bluetoothDevice.connectGatt(
                appContext,
                !direct,
                gattCallback,
                BluetoothDevice.TRANSPORT_LE,
            )
            gatt = connectedGatt
            session++
            rxBuffer = ByteArray(0)
            if (direct) {
                val expectedSession = session
                val timeout = Runnable {
                    if (session == expectedSession && currentState == "connecting") {
                        recoverLocked("Таймаут подключения")
                    }
                }
                initialConnectTimeout = timeout
                handler.postDelayed(timeout, CONNECT_TIMEOUT_MS)
            }
        } catch (error: Exception) {
            recoverLocked("Не удалось открыть GATT: ${error.message}")
        }
    }

    private fun recoverLocked(reason: String) {
        if (userDisconnected || !store.snapshot().desiredEnabled) return
        closeGattLocked(reason)
        updateStateLocked("reconnecting", reason)
        if (reconnectScheduled) return
        reconnectScheduled = true
        handler.postDelayed({
            reconnectScheduled = false
            if (userDisconnected || currentState != "reconnecting" || gatt != null) {
                return@postDelayed
            }
            val device = currentDevice ?: return@postDelayed
            openGattLocked(device, direct = false)
        }, RECONNECT_DELAY_MS)
    }

    private fun closeGattLocked(reason: String) {
        initialConnectTimeout?.let { handler.removeCallbacks(it) }
        initialConnectTimeout = null
        cancelHandshakeLocked()
        val oldGatt = gatt
        gatt = null
        writeCharacteristic = null
        notifyCharacteristic = null
        rxBuffer = ByteArray(0)
        session++
        failWritesLocked(reason)
        try {
            oldGatt?.disconnect()
            oldGatt?.close()
        } catch (_: Exception) {
        }
    }

    private fun updateStateLocked(state: String, reason: String? = null) {
        currentState = state
        Log.i(TAG, "state=$state device=${currentDevice?.id} reason=$reason")
        val event = mutableMapOf<String, Any?>(
            "type" to "connectionState",
            "state" to state,
        )
        currentDevice?.let { event["device"] = it.toMap() }
        reason?.let { event["reason"] = it }
        if (state == "connected") {
            event["messagePush"] = messagePush
            event["echoCompatibility"] = echoCompatibility
        }
        connectionEvent = event
        WatchEvents.updateConnection(event)
    }

    private fun sendHandshakeLocked(opcode: Int, attempt: Int) {
        val activeGatt = gatt ?: return
        val activeSession = session
        handshakeOpcode = opcode
        handshakeAttempt = attempt
        cancelHandshakeTimeoutLocked()
        val frame = if (opcode == 0x01) WatchProtocol.setTime() else WatchProtocol.requestConfig()
        enqueueWriteLocked(frame, activeSession, internal = true) { success, error ->
            handler.post {
                if (activeGatt !== gatt || activeSession != session) return@post
                if (!success) {
                    recoverLocked("Handshake: ${error ?: "ошибка записи"}")
                    return@post
                }
                val timeout = Runnable { onHandshakeTimeoutLocked(opcode, attempt, activeSession) }
                handshakeTimeout = timeout
                handler.postDelayed(timeout, HANDSHAKE_TIMEOUT_MS)
            }
        }
    }

    private fun onHandshakeTimeoutLocked(opcode: Int, attempt: Int, expectedSession: Int) {
        if (expectedSession != session || handshakeOpcode != opcode || handshakeAttempt != attempt) {
            return
        }
        if (attempt < MAX_HANDSHAKE_ATTEMPTS) {
            sendHandshakeLocked(opcode, attempt + 1)
        } else if (opcode == 0x62) {
            finishHandshakeLocked(messagePush = false, echoCompatibility = false)
        } else {
            recoverLocked("Часы не подтвердили синхронизацию времени")
        }
    }

    private fun finishHandshakeLocked(messagePush: Boolean, echoCompatibility: Boolean) {
        cancelHandshakeLocked()
        this.messagePush = messagePush
        this.echoCompatibility = echoCompatibility
        store.savePushMode(messagePush, echoCompatibility)
        updateStateLocked("connected")
        store.oneTimeAlarms().keys.forEach(::disableOneTimeAlarm)
    }

    private fun consumeRxLocked(value: ByteArray) {
        rxBuffer += value
        while (rxBuffer.size >= WatchProtocol.FRAME_LENGTH) {
            val frame = rxBuffer.copyOfRange(0, WatchProtocol.FRAME_LENGTH)
            rxBuffer = rxBuffer.copyOfRange(WatchProtocol.FRAME_LENGTH, rxBuffer.size)
            WatchEvents.post(mapOf("type" to "rx", "data" to frame))
            if (!WatchProtocol.isValid(frame)) continue
            val opcode = frame[0].toInt() and 0xff
            if (handshakeOpcode != opcode) continue
            cancelHandshakeTimeoutLocked()
            if (opcode == 0x01) {
                sendHandshakeLocked(0x62, attempt = 1)
            } else if (opcode == 0x62) {
                val echo = WatchProtocol.isZeroPayload(frame)
                finishHandshakeLocked(
                    messagePush = frame[2].toInt() == 1,
                    echoCompatibility = echo,
                )
            }
        }
    }

    private fun cancelHandshakeTimeoutLocked() {
        handshakeTimeout?.let { handler.removeCallbacks(it) }
        handshakeTimeout = null
    }

    private fun cancelHandshakeLocked() {
        cancelHandshakeTimeoutLocked()
        handshakeOpcode = null
        handshakeAttempt = 0
    }

    private fun enqueueWriteLocked(
        frame: ByteArray,
        session: Int,
        delayMs: Long = 0,
        internal: Boolean = false,
        callback: (Boolean, String?) -> Unit,
    ) {
        writes.addLast(PendingWrite(frame, session, delayMs, internal, callback))
        pumpWritesLocked()
    }

    private fun pumpWritesLocked() {
        if (writeInFlight) return
        while (writes.isNotEmpty()) {
            val pending = writes.removeFirst()
            if (pending.session != session) {
                completeWrite(pending, success = false, status = null, message = "Сессия закрыта")
                continue
            }
            writeInFlight = true
            completedWrite = pending
            handler.postDelayed({ performWriteLocked(pending) }, pending.delayMs)
            return
        }
    }

    private fun performWriteLocked(pending: PendingWrite) {
        val activeGatt = gatt
        val characteristic = writeCharacteristic
        if (pending.session != session || activeGatt == null || characteristic == null) {
            writeInFlight = false
            completedWrite = null
            completeWrite(pending, success = false, status = null, message = "Часы не подключены")
            pumpWritesLocked()
            return
        }
        val started = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activeGatt.writeCharacteristic(
                characteristic,
                pending.frame,
                BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT,
            ) == BluetoothStatusCodes.SUCCESS
        } else {
            @Suppress("DEPRECATION")
            characteristic.value = pending.frame
            @Suppress("DEPRECATION")
            activeGatt.writeCharacteristic(characteristic)
        }
        if (!started) {
            writeInFlight = false
            completedWrite = null
            completeWrite(pending, success = false, status = null, message = "GATT отклонил запись")
            recoverLocked("GATT отклонил запись")
        }
    }

    private fun failWritesLocked(message: String) {
        writeInFlight = false
        completedWrite?.let {
            completeWrite(it, success = false, status = null, message = message)
        }
        completedWrite = null
        while (writes.isNotEmpty()) {
            completeWrite(writes.removeFirst(), success = false, status = null, message = message)
        }
    }

    private fun completeWrite(
        pending: PendingWrite,
        success: Boolean,
        status: Int?,
        message: String? = null,
    ) {
        val error = message ?: status?.let { "GATT status $it" }
        WatchEvents.runOnMain { pending.callback(success, error) }
    }

    private fun postError(message: String) {
        WatchEvents.post(mapOf("type" to "error", "message" to message))
    }

    private data class PendingWrite(
        val frame: ByteArray,
        val session: Int,
        val delayMs: Long,
        val internal: Boolean,
        val callback: (Boolean, String?) -> Unit,
    )

    companion object {
        private const val SCAN_TIMEOUT_MS = 15_000L
        private const val CONNECT_TIMEOUT_MS = 20_000L
        private const val HANDSHAKE_TIMEOUT_MS = 3_000L
        private const val RECONNECT_DELAY_MS = 1_000L
        private const val PUSH_FRAME_INTERVAL_MS = 50L
        private const val MAX_HANDSHAKE_ATTEMPTS = 3
        private const val ONE_TIME_DISABLE_DELAY_MS = 2 * 60 * 1000L
        private const val TAG = "WatchBle"

        @Volatile
        private var instance: WatchConnectionRuntime? = null

        fun get(context: Context): WatchConnectionRuntime =
            instance ?: synchronized(this) {
                instance ?: WatchConnectionRuntime(context).also { instance = it }
            }
    }
}
