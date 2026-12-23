package com.siulyn.kotolia.browser

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.security.MessageDigest

private fun siteFile(context: Context, address: String): File? {
    val uri = Uri.parse(address)
    val host = uri.host?.lowercase() ?: return null
    if (uri.scheme !in listOf("http", "https")) return null
    val origin = "${uri.scheme}://$host:${uri.port}"
    val key = MessageDigest.getInstance("SHA-256").digest(origin.toByteArray()).joinToString("") { "%02x".format(it) }
    return File(File(context.cacheDir, "site-icons"), key)
}

internal suspend fun cacheSiteIcon(context: Context, address: String, icon: Bitmap) = withContext(Dispatchers.IO) {
    runCatching {
        val file = siteFile(context, address) ?: return@runCatching
        val folder = file.parentFile ?: return@runCatching
        folder.mkdirs()
        val image = Bitmap.createScaledBitmap(icon, 64, 64, true)
        file.outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
        val entries = folder.listFiles().orEmpty()
        if (entries.size > 256) entries.sortedBy { it.lastModified() }.take(entries.size - 256).forEach { it.delete() }
    }
    Unit
}

@Composable
internal fun SiteIcon(
    address: String, size: Dp = 24.dp, frame: @Composable (@Composable () -> Unit) -> Unit = { it() }, fallback: @Composable () -> Unit,
) {
    val context = LocalContext.current
    val icon by produceState<Bitmap?>(null, address) {
        value = null
        value = withContext(Dispatchers.IO) {
            runCatching { siteFile(context, address)?.takeIf { it.isFile }?.let { BitmapFactory.decodeFile(it.path) } }.getOrNull()
        }
    }
    val image = icon
    if (image == null) fallback()
    else frame { Image(image.asImageBitmap(), null, Modifier.size(size)) }
}

private val inks = listOf(0xFF2468C9, 0xFFC9402C, 0xFF12806A, 0xFF7A4FC4, 0xFFB0620C, 0xFF0B7FA6, 0xFFB23A78, 0xFF4C5F86).map { Color(it) }

/** A site's own icon, or its initial on a colour that always belongs to that site. */
@Composable
internal fun SiteTile(address: String, name: String, size: Dp) {
    val host = remember(address) { Uri.parse(address).host.orEmpty().removePrefix("www.") }
    val ink = inks[Math.floorMod(host.hashCode(), inks.size)]
    val shape = RoundedCornerShape(size * .3f)
    SiteIcon(address, size * .56f, { icon ->
        Box(Modifier.size(size).background(Color.White, shape), contentAlignment = Alignment.Center) { icon() }
    }) {
        Box(Modifier.size(size).background(Brush.linearGradient(listOf(lerp(ink, Color.White, .22f), ink)), shape),
            contentAlignment = Alignment.Center) {
            Text((name.ifBlank { host }).trim().take(1).uppercase(), color = Color.White, fontWeight = FontWeight.Black,
                fontSize = with(LocalDensity.current) { (size * .46f).toSp() })
        }
    }
}
