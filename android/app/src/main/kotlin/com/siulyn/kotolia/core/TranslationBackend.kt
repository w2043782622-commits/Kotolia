package com.siulyn.kotolia.core

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import java.io.File
import java.io.IOException

internal object TranslationBackend {
    val idleOptions = setOf("0", "1", "5", "10", "30", "60")

    fun options(context: Context) = buildMap {
        val arm64 = android.os.Process.is64Bit() && Build.SUPPORTED_ABIS.firstOrNull() == "arm64-v8a"
        val snapdragon = arm64 && (Build.HARDWARE.equals("qcom", ignoreCase = true) ||
            (Build.VERSION.SDK_INT >= 31 && (Build.SOC_MANUFACTURER.equals("QTI", ignoreCase = true) ||
                Build.SOC_MANUFACTURER.contains("qualcomm", ignoreCase = true) ||
                Build.SOC_MODEL.startsWith("SM8", ignoreCase = true))))
        if (snapdragon) put("opencl", "Adreno GPU")
        else if (arm64 && Build.VERSION.SDK_INT >= 29 &&
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_VULKAN_HARDWARE_VERSION, 0x402000)
        ) put("vulkan", "Vulkan GPU")
        put("cpu", "CPU")
        if (snapdragon && Build.VERSION.SDK_INT >= 31) put("hexagon", "Hexagon NPU")
    }

    // FastRPC opens DSP firmware by file path. Stage only for NPU requests.
    @Synchronized
    fun prepareHexagon(context: Context): Boolean {
        val folder = "htp-b13171"
        val target = File(context.filesDir, folder)
        if (target.isDirectory) return true
        val staging = File(context.filesDir, "$folder.partial")
        return try {
            staging.mkdirs()
            for (arch in listOf(73, 75, 79, 81, 85)) {
                val name = "libggml-htp-v$arch.so"
                context.assets.open("$folder/$name").use { data ->
                    File(staging, name).outputStream().use { data.copyTo(it) }
                }
            }
            staging.renameTo(target)
        } catch (_: IOException) {
            false
        }
    }
}
