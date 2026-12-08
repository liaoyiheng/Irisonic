package cn.toside.music.liquid.data.prefs

import cn.toside.music.liquid.data.model.LibraryPin
import cn.toside.music.liquid.data.model.LibraryPinType
import cn.toside.music.liquid.data.model.PinTapAction
import cn.toside.music.liquid.data.model.PlaylistFolder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LibraryOrganizationSerializationTest {
    @Test
    fun pinsRoundTripPreservesEntryOrderAndTapActions() {
        val pins = listOf(
            LibraryPin("local-1", "收藏", targetId = "love", tapAction = PinTapAction.PLAY),
            LibraryPin(
                id = "wy-1",
                title = "每日推荐",
                subtitle = "网易云",
                coverUrl = "https://example.test/cover.jpg",
                type = LibraryPinType.ONLINE_PLAYLIST,
                targetId = "123",
                source = "wy",
                tapAction = PinTapAction.SHUFFLE,
            ),
        )

        assertEquals(pins, decodeLibraryPins(encodeLibraryPins(pins)))
    }

    @Test
    fun pinDecodingKeepsFirstSixDistinctEntries() {
        val raw = """[
            {"id":"a","title":"First","targetId":"1"},
            {"id":"a","title":"Duplicate","targetId":"2"},
            {"id":"b","title":"Second","targetId":"2"},
            {"id":"c","title":"Third","targetId":"3"},
            {"id":"d","title":"Fourth","targetId":"4"},
            {"id":"e","title":"Fifth","targetId":"5"},
            {"id":"f","title":"Sixth","targetId":"6"},
            {"id":"g","title":"Seventh","targetId":"7"}
        ]"""

        val pins = decodeLibraryPins(raw)

        assertEquals(listOf("a", "b", "c", "d", "e", "f"), pins.map { it.id })
        assertEquals("First", pins.first().title)
    }

    @Test
    fun foldersRoundTripPreservesMembershipAndCreationTime() {
        val folders = listOf(
            PlaylistFolder("work", "工作", listOf("one", "two"), createdAt = 42L),
            PlaylistFolder("empty", "空文件夹"),
        )

        assertEquals(folders, decodePlaylistFolders(encodePlaylistFolders(folders)))
    }

    @Test
    fun folderDecodingDropsBlankNamesAndKeepsFirstDistinctIds() {
        val raw = """[
            {"id":"a","name":"First","playlistIds":["one","one","two"]},
            {"id":"a","name":"Duplicate","playlistIds":["three"]},
            {"id":"blank","name":"  "},
            {"id":"b","name":"Second"}
        ]"""

        assertEquals(
            listOf(PlaylistFolder("a", "First", listOf("one", "two")), PlaylistFolder("b", "Second")),
            decodePlaylistFolders(raw),
        )
    }

    @Test
    fun unknownFieldsAreIgnoredAndMissingOptionalFieldsUseDefaults() {
        val pinJson = """[{"id":"pin","title":"Title","targetId":"target","future":{"version":2}}]"""
        val folderJson = """[{"id":"folder","name":"Folder","future":true}]"""

        assertEquals(listOf(LibraryPin("pin", "Title", targetId = "target")), decodeLibraryPins(pinJson))
        assertEquals(listOf(PlaylistFolder("folder", "Folder")), decodePlaylistFolders(folderJson))
    }

    @Test
    fun invalidJsonFallsBackToEmptyCollections() {
        assertTrue(decodeLibraryPins("[{\"id\":").isEmpty())
        assertTrue(decodePlaylistFolders("{\"name\":\"wrong shape\"}").isEmpty())
    }

    @Test
    fun absentPreferencesDefaultToEmptyCollections() {
        assertTrue(decodeLibraryPins(null).isEmpty())
        assertTrue(decodePlaylistFolders(null).isEmpty())
    }
}
