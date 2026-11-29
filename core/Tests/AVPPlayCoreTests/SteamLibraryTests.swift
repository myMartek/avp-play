import XCTest
import CoreGraphics
import ImageIO
@testable import AVPPlayCore

/// Die Steam-Spiele mit Android-Fassung: was aus SteamCMDs Ausgaben gelesen wird, und wie aus einem Depot ein
/// Entwurf entsteht.
final class SteamLibraryTests: XCTestCase {
    /// Gekürzte Ausgabe von `licenses_print`, in der Form des Werkzeugs.
    private let licences = """
    Logging in using cached credentials.
    License packageID 0:
     - State   : Active (flags 0x200) - Purchased : Fri Oct 10 16:43:20 2003 in "", Complimentary
     - Apps\t: 5, 7, 8, 90, ... (196 in total)
     - Depots : 0, 1, ... (300 in total)
    License packageID 12345:
     - State   : Active (flags 0x0) - Purchased : Mon Jan 1 10:00:00 2024 in "DE", Wallet
     - Apps\t: 885000,  (1 in total)
    License packageID 999:
     - State   : Expired (flags 0x0) - Purchased : Mon Jan 1 10:00:00 2024 in "DE", Wallet
     - Apps\t: 111111,  (1 in total)
    """

    func testLicencesNameActiveAppsAndShortenedPackages() {
        let read = SteamLibraryRead.licensed(licences)
        XCTAssertEqual(read.apps, ["5", "7", "8", "90", "885000"])
        XCTAssertEqual(read.truncated, ["0"])
    }

    func testPackageAppsComeFromAppIds() {
        let output = """
        PackageID : 8664, change number : 26253459/26253459
        "8664"
        {
        \t"packageid"\t\t"8664"
        \t"appids"
        \t{
        \t\t"0"\t\t"3900"
        \t\t"1"\t\t"3910"
        \t}
        }
        """
        XCTAssertEqual(SteamLibraryRead.packageApps(SteamKeyValues.blocks(output, header: "PackageID")), ["3900", "3910"])
    }

    /// App-Daten in der Form von `app_info_print`: ein Spiel mit Android-Depot, Zusatzinhalt und Windows-Depot, ein
    /// Spiel nur für Windows und ein Zusatzinhalt.
    private let appInfo = """
    AppID : 885000, change number : 39880928/0, last change : Sat Oct 17 14:16:53 2026
    "885000"
    {
    \t"common"
    \t{
    \t\t"name"\t\t"Synth \\"Riders\\""
    \t\t"type"\t\t"Game"
    \t\t"oslist"\t\t"windows,android"
    \t}
    \t"config"
    \t{
    \t\t"launch"
    \t\t{
    \t\t\t"0"
    \t\t\t{
    \t\t\t\t"executable"\t\t"SynthRiders.exe"
    \t\t\t\t"config"
    \t\t\t\t{
    \t\t\t\t\t"oslist"\t\t"windows"
    \t\t\t\t}
    \t\t\t}
    \t\t\t"1"
    \t\t\t{
    \t\t\t\t"executable"\t\t"SynthRidersFrame.apk"
    \t\t\t\t"config"
    \t\t\t\t{
    \t\t\t\t\t"oslist"\t\t"android"
    \t\t\t\t}
    \t\t\t}
    \t\t}
    \t}
    \t"depots"
    \t{
    \t\t"885001"
    \t\t{
    \t\t\t"config"
    \t\t\t{
    \t\t\t\t"oslist"\t\t"windows"
    \t\t\t}
    \t\t\t"manifests"
    \t\t\t{
    \t\t\t\t"public"
    \t\t\t\t{
    \t\t\t\t\t"gid"\t\t"111"
    \t\t\t\t\t"size"\t\t"5"
    \t\t\t\t}
    \t\t\t}
    \t\t}
    \t\t"885002"
    \t\t{
    \t\t\t"config"
    \t\t\t{
    \t\t\t\t"oslist"\t\t"android"
    \t\t\t}
    \t\t\t"manifests"
    \t\t\t{
    \t\t\t\t"public"
    \t\t\t\t{
    \t\t\t\t\t"gid"\t\t"4910607680297335048"
    \t\t\t\t\t"size"\t\t"763448501"
    \t\t\t\t}
    \t\t\t}
    \t\t}
    \t\t"885009"
    \t\t{
    \t\t\t"config"
    \t\t\t{
    \t\t\t\t"oslist"\t\t"android"
    \t\t\t}
    \t\t\t"dlcappid"\t\t"885010"
    \t\t\t"manifests"
    \t\t\t{
    \t\t\t\t"public"
    \t\t\t\t{
    \t\t\t\t\t"gid"\t\t"222"
    \t\t\t\t}
    \t\t\t}
    \t\t}
    \t\t"branches"
    \t\t{
    \t\t\t"public"
    \t\t\t{
    \t\t\t\t"buildid"\t\t"1"
    \t\t\t}
    \t\t}
    \t}
    }
    AppID : 620980, change number : 1/0, last change : Thu Oct 15 19:17:21 2026
    "620980"
    {
    \t"common"
    \t{
    \t\t"name"\t\t"Beat Saber"
    \t\t"type"\t\t"Game"
    \t}
    \t"depots"
    \t{
    \t\t"620981"
    \t\t{
    \t\t\t"config"
    \t\t\t{
    \t\t\t\t"oslist"\t\t"windows"
    \t\t\t}
    \t\t}
    \t}
    }
    AppID : 885010, change number : 1/0, last change : Thu Oct 15 19:17:21 2026
    "885010"
    {
    \t"common"
    \t{
    \t\t"name"\t\t"Synth Riders – DLC"
    \t\t"type"\t\t"DLC"
    \t}
    }
    """

    func testOnlyGamesWithAnOwnAndroidDepotAreKept() {
        let apps = SteamLibraryRead.androidApps(SteamKeyValues.blocks(appInfo, header: "AppID"))
        XCTAssertEqual(apps, [SteamAndroidApp(appId: "885000", name: "Synth \"Riders\"",
                                              depots: [.init(id: "885002", manifest: "4910607680297335048", bytes: 763_448_501)],
                                              apks: ["SynthRidersFrame.apk"])])
        XCTAssertEqual(apps.first?.bytes, 763_448_501)
    }

    func testDepotWithoutPublicVersionIsLeftOut() {
        let noManifest = appInfo.replacingOccurrences(of: "\"4910607680297335048\"", with: "\"not a number\"")
        XCTAssertEqual(SteamLibraryRead.androidApps(SteamKeyValues.blocks(noManifest, header: "AppID")), [])
    }

    private let app = SteamAndroidApp(appId: "2059670", name: "Moss II VR",
                                      depots: [.init(id: "2059672", manifest: "8991431504875240653", bytes: 5_157_251_648)],
                                      apks: ["Moss2-arm64.apk", "Moss2-Android-Test-arm64.apk", "Moss2-Android-Shipping-arm64.apk"])

    func testApkIsTheShippingOneFromTheLaunchOptions() {
        let files = [SteamDraft.DepotFile(path: "Moss2-Android-Test-arm64.apk", size: 1),
                     SteamDraft.DepotFile(path: "Moss2-Android-Shipping-arm64.apk", size: 2)]
        XCTAssertEqual(SteamDraft.apk(in: files, launch: app.apks)?.name, "Moss2-Android-Shipping-arm64.apk")
        // Ohne passende Startoption: das einzige APK im Depot, sonst keins.
        XCTAssertEqual(SteamDraft.apk(in: [.init(path: "game.apk", size: 1)], launch: [])?.name, "game.apk")
        XCTAssertNil(SteamDraft.apk(in: files, launch: []))
    }

    func testFilesArePlacedLikeOnAQuest() {
        let pkg = "com.polyarc.Moss2"
        XCTAssertEqual(SteamDraft.placement(of: .init(path: "main.1.com.polyarc.Moss2.obb", size: 1), package: pkg).role, "main-obb")
        XCTAssertEqual(SteamDraft.placement(of: .init(path: "main.1.com.polyarc.Moss2.obb", size: 1), package: pkg).dest, DraftRecipe.obbPlaceholder)
        XCTAssertEqual(SteamDraft.placement(of: .init(path: "Android/obb/com.polyarc.Moss2/patch.1.obb", size: 1), package: pkg).dest,
                       "android-files/Android/obb/com.polyarc.Moss2")
        XCTAssertEqual(SteamDraft.placement(of: .init(path: "bundles/a.bundle", size: 1), package: pkg).dest,
                       "android-files/Android/obb/com.polyarc.Moss2/bundles")
        XCTAssertEqual(SteamDraft.placement(of: .init(path: "a.bundle", size: 1), package: pkg).dest, "android-files/Android/obb/com.polyarc.Moss2")
        // Ein Ordner `obb` ganz oben ist der OBB-Ordner des Pakets (Escape Simulator: obb/assets/*.bundle).
        XCTAssertEqual(SteamDraft.placement(of: .init(path: "obb/assets/vr.bundle", size: 1), package: pkg).dest,
                       "android-files/Android/obb/com.polyarc.Moss2/assets")
        XCTAssertEqual(SteamDraft.placement(of: .init(path: "OBB/a.bundle", size: 1), package: pkg).dest, "android-files/Android/obb/com.polyarc.Moss2")
        XCTAssertEqual(SteamDraft.placement(of: .init(path: "obbdata/a.bundle", size: 1), package: pkg).dest,
                       "android-files/Android/obb/com.polyarc.Moss2/obbdata")
    }

    func testDraftCarriesChecksumsAndTheSteamSource() throws {
        let files = [SteamDraft.DepotFile(path: "Moss2-Android-Shipping-arm64.apk", size: 200),
                     SteamDraft.DepotFile(path: "Moss2-Android-Test-arm64.apk", size: 100),
                     SteamDraft.DepotFile(path: "main.42.com.polyarc.Moss2.obb", size: 300)]
        let recipe = try SteamDraft.make(app: app, files: files, package: "com.polyarc.Moss2", versionCode: 42, versionName: "1.0",
                                         target: "x2059670", minCommit: "") { String(repeating: "a", count: 63) + String($0.size % 10) }
        XCTAssertEqual(recipe.id, "steam-2059670")
        XCTAssertEqual(recipe.source, .steam)
        XCTAssertEqual(recipe.store.steamAppId, "2059670")
        XCTAssertEqual(recipe.files.map(\.role), ["apk", "main-obb"], "die Testfassung des APKs gehört nicht dazu")
        XCTAssertEqual(recipe.files[0].localName, "x2059670.apk")
        XCTAssertEqual(recipe.files.map(\.size), [200, 300])
        XCTAssertTrue(recipe.files.allSatisfy { $0.sha256 != nil && $0.source?.steam?.depots.first?.manifest == "8991431504875240653" })
        XCTAssertEqual(SteamDraft.appId(of: recipe.id), "2059670")
        XCTAssertNil(SteamDraft.appId(of: "store-2059670"))
    }

    func testDraftKeepsTwoFilesOfTheSameNameApart() throws {
        let files = [SteamDraft.DepotFile(path: "Moss2-arm64.apk", size: 1),
                     SteamDraft.DepotFile(path: "a/data.bin", size: 1), SteamDraft.DepotFile(path: "b/c/data.bin", size: 2),
                     SteamDraft.DepotFile(path: "data.bin", size: 3)]
        let recipe = try SteamDraft.make(app: app, files: files, package: "p", versionCode: 1, versionName: "", target: "x2059670",
                                         minCommit: "") { _ in String(repeating: "b", count: 64) }
        let data = recipe.files.filter { $0.role == "content-bundle" }
        XCTAssertEqual(data.map(\.name), ["data.bin", "b_c__data.bin", "root__data.bin"])
        XCTAssertEqual(data.map { StagePlan.destination(for: $0) }, [
            "Documents/android-files/Android/obb/p/a/data.bin",
            "Documents/android-files/Android/obb/p/b/c/data.bin",
            "Documents/android-files/Android/obb/p/data.bin",
        ], "on the device each file is called as in the depot again")
        XCTAssertEqual(SteamDraft.storeName(for: .init(path: "x/data.bin", size: 1), taken: ["x__data.bin"]), "x__data.bin-2")
        XCTAssertEqual(SteamDraft.storeName(for: .init(path: ".hidden/data.bin", size: 1), taken: []), "_.hidden__data.bin")
        let deep = String(repeating: "folder/", count: 40) + "data.bin"
        XCTAssertEqual(SteamDraft.storeName(for: .init(path: deep, size: 1), taken: []).count, 12 + 2 + 8)
    }

    func testAdopterFindsSameNamedFilesByChecksum() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-dup-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let depot = dir.appendingPathComponent("depot", isDirectory: true)
        for (path, text) in [("game.apk", "apk"), ("a/analytics.json", "{\"a\":1}"), ("b/analytics.json", "{\"b\":22}")] {
            let url = depot.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let listed = SteamDraft.listFiles(in: [depot])
        let urls = Dictionary(uniqueKeysWithValues: listed.map { ($0.file.path, $0.url) })
        let one = SteamAndroidApp(appId: "1", name: "One", depots: [.init(id: "2", manifest: "3", bytes: 1)], apks: [])
        let recipe = try SteamDraft.make(app: one, files: listed.map(\.file), package: "p", versionCode: 1, versionName: "",
                                         target: "x1", minCommit: "") { try Hashing.sha256(of: urls[$0.path]!) }
        let store = ContentStore(root: dir.appendingPathComponent("store", isDirectory: true))
        let result = try Adopter(store: store).adopt(recipe: recipe, from: [depot], maxDepth: 8)
        XCTAssertEqual(Set(result.adopted), Set(recipe.files.map(\.name)))
        for file in recipe.files where file.role == "content-bundle" {
            let stored = try Data(contentsOf: store.url(for: file, in: recipe))
            let original = try Data(contentsOf: depot.appendingPathComponent(String(file.dest!.dropFirst("android-files/Android/obb/p/".count)))
                .appendingPathComponent(file.localName ?? file.name))
            XCTAssertEqual(stored, original)
        }
    }

    func testDraftWithoutApkIsRefused() {
        XCTAssertThrowsError(try SteamDraft.make(app: app, files: [.init(path: "readme.txt", size: 1)], package: "p", versionCode: 1,
                                                 versionName: "", target: "x2059670", minCommit: "") { _ in "" }) { error in
            XCTAssertEqual(error as? SteamDraftError, .noApk)
        }
    }

    func testPlaceholderIsASteamGameWithoutFiles() {
        let placeholder = SteamDraft.placeholder(app: app)
        XCTAssertEqual(placeholder.id, "steam-2059670")
        XCTAssertEqual(placeholder.source, .steam)
        XCTAssertTrue(placeholder.files.isEmpty)
        XCTAssertEqual(OwnershipCache.key(for: placeholder), "steam:2059670")
    }

    func testListingSkipsSteamsOwnFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-depot-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("Android/obb/p"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: dir.appendingPathComponent("game.apk"))
        try Data("1".utf8).write(to: dir.appendingPathComponent("steam_appid.txt"))
        try Data("yy".utf8).write(to: dir.appendingPathComponent("Android/obb/p/main.1.p.obb"))
        let listed = SteamDraft.listFiles(in: [dir]).map(\.file).sorted { $0.path < $1.path }
        XCTAssertEqual(listed, [.init(path: "Android/obb/p/main.1.p.obb", size: 2), .init(path: "game.apk", size: 1)])
    }

    func testLibraryCacheGoesStaleAfterADay() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-steamlib-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let cache = SteamLibraryCache(store: ContentStore(root: dir))
        XCTAssertNil(cache.load())
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let library = SteamLibrary(checked: now, apps: [app])
        try cache.save(library)
        XCTAssertEqual(cache.load(), library)
        XCTAssertFalse(library.isStale(now: now.addingTimeInterval(3600)))
        XCTAssertTrue(library.isStale(now: now.addingTimeInterval(25 * 3600)))
        cache.clear()
        XCTAssertNil(cache.load())
    }
}

/// Titelbilder von Steam: welche Adressen und Bilder angenommen werden, und wie der Zwischenspeicher sie führt.
final class SteamArtTests: XCTestCase {
    func testFixedAddressesAndHosts() {
        XCTAssertEqual(SteamArt.fixedURLs(steamAppId: "438100").map(\.lastPathComponent), ["capsule_616x353.jpg", "header.jpg"])
        XCTAssertTrue(SteamArt.isAllowedImageHost(URL(string: "https://shared.akamai.steamstatic.com/a.jpg")!))
        XCTAssertFalse(SteamArt.isAllowedImageHost(URL(string: "http://shared.akamai.steamstatic.com/a.jpg")!))
        XCTAssertFalse(SteamArt.isAllowedImageHost(URL(string: "https://steamstatic.com.evil.example/a.jpg")!))
    }

    func testLandscapeShapes() {
        XCTAssertTrue(SteamArt.isLandscape(width: 616, height: 353))
        XCTAssertTrue(SteamArt.isLandscape(width: 460, height: 215))
        XCTAssertFalse(SteamArt.isLandscape(width: 600, height: 900), "Hochformat")
        XCTAssertFalse(SteamArt.isLandscape(width: 231, height: 87), "zu klein")
        XCTAssertFalse(SteamArt.isLandscape(width: 3840, height: 1240), "Bibliotheks-Banner")
    }

    func testHeaderImageFromAppDetails() {
        let ok = Data(#"{"4688290":{"success":true,"data":{"header_image":"https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/4688290/6b7a/header.jpg?t=1"}}}"#.utf8)
        XCTAssertEqual(SteamArt.headerImage(inAppDetails: ok, steamAppId: "4688290")?.lastPathComponent, "header.jpg")
        let foreign = Data(#"{"4688290":{"success":true,"data":{"header_image":"https://evil.example/header.jpg"}}}"#.utf8)
        XCTAssertNil(SteamArt.headerImage(inAppDetails: foreign, steamAppId: "4688290"))
        XCTAssertNil(SteamArt.headerImage(inAppDetails: Data(#"{"4688290":{"success":false}}"#.utf8), steamAppId: "4688290"))
        XCTAssertNil(SteamArt.headerImage(inAppDetails: ok, steamAppId: "1"))
    }

    func testCacheKeysForSteamPictures() {
        XCTAssertTrue(CoverCache.isAppId("steam-438100"))
        XCTAssertTrue(CoverCache.isAppId("2264524423619421"))
        XCTAssertFalse(CoverCache.isAppId("steam-"))
        XCTAssertFalse(CoverCache.isAppId("steam-../x"))
    }

    func testLoaderAsksSteamForSteamKeys() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-steamart-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let asked = Asked()
        let loader = CoverLoader(cache: CoverCache(directory: dir), fromCatalog: { _ in nil },
                                 fromSteam: { id in await asked.add("steam:\(id)"); return nil },
                                 fetch: { id in await asked.add("meta:\(id)"); return nil })
        _ = await loader.image(appId: "steam-438100")
        _ = await loader.image(appId: "2264524423619421")
        let calls = await asked.all
        XCTAssertEqual(calls.sorted(), ["meta:2264524423619421", "steam:438100"])
    }

    private actor Asked {
        var all: [String] = []
        func add(_ s: String) { all.append(s) }
    }
}

/// Icon und Startbild eines installierten Steam-Spiels aus Bibliotheksbild und Logo von Steam.
final class SteamIconArtTests: XCTestCase {
    private func png(width: Int, height: Int) -> Data {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    func testSteamGameUsesFetchedLibraryArt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-steamicon-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let store = ContentStore(root: dir)
        let recipe = SteamDraft.placeholder(app: SteamAndroidApp(appId: "999999901", name: "Test", depots: [], apks: []))
        XCTAssertNil(Toolchain.chooseIcon(recipe: recipe, store: store))
        let folder = Toolchain.steamArtURL(store: store, recipe: recipe).appendingPathComponent("999999901", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try png(width: 1920, height: 620).write(to: folder.appendingPathComponent("library_hero.jpg"))
        try png(width: 640, height: 360).write(to: folder.appendingPathComponent("logo.png"))
        guard case .layered? = Toolchain.chooseIcon(recipe: recipe, store: store)?.source else { return XCTFail("kein Icon aus den Steam-Bildern") }
        XCTAssertNotNil(StartHero.choose(recipe: recipe, store: store))
    }
}
