package com.siulyn.kotolia.library

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CategoryWallTest {
    private fun wall(count: Int, lanes: Int = 2) = categoryWall(List(count) { "movies:$it" }, lanes, 160f, 12f, 56f)

    @Test fun wideTilesFollowLanesThatEndTogether() {
        for (lanes in 2..3) {
            val tiles = wall(60, lanes)
            assertTrue(tiles.count { it.wide } >= 5)
            tiles.forEachIndexed { index, tile ->
                if (!tile.wide) return@forEachIndexed
                for (lane in 0 until lanes) {
                    val above = tiles.take(index).last { it.wide || it.lane == lane }
                    assertEquals(tile.top, above.top + above.height + 12f, .1f)
                }
            }
            assertTrue(tiles.all { it.height in 80f..290f })
        }
    }

    @Test fun librariesKeepTheirPlace() {
        assertEquals(wall(20).map { it.top to it.lane }, wall(20).map { it.top to it.lane })
        // One more at the end moves none of those that were already hanging, except to trim the last of each lane.
        assertEquals(wall(20).take(16).map { it.top }, wall(21).take(16).map { it.top })
    }

    @Test fun longSeasonsComeInParts() {
        assertEquals(listOf(0..11, 12..23, 24..35), episodeParts(36))
        assertEquals(listOf(0..11, 12..25), episodeParts(26))
        assertEquals(1, episodeParts(18).size)
        assertTrue(episodeParts(0).single().isEmpty())
        for (count in 1..1200) assertEquals((0 until count).toList(), episodeParts(count).flatten())
    }
}
