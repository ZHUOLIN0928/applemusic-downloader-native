import Foundation

public struct CatalogSession: Codable, Sendable, Equatable {
    public var authenticated: Bool?
    public var storefront: String?
    public var region: String?
    public var regions: [String]?

    public init(authenticated: Bool? = nil, storefront: String? = nil, region: String? = nil, regions: [String]? = nil) {
        self.authenticated = authenticated
        self.storefront = storefront
        self.region = region
        self.regions = regions
    }
}

public struct BrowseArtistRef: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct BrowseResource: Codable, Sendable, Hashable, Identifiable {
    public var coverPlaylistId: String?
    public var id: String
    public var type: String
    public var title: String
    public var artist: String
    public var albumTitle: String?
    public var description: String?
    public var editorialLabel: String?
    public var playlistType: String?
    public var releaseDate: String?
    public var genres: [String]?
    public var copyright: String?
    public var recordLabel: String?
    public var contentRating: String?
    public var audioVariants: [String]?
    public var artistId: String?
    public var relatedArtist: String?
    public var artists: [BrowseArtistRef]?
    public var artwork: String
    public var previewUrl: String?
    public var url: String
    public var downloadable: Bool
    public var trackCount: Int?
    public var duration: Int?
    public var discNumber: Int?
    public var trackNumber: Int?
    public var sourceId: String?
    public var unavailableReason: String?

    public init(
        coverPlaylistId: String? = nil,
        id: String,
        type: String,
        title: String,
        artist: String = "",
        albumTitle: String? = nil,
        description: String? = nil,
        editorialLabel: String? = nil,
        playlistType: String? = nil,
        releaseDate: String? = nil,
        genres: [String]? = nil,
        copyright: String? = nil,
        recordLabel: String? = nil,
        contentRating: String? = nil,
        audioVariants: [String]? = nil,
        artistId: String? = nil,
        relatedArtist: String? = nil,
        artists: [BrowseArtistRef]? = nil,
        artwork: String = "",
        previewUrl: String? = nil,
        url: String = "",
        downloadable: Bool = true,
        trackCount: Int? = nil,
        duration: Int? = nil,
        discNumber: Int? = nil,
        trackNumber: Int? = nil,
        sourceId: String? = nil,
        unavailableReason: String? = nil
    ) {
        self.coverPlaylistId = coverPlaylistId
        self.id = id
        self.type = type
        self.title = title
        self.artist = artist
        self.albumTitle = albumTitle
        self.description = description
        self.editorialLabel = editorialLabel
        self.playlistType = playlistType
        self.releaseDate = releaseDate
        self.genres = genres
        self.copyright = copyright
        self.recordLabel = recordLabel
        self.contentRating = contentRating
        self.audioVariants = audioVariants
        self.artistId = artistId
        self.relatedArtist = relatedArtist
        self.artists = artists
        self.artwork = artwork
        self.previewUrl = previewUrl
        self.url = url
        self.downloadable = downloadable
        self.trackCount = trackCount
        self.duration = duration
        self.discNumber = discNumber
        self.trackNumber = trackNumber
        self.sourceId = sourceId
        self.unavailableReason = unavailableReason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.coverPlaylistId = try c.decodeIfPresent(String.self, forKey: .coverPlaylistId)
        self.id = try c.decode(String.self, forKey: .id)
        self.type = try c.decodeIfPresent(String.self, forKey: .type) ?? ""
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.artist = try c.decodeIfPresent(String.self, forKey: .artist) ?? ""
        self.albumTitle = try c.decodeIfPresent(String.self, forKey: .albumTitle)
        self.description = try c.decodeIfPresent(String.self, forKey: .description)
        self.editorialLabel = try c.decodeIfPresent(String.self, forKey: .editorialLabel)
        self.playlistType = try c.decodeIfPresent(String.self, forKey: .playlistType)
        self.releaseDate = try c.decodeIfPresent(String.self, forKey: .releaseDate)
        self.genres = try c.decodeIfPresent([String].self, forKey: .genres)
        self.copyright = try c.decodeIfPresent(String.self, forKey: .copyright)
        self.recordLabel = try c.decodeIfPresent(String.self, forKey: .recordLabel)
        self.contentRating = try c.decodeIfPresent(String.self, forKey: .contentRating)
        self.audioVariants = try c.decodeIfPresent([String].self, forKey: .audioVariants)
        self.artistId = try c.decodeIfPresent(String.self, forKey: .artistId)
        self.relatedArtist = try c.decodeIfPresent(String.self, forKey: .relatedArtist)
        self.artists = try c.decodeIfPresent([BrowseArtistRef].self, forKey: .artists)
        self.artwork = try c.decodeIfPresent(String.self, forKey: .artwork) ?? ""
        self.previewUrl = try c.decodeIfPresent(String.self, forKey: .previewUrl)
        self.url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        self.downloadable = try c.decodeIfPresent(Bool.self, forKey: .downloadable) ?? false
        self.trackCount = try c.decodeIfPresent(Int.self, forKey: .trackCount)
        self.duration = try c.decodeIfPresent(Int.self, forKey: .duration)
        self.discNumber = try c.decodeIfPresent(Int.self, forKey: .discNumber)
        self.trackNumber = try c.decodeIfPresent(Int.self, forKey: .trackNumber)
        self.sourceId = try c.decodeIfPresent(String.self, forKey: .sourceId)
        self.unavailableReason = try c.decodeIfPresent(String.self, forKey: .unavailableReason)
    }

    /// Safely resizes `mzstatic.com` artwork URLs (e.g. `500x500bb`, `960x540`, `{w}x{h}`).
    public func artworkURL(size: Int = 500) -> URL? {
        let trimmed = artwork.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let clamped = max(60, min(3000, size))
        if trimmed.contains("{w}") || trimmed.contains("{h}") {
            let replaced = trimmed
                .replacingOccurrences(of: "{w}", with: String(clamped))
                .replacingOccurrences(of: "{h}", with: String(clamped))
            return URL(string: replaced)
        }
        guard let url = URL(string: trimmed) else { return nil }
        guard let host = url.host?.lowercased(), host.hasSuffix("mzstatic.com") else {
            return url
        }
        var path = trimmed
        let pattern = #"/([0-9]{2,4})x([0-9]{2,4})(bb|cc|sr|bf|mv)?\."#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)),
           let fullRange = Range(match.range, in: path) {
            let suffix = match.range(at: 3).location != NSNotFound
                ? String(path[Range(match.range(at: 3), in: path)!])
                : "bb"
            path.replaceSubrange(fullRange, with: "/\(clamped)x\(clamped)\(suffix).")
            return URL(string: path) ?? url
        }
        return url
    }

    public var durationSeconds: TimeInterval {
        guard let duration, duration > 0 else { return 0 }
        return TimeInterval(duration) / 1000.0
    }
}

public struct ArtistHome: Codable, Sendable, Equatable {
    public var latestRelease: BrowseResource?
    public var topSongs: [BrowseResource]?

    public init(latestRelease: BrowseResource? = nil, topSongs: [BrowseResource]? = nil) {
        self.latestRelease = latestRelease
        self.topSongs = topSongs
    }
}

public struct BrowseGroup: Codable, Sendable, Equatable, Identifiable {
    public var type: String
    public var items: [BrowseResource]
    public var nextOffset: Int?
    public var title: String?
    public var layout: String?
    public var recommendationId: String?

    public var id: String {
        if let recommendationId, !recommendationId.isEmpty { return recommendationId }
        return "\(type)-\(title ?? "")-\(items.first?.id ?? "")"
    }

    public init(
        type: String,
        items: [BrowseResource] = [],
        nextOffset: Int? = nil,
        title: String? = nil,
        layout: String? = nil,
        recommendationId: String? = nil
    ) {
        self.type = type
        self.items = items
        self.nextOffset = nextOffset
        self.title = title
        self.layout = layout
        self.recommendationId = recommendationId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.type = try c.decodeIfPresent(String.self, forKey: .type) ?? ""
        self.items = try c.decodeIfPresent([BrowseResource].self, forKey: .items) ?? []
        self.nextOffset = try c.decodeIfPresent(Int.self, forKey: .nextOffset)
        self.title = try c.decodeIfPresent(String.self, forKey: .title)
        self.layout = try c.decodeIfPresent(String.self, forKey: .layout)
        self.recommendationId = try c.decodeIfPresent(String.self, forKey: .recommendationId)
    }
}

public struct BrowseResponse: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var storefront: String
    public var groups: [BrowseGroup]
    public var resource: BrowseResource?
    public var tracks: [BrowseResource]?
    public var nextOffset: Int?
    public var feed: String?
    public var bestResults: [BrowseResource]?
    public var artistHome: ArtistHome?

    public init(
        schemaVersion: Int = 1,
        storefront: String = "us",
        groups: [BrowseGroup] = [],
        resource: BrowseResource? = nil,
        tracks: [BrowseResource]? = nil,
        nextOffset: Int? = nil,
        feed: String? = nil,
        bestResults: [BrowseResource]? = nil,
        artistHome: ArtistHome? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.storefront = storefront
        self.groups = groups
        self.resource = resource
        self.tracks = tracks
        self.nextOffset = nextOffset
        self.feed = feed
        self.bestResults = bestResults
        self.artistHome = artistHome
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.storefront = try c.decodeIfPresent(String.self, forKey: .storefront) ?? ""
        self.groups = try c.decodeIfPresent([BrowseGroup].self, forKey: .groups) ?? []
        self.resource = try c.decodeIfPresent(BrowseResource.self, forKey: .resource)
        self.tracks = try c.decodeIfPresent([BrowseResource].self, forKey: .tracks)
        self.nextOffset = try c.decodeIfPresent(Int.self, forKey: .nextOffset)
        self.feed = try c.decodeIfPresent(String.self, forKey: .feed)
        self.bestResults = try c.decodeIfPresent([BrowseResource].self, forKey: .bestResults)
        self.artistHome = try c.decodeIfPresent(ArtistHome.self, forKey: .artistHome)
    }
}

public struct ResolveDownloadResponse: Codable, Sendable, Equatable {
    public var schemaVersion: Int?
    public var url: String
    public var sourceStorefront: String?
    public var targetStorefront: String?
    public var converted: Bool?

    public init(
        schemaVersion: Int? = 1,
        url: String,
        sourceStorefront: String? = nil,
        targetStorefront: String? = nil,
        converted: Bool? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.url = url
        self.sourceStorefront = sourceStorefront
        self.targetStorefront = targetStorefront
        self.converted = converted
    }
}
