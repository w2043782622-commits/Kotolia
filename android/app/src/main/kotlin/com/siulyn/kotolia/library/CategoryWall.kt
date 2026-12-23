package com.siulyn.kotolia.library

/** One tile of the wall. A wide one crosses every lane. */
internal class WallTile(val height: Float, val wide: Boolean, val lane: Int, val top: Float)

/** Height against the width of a lane. */
private val tileShapes = floatArrayOf(1.42f, .84f, 1.14f, .98f)

/** The same library always draws the same lot, on every device and at every visit. */
private fun lot(id: String) = id.encodeToByteArray().fold(0x811c9dc5.toInt()) { hash, byte -> (hash xor (byte.toInt() and 0xff)) * 0x01000193 } ushr 8

/**
 * Hangs the libraries in lanes of uneven tiles, and now and then lets one cross them all.
 * The lanes above a wide tile are trimmed to end together, so it leaves no hole.
 */
internal fun categoryWall(ids: List<String>, lanes: Int, width: Float, gap: Float, drop: Float): List<WallTile> {
    val tiles = mutableListOf<WallTile>()
    val ends = FloatArray(lanes) { if (it % 2 == 1) drop else 0f }
    val last = IntArray(lanes) { -1 }
    var since = 0
    var shape = -1
    ids.forEach { id ->
        val lot = lot(id)
        // Only where the lanes end close to each other already, so trimming never spoils a tile.
        val close = ends.max() - ends.min() <= width * .5f
        if (lanes <= 3 && close && since > lanes && (lot % 2 == 0 || since > lanes * 2)) {
            val level = ends.average().toFloat()
            last.forEachIndexed { lane, index ->
                if (index < 0) return@forEachIndexed
                tiles[index] = tiles[index].run { WallTile(height + level - ends[lane], false, lane, top) }
            }
            tiles += WallTile(width * .94f, true, 0, level)
            ends.fill(level + width * .94f + gap)
            last.fill(-1)
            since = 0
        } else {
            shape = (lot / 3 % tileShapes.size).let { if (it == shape) (it + 1) % tileShapes.size else it }
            val lane = ends.indices.minBy { ends[it] }
            val height = width * tileShapes[shape]
            last[lane] = tiles.size
            tiles += WallTile(height, false, lane, ends[lane])
            ends[lane] += height + gap
            since++
        }
    }
    return tiles
}
