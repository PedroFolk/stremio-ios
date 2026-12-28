import XCTest
@testable import StremioIOS

final class StreamTraitParserTests: XCTestCase {
    private let gb: Double = 1024 * 1024 * 1024
    private let mb: Double = 1024 * 1024

    func testResolutionTable() {
        let table: [(String, Int)] = [
            ("Torrentio\n4k", 2160),
            ("Movie.2160p.WEB-DL", 2160),
            ("UHD BluRay", 2160),
            ("Dune 1080p HEVC", 1080),
            ("FHD x264", 1080),
            ("Full HD Dublado", 1080),
            ("Movie.720p.WEB", 720),
            ("HD rip", 720),
            ("480p DVDRip", 480),
            ("SD quality", 480),
            ("HDR10 only", 0),
            ("SDR WEB", 0),
            ("Movie", 0),
            ("", 0)
        ]
        for (text, expected) in table {
            XCTAssertEqual(StreamTraitParser.resolution(in: text), expected, text)
        }
    }

    func testDynamicRangeTable() {
        let table: [(String, Bool, Bool)] = [
            ("4k DV", false, true),
            ("Dune.2160p.DoVi.mkv", false, true),
            ("Dolby Vision", false, true),
            ("HDR10+", true, false),
            ("HDR", true, false),
            ("Movie.2160p.HDR10.mkv", true, false),
            ("HDRip 720p", false, false),
            ("DVDRip", false, false),
            ("1080p SDR", false, false)
        ]
        for (text, hdr, dv) in table {
            XCTAssertEqual(StreamTraitParser.isHDR(text), hdr, text)
            XCTAssertEqual(StreamTraitParser.isDolbyVision(text), dv, text)
        }
    }

    func testCachedTable() {
        let table: [(String, String?)] = [
            ("[RD+] Torrentio\n4k", "RD+"),
            ("RD+ 1080p", "RD+"),
            ("[AD+] Torrentio", "AD+"),
            ("PM+ Comet", "PM+"),
            ("tb+ 720p", "TB+"),
            ("Instant cached 1080p", "Cached"),
            ("[RD download] Torrentio", nil),
            ("Movie.HDR10+.mkv", nil),
            ("Plain 1080p", nil)
        ]
        for (text, expected) in table {
            XCTAssertEqual(StreamTraitParser.cachedTag(in: text), expected, text)
        }
    }

    func testSizeTable() {
        let table: [(String, Int64?)] = [
            ("💾 24.6 GB", Int64((24.6 * gb).rounded())),
            ("850 MB", Int64((850 * mb).rounded())),
            ("👤 12 💾 2.1 GB ⚙️ YTS", Int64((2.1 * gb).rounded())),
            ("4,2 GB", Int64((4.2 * gb).rounded())),
            ("1.5GiB", Int64((1.5 * gb).rounded())),
            ("1 TB", Int64(1024 * gb)),
            ("Movie.1080p.x264", nil),
            ("GB only", nil)
        ]
        for (text, expected) in table {
            XCTAssertEqual(StreamTraitParser.sizeBytes(in: text), expected, text)
        }
    }

    func testSeedersTable() {
        XCTAssertEqual(StreamTraitParser.seeders(in: "👤 152 💾 2 GB"), 152)
        XCTAssertEqual(StreamTraitParser.seeders(in: "Seeders: 33"), 33)
        XCTAssertEqual(StreamTraitParser.seeders(in: "seeds 7"), 7)
        XCTAssertNil(StreamTraitParser.seeders(in: "1080p 2 GB"))
    }

    func testSeederVariantsDistinguishZeroFromUnknown() {
        let table: [(String, Int?)] = [
            ("👥 142", 142),
            ("🌱 142 💾 1.2 GB", 142),
            ("👤 142, 💾 3 GB", 142),
            ("S: 142", 142),
            ("Seeds: 142", 142),
            ("Seeders: 142", 142),
            ("Peers: 5", 5),
            ("142 seeds", 142),
            ("142 seeders", 142),
            ("12 peers", 12),
            ("Dune 2 Seeds: 9", 9),
            ("👤 0", 0),
            ("Seeders: 0", 0),
            ("0 peers", 0),
            // Unknown: no count, sizes, years, resolutions and episode tags are not peers.
            ("Movie.2024.1080p.WEB-DL", nil),
            ("Size: 4.2 GB", nil),
            ("👤 4.5 GB", nil),
            ("seeds: 12GB", nil),
            ("S01E02 2160p", nil),
            ("Seasons: 3", nil),
            ("Seeds: N/A", nil),
            ("", nil)
        ]
        for (text, expected) in table {
            XCTAssertEqual(StreamTraitParser.seeders(in: text), expected, text)
        }
    }

    func testBehaviorHintSeedersDecodeAndWin() throws {
        let json = #"{"infoHash":"abc","title":"👤 3","behaviorHints":{"seeders":"57","filename":"a.mkv"}}"#
        let stream = try JSONDecoder().decode(StreamSource.self, from: Data(json.utf8))
        XCTAssertEqual(stream.behaviorHints?.seeders, 57)
        XCTAssertEqual(stream.behaviorHints?.filename, "a.mkv")
        XCTAssertEqual(StreamTraits(stream: stream).seeders, 57)

        let plain = try JSONDecoder().decode(StreamSource.self, from: Data(#"{"infoHash":"abc","title":"👤 3","behaviorHints":{"seeders":{"bad":1}}}"#.utf8))
        XCTAssertNil(plain.behaviorHints?.seeders)
        XCTAssertEqual(StreamTraits(stream: plain).seeders, 3)
    }

    func testRemux() {
        XCTAssertTrue(StreamTraitParser.isRemux("Movie.2160p.BluRay.REMUX.mkv"))
        XCTAssertTrue(StreamTraitParser.isRemux("BDRemux"))
        XCTAssertFalse(StreamTraitParser.isRemux("WEB-DL"))
    }

    func testLanguageTable() {
        let table: [(String, [String])] = [
            ("Dune PT-BR 1080p", ["pt-BR"]),
            ("Dublado", ["pt-BR"]),
            ("Dual Áudio", ["pt-BR"]),
            ("Portuguese subs", ["pt-BR"]),
            ("🇧🇷", ["pt-BR"]),
            ("English", ["en"]),
            ("🇬🇧 / 🇺🇸", ["en"]),
            ("MULTi", ["multi"]),
            ("Dual Audio ENG 🇧🇷", ["pt-BR", "en"]),
            ("Movie 1080p", [])
        ]
        for (text, expected) in table {
            XCTAssertEqual(StreamTraitParser.languages(in: text), expected, text)
        }
    }

    func testFormatSize() {
        XCTAssertEqual(StreamTraitParser.formatSize(Int64((24.6 * gb).rounded())), "24.6 GB")
        XCTAssertEqual(StreamTraitParser.formatSize(Int64((850 * mb).rounded())), "850 MB")
    }

    func testTraitsFromTorrentioLikeStream() {
        let stream = StreamSource(
            url: "https://debrid.example/dl/1",
            name: "[RD+] Torrentio\n4k DV | HDR",
            title: "Dune.Part.Two.2024.2160p.WEB-DL.DV.HDR10+.mkv\n👤 152 💾 24.6 GB ⚙️ ThePirateBay\nMulti Audio"
        )
        let traits = StreamTraits(stream: stream)
        XCTAssertEqual(traits.resolution, 2160)
        XCTAssertTrue(traits.isDolbyVision)
        XCTAssertTrue(traits.isHDR)
        XCTAssertEqual(traits.cachedTag, "RD+")
        XCTAssertEqual(traits.seeders, 152)
        XCTAssertEqual(traits.languages, ["multi"])
        XCTAssertEqual(traits.badge, "4K DV · RD+ · 24.6 GB")
    }

    func testTraitsPreferBehaviorHintsSizeAndFilename() {
        let stream = StreamSource(
            url: "https://cdn.example/a.mkv",
            name: "Addon",
            behaviorHints: StreamBehaviorHints(filename: "Show.S01E01.1080p.HDR.mkv", videoSize: Int64(850 * mb))
        )
        let traits = StreamTraits(stream: stream)
        XCTAssertEqual(traits.resolution, 1080)
        XCTAssertTrue(traits.isHDR)
        XCTAssertFalse(traits.isDolbyVision)
        XCTAssertEqual(traits.badge, "1080p · HDR · 850 MB")
    }
}
