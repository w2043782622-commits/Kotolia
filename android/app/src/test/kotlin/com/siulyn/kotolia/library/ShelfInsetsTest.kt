package com.siulyn.kotolia.library

import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ShelfInsetsTest {
    @Test fun tilesKeepEqualWidthsAndNeverAskForNegativeRoom() {
        for (columns in 1..12) for (gap in listOf(8.dp, 12.dp, 14.dp)) {
            val tiles = (0 until columns).map { tileInsets(it, columns, gap) }
            assertEquals(20f, tiles.first().first.value, .01f)
            assertEquals(20f, tiles.last().second.value, .01f)
            for ((start, end) in tiles) {
                assertTrue(start.value >= 0f && end.value >= 0f)
                assertEquals(tiles[0].first.value + tiles[0].second.value, start.value + end.value, .01f)
            }
            for ((left, right) in tiles.zipWithNext()) assertTrue(left.second.value + right.first.value >= gap.value - .01f)
        }
    }
}
