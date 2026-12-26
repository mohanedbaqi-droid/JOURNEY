package com.journey.control

import android.app.Application
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.ViewModelStore

/** One connection to the car, shared by the phone screen and Android Auto.
 *  Two of them would fight over the Bluetooth link. Main thread only. */
object JourneyCore {
    private var store = ViewModelStore()
    private var users = 0

    fun acquire(app: Application): JourneyViewModel {
        users++
        return ViewModelProvider(store, ViewModelProvider.AndroidViewModelFactory.getInstance(app))[JourneyViewModel::class.java]
    }

    /** [keep] while the phone screen is only being rebuilt (rotation, theme). */
    fun release(keep: Boolean = false) {
        users = (users - 1).coerceAtLeast(0)
        if (users == 0 && !keep) { store.clear(); store = ViewModelStore() }
    }
}
