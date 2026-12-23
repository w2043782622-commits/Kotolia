package com.siulyn.kotolia

import com.siulyn.kotolia.core.CoreCommand
import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.appcompat.app.AppCompatActivity
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.*
import androidx.core.view.WindowCompat
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.app.Shell
import com.siulyn.kotolia.diagnostics.Diagnostics
import com.siulyn.kotolia.library.importVideo
import com.siulyn.kotolia.shared.KotoliaTheme
import com.siulyn.kotolia.shared.StatusIcons

class MainActivity : AppCompatActivity() {
    private val store by viewModels<LibraryStore>()

    override fun onStart() {
        super.onStart()
        Diagnostics.foreground(application)
    }

    override fun onStop() {
        Diagnostics.event("app.background")
        super.onStop()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW &&
            level != android.content.ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN
        ) {
            Diagnostics.event("app.memory_pressure", level)
            store.launch { store.request(CoreCommand.Models.releaseTranslation) }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (savedInstanceState == null)
            intent.data?.takeIf { it.scheme == "content" }?.let { store.importVideo(it) }
        setContent {
            val dark =
                when (store.appearance) {
                    "dark" -> true
                    "light" -> false
                    else -> isSystemInDarkTheme()
                }
            SideEffect {
                StatusIcons.theme(window, darkIcons = !dark)
                WindowCompat.getInsetsController(window, window.decorView).isAppearanceLightNavigationBars = !dark
            }
            KotoliaTheme(dark) { Shell(store) }
        }
    }
}
