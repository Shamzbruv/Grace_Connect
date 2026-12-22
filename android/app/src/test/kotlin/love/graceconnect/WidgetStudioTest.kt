package love.graceconnect

import org.junit.Assert.*
import org.junit.Test

class WidgetStudioTest {
    @Test fun launcherSizesRespectPrivacyAndAvailableSpace() {
        // Synthetic launcher bounds in dp, including restoration and landscape.
        val grids = listOf(0 to 0, 108 to 64, 155 to 92, 180 to 114, 195 to 140,
            225 to 180, 250 to 205, 282 to 238, 308 to 252, 360 to 104, 600 to 390)
        for ((width, height) in grids) for (font in listOf(.85f, 1f, 1.35f, 2f)) {
            for (scale in listOf(.85f, 1f, 1.25f)) {
                val lock = StudioLayout.resolve(width, height, true, scale, font)
                assertFalse(lock.actions)
                val home = StudioLayout.resolve(width, height, false, scale, font)
                assertTrue(home.lines in 1..14)
                assertTrue(lock.lines >= home.lines)
                if (width < 195 || height < 140) {
                    assertFalse(home.header)
                    assertFalse(home.actions)
                }
                if (height < 95) assertFalse(home.reference)
            }
        }
    }

    @Test fun scaleIsBoundedAndAccessibilityTakesPriority() {
        fun layout(scale: Float, font: Float) = StudioLayout.resolve(300, 245, false, scale, font)
        assertTrue(layout(1f, 1f).actions)
        assertFalse(layout(1f, 2f).actions)
        assertEquals(layout(1.25f, 1f), layout(9f, 1f))
        assertEquals(layout(.85f, 1f), layout(0f, 1f))
        assertEquals(layout(1f, 1f), layout(Float.NaN, 1f))
        assertTrue(layout(1f, 1f).textSp > layout(.85f, 1f).textSp)
    }
}
