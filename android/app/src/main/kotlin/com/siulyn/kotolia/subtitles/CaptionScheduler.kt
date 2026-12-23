package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.AudioCore
import com.siulyn.kotolia.core.CaptionWindow
import com.siulyn.kotolia.core.WindowResult

/** One VOD task owns this queue. The only JNI traffic after opening is a choice and cache deltas. */
internal class CaptionScheduler(private val windows: List<CaptionWindow>) : AutoCloseable {
    private val output = LongArray(3)
    private var handle = AudioCore.createSchedule(LongArray(windows.size * 2) { offset ->
        val window = windows[offset / 2]
        if (offset % 2 == 0) window.start else window.end
    })

    init { check(handle != 0L) { "Invalid caption plan" } }

    class Choice(val index: Int, val window: CaptionWindow, val deferPast: Boolean, val nextEnd: Long)

    fun next(position: Long, interrupted: Boolean): Choice? {
        check(handle != 0L)
        AudioCore.pickWindow(handle, position, interrupted, output)
        val index = output[0].toInt()
        if (index < 0) return null
        return Choice(index, windows[index], output[1] != 0L, output[2])
    }

    fun commit(choice: Choice, result: WindowResult): Int {
        check(handle != 0L)
        return AudioCore.commitWindow(handle, choice.index, result.deferred, result.completed.toLongArray())
    }

    override fun close() {
        AudioCore.destroySchedule(handle)
        handle = 0L
    }
}
