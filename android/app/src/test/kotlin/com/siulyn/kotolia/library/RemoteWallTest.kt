package com.siulyn.kotolia.library

import org.junit.Assert.assertEquals
import org.junit.Test

class RemoteWallTest {
    @Test
    fun mixesLibrariesAndContinuesWithTheLongerOne() {
        val films = ArrayDeque(listOf("f1", "f2", "f3", "f4"))
        val shows = ArrayDeque(listOf("s1"))
        assertEquals(listOf("f1", "s1", "f2"), takeInTurn(listOf(films, shows), 3))
        assertEquals(listOf("f3", "f4"), takeInTurn(listOf(films, shows), 30))
        assertEquals(emptyList<String>(), takeInTurn(listOf(films, shows), 30))
    }
}
