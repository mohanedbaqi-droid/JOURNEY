package com.journey.control

import android.app.Application
import android.graphics.Bitmap
import androidx.car.app.model.MessageTemplate
import androidx.car.app.model.PaneTemplate
import androidx.car.app.testing.TestCarContext
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

/** The Android Auto templates: the car library rejects a bad one as it is built. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class CarScreenTest {
    @Test fun carScreenBuilds() {
        val app = ApplicationProvider.getApplicationContext<Application>()
        val vm = JourneyCore.acquire(app)
        val car = TestCarContext.createCarContext(app)
        // A real car states its level on connect; the image in the pane needs 4.
        @Suppress("RestrictedApi")
        car.updateHandshakeInfo(androidx.car.app.HandshakeInfo("androidx.car.app.test", 5))
        val screen = JourneyCarScreen(car, vm)
        assertTrue(screen.onGetTemplate() is MessageTemplate)   // no car yet
        val open = VehicleState(online = true, doorsValid = true, doorKnownMask = 0x7E, doorOpenMask = 0x02)
        val dir = File("build/test-results/testDebugUnitTest").also { it.mkdirs() }
        for ((device, name) in listOf("TEST0001" to "auto-customer.png", "27A77884" to "auto-owner.png")) {
            vm.selectedDeviceID.value = device
            assertTrue(screen.onGetTemplate() is PaneTemplate)
            File(dir, name).outputStream().use { screen.picture(open).compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
        JourneyCore.release()
    }
}
