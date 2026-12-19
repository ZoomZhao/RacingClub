package com.zoomzhao.racingclub

import android.content.Context

/** Each instrumentation test starts with no migrated or legacy session. */
internal fun cleanTestProgress(context: Context) {
    for (name in listOf("progress-v1", "progress-v2", "settings-v1")) {
        check(context.getSharedPreferences(name, 0).edit().clear().commit())
    }
    check(context.getSharedPreferences("settings-v1", 0).edit().putBoolean("tutorial-seen", true).commit())
}
