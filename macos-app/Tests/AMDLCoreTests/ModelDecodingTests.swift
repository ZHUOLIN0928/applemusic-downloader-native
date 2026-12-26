import Foundation
import Testing
@testable import AMDLCore

@Suite("ModelDecodingTests")
struct ModelDecodingTests {
    private let decoder = JSONDecoder()

    @Test func decodeNativeStateAndRuntimeWithHVF() throws {
        let json = """
        {
          "runtime": {
            "runtime": "native",
            "phase": "ready",
            "stage": "guest_ready",
            "guestMachine": "aarch64",
            "regions": ["us", "cn", "jp"],
            "sessionVerified": true,
            "authState": "authenticated",
            "accelerator": "hvf",
            "bundleVerifyMs": 120,
            "statePrepareMs": 45,
            "guestBootMs": 980
          },
          "session": {
            "state": "authenticated",
            "region": "us",
            "diagnostics": {
              "events": [
                {
                  "traceId": "abc123",
                  "seq": 1,
                  "attempt": 1,
                  "at": 1735130000,
                  "stage": "music_storefront",
                  "outcome": "ok"
                }
              ]
            }
          },
          "downloadDirectory": "/Users/listener/Music",
          "native": true
        }
        """
        let response = try decoder.decode(NativeStateResponse.self, from: Data(json.utf8))
        #expect(response.native)
        #expect(response.runtime.accelerator == "hvf")
        #expect(response.runtime.guestMachine == "aarch64")
        #expect(response.runtime.isReady)
        #expect(response.session.isAuthenticated)
        #expect(response.session.region == "us")
        #expect(response.session.diagnostics?.events.count == 1)
    }

    @Test func decodeAuthInteraction() throws {
        let json = """
        {
          "protocolVersion": 1,
          "scope": "0123456789abcdef0123456789abcdef",
          "attemptId": "10",
          "requestId": "20",
          "expiresAfterMs": 60000,
          "kind": 2,
          "unsupported": 0,
          "textTruncated": false,
          "title": "Two-Factor Authentication",
          "message": "Enter the 6-digit code.",
          "buttons": [
            { "id": "1", "label": "Continue", "role": 1, "enabled": true, "unsupported": 0 }
          ],
          "fields": [
            { "id": "2", "label": "Code", "type": 2, "required": true, "minBytes": 6, "maxBytes": 6, "digitsOnly": true }
          ]
        }
        """
        let interaction = try decoder.decode(AuthInteraction.self, from: Data(json.utf8))
        #expect(interaction.protocolVersion == 1)
        #expect(interaction.buttons.first?.label == "Continue")
        #expect(interaction.fields.first?.digitsOnly == true)
    }

    @Test func decodeBrowseResponseAndArtworkResize() throws {
        let json = """
        {
          "schemaVersion": 1,
          "storefront": "us",
          "groups": [
            {
              "type": "albums",
              "title": "New Releases",
              "items": [
                {
                  "id": "123456",
                  "type": "albums",
                  "title": "Midnight",
                  "artist": "Test Artist",
                  "artwork": "https://is1-ssl.mzstatic.com/image/thumb/Music126/v4/aa/bb/cc/cover.jpg/500x500bb.jpg",
                  "url": "https://music.apple.com/us/album/midnight/123456",
                  "downloadable": true,
                  "duration": 215000
                }
              ],
              "nextOffset": 20
            }
          ]
        }
        """
        let browse = try decoder.decode(BrowseResponse.self, from: Data(json.utf8))
        #expect(browse.groups.count == 1)
        let item = try #require(browse.groups.first?.items.first)
        #expect(item.title == "Midnight")
        #expect(abs(item.durationSeconds - 215.0) < 0.001)
        #expect(
            item.artworkURL(size: 1200)?.absoluteString ==
            "https://is1-ssl.mzstatic.com/image/thumb/Music126/v4/aa/bb/cc/cover.jpg/1200x1200bb.jpg"
        )
    }

    @Test func decodeJobWithTransfer() throws {
        let json = """
        {
          "id": "job-1",
          "url": "https://music.apple.com/us/album/test/123",
          "title": "Test Album",
          "quality": "alac",
          "existingPolicy": "skip",
          "status": "running",
          "attempt": 1,
          "total": 10,
          "succeeded": 4,
          "failed": 0,
          "skipped": 0,
          "unavailable": 0,
          "transfer": {
            "bytes": 10485760,
            "bytesPerSecond": 2097152,
            "at": 1735130010,
            "phase": "downloading",
            "totals": {
              "bytes": 10485760,
              "totalBytes": 20971520,
              "processedBytes": 5242880,
              "items": 10,
              "unknownItems": 0,
              "estimated": true,
              "progress": 0.45
            }
          }
        }
        """
        let job = try decoder.decode(Job.self, from: Data(json.utf8))
        #expect(job.isActive)
        #expect(job.transfer?.bytesPerSecond == 2_097_152)
        #expect(abs(job.progressFraction - 0.45) < 0.001)
    }

    @Test func decodeLyricsSyllableAndLine() throws {
        let json = """
        {
          "lines": [
            {
              "start": 1000,
              "end": 3000,
              "text": "Hello world",
              "words": [
                { "start": 1000, "end": 1800, "text": "Hello " },
                { "start": 1800, "end": 3000, "text": "world" }
              ]
            },
            {
              "start": 3500,
              "text": "Line only"
            }
          ]
        }
        """
        let lyrics = try decoder.decode(LyricsResponse.self, from: Data(json.utf8))
        #expect(lyrics.isTimed)
        #expect(lyrics.hasSyllableTiming)
        #expect(lyrics.lines.count == 2)
        #expect(lyrics.lines[0].words?.count == 2)
        #expect(lyrics.lines[1].words == nil)
    }

    @Test func decodeDownloadPreferences() throws {
        let json = """
        {
          "downloadRegion": "jp",
          "metadataRegion": "jp",
          "lyricsRegion": "jp",
          "language": "ja-JP",
          "saveLyrics": true,
          "embedLyrics": true,
          "lyricsType": "syllable-lyrics",
          "lyricsFormat": "ttml",
          "embedCover": true,
          "coverFormat": "png",
          "coverSize": "3000x3000",
          "saveArtistCover": true,
          "saveAnimatedArtwork": true,
          "useSongInfoForPlaylist": false,
          "alacMax": 192000,
          "mvMax": 2160,
          "songFileFormat": "{SongNumer}. {SongName}",
          "folderFormat": "{ArtistName}/{AlbumName}"
        }
        """
        let prefs = try decoder.decode(DownloadPreferences.self, from: Data(json.utf8))
        #expect(prefs.downloadRegion == "jp")
        #expect(prefs.lyricsFormat == "ttml")
        #expect(prefs.coverSize == "3000x3000")
        #expect(prefs.saveAnimatedArtwork)
    }
}
