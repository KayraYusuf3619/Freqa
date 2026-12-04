import XCTest
import UIKit
@testable import Freqa

final class FreqaTests: XCTestCase {

    // MARK: - 1. StreamResolver Regression Tests (Prevents Wrong-Song Bug!)

    func testStreamResolverRejectsCrossTrackStaleURL() {
        let skilletUrl = "https://rr3---sn-test.googlevideo.com/videoplayback?expire=1999999999&itag=140&id=skillet"
        let assigned = [skilletUrl: "SKILLET_ID1"]

        // When resolving Tame Impala, a URL previously assigned to Skillet MUST be rejected!
        XCTAssertFalse(
            StreamResolver.isURLValidForVideo(
                urlString: skilletUrl,
                targetVideoId: "TAMEIMP_ID2",
                pageVideoId: "TAMEIMP_ID2",
                previouslyAssigned: assigned
            )
        )
    }

    func testStreamResolverRejectsMismatchedPageVideoId() {
        let freshUrl = "https://rr3---sn-test.googlevideo.com/videoplayback?expire=1999999999&itag=140&id=fresh"

        // If pageVideoId is still the previous song, reject!
        XCTAssertFalse(
            StreamResolver.isURLValidForVideo(
                urlString: freshUrl,
                targetVideoId: "TAMEIMP_ID2",
                pageVideoId: "SKILLET_ID1",
                previouslyAssigned: [:]
            )
        )

        // When pageVideoId matches targetVideoId and URL isn't owned by another song, accept!
        XCTAssertTrue(
            StreamResolver.isURLValidForVideo(
                urlString: freshUrl,
                targetVideoId: "TAMEIMP_ID2",
                pageVideoId: "TAMEIMP_ID2",
                previouslyAssigned: [:]
            )
        )
    }

    func testStreamResolverCacheIsolatesVideoIds() {
        let urlA = URL(string: "https://rr1---sn.googlevideo.com/videoplayback?id=A")!
        let streamA = ResolvedAudioStream(
            videoId: "VIDEO_AAAA1",
            url: urlA,
            headers: ["User-Agent": "TestUA"],
            contentLength: 4_000_000,
            isHLS: false,
            isAudioOnly: true,
            sourceName: "TEST",
            resolvedAt: Date()
        )
        // Storing streamA under a different key MUST be ignored
        StreamResolver.shared.storeCachedStream(streamA, for: "VIDEO_BBBB2")
        XCTAssertNil(StreamResolver.shared.cachedStream(for: "VIDEO_BBBB2"))

        // Storing streamA under its own videoId succeeds
        StreamResolver.shared.storeCachedStream(streamA, for: "VIDEO_AAAA1")
        XCTAssertEqual(StreamResolver.shared.cachedStream(for: "VIDEO_AAAA1")?.url, urlA)
        StreamResolver.shared.invalidateCache(for: "VIDEO_AAAA1")
        XCTAssertNil(StreamResolver.shared.cachedStream(for: "VIDEO_AAAA1"))
    }

    // MARK: - 2. Persistent Playlist & Library Sort Tests

    func testPersistentPlaylistAndLibrarySortOptions() {
        let testPlaylistId = "TEST_PL_SORT_\(UUID().uuidString)"
        XCTAssertEqual(LibraryStore.shared.sortOption(forPlaylistId: testPlaylistId), .recent)

        LibraryStore.shared.setSortOption(.artistAZ, forPlaylistId: testPlaylistId)
        XCTAssertEqual(LibraryStore.shared.sortOption(forPlaylistId: testPlaylistId), .artistAZ)

        LibraryStore.shared.setSortOption(.albumAZ, forPlaylistId: testPlaylistId)
        XCTAssertEqual(LibraryStore.shared.sortOption(forPlaylistId: testPlaylistId), .albumAZ)

        let originalLibSort = LibraryStore.shared.librarySortOption
        LibraryStore.shared.librarySortOption = .titleAZ
        XCTAssertEqual(LibraryStore.shared.librarySortOption, .titleAZ)
        LibraryStore.shared.librarySortOption = originalLibSort
    }

    // MARK: - 3. Batch Add & Sorting Accuracy Tests

    func testBatchAddSongsAndSorting() {
        let s1 = Song(id: "T_S1", title: "Zebra", artist: "Alpha", album: "Moon", coverUrl: nil)
        let s2 = Song(id: "T_S2", title: "Apple", artist: "Charlie", album: "Sun", coverUrl: nil)
        let s3 = Song(id: "T_S3", title: "Mango", artist: "Bravo", album: "Earth", coverUrl: nil)

        let pl = LibraryStore.shared.createPlaylist(title: "UnitTest Mix", initialSongs: [s1])
        let added = LibraryStore.shared.addSongs([s1, s2, s3], toPlaylist: pl.id)
        XCTAssertEqual(added, 2, "Duplicate s1 should not be re-added")

        let fetched = LibraryStore.shared.playlist(byId: pl.id)
        XCTAssertEqual(fetched?.songs.count, 3)

        let byTitle = LibraryStore.shared.sortSongs([s1, s2, s3], by: .titleAZ)
        XCTAssertEqual(byTitle.map { $0.id }, ["T_S2", "T_S3", "T_S1"])

        let byArtist = LibraryStore.shared.sortSongs([s1, s2, s3], by: .artistAZ)
        XCTAssertEqual(byArtist.map { $0.id }, ["T_S1", "T_S3", "T_S2"])

        let byAlbum = LibraryStore.shared.sortSongs([s1, s2, s3], by: .albumAZ)
        XCTAssertEqual(byAlbum.map { $0.id }, ["T_S3", "T_S1", "T_S2"])

        LibraryStore.shared.deletePlaylist(id: pl.id)
    }

    // MARK: - 4. Dynamic Artwork Palette Extraction Test

    func testArtworkPaletteExtractionProducesRichPalette() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64))
        let vibrantOrangeImage = renderer.image { ctx in
            UIColor(hex: "E14B1A").setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }

        let exp = expectation(description: "Extract palette")
        ArtworkPaletteCache.shared.extract(from: vibrantOrangeImage, cacheKey: nil) { palette in
            XCTAssertFalse(palette.isDefault)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 3.0)
    }

    // MARK: - 5. UIKit Smoke Tests (Zero Crashes + Tab Bar Title Integrity!)

    func testAllCoreViewControllersLoadCleanly() {
        let tabBar = MainTabBarController()
        tabBar.loadViewIfNeeded()

        // Verify Home tab NEVER gets overwritten by "Good evening"
        XCTAssertEqual(tabBar.viewControllers?.count, 4)
        XCTAssertEqual(tabBar.viewControllers?.first?.tabBarItem.title, "Home")
        XCTAssertEqual(tabBar.viewControllers?[1].tabBarItem.title, "Search")
        XCTAssertEqual(tabBar.viewControllers?[2].tabBarItem.title, "Your Library")
        XCTAssertEqual(tabBar.viewControllers?[3].tabBarItem.title, "Settings")

        let sampleSong = Song(id: "pkcJEvMcnEg", title: "Lithium", artist: "Nirvana", album: "Nevermind", coverUrl: nil)
        let samplePlaylist = Playlist(id: "PL_SMOKE", title: "Smoke Test", subtitle: "Test", coverUrl: nil, songs: [sampleSong], isLocal: true)

        let vcs: [UIViewController] = [
            HomeViewController(),
            SearchViewController(),
            LibraryViewController(),
            {
                let vc = PlaylistDetailViewController()
                vc.playlist = samplePlaylist
                return vc
            }(),
            {
                let vc = PlayerViewController()
                vc.song = sampleSong
                return vc
            }(),
            {
                let vc = LyricsViewController()
                vc.song = sampleSong
                return vc
            }(),
            SettingsViewController(),
            EqualizerViewController(),
            QueueViewController(),
            StatsViewController(),
            ArtistViewController(artistName: "Nirvana")
        ]

        for vc in vcs {
            vc.loadViewIfNeeded()
            vc.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            vc.view.layoutIfNeeded()
        }
    }

    // MARK: - 6. Multi-Select -> Select All -> Delete Regression Tests

    func testLibrarySelectAllAndBulkDeleteLikedSongsDoesNotCrash() {
        let existingLiked = LibraryStore.shared.likedSongs
        defer {
            // Restore original liked songs after test
            let currentIds = Set(LibraryStore.shared.likedSongs.map { $0.id })
            if !currentIds.isEmpty {
                LibraryStore.shared.removeLikedSongs(ids: currentIds)
            }
            for s in existingLiked.reversed() {
                if !LibraryStore.shared.isLiked(s.id) {
                    LibraryStore.shared.toggleLike(s)
                }
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }

        // Start clean and seed 5 liked songs
        let seedIds = Set(existingLiked.map { $0.id })
        if !seedIds.isEmpty {
            LibraryStore.shared.removeLikedSongs(ids: seedIds)
        }
        let testSongs = (1...5).map { i in
            Song(id: "LIKE_DEL_\(i)", title: "Liked Track \(i)", artist: "Artist \(i)", album: "Album \(i)", coverUrl: nil)
        }
        for s in testSongs {
            LibraryStore.shared.toggleLike(s)
        }

        let libraryVC = LibraryViewController()
        libraryVC.loadViewIfNeeded()
        libraryVC.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        libraryVC.selectLibraryTab(index: 0) // Liked
        libraryVC.view.layoutIfNeeded()

        XCTAssertEqual(libraryVC.tableView.numberOfRows(inSection: 0), 5)

        // Materialize visible cells, then Select All -> Bulk Delete
        _ = libraryVC.tableView(libraryVC.tableView, cellForRowAt: IndexPath(row: 0, section: 0))
        libraryVC.enterMultiSelect()
        libraryVC.toggleSelectAllTapped()
        let picked = libraryVC.currentSelectedSongs()
        XCTAssertEqual(picked.count, 5)

        libraryVC.performBulkDelete(songs: picked)
        libraryVC.view.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))

        XCTAssertTrue(LibraryStore.shared.likedSongs.isEmpty)
        XCTAssertEqual(libraryVC.tableView.numberOfRows(inSection: 0), 0)
    }

    func testLibrarySelectAllAndBulkDeleteDownloadsDoesNotCrash() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let originalDownloads = DownloadManager.shared.getDownloadedSongs()
        let testSongs = (1...4).map { i in
            Song(
                id: "DL_DEL_\(i)",
                title: "Downloaded Track \(i)",
                artist: "Artist \(i)",
                album: "Album \(i)",
                coverUrl: nil,
                isDownloaded: true,
                localFilePath: "DL_DEL_\(i).m4a"
            )
        }
        let dummyData = Data(repeating: 0xAA, count: 32_768)
        for s in testSongs {
            if let path = s.localFilePath {
                try? dummyData.write(to: docs.appendingPathComponent(path))
            }
        }
        defer {
            for s in testSongs {
                if let path = s.localFilePath {
                    try? FileManager.default.removeItem(at: docs.appendingPathComponent(path))
                }
            }
            DownloadManager.shared.setDownloadedRegistryForTesting(originalDownloads)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }

        DownloadManager.shared.setDownloadedRegistryForTesting(testSongs)

        let libraryVC = LibraryViewController()
        libraryVC.loadViewIfNeeded()
        libraryVC.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        libraryVC.selectLibraryTab(index: 3) // Downloads
        libraryVC.reloadAllData()
        libraryVC.view.layoutIfNeeded()

        XCTAssertEqual(libraryVC.tableView.numberOfRows(inSection: 0), 4)
        _ = libraryVC.tableView(libraryVC.tableView, cellForRowAt: IndexPath(row: 0, section: 0))

        libraryVC.enterMultiSelect()
        libraryVC.toggleSelectAllTapped()
        let picked = libraryVC.currentSelectedSongs()
        XCTAssertEqual(picked.count, 4)

        libraryVC.performBulkDelete(songs: picked)
        libraryVC.view.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))

        XCTAssertTrue(DownloadManager.shared.getDownloadedSongs().isEmpty)
        XCTAssertEqual(libraryVC.tableView.numberOfRows(inSection: 0), 0)
    }

    // MARK: - 7. Community Discord Invite & Settings UI Tests

    func testSettingsCommunityDiscordInviteIsValid() {
        XCTAssertTrue(SettingsViewController.discordInviteURLString.hasPrefix("https://discord.gg/"))
        XCTAssertNotNil(URL(string: SettingsViewController.discordInviteURLString))

        let settingsVC = SettingsViewController()
        settingsVC.loadViewIfNeeded()
        settingsVC.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        settingsVC.view.layoutIfNeeded()

        XCTAssertEqual(settingsVC.tableView.numberOfSections, 6)
        XCTAssertEqual(settingsVC.tableView.numberOfRows(inSection: 5), 2)

        let joinCell = settingsVC.tableView(settingsVC.tableView, cellForRowAt: IndexPath(row: 0, section: 5))
        let ticketCell = settingsVC.tableView(settingsVC.tableView, cellForRowAt: IndexPath(row: 1, section: 5))
        XCTAssertEqual(joinCell.textLabel?.text, "Join Freqa Discord")
        XCTAssertEqual(ticketCell.textLabel?.text, "Suggestions & Bug Reports")
    }

    // MARK: - 8. publik Sign-In Gate & Module Tests

    func testPublikGateModuleConfiguration() {
        XCTAssertEqual(Publik.appSlug, "freqa")
        XCTAssertFalse(Publik.usesAI)
        XCTAssertTrue(Publik.appToken.hasPrefix("pat_"), "Bundled publik-app-token.txt must contain a valid pat_ token")

        let gateVC = PublikGateViewController()
        gateVC.loadViewIfNeeded()
        gateVC.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        gateVC.view.layoutIfNeeded()
        XCTAssertNotNil(gateVC.view)
    }
}
