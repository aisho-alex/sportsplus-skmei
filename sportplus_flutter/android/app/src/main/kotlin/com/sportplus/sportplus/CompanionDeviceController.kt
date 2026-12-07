package com.sportplus.sportplus

import android.app.Activity
import android.companion.AssociationInfo
import android.companion.AssociationRequest
import android.companion.BluetoothDeviceFilter
import android.companion.CompanionDeviceManager
import android.content.Intent
import android.content.IntentSender
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.MethodChannel

class CompanionDeviceController(private val activity: MainActivity) {
    private val manager: CompanionDeviceManager?
        get() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            activity.getSystemService(CompanionDeviceManager::class.java)
        } else {
            null
        }
    private val store get() = WatchConnectionRuntime.get(activity).store
    private var pendingResult: MethodChannel.Result? = null

    val isSupported: Boolean get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && manager != null

    fun isAssociated(): Boolean {
        val currentManager = manager ?: return false
        val deviceId = store.snapshot().device?.id ?: return false
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                currentManager.myAssociations.any {
                    it.deviceMacAddress?.toString()?.equals(deviceId, ignoreCase = true) == true
                }
            } else {
                @Suppress("DEPRECATION")
                currentManager.associations.contains(deviceId)
            }
        } catch (_: Exception) {
            false
        }
    }

    fun associate(id: String, name: String, result: MethodChannel.Result) {
        Log.i("WatchBle", "companion associate $id")
        val currentManager = manager
        if (currentManager == null) {
            result.success(false)
            return
        }
        if (isAssociated()) {
            result.success(true)
            return
        }
        if (pendingResult != null) {
            result.success(false)
            return
        }
        pendingResult = result
        val filter = BluetoothDeviceFilter.Builder().setAddress(id).build()
        val request = AssociationRequest.Builder()
            .addDeviceFilter(filter)
            .setDeviceProfile(AssociationRequest.DEVICE_PROFILE_WATCH)
            .setSingleDevice(true)
            .build()
        WatchConnectionRuntime.get(activity).pauseForAssociation()
        Handler(Looper.getMainLooper()).postDelayed({
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    currentManager.associate(request, activity.mainExecutor, modernCallback)
                } else {
                    @Suppress("DEPRECATION")
                    currentManager.associate(
                        request,
                        legacyCallback,
                        Handler(Looper.getMainLooper()),
                    )
                }
            } catch (error: Exception) {
                Log.w("WatchBle", "companion start failed", error)
                complete(false)
            }
        }, 500)
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != ASSOCIATION_REQUEST_CODE) return false
        if (resultCode != Activity.RESULT_OK) {
            complete(false)
        } else if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            complete(isAssociated())
        } else {
            val info = data?.getParcelableExtra(
                CompanionDeviceManager.EXTRA_ASSOCIATION,
                AssociationInfo::class.java,
            )
            if (info != null) onAssociationCreated(info)
        }
        return true
    }

    private val modernCallback = object : CompanionDeviceManager.Callback() {
        override fun onAssociationPending(intentSender: IntentSender) {
            launchChooser(intentSender)
        }

        override fun onAssociationCreated(associationInfo: AssociationInfo) {
            this@CompanionDeviceController.onAssociationCreated(associationInfo)
        }

        override fun onFailure(errorCode: Int, error: CharSequence?) {
            Log.w("WatchBle", "companion failure code=$errorCode error=$error")
            complete(false)
        }

        override fun onFailure(error: CharSequence?) {
            Log.w("WatchBle", "companion failure error=$error")
            complete(false)
        }
    }

    private val legacyCallback = object : CompanionDeviceManager.Callback() {
        @Suppress("OVERRIDE_DEPRECATION")
        override fun onDeviceFound(intentSender: IntentSender) {
            launchChooser(intentSender)
        }

        override fun onFailure(error: CharSequence?) {
            Log.w("WatchBle", "companion legacy failure error=$error")
            complete(false)
        }
    }

    private fun onAssociationCreated(info: AssociationInfo) {
        if (pendingResult == null && store.snapshot().associationId == info.id) return
        Log.i("WatchBle", "companion associated id=${info.id}")
        store.saveAssociationId(info.id)
        WatchCompanionPresence.observe(activity)
        complete(true)
    }

    private fun launchChooser(intentSender: IntentSender) {
        try {
            activity.startIntentSenderForResult(
                intentSender,
                ASSOCIATION_REQUEST_CODE,
                null,
                0,
                0,
                0,
            )
        } catch (_: Exception) {
            complete(false)
        }
    }

    private fun complete(associated: Boolean) {
        pendingResult?.success(associated)
        pendingResult = null
        val snapshot = store.snapshot()
        if (snapshot.desiredEnabled && snapshot.device != null) {
            try {
                WatchConnectionService.restore(activity)
            } catch (_: Exception) {
            }
        }
    }

    private companion object {
        const val ASSOCIATION_REQUEST_CODE = 1301
    }
}
