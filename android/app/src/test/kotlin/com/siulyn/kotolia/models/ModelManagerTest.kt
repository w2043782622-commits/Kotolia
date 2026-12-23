package com.siulyn.kotolia.models

import com.siulyn.kotolia.MemorySettings
import org.junit.Assert.*
import org.junit.Test

class ModelManagerTest {
    @Test fun existingModelCheckpointRemainsReadableAndRestoresPaused() {
        val settings = MemorySettings()
        val checkpoint = PackDownload("daily", 9000000000L, 6100000000L, paused = true)
        settings.prefs.saveModelCheckpoint(checkpoint)
        assertEquals("daily", settings.data["pausedPack"])
        assertEquals(6100000000L, settings.data["packBytes"])
        assertEquals(checkpoint, settings.prefs.pausedModelPack())
    }

    @Test fun resumeUsesInstalledOffsetButShowsRetainedPartialBytes() {
        val state = ModelManager(PackDownload("prepare:voice,text", 300, 125, paused = true))
        assertEquals(100L, state.begin("prepare:voice,text", remaining = 200))
        assertEquals(125L, state.download?.bytes)
        state.received(150)
        assertEquals(0.5, state.download!!.fraction, 0.0001)
        state.verifying(true)
        state.received(180)
        assertEquals(PackDownload("prepare:voice,text", 300, 150, paused = true), state.pause())
        state.received(180)
        assertEquals(150L, state.download?.bytes)
    }

    @Test fun anotherSetupDoesNotInheritOldProgressOrSaveAfterSuccess() {
        val state = ModelManager(PackDownload("old", 1000, 500, paused = true))
        assertEquals(0L, state.begin("new", remaining = 10))
        assertEquals(PackDownload("new", 10, 0), state.download)
        state.verifying(true)
        state.verifying(false)
        state.received(10)
        assertEquals(1.0, state.download!!.fraction, 0.0001)
        state.clear()
        assertNull(state.pause())
    }
}
