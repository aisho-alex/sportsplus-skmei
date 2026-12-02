package com.sportplus.sportplus

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.ContactsContract

/**
 * Номер → display name контакта через `ContactsContract.PhoneLookup`
 * (`e/a.java:331-347` оригинала, `reverse/protocol/notifications.md` §1.2).
 *
 * Без READ_CONTACTS (или при любой ошибке провайдера) возвращает `null` —
 * вызывающий код показывает сам номер, как оригинал.
 */
object ContactLookup {

    fun displayName(context: Context, number: String): String? {
        if (!context.hasPermission(Manifest.permission.READ_CONTACTS)) return null
        val uri = Uri.withAppendedPath(
            ContactsContract.PhoneLookup.CONTENT_FILTER_URI,
            Uri.encode(number),
        )
        return try {
            context.contentResolver.query(
                uri,
                arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    cursor.getString(0)?.takeIf { it.isNotBlank() }
                } else {
                    null
                }
            }
        } catch (e: RuntimeException) {
            // Контакт-провайдер может быть недоступен/занят — не роняем
            // receiver/сервис из-за имени контакта.
            null
        }
    }
}

/** Runtime-разрешения существуют с API 23; ниже они выданы при установке. */
internal fun Context.hasPermission(permission: String): Boolean =
    Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
        checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
