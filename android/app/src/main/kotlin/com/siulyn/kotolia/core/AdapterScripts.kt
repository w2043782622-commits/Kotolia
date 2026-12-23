package com.siulyn.kotolia.core

import android.content.SharedPreferences

/** Site scripts, addressed by host. */
internal val siteScripts = ScriptSettings("webAdapter.", "webEnabled.")

internal fun adapterFor(prefs: SharedPreferences, host: String): String =
    if (prefs[siteScripts.enabled(host)]) prefs[siteScripts.code(host)] else ""
