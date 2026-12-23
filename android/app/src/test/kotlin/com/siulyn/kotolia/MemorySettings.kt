package com.siulyn.kotolia

import android.content.SharedPreferences
import java.lang.reflect.Proxy

internal class MemorySettings {
    val data = mutableMapOf<String, Any?>()
    var writes = 0
    val prefs = Proxy.newProxyInstance(
        javaClass.classLoader, arrayOf(SharedPreferences::class.java),
    ) { _, method, args ->
        when (method.name) {
            "getAll" -> data.toMap()
            "getString", "getBoolean", "getLong", "getInt", "getFloat" -> data[args[0]] ?: args[1]
            "edit" -> editor()
            else -> error("Unexpected settings read")
        }
    } as SharedPreferences

    private fun editor(): SharedPreferences.Editor {
        val changes = data.toMutableMap()
        return Proxy.newProxyInstance(
            javaClass.classLoader, arrayOf(SharedPreferences.Editor::class.java),
        ) { instance, method, args ->
            when (method.name) {
                "putBoolean", "putString", "putLong", "putInt", "putFloat" -> { changes[args[0] as String] = args[1]; instance }
                "remove" -> { changes.remove(args[0]); instance }
                "clear" -> { changes.clear(); instance }
                "apply" -> { writes++; data.clear(); data.putAll(changes) }
                else -> error("Unexpected settings write")
            }
        } as SharedPreferences.Editor
    }
}
