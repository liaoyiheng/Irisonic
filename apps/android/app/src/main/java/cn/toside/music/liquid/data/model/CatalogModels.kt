package cn.toside.music.liquid.data.model

import kotlinx.serialization.Serializable

@Serializable
data class AlbumSummary(
    val id: String,
    val mid: String? = null,
    val name: String,
    val artistName: String = "",
    val artistId: String? = null,
    val picUrl: String? = null,
    val publishTime: String? = null,
    val trackCount: Int = 0,
    val company: String? = null,
    val source: String = MusicSources.WY,
)

@Serializable
data class ArtistSummary(
    val id: String,
    val mid: String? = null,
    val name: String,
    val alias: String? = null,
    val picUrl: String? = null,
    val musicCount: Int = 0,
    val albumCount: Int = 0,
    val source: String = MusicSources.WY,
)

@Serializable
data class AlbumDetailResult(
    val album: AlbumSummary,
    val description: String? = null,
    val tracks: List<MusicInfo> = emptyList(),
)

@Serializable
data class ArtistDetailResult(
    val artist: ArtistSummary,
    val description: String? = null,
    val hotTracks: List<MusicInfo> = emptyList(),
    val albums: List<AlbumSummary> = emptyList(),
)

@Serializable
data class DiscoverSpotlightResult(
    val source: String = MusicSources.WY,
    val newAlbums: List<AlbumSummary> = emptyList(),
    val newSongs: List<MusicInfo> = emptyList(),
    val hotArtists: List<ArtistSummary> = emptyList(),
)

@Serializable
data class CatalogSearchResult<T>(
    val list: List<T> = emptyList(),
    val total: Int = 0,
    val hasMore: Boolean = false,
    val source: String = MusicSources.WY,
)
