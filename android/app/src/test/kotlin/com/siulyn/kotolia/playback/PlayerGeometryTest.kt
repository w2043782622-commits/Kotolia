package com.siulyn.kotolia.playback

import org.json.JSONObject
import com.siulyn.kotolia.subtitles.twoLanguages
import com.siulyn.kotolia.subtitles.cueText
import com.siulyn.kotolia.subtitles.CueTimeline
import android.content.SharedPreferences
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.IntSize
import com.siulyn.kotolia.core.obj
import com.siulyn.kotolia.downloads.downloadableExtension
import java.lang.reflect.Proxy
import org.junit.Assert.*
import org.junit.Test

class PlayerGeometryTest {
    @Test fun rotationIsTemporaryAndOnlySettingsChooseTheNextFullscreenDirection() {
        val values = mutableMapOf<String, Any>()
        val prefs = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences::class.java)) { _, method, args ->
            when (method.name) {
                "getBoolean", "getString", "getFloat" -> values[args[0]] ?: args[1]
                else -> error("Unexpected preference access: " + method.name)
            }
        } as SharedPreferences
        assertEquals(ScreenDirection.Video, ScreenDirection.saved(prefs))
        values["autoRotateFullscreen"] = false
        assertEquals(ScreenDirection.System, ScreenDirection.saved(prefs))
        for (setting in ScreenDirection.entries) {
            values[ScreenDirection.KEY] = setting.id
            val options = PlayerOptions(prefs, 3f, initialFullscreen = true)
            assertEquals(setting, options.direction)
            options.direction = ScreenDirection.rotated(isLandscape = false)
            assertEquals(ScreenDirection.Landscape, options.direction)
            options.direction = ScreenDirection.rotated(isLandscape = true)
            assertEquals(ScreenDirection.Portrait, options.direction)
            options.exitFullscreen()
            assertEquals(setting, options.direction)
        }
    }

    @Test fun playbackBufferLeavesHeapForOtherScreens() {
        assertEquals(8 shl 20, playbackBufferBytes(64L shl 20))
        assertEquals(16 shl 20, playbackBufferBytes(256L shl 20))
        assertEquals(24 shl 20, playbackBufferBytes(512L shl 20))
    }

    @Test fun playerDownloadsUseTheOriginalSupportedWebSource() {
        assertEquals("m3u8", downloadableExtension("https://example.org/movie.M3U8?v=1"))
        assertEquals("mp4", downloadableExtension("https://example.org/movie.mp4"))
        assertNull(downloadableExtension("file:///movie.mp4"))
        assertNull(downloadableExtension("https://example.org/movie.flv"))
        assertNull(downloadableExtension("https://example.org/watch?url=movie.mp4"))
    }

    @Test fun longBilingualLinesKeepSeparateSpaceForBothSpeakers() {
        val first = obj("speaker" to "甲", "text" to "今日は駅まで歩きましょう。".repeat(4),
            "translation" to "今天一起走到车站吧。".repeat(4))
        val second = obj("speaker" to "乙", "text" to "今すぐ行くよ。", "translation" to "我马上就去。")
        val lines = captionLines(listOf(first, second), "bilingual") { it }
        assertEquals(4, lines.size)
        assertTrue(lines[0].startsWith("甲"))
        assertTrue(lines[2].startsWith("乙"))
        for (height in listOf(64, 112, 230, 400)) {
            val budget = captionBudgets(listOf(120, 105, 14, 14), height, 14)
            assertEquals(height, budget.sum())
            assertTrue(budget.all { it >= 14 })
            assertTrue(budget[0] >= budget[3])
        }
        assertEquals(2, captionLines(listOf(first, second), "original") { it }.size)
        assertTrue(captionLines(listOf(first), "hidden") { it }.isEmpty())
    }

    @Test fun dragStartsAtTouchDownAndLargeDurationsAreBounded() {
        assertEquals(SeekPreview(2_820_000, 120_000), SeekPreview.from(2_700_000, 7_200_000, 1.4f))
        assertEquals(SeekPreview(2_640_000, -60_000), SeekPreview.from(2_700_000, 7_200_000, -.5f))
        assertEquals(SeekPreview(0, -3000), SeekPreview.from(3000, 10_000, -.7f))
        assertEquals(SeekPreview(9000, 1000), SeekPreview.from(8000, 9000, .9f))
        assertNull(SeekPreview.from(0, -1L, 1f))
        assertNull(SeekPreview.from(0, 0, 1f))
        assertNull(SeekPreview.from(0, 10_000, Float.NaN))
    }

    @Test fun pinchPreservesFocusAndPanStopsAtVisibleEdges() {
        val screen = IntSize(400, 800)
        val start = pictureOffset(Offset.Zero, Offset(70f, 80f), Offset(10f, 12f), 2f, 2f, screen, 16f / 9)
        assertEquals(Offset(-60f, 0f), start)
        val edge = pictureOffset(start, Offset.Zero, Offset(800f, 800f), 1f, 2f, screen, 16f / 9)
        assertEquals(Offset(200f, 0f), edge)
        val reset = pictureOffset(edge, Offset.Zero, Offset.Zero, .5f, 1f, screen, 16f / 9)
        assertEquals(Offset.Zero, reset)
        val portrait = pictureOffset(Offset.Zero, Offset.Zero, Offset(-900f, -900f), 2f, 2f, IntSize(800, 400), .5f)
        assertEquals(Offset(0f, -200f), portrait)
    }

    @Test fun orientationUsesDisplayRatioAndRetainsUnknownOrSquareOrientation() {
        assertEquals(VideoShape.Square, VideoShape.from(0, 0, 1f))
        assertEquals(VideoShape.Square, VideoShape.from(100, 98, 1f))
        assertEquals(VideoShape.Portrait, VideoShape.from(720, 1280, 1f))
        assertEquals(VideoShape.Landscape, VideoShape.from(720, 1280, 2f))
    }

    @Test fun moveAndResizeStayWithinAvailableSpace() {
        val moved = SubtitleBox().moved(-5f, 5f).constrained(.3f, .25f)
        assertEquals(0f, moved.x, .00001f)
        assertEquals(1f, moved.y + moved.height, .00001f)
        val shrunk = moved.resized(-1f, -1f).constrained(.3f, .25f)
        assertEquals(.3f, shrunk.width, .00001f)
        assertEquals(.25f, shrunk.height, .00001f)
        val compact = moved.constrained(.8f, 3f)
        assertEquals(1f, compact.height, .00001f)
        assertEquals(0f, compact.y, .00001f)
        assertEquals(SubtitleBox(), SubtitleBox(Float.NaN).constrained(0f, 0f))
    }

    @Test fun resizingGripKeepsOppositeCornerAnchoredEvenAtEdges() {
        val initial = SubtitleBox(.45f, .55f, .42f, .32f)
        val expanded = initial.resized(.65f, .8f).constrained(.25f, .2f)
        assertEquals(initial.x, expanded.x, .00001f)
        assertEquals(initial.y, expanded.y, .00001f)
        assertEquals(1f, expanded.x + expanded.width, .00001f)
        assertEquals(1f, expanded.y + expanded.height, .00001f)
        val reversed = expanded.resized(-.03f, -.04f).constrained(.25f, .2f)
        assertEquals(.97f, reversed.x + reversed.width, .00001f)
        assertEquals(.96f, reversed.y + reversed.height, .00001f)
    }

    @Test
    fun oneLanguageStaysOneLine() {
        val plain = JSONObject().put("start", 0L).put("end", 900L).put("text", "Nobody is coming.").put("translation", "")
        for (mode in listOf("bilingual", "translation", "original"))
            assertEquals(listOf("Nobody is coming."), captionLines(listOf(plain), mode) { it })
        assertTrue(!CueTimeline(listOf(plain)).bilingual)
    }

    @Test
    fun filesWithTwoLanguagesAreSplit() {
        val rows = listOf("\u706F\u5854\u4EAE\u4E86\nThe light is on.", "\u8D70\u5427\nLet's go.", "\u2026")
            .map { JSONObject().put("start", 0L).put("end", 900L).put("text", it).put("translation", "") }
        val timeline = CueTimeline(rows)
        assertTrue(timeline.dual)
        assertEquals("\u706F\u5854\u4EAE\u4E86", rows[0].cueText(true).lead)
        assertEquals(listOf("The light is on."), captionLines(rows.take(1), "original", timeline.dual) { it })
        assertEquals(2, captionParts(rows.take(1), "bilingual", timeline.dual) { it }.size)
        assertEquals(1, captionParts(rows.takeLast(1), "bilingual", timeline.dual) { it }.size)
    }

    @Test
    fun wrappedLinesAndStrayWordsAreNotAnotherLanguage() {
        assertEquals(null, twoLanguages("I walked all night\nand never saw the sea."))
        assertEquals(null, twoLanguages("\u4ED6\u53EB Tom\n\u4F4F\u5728\u6D77\u8FB9"))
        val rows = listOf("\u597D\nOK", "\u8D70\u5427", "\u7B49\u7B49", "\u518D\u89C1").map { JSONObject().put("start", 0L).put("end", 900L).put("text", it).put("translation", "") }
        assertTrue(!CueTimeline(rows).dual)
    }
}
