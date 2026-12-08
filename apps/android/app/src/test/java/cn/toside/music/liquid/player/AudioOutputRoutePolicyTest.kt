package cn.toside.music.liquid.player

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AudioOutputRoutePolicyTest {

    @Test
    fun emptyDeviceListFallsBackToBuiltInSpeaker() {
        val state = resolveAudioOutputState(emptyList())
        assertEquals(DEFAULT_SPEAKER_NAME, state.activeDevice.name)
        assertEquals(AudioOutputKind.SPEAKER, state.activeDevice.kind)
        assertTrue(state.activeDevice.isActive)
        assertEquals(1, state.connectedDevices.size)
        assertEquals(state.activeDevice, state.connectedDevices.single())
    }

    @Test
    fun bluetoothHeadsetBeatsBuiltInSpeakerWhenBothConnected() {
        val state = resolveAudioOutputState(
            listOf(
                AudioOutputDevice(id = "spk", name = DEFAULT_SPEAKER_NAME, kind = AudioOutputKind.SPEAKER),
                AudioOutputDevice(id = "bt1", name = "ULT WEAR", kind = AudioOutputKind.BLUETOOTH),
            ),
        )
        assertEquals("ULT WEAR", state.activeDevice.name)
        assertEquals(AudioOutputKind.BLUETOOTH, state.activeDevice.kind)
        assertTrue(state.activeDevice.isActive)
        assertEquals(listOf("ULT WEAR", DEFAULT_SPEAKER_NAME), state.connectedDevices.map { it.name })
        assertFalse(state.connectedDevices.last().isActive)
    }

    @Test
    fun mixedConnectedDevicesSortByPriorityAndDeduplicate() {
        val state = resolveAudioOutputState(
            listOf(
                AudioOutputDevice(id = "spk1", name = "2201123C", kind = AudioOutputKind.SPEAKER),
                AudioOutputDevice(id = "wired", name = "有线耳机", kind = AudioOutputKind.WIRED_HEADSET),
                AudioOutputDevice(id = "usb", name = "FiiO KA13", kind = AudioOutputKind.USB_AUDIO),
                AudioOutputDevice(id = "bt1", name = "ULT WEAR", kind = AudioOutputKind.BLUETOOTH),
                AudioOutputDevice(id = "bt2", name = "ULT WEAR", kind = AudioOutputKind.BLUETOOTH),
                AudioOutputDevice(id = "spk2", name = "Xiaomi 12", kind = AudioOutputKind.SPEAKER),
            ),
        )
        assertEquals(
            listOf(
                AudioOutputKind.BLUETOOTH,
                AudioOutputKind.USB_AUDIO,
                AudioOutputKind.WIRED_HEADSET,
                AudioOutputKind.SPEAKER,
            ),
            state.connectedDevices.map { it.kind },
        )
        assertEquals("ULT WEAR", state.activeDevice.name)
        assertEquals(1, state.connectedDevices.count { it.isActive })
    }

    @Test
    fun explicitActiveRouteWinsOverHigherPriorityInactiveRoute() {
        val state = resolveAudioOutputState(
            listOf(
                AudioOutputDevice(id = "bt", name = "ULT WEAR", kind = AudioOutputKind.BLUETOOTH, isActive = false),
                AudioOutputDevice(id = "spk", name = DEFAULT_SPEAKER_NAME, kind = AudioOutputKind.SPEAKER, isActive = true),
            ),
        )
        assertEquals(AudioOutputKind.SPEAKER, state.activeDevice.kind)
        assertEquals(DEFAULT_SPEAKER_NAME, state.activeDevice.name)
        assertTrue(state.activeDevice.isActive)
        assertFalse(state.connectedDevices.first { it.kind == AudioOutputKind.BLUETOOTH }.isActive)
    }

    @Test
    fun builtInSpeakerNeverExposesDeviceModelString() {
        val state = resolveAudioOutputState(
            listOf(AudioOutputDevice(id = "spk", name = "2201123C", kind = AudioOutputKind.SPEAKER)),
        )
        assertEquals(DEFAULT_SPEAKER_NAME, state.activeDevice.name)
        assertEquals(DEFAULT_SPEAKER_NAME, sanitizeAudioOutputName("Xiaomi 12", AudioOutputKind.SPEAKER, "Xiaomi 12"))
        assertEquals("有线耳机", sanitizeAudioOutputName("2201123C", AudioOutputKind.WIRED_HEADSET, "2201123C"))
        assertEquals("蓝牙音频", sanitizeAudioOutputName("   ", AudioOutputKind.BLUETOOTH))
        assertEquals("USB 音频", sanitizeAudioOutputName("", AudioOutputKind.USB_AUDIO))
    }
}
