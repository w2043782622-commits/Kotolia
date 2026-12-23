package com.siulyn.kotolia.browser

import androidx.compose.ui.unit.dp
import org.junit.Assert.*
import org.junit.Test

class BrowserScrollTest {
    @Test fun controlsStayInsideTheSurfaceThroughoutCollapseAndExpansion() {
        for (width in listOf(190, 240, 300, 560, 900)) {
            for (step in 0..100) {
                for (closing in listOf(false, true)) {
                    val bar = browserBarLayout(width.dp, 146.dp, true, closing, step / 100f)
                    assertTrue(bar.width <= minOf(width.dp, 580.dp))
                    assertTrue(bar.height in 48.dp..58.dp)
                    if (closing || step > 0) {
                        assertTrue(bar.compact)
                        assertFalse(bar.videoButton || bar.tabsButton)
                    } else {
                        val buttons = 2 + listOf(bar.videoButton, bar.tabsButton).count { it }
                        assertTrue(bar.width >= (48 * buttons + 84).dp)
                    }
                }
            }
        }
    }

    @Test fun programmaticMovementAndUnscrolledGesturesNeverCollapse() {
        val bar = BrowserScroll(1f)
        assertFalse(bar.moved(500, 0))
        bar.beginDrag()
        assertFalse(bar.moved(500, 500))
        bar.endDrag()
        assertFalse(bar.moved(900, 500))
    }

    @Test fun smallConfirmedStepsAccumulateUntilDirectionChanges() {
        val bar = BrowserScroll(2f)
        bar.beginDrag()
        assertFalse(bar.moved(175, 150))
        bar.beginDrag()
        assertTrue(bar.moved(195, 175))
        assertTrue(bar.moved(188, 195))
        assertFalse(bar.moved(181, 188))
        assertFalse(bar.moved(200, 181))
        assertTrue(bar.moved(225, 200))
        bar.expand()
        assertFalse(bar.compact)
        assertFalse(bar.moved(300, 225))
    }

    @Test fun nearTheTopAndNavigationAlwaysRestoreControls() {
        val bar = BrowserScroll(1f)
        bar.beginDrag()
        assertFalse(bar.moved(40, 0))
        assertTrue(bar.moved(75, 40))
        assertFalse(bar.moved(10, 75))
        bar.expand()
        assertFalse(bar.compact)
    }
}
