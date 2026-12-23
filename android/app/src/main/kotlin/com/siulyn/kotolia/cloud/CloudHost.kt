package com.siulyn.kotolia.cloud

import com.siulyn.kotolia.core.CoreAccess
import com.siulyn.kotolia.core.Messenger

/** Provider requests need the saved service and the shared message builder, never the library. */
internal interface CloudHost : CoreAccess, Messenger {
    val cloud: CloudService
}
