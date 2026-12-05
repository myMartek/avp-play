import XCTest
@testable import AVPPlayCore
import ImageIO

final class RecipeTests: XCTestCase {
    func recipe(files: [RecipeFile], addons: Addons? = nil) -> Recipe {
        Recipe(schema: 1, id: "demo", title: "Demo", package: "com.example.demo", versionName: "1.0", versionCode: 7,
               store: .init(appId: "123"), toolchain: .init(target: "demo", minCommit: "abc"), files: files,
               addons: addons, status: .init(playability: "untested", download: "unknown", notes: nil), icon: nil)
    }
    func file(_ name: String, required: Bool = true, size: Int64? = 10, sha: String? = nil, locale: String? = nil,
              dest: String? = "android-files/obb") -> RecipeFile {
        RecipeFile(name: name, role: "x", id: "42", size: size, sha256: sha, required: required, dest: dest,
                   localName: nil, locale: locale, source: nil)
    }

    func testValidRecipePasses() throws {
        try recipe(files: [file("a.obb"), file("b.obb", sha: String(repeating: "a", count: 64))]).validate()
    }

    func testRejectsPathsLeadingOutside() {
        for bad in ["../x", "a/b", ".hidden", "", "..", "a\\b"] {
            XCTAssertThrowsError(try recipe(files: [file(bad)]).validate(), "Name \(bad)")
        }
        for bad in ["/etc", "a/../b", "a//b", "../x"] {
            XCTAssertThrowsError(try recipe(files: [file("a", dest: bad)]).validate(), "Ziel \(bad)")
        }
    }

    func testRejectsNonNumericIdsDuplicateNamesAndBadChecksums() {
        var f = file("a"); f.id = "12; rm -rf"
        XCTAssertThrowsError(try recipe(files: [f]).validate())
        XCTAssertThrowsError(try recipe(files: [file("a"), file("a")]).validate())
        XCTAssertThrowsError(try recipe(files: [file("a", sha: "xyz")]).validate())
        var r = recipe(files: [file("a")]); r.schema = 2
        XCTAssertThrowsError(try r.validate()) { XCTAssertEqual($0 as? RecipeError, .unsupportedSchema(2)) }
    }

    func testShippedRecipesLoadAndValidate() throws {
        // die mitgelieferten Rezepte: Paket liegt in <Projekt>/core, Rezepte in <Projekt>/recipes
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("recipes")
        let all = try RecipeStore(directory: dir).loadAll()
        // Die Referenzspiele und Sonderapps sind da; dazu kommen Rezepte, die aus einem geprüften Entwurf entstanden
        // sind. Die tragen die Kennung des Entwurfs (`store-<App-Kennung>`), damit schon Geladenes weiter gilt.
        let ids = Set(all.map(\.id))
        let byHand: Set<String> = ["alyx", "batman", "beatsaber140", "csvr", "doom3quest", "halflife", "hl2", "jkxr-academy", "jkxr-outcast", "moss", "portal", "revc", "skyrimvr", "vivecraft", "walkabout", "wrath2"]
        XCTAssertTrue(ids.isSuperset(of: byHand))
        for recipe in all where !byHand.contains(recipe.id) {
            // (a verified Steam draft carries the Steam key instead, `steam-<Steam app id>`)
            XCTAssertEqual(recipe.id, recipe.store.appId.map(DraftRecipe.identifier(appId:))
                ?? recipe.store.steamAppId.flatMap(SteamCatalogGame.serviceKey(steamAppId:)), "\(recipe.id)")
            // verified or community-confirmed; anything else does not belong in the shipped recipes
            XCTAssertTrue(["verified", "community"].contains(recipe.status.playability),
                          "\(recipe.id): \(recipe.status.playability)")
            XCTAssertFalse(recipe.files.isEmpty, "\(recipe.id)")
        }
        // JKXR: an open-source engine built from source with a toolchain of its own kind, one recipe (and app) per
        // game. Each game's data is one data folder from the player's Steam purchase, only its 'base', in the folder
        // the app has always read; there are no single files.
        for (id, dest) in [("jkxr-outcast", "JediOutcast"), ("jkxr-academy", "JediAcademy")] {
            let jkxr = try XCTUnwrap(all.first { $0.id == id })
            XCTAssertEqual(jkxr.toolchain.kind, "jkxr", id)
            XCTAssertEqual(jkxr.toolchain.target, id)
            XCTAssertTrue(jkxr.files.isEmpty, id)
            let trees = TreeStore.dataTrees(of: jkxr)
            XCTAssertEqual(trees.count, 1, id)
            XCTAssertEqual(trees.first?.dest, dest)
            XCTAssertEqual(trees.first?.only, ["base"])
            XCTAssertEqual(trees.first?.source.steam?.folder, "GameData")
            XCTAssertTrue(trees.first?.markers.allSatisfy { $0.path.hasPrefix("base/") } ?? false, id)
            XCTAssertTrue(SteamFetcher.fetchesInJob(jkxr), id)
            // Steam has no library pictures for these two: the app icon is the game's client icon.
            XCTAssertEqual(jkxr.icon?.steamClientIcon?.count, 40, id)
        }
        // Skyrim VR: a Windows game with a toolchain of its own kind; its two folders come from the user's Steam
        // account, and both are for the toolchain (nothing goes to the device as a data folder).
        let skyrim = try XCTUnwrap(all.first { $0.id == "skyrimvr" })
        XCTAssertEqual(skyrim.toolchain.kind, "vxruntime")
        // Its only files are the language packs: optional, chosen by language, each from that language's Steam depot.
        // A voice archive has a name of its own and goes into the game's Data folder. A file that carries the name of
        // one of the game's own (the Japanese and Chinese archives, one Polish strings file) is kept under a name of
        // its own in the library and goes to a folder of its language on the device, from where the game's app puts
        // it in place for the language in use. All are emptied on the device when no longer wanted (the app treats an
        // empty one as absent). The texts of the other languages need no file.
        XCTAssertEqual(Set(skyrim.files.compactMap(\.locale)), ["de-DE", "fr-FR", "it-IT", "es-ES", "pl-PL", "ru-RU", "ja-JP", "zh-TW"])
        XCTAssertEqual(Set(skyrim.files.map(\.name)).count, skyrim.files.count, "every file has its own name in the library")
        XCTAssertEqual(Set(skyrim.files.compactMap { StagePlan.destination(for: $0) }).count, skyrim.files.count, "and its own place on the device")
        for file in skyrim.files {
            XCTAssertFalse(file.required, file.name)
            XCTAssertEqual(file.role, "audio-locale", file.name)
            XCTAssertEqual(file.clearable, true, file.name)
            XCTAssertEqual(file.source?.steam?.app, "611670", file.name)
            XCTAssertEqual(file.source?.steam?.depots.count, 1, file.name)
            XCTAssertNotNil(file.sha256, file.name)
            XCTAssertNotNil(file.size, file.name)
            let code = String((file.locale ?? "").prefix(2))
            if file.name.hasPrefix("Skyrim - Voices_") {
                XCTAssertEqual(file.name, "Skyrim - Voices_\(code)0.bsa")
                XCTAssertEqual(file.dest, "root/SkyrimVR/Data", file.name)
                XCTAssertNil(file.localName, file.name)
            } else {
                XCTAssertTrue(file.dest?.hasPrefix("root/lang/\(code)/Data") == true, file.name)
                XCTAssertNotNil(file.localName, file.name)
                XCTAssertTrue(file.name.contains(".\(code)."), file.name)
            }
        }
        XCTAssertEqual(skyrim.files.filter { $0.name.hasPrefix("Skyrim - Voices_") }.count, 7, "Chinese has no voices of its own")
        XCTAssertEqual(TreeStore.toolchainTrees(of: skyrim).map(\.role), [.game, .sysroot])
        XCTAssertTrue(TreeStore.dataTrees(of: skyrim).isEmpty)
        XCTAssertTrue(SteamFetcher.fetchesInJob(skyrim))
        XCTAssertEqual(Set((skyrim.trees ?? []).compactMap { $0.source.steam?.app }), ["611670", "250820"])
        // GTA Vice City through reVC: a toolchain of its own kind, pinned to a commit; the game is one folder from the
        // user's Steam account (no single files), for the toolchain, and a job fetches it.
        let revc = try XCTUnwrap(all.first { $0.id == "revc" })
        XCTAssertEqual(revc.toolchain.kind, "revc")
        XCTAssertNotNil(revc.toolchain.source)
        XCTAssertTrue(revc.files.isEmpty)
        XCTAssertEqual(TreeStore.toolchainTrees(of: revc).map(\.role), [.game])
        XCTAssertEqual((revc.trees ?? []).compactMap { $0.source.steam?.app }, ["12110"])
        XCTAssertTrue(SteamFetcher.fetchesInJob(revc))
        // Half-Life through LambdaVision: a toolchain of its own kind, pinned to a commit; the game is one folder from
        // the user's Steam account (the pre-anniversary depots of app 70), for the toolchain, and a job fetches it.
        let halflife = try XCTUnwrap(all.first { $0.id == "halflife" })
        XCTAssertEqual(halflife.toolchain.kind, "lambdavision")
        XCTAssertNotNil(halflife.toolchain.source)
        XCTAssertTrue(halflife.files.isEmpty)
        XCTAssertEqual(TreeStore.toolchainTrees(of: halflife).map(\.role), [.game])
        XCTAssertEqual((halflife.trees ?? []).compactMap { $0.source.steam?.app }, ["70"])
        XCTAssertEqual((halflife.trees ?? []).flatMap { $0.source.steam?.depots.map(\.id) ?? [] }, ["1", "96"])
        XCTAssertTrue(SteamFetcher.fetchesInJob(halflife))
        // Every other shipped game is Klepton's, but for the two JKXR games.
        XCTAssertEqual(all.filter { $0.toolchain.kind != nil }.map(\.id).sorted(), ["halflife", "jkxr-academy", "jkxr-outcast", "revc", "skyrimvr"])
        // Counter-Strike: ein frei ladbares APK mit Prüfsumme, und die Daten des Originalspiels als ein Ordner aus dem
        // Steam-Konto des Nutzers – nur 'cstrike' und 'valve', an dem Ort, an dem die Engine sie sucht.
        let cs = try XCTUnwrap(all.first { $0.id == "csvr" })
        XCTAssertEqual(cs.files.map(\.role), ["apk"])
        XCTAssertEqual(cs.files[0].source?.kind, .url)
        XCTAssertNotNil(cs.files[0].sha256)
        let data = try XCTUnwrap(TreeStore.dataTrees(of: cs).first)
        XCTAssertEqual(TreeStore.dataTrees(of: cs).count, 1)
        XCTAssertTrue(TreeStore.toolchainTrees(of: cs).isEmpty)
        XCTAssertEqual(data.dest, "android-files/xash")
        XCTAssertEqual(data.only.map(Set.init), ["cstrike", "valve"])
        XCTAssertEqual(data.source.kind, .user)
        XCTAssertEqual(data.source.steam?.app, "10")
        XCTAssertEqual(data.source.steam?.depots.map(\.id), ["11", "1"])
        XCTAssertTrue(data.markers.allSatisfy { m in data.only!.contains { m.path.hasPrefix($0 + "/") } })

        // Half-Life: Alyx bietet die deutsche Sprachausgabe als wählbare Datei an: nie Pflicht, aus dem Steam-Konto
        // des Nutzers in einer festgelegten Fassung, und am Ziel das Archiv des Sprachordners, den das Spiel einbindet.
        let alyx = try XCTUnwrap(all.first { $0.id == "alyx" })
        XCTAssertTrue(alyx.files.allSatisfy { !$0.required })
        let voices = try XCTUnwrap(alyx.files.first { $0.role == "voices" })
        XCTAssertNotNil(voices.title)
        XCTAssertNotNil(voices.size)
        XCTAssertEqual(voices.source?.kind, .user)
        XCTAssertEqual(voices.source?.steam?.app, "546560")
        XCTAssertEqual(voices.source?.steam?.depots.count, 1)
        XCTAssertEqual(StagePlan.destination(for: voices), "Documents/lx/game/hlvr_german/pak01_dir.vpk")
        XCTAssertEqual(voices.clearable, true)
        XCTAssertFalse(FetchPlan.wantedFiles(recipe: alyx, selection: FetchSelection()).contains(voices))
        XCTAssertTrue(FetchPlan.wantedFiles(recipe: alyx, selection: FetchSelection(optionalNames: [voices.name])).contains(voices))
        let wrath = try XCTUnwrap(all.first { $0.id == "wrath2" })
        XCTAssertEqual(wrath.files.filter(\.required).count, 84)
        XCTAssertTrue(wrath.files.filter(\.required).allSatisfy { $0.sha256 != nil && $0.size != nil })
        let bs = try XCTUnwrap(all.first { $0.id == "beatsaber140" })
        XCTAssertEqual(bs.addons?.kind, .deliveredAssets)
        XCTAssertEqual(bs.addons?.items?.count, 280)
        // Beat Saber folgt seit 1.45 dem Store wie die anderen: nichts hält es bei seiner Fassung.
        XCTAssertNil(bs.store.pinned)
        XCTAssertEqual(bs.versionCode, 3237)
        XCTAssertTrue(bs.files.allSatisfy { $0.sha256 != nil && $0.size != nil })
        // …und die Fassungen davor bleiben als weitere geprüfte wählbar: dasselbe Spiel, derselbe Eintrag der Toolchain.
        let variants = RecipeStore(directory: dir).loadVariants()
        XCTAssertEqual(Set(variants.filter { $0.id == "beatsaber140" }.map(\.versionCode)), [1716, 3148])
        XCTAssertEqual(variants.first { $0.id == "beatsaber140" && $0.versionCode == 3148 }?.addons?.items?.count, 280)
        let old = try XCTUnwrap(variants.first { $0.id == "beatsaber140" && $0.versionCode == 1716 })
        XCTAssertEqual(old.versionCode, 1716)
        XCTAssertEqual(old.toolchain.target, bs.toolchain.target)
        XCTAssertEqual(old.store.appId, bs.store.appId)
        XCTAssertNil(old.store.pinned)
        XCTAssertEqual(old.status.playability, "verified")
        XCTAssertEqual(old.addons?.items?.count, 248)
        // Walkabout war vor 6.8 mit 6.7 geprüft; auch die bleibt als geprüfte Fassung wählbar.
        let golf = try XCTUnwrap(all.first { $0.id == "walkabout" })
        let golfOld = try XCTUnwrap(variants.first { $0.id == "walkabout" })
        XCTAssertEqual(golfOld.versionCode, 60366)
        XCTAssertEqual(golfOld.versionName, "6.7")
        XCTAssertEqual(golfOld.toolchain.target, golf.toolchain.target)
        XCTAssertEqual(golfOld.status.playability, "verified")
        XCTAssertTrue(variants.allSatisfy { v in all.contains { $0.id == v.id && $0.versionCode != v.versionCode } },
                      "jede weitere Fassung gehört zu einem Spiel des Ordners und ist eine andere als dessen")
    }
}

final class FetchPlanTests: XCTestCase {
    let helper = RecipeTests()

    func testOnlyRequiredFilesUnlessSelected() {
        let r = helper.recipe(files: [helper.file("main.obb"), helper.file("de.obb", required: false, locale: "de-DE"),
                                      helper.file("fr.obb", required: false, locale: "fr-FR"),
                                      helper.file("extra.bin", required: false)])
        XCTAssertEqual(FetchPlan.wantedFiles(recipe: r, selection: .init()).map(\.name), ["main.obb"])
        XCTAssertEqual(FetchPlan.wantedFiles(recipe: r, selection: .init(locales: ["de-DE"])).map(\.name), ["main.obb", "de.obb"])
        XCTAssertEqual(FetchPlan.wantedFiles(recipe: r, selection: .init(optionalNames: ["extra.bin"])).map(\.name),
                       ["main.obb", "extra.bin"])
    }

    func testAddonsAreNeverPlannedWithoutConfirmedPurchase() {
        let items = [AddonItem(sku: "P1S1", name: "songa", id: "1", size: nil, sha256: nil, group: "p1"),
                     AddonItem(sku: "P1S2", name: "songb", id: "2", size: nil, sha256: nil, group: "p1")]
        let r = helper.recipe(files: [helper.file("main.obb")],
                              addons: Addons(kind: .deliveredAssets, dest: "android-files/klepton-assets", items: items))
        XCTAssertEqual(FetchPlan.wantedFiles(recipe: r, selection: .init()).map(\.name), ["main.obb"])
        XCTAssertEqual(FetchPlan.wantedFiles(recipe: r, selection: .init(ownedSKUs: ["P1S2", "P9S9"])).map(\.name),
                       ["main.obb", "songb"])
    }

    func testActionsFollowLocalState() {
        let r = helper.recipe(files: [helper.file("a"), helper.file("b"), helper.file("c"), helper.file("d"),
                                      helper.file("e", size: nil)])
        let states: [String: ContentStore.FileState] = ["a": .missing, "b": .present(size: 10), "c": .present(size: 9),
                                                        "d": .partial(4), "e": .partial(4)]
        let plan = FetchPlan.plan(recipe: r, selection: .init()) { states[$0.name]! }
        XCTAssertEqual(plan.map(\.action), [.download, .keep, .download, .resume(from: 4), .resume(from: 4)])
    }

    func testOnlyRestrictsThePlan() {
        let r = helper.recipe(files: [helper.file("a"), helper.file("b")])
        XCTAssertEqual(FetchPlan.wantedFiles(recipe: r, selection: .init(only: ["b"])).map(\.name), ["b"])
    }
}

final class MetaClientTests: XCTestCase {
    func testNextPageDropsTokenAndStaysOnHost() {
        let next = MetaClient.sanitizedNextPage("https://graph.oculus.com/1/viewer_purchases?after=abc&access_token=OCAsecretsecretsecretsecret&limit=200")
        XCTAssertEqual(next?.host, "graph.oculus.com")
        XCTAssertFalse(next!.absoluteString.contains("access_token"))
        XCTAssertTrue(next!.absoluteString.contains("after=abc"))
        XCTAssertNil(MetaClient.sanitizedNextPage("https://example.com/1/viewer_purchases?after=abc"))
        XCTAssertNil(MetaClient.sanitizedNextPage("http://graph.oculus.com/1/viewer_purchases"))
    }

    func testRequestCarriesTokenOnlyInHeader() {
        let r = MetaClient.request(MetaClient.graphURL(path: "/me", query: [URLQueryItem(name: "fields", value: "id")]),
                                   token: "FRLexampleexampleexample")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer FRLexampleexampleexample")
        XCTAssertFalse(r.url!.absoluteString.contains("FRL"))
    }

    func testContentRangeTotal() {
        XCTAssertEqual(DownloadDelegate.totalSize(contentRange: "bytes 0-4095/43406683"), 43406683)
        XCTAssertNil(DownloadDelegate.totalSize(contentRange: "bytes 0-4095/*"))
        XCTAssertNil(DownloadDelegate.totalSize(contentRange: nil))
    }

    func testSKUFilter() {
        XCTAssertTrue(MetaClient.isPlainSKU("P17S1"))
        XCTAssertFalse(MetaClient.isPlainSKU("a b"))
        XCTAssertFalse(MetaClient.isPlainSKU("a\nsku evil"))
        XCTAssertFalse(MetaClient.isPlainSKU(""))
    }
}

final class SupportTests: XCTestCase {
    func testRedaction() {
        let token = "FRL" + String(repeating: "a", count: 175)
        XCTAssertEqual(Redaction.redact("x \(token) y"), "x <REDACTED> y")
        XCTAssertEqual(Redaction.redact("https://h/?id=1&access_token=abcDEF123&x=2"), "https://h/?id=1&access_token=<REDACTED>&x=2")
        XCTAssertEqual(Redaction.redact("Authorization: Bearer abc.def"), "Authorization: Bearer <REDACTED>")
        XCTAssertEqual(Redaction.redact("nichts Geheimes"), "nichts Geheimes")
    }

    func testTransferDropIsRecognisedFromTheSyncLog() throws {
        let drop = """
        [stage] -> Documents/lx/game/hlvr
        ERROR: The specified file could not be transferred. (com.apple.dt.CoreDeviceError error 7000 (0x1B58))
            The file service client failed to write data to the network socket because the socket was closed unexpectedly.
        !! staging game/hlvr failed — run this again to resume
        """
        XCTAssertTrue(Installer.isTransferDrop(drop))
        XCTAssertFalse(Installer.isTransferDrop("!! no mirror for target alyx — KL_LX_GAME is not set"))
        // Nur der Teil ab der Marke zählt: ein früherer Abbruch im selben Protokoll macht aus einem neuen Fehler keinen Abbruch.
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("qi-sync-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: log) }
        try Data((drop + "\n").utf8).write(to: log)
        let mark = ContentStore.fileSize(log) ?? 0
        let handle = try FileHandle(forWritingTo: log)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("!! something else\n".utf8))
        try handle.close()
        XCTAssertFalse(Installer.isTransferDrop(Installer.text(of: log, from: mark)))
        XCTAssertTrue(Installer.isTransferDrop(Installer.text(of: log, from: 0)))
    }

    func testApkMatchesRecipeEvenWhenTheRecipeKnowsNoPackage() {
        // Der Katalog führt nicht zu jedem Spiel den Paketnamen; ein Entwurf hat dann ein leeres Feld (Battle Talent).
        let helper = RecipeTests()
        var r = helper.recipe(files: [helper.file("a.apk")])            // com.example.demo, Code 7
        let info = ApkUnpacker.Info(package: "com.example.demo", versionCode: "7", versionName: "1.0", files: 1)
        XCTAssertTrue(Toolchain.apkMatches(info, recipe: r))
        XCTAssertFalse(Toolchain.apkMatches(ApkUnpacker.Info(package: "com.example.other", versionCode: "7", versionName: nil, files: 1), recipe: r))
        XCTAssertFalse(Toolchain.apkMatches(ApkUnpacker.Info(package: "com.example.demo", versionCode: "8", versionName: nil, files: 1), recipe: r))
        r.package = ""
        XCTAssertTrue(Toolchain.apkMatches(info, recipe: r), "unbekanntes Paket: der Versionscode entscheidet")
        XCTAssertFalse(Toolchain.apkMatches(ApkUnpacker.Info(package: "com.example.demo", versionCode: "8", versionName: nil, files: 1), recipe: r))
    }

    func testToolStartErrorsNameTheToolAndTheRemedy() {
        // Derselbe Fehlertyp dient Metas und Valves Werkzeug; die Meldung muss sagen, welches gemeint ist.
        XCTAssertTrue("\(LoginError.couldNotStart(tool: "steamcmd", why: "x"))".hasPrefix("steamcmd "))
        let rosetta = "\(LoginError.needsRosetta(tool: "steamcmd"))"
        XCTAssertTrue(rosetta.contains("steamcmd") && rosetta.contains(LoginError.rosettaCommand), rosetta)
    }

    func testGateDelay() {
        let t0 = ContinuousClock.now
        XCTAssertEqual(RequestGate.delay(lastFinished: nil, now: t0, minInterval: .seconds(5)), .zero)
        XCTAssertEqual(RequestGate.delay(lastFinished: t0, now: t0 + .seconds(2), minInterval: .seconds(5)), .seconds(3))
        XCTAssertEqual(RequestGate.delay(lastFinished: t0, now: t0 + .seconds(9), minInterval: .seconds(5)), .zero)
    }

    func testSha256OfFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qi-hash-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("abc".utf8).write(to: url)
        XCTAssertEqual(try Hashing.sha256(of: url), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testStoreStates() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qi-store-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let helper = RecipeTests()
        let f = helper.file("a.obb")
        let r = helper.recipe(files: [f])
        let store = ContentStore(root: root)
        XCTAssertEqual(store.state(of: f, in: r), .missing)
        try FileManager.default.createDirectory(at: store.directory(for: r), withIntermediateDirectories: true)
        try Data(count: 4).write(to: store.partialURL(for: f, in: r))
        XCTAssertEqual(store.state(of: f, in: r), .partial(4))
        try Data(count: 10).write(to: store.url(for: f, in: r))
        XCTAssertEqual(store.state(of: f, in: r), .present(size: 10))
    }
}

final class AdopterTests: XCTestCase {
    func testAdoptsOnlyVerifiedFiles() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("qi-adopt-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let source = tmp.appendingPathComponent("quelle/tief/er")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: source.appendingPathComponent("good.obb"))
        try Data("abd".utf8).write(to: source.appendingPathComponent("wrong.obb"))        // gleiche Größe, anderer Inhalt
        try Data("abc".utf8).write(to: source.appendingPathComponent("local.apk"))        // unter dem lokalen Namen
        try Data("abc".utf8).write(to: source.appendingPathComponent("nohash.bundle"))
        let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        let helper = RecipeTests()
        var apk = helper.file("Store-Name.apk", size: 3, sha: abc); apk.localName = "local.apk"
        let recipe = helper.recipe(files: [helper.file("good.obb", size: 3, sha: abc), helper.file("wrong.obb", size: 3, sha: abc),
                                           apk, helper.file("nohash.bundle", size: 3), helper.file("absent.obb", size: 3, sha: abc)])
        let store = ContentStore(root: tmp.appendingPathComponent("bestand"))
        let first = try Adopter(store: store).adopt(recipe: recipe, from: [tmp.appendingPathComponent("quelle")])
        XCTAssertEqual(first.adopted.sorted(), ["Store-Name.apk", "good.obb"])
        XCTAssertEqual(first.mismatched, ["wrong.obb"])
        XCTAssertEqual(first.unverifiable, ["nohash.bundle"])
        XCTAssertEqual(first.notFound, ["absent.obb"])
        XCTAssertEqual(try Hashing.sha256(of: store.url(for: apk, in: recipe)), abc)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url(for: helper.file("wrong.obb"), in: recipe).path))
        let second = try Adopter(store: store).adopt(recipe: recipe, from: [tmp.appendingPathComponent("quelle")])
        XCTAssertEqual(second.adopted, [])
        XCTAssertEqual(second.alreadyPresent, 2)
        // eine einzelne Datei als Quelle
        try Data("abc".utf8).write(to: tmp.appendingPathComponent("absent.obb"))
        let third = try Adopter(store: store).adopt(recipe: recipe, from: [tmp.appendingPathComponent("absent.obb")])
        XCTAssertEqual(third.adopted, ["absent.obb"])
    }
}

extension AdopterTests {
    /// Eine wählbare Sprachausgabe heißt am Ziel wie ein Archiv des Spiels. Wer den Spielordner übernimmt, bekommt
    /// deshalb keine Meldung über eine „andere Fassung“ – die Datei ist dort schlicht nicht dabei.
    func testAGameArchiveUnderTheDestinationNameIsNotAnotherVersion() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("qi-adopt-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let game = tmp.appendingPathComponent("game/hlvr"), workshop = tmp.appendingPathComponent("workshop/content/546560/3478102838")
        for dir in [game, workshop] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        try Data("das Archiv des Spiels".utf8).write(to: game.appendingPathComponent("pak01_dir.vpk"))
        try Data("abc".utf8).write(to: workshop.appendingPathComponent("3478102838.vpk"))
        let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        let helper = RecipeTests()
        var voices = helper.file("3478102838.vpk", required: false, size: 3, sha: abc, dest: "lx/game/hlvr_german")
        voices.localName = "pak01_dir.vpk"
        let recipe = helper.recipe(files: [voices])
        let store = ContentStore(root: tmp.appendingPathComponent("bestand"))

        let fromGame = try Adopter(store: store).adopt(recipe: recipe, from: [tmp.appendingPathComponent("game")])
        XCTAssertEqual(fromGame.mismatched, [])
        XCTAssertEqual(fromGame.notFound, ["3478102838.vpk"])
        // Unter ihrem eigenen Namen in einer anderen Fassung ist sie dagegen genau das: eine andere Fassung.
        let other = tmp.appendingPathComponent("anders")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data("abd".utf8).write(to: other.appendingPathComponent("3478102838.vpk"))
        XCTAssertEqual(try Adopter(store: store).adopt(recipe: recipe, from: [other]).mismatched, ["3478102838.vpk"])

        XCTAssertEqual(try Adopter(store: store).adopt(recipe: recipe, from: [tmp.appendingPathComponent("workshop")]).adopted, ["3478102838.vpk"])
        XCTAssertEqual(StagePlan.destination(for: voices), "Documents/lx/game/hlvr_german/pak01_dir.vpk")
    }
}

final class ApkUnpackerTests: XCTestCase {
    func testEntryFilterAndSafety() {
        XCTAssertTrue(ApkUnpacker.wanted("assets/bin/Data/x"))
        XCTAssertTrue(ApkUnpacker.wanted("lib/arm64-v8a/libmain.so"))
        XCTAssertFalse(ApkUnpacker.wanted("lib/armeabi-v7a/libmain.so"))
        XCTAssertFalse(ApkUnpacker.wanted("classes.dex"))
        XCTAssertTrue(ApkUnpacker.isSafeEntry("assets/a/b"))
        XCTAssertFalse(ApkUnpacker.isSafeEntry("../etc/passwd"))
        XCTAssertFalse(ApkUnpacker.isSafeEntry("assets/../../x"))
        XCTAssertFalse(ApkUnpacker.isSafeEntry("/abs"))
    }

    func testValueFormatting() {
        XCTAssertEqual(AXML.floatText(Float(2.1).bitPattern), "2.1")
        XCTAssertEqual(AXML.escape("a&b<c>\"d"), "a&amp;b&lt;c&gt;&quot;d")
        XCTAssertEqual(AXML.typedValue(type: 0x12, data: 1, raw: 0xFFFF_FFFF, strings: []), "true")
        XCTAssertEqual(AXML.typedValue(type: 0x10, data: 0xFFFF_FFFF, raw: 0xFFFF_FFFF, strings: []), "-1")
        XCTAssertEqual(AXML.typedValue(type: 0x01, data: 0x7f090021, raw: 0xFFFF_FFFF, strings: []), "@0x7f090021")
        XCTAssertEqual(AXML.typedValue(type: 0x03, data: 1, raw: 1, strings: ["a", "b"]), "b")
    }

    func testRejectsGarbage() {
        XCTAssertThrowsError(try AXML.decode(Data([1, 2, 3])))
        XCTAssertThrowsError(try AXML.decode(Data([3, 0, 8, 0, 0xFF, 0xFF, 0xFF, 0x7F, 1, 0, 8, 0, 0xFF, 0xFF, 0, 0])))
    }
}

final class StageTests: XCTestCase {
    let helper = RecipeTests()

    func testDestinations() {
        var apk = helper.file("Store.apk", dest: ""); apk.localName = "game.apk"
        XCTAssertEqual(StagePlan.destination(for: apk), "Documents/game.apk")
        XCTAssertEqual(StagePlan.destination(for: helper.file("main.obb", dest: "android-files/obb")), "Documents/android-files/obb/main.obb")
        XCTAssertNil(StagePlan.destination(for: helper.file("de.lang", dest: nil)))
    }

    func testOnlyMissingOrChangedFilesAreCopied() {
        let u = URL(fileURLWithPath: "/x")
        let a = helper.file("a.obb"), b = helper.file("b.obb"), c = helper.file("c.obb"), d = helper.file("d.lang", dest: nil)
        let items = StagePlan.plan(local: [(a, u, 10), (b, u, 10), (c, u, 10), (d, u, 10)],
                                   remote: ["Documents/android-files/obb/a.obb": 10, "Documents/android-files/obb/b.obb": 9])
        XCTAssertEqual(items.map(\.destination), ["Documents/android-files/obb/b.obb", "Documents/android-files/obb/c.obb"])
    }

    func testAddonFileContents() {
        let items = [AddonItem(sku: "P1S2", name: "songb", id: "22", size: nil, sha256: nil, group: nil),
                     AddonItem(sku: "P1S1", name: "songa", id: "11", size: nil, sha256: nil, group: nil)]
        XCTAssertEqual(AddonFiles.assetIndex(items),
                       "# klepton-assets v1 — vom Store gelieferte Zusatzdateien\nasset 11 songa\nasset 22 songb\n")
        let text = AddonFiles.entitlements(appId: "123", skus: ["Tiki", "Alice"], verified: Date(timeIntervalSince1970: 0))
        XCTAssertTrue(text.contains("app_id 123\nverified 1970-01-01T00:00:00Z\nsku Alice\nsku Tiki\n"))
    }

    func testConfirmedPurchasesSurviveAFailedRefresh() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qi-purch-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ContentStore(root: root)
        let r = helper.recipe(files: [helper.file("a")])
        struct Offline: Error {}

        let none = await PurchaseRecord.refresh(store: store, recipe: r) { _ in throw Offline() }
        XCTAssertNil(none)                                             // nie bestätigt: nichts freischalten

        let first = await PurchaseRecord.refresh(store: store, recipe: r) { _ in ["B", "A"] }
        XCTAssertEqual(first?.record.skus, ["A", "B"]); XCTAssertEqual(first?.source, .fresh)

        let failed = await PurchaseRecord.refresh(store: store, recipe: r) { _ in throw Offline() }
        XCTAssertEqual(failed?.record.skus, ["A", "B"])                // bestätigter Stand bleibt
        if case .cached = failed?.source {} else { XCTFail("erwartet: zwischengespeicherter Stand") }

        let refunded = await PurchaseRecord.refresh(store: store, recipe: r) { _ in ["A"] }
        XCTAssertEqual(refunded?.record.skus, ["A"])                   // erfolgreiche Abfrage ersetzt (Rückgabe wird sichtbar)
    }

    func testDeviceJsonParsing() throws {
        let devices = #"{"result":{"devices":[{"hardwareProperties":{"platform":"visionOS","reality":"physical","udid":"U1"},"connectionProperties":{"tunnelState":"connected","pairingState":"paired"},"deviceProperties":{"name":"VP","osVersionNumber":"27.2","developerModeStatus":"enabled"}},{"hardwareProperties":{"platform":"visionOS","reality":"simulated","udid":"S1"}},{"hardwareProperties":{"platform":"iOS","reality":"physical","udid":"I1"}}]}}"#
        XCTAssertEqual(try DeviceControl.parseDevices(Data(devices.utf8)),
                       [Device(udid: "U1", name: "VP", osVersion: "27.2", reachable: true, paired: true, developerMode: true, connected: true)])
        let files = #"{"result":{"files":[{"metadata":{"size":8964688},"name":"a","relativePath":"a","resources":{"isDirectory":false}},{"metadata":{"size":96},"relativePath":"dir","resources":{"isDirectory":true}}]}}"#
        XCTAssertEqual(try DeviceControl.parseFiles(Data(files.utf8)),
                       [RemoteFile(relativePath: "a", size: 8964688, isDirectory: false), RemoteFile(relativePath: "dir", size: 96, isDirectory: true)])
    }

    func testDefaultBundleId() {
        XCTAssertEqual(Toolchain.defaultBundleId(target: "moss", user: "Anna"), "anna.dev.klepton.target.moss")
    }
}

extension StageTests {
    /// Abgewähltes wird vom Gerät genommen – aber nur, was das Rezept dafür freigibt, was wirklich nicht gewählt ist
    /// und was dort noch mit Inhalt liegt.
    func testOnlyUnchosenClearableFilesWithContentAreWithdrawn() {
        let helper = RecipeTests()
        var voices = helper.file("voices.vpk", required: false, dest: "lx/game/hlvr_german")
        voices.localName = "pak01_dir.vpk"
        voices.clearable = true
        let language = helper.file("de.obb", required: false, locale: "de-DE")       // wählbar, aber nicht zum Leeren freigegeben
        var needed = helper.file("main.obb")
        needed.clearable = true                                                        // Pflichtdateien werden nie geleert
        let recipe = helper.recipe(files: [voices, language, needed])
        let there: [String: Int64] = ["Documents/lx/game/hlvr_german/pak01_dir.vpk": 1_429_961_940,
                                      "Documents/android-files/obb/de.obb": 10, "Documents/android-files/obb/main.obb": 10]

        let gone = StagePlan.withdrawals(recipe: recipe, wanted: ["main.obb"], remote: there)
        XCTAssertEqual(gone.map(\.destination), ["Documents/lx/game/hlvr_german/pak01_dir.vpk"])
        XCTAssertEqual(gone.first?.size, 1_429_961_940)
        // gewählt: bleibt
        XCTAssertTrue(StagePlan.withdrawals(recipe: recipe, wanted: ["main.obb", "voices.vpk"], remote: there).isEmpty)
        // schon geleert oder nie dort gewesen: nichts zu tun
        XCTAssertTrue(StagePlan.withdrawals(recipe: recipe, wanted: [], remote: ["Documents/lx/game/hlvr_german/pak01_dir.vpk": 0]).isEmpty)
        XCTAssertTrue(StagePlan.withdrawals(recipe: recipe, wanted: [], remote: [:]).isEmpty)
        // und eine geleerte Datei gilt beim Kopieren als fehlend: wieder angehakt, kommt sie zurück
        let plan = StagePlan.plan(local: [(voices, URL(fileURLWithPath: "/x/voices.vpk"), 1_429_961_940)],
                                  remote: ["Documents/lx/game/hlvr_german/pak01_dir.vpk": 0])
        XCTAssertEqual(plan.map(\.destination), ["Documents/lx/game/hlvr_german/pak01_dir.vpk"])
    }
}

final class AppIconTests: XCTestCase {
    /// Ein einfarbiges Testbild als PNG.
    func png(_ size: Int, red: CGFloat) -> Data {
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: red, green: 0.2, blue: 0.4, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    func testLayersAreFullSizeAndBackIsOpaque() throws {
        for source in [AppIcon.Source.single(png(192, red: 1)), .adaptive(background: png(432, red: 0), foreground: png(432, red: 1)),
                       .adaptive(background: nil, foreground: png(432, red: 1))] {
            let layers = try XCTUnwrap(AppIcon.layers(from: source))
            for data in [layers.back, layers.middle, layers.front] {
                let image = try XCTUnwrap(AppIcon.image(data))
                XCTAssertEqual(image.width, 1024); XCTAssertEqual(image.height, 1024)
            }
            let back = try XCTUnwrap(AppIcon.image(layers.back))
            XCTAssertTrue([.none, .noneSkipLast, .noneSkipFirst].contains(back.alphaInfo), "hinterste Ebene muss deckend sein")
        }
    }

    func testWritesImageStack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-icon-\(UUID().uuidString).solidimagestack")
        defer { try? FileManager.default.removeItem(at: dir) }
        try AppIcon.writeImageStack(.single(png(192, red: 1)), to: dir)
        for layer in ["Front", "Middle", "Back"] {
            let base = dir.appendingPathComponent("\(layer).solidimagestacklayer/Content.imageset")
            XCTAssertTrue(FileManager.default.fileExists(atPath: base.appendingPathComponent("\(layer.lowercased()).png").path))
            let json = try JSONSerialization.jsonObject(with: Data(contentsOf: base.appendingPathComponent("Contents.json"))) as? [String: Any]
            XCTAssertNotNil(json?["images"])
        }
        let top = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("Contents.json"))) as? [String: Any]
        XCTAssertEqual((top?["layers"] as? [[String: String]])?.count, 3)
    }

    func testDensityRanking() {
        XCTAssertGreaterThan(ResourceTable.rank(640), ResourceTable.rank(480))
        XCTAssertEqual(ResourceTable.rank(0xFFFE), 0); XCTAssertEqual(ResourceTable.rank(0), 0)
        XCTAssertTrue(AppIcon.isBitmap("res/Gx.PNG")); XCTAssertFalse(AppIcon.isBitmap("res/a.xml"))
    }

    func testPlaceholderAndCustomIcon() throws {
        let ordinary = AppIcon.Source.single(png(64, red: 0.5))
        XCTAssertFalse(AppIcon.isEnginePlaceholder(ordinary))
        XCTAssertEqual(AppIcon.fingerprint(ordinary).count, 64)
        // bei zweiteiligen Icons zählt der Vordergrund
        XCTAssertEqual(AppIcon.fingerprint(.adaptive(background: png(8, red: 0), foreground: png(64, red: 0.5))),
                       AppIcon.fingerprint(ordinary))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qi-custom-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertNil(AppIcon.custom(at: url))                      // gibt es nicht
        try Data("kein Bild".utf8).write(to: url)
        XCTAssertNil(AppIcon.custom(at: url))                      // kein Bild
        try png(256, red: 1).write(to: url)
        XCTAssertNotNil(AppIcon.custom(at: url))
    }

    func testResourceTableRejectsGarbage() {
        XCTAssertThrowsError(try ResourceTable.candidates(arsc: Data([1, 2, 3]), resourceId: 0x7f010000))
    }
}

final class StoreArtTests: XCTestCase {
    func testImageURLsFromStorePage() {
        let page = """
        <html><script type="application/ld+json" nonce="x">{"@context":"https://schema.org","@graph":[{"@type":["SoftwareApplication","Product"],"name":"Demo","image":[{"@id":"https://scontent-fra5-1.oculuscdn.com/v/a.webp?sig=1"},{"@id":"https://evil.example.com/b.webp"},{"@id":"http://scontent.oculuscdn.com/c.webp"},{"@id":"https://scontent.xx.fbcdn.net/d.webp"}]}]}</script></html>
        """
        XCTAssertEqual(StoreArt.imageURLs(inStorePage: page).map(\.host), ["scontent-fra5-1.oculuscdn.com", "scontent.xx.fbcdn.net"])
        XCTAssertEqual(StoreArt.imageURLs(inStorePage: "<html>nichts</html>"), [])
    }

    func testSquareCoverRule() {
        XCTAssertTrue(StoreArt.isSquareCover(width: 1440, height: 1440))
        XCTAssertTrue(StoreArt.isSquareCover(width: 1440, height: 1430))
        XCTAssertFalse(StoreArt.isSquareCover(width: 2560, height: 1440))
        XCTAssertFalse(StoreArt.isSquareCover(width: 1008, height: 1440))
        XCTAssertFalse(StoreArt.isSquareCover(width: 96, height: 96))
    }
}

final class SpecialAppTests: XCTestCase {
    let helper = RecipeTests()

    func testSourcesAreValidated() throws {
        var free = helper.file("port.apk", sha: String(repeating: "a", count: 64)); free.id = ""
        free.source = FileSource(kind: .url, url: "https://example.org/port.apk", hint: nil)
        var own = helper.file("pak000.pk4"); own.id = ""
        own.source = FileSource(kind: .user, url: nil, hint: "aus deinem Steam-Kauf")
        try helper.recipe(files: [free, own]).validate()

        var noHash = free; noHash.sha256 = nil                           // freier Download ohne Prüfsumme
        XCTAssertThrowsError(try helper.recipe(files: [noHash]).validate())
        var plain = free; plain.source?.url = "http://example.org/port.apk"   // kein https
        XCTAssertThrowsError(try helper.recipe(files: [plain]).validate())
        var storeWithoutId = helper.file("x.obb"); storeWithoutId.id = ""     // Store-Datei braucht eine ID
        XCTAssertThrowsError(try helper.recipe(files: [storeWithoutId]).validate())
    }

    func testUserFilesAreNeverPlannedForDownload() {
        var own = helper.file("pak000.pk4"); own.source = FileSource(kind: .user, url: nil, hint: nil)
        let r = helper.recipe(files: [own, helper.file("main.obb")])
        let missing = FetchPlan.plan(recipe: r, selection: .init()) { _ in .missing }
        XCTAssertEqual(missing.map(\.action), [.needsUser, .download])
        let present = FetchPlan.plan(recipe: r, selection: .init()) { _ in .present(size: 10) }
        XCTAssertEqual(present.map(\.action), [.keep, .keep])
    }

    func testSteamLibraryIcon() throws {
        let tests = AppIconTests()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qi-steam-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertNil(AppIcon.steamLibrary(appId: "9050", cacheRoots: [root]))
        let dir = root.appendingPathComponent("9050")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try tests.png(64, red: 0).write(to: dir.appendingPathComponent("library_hero.jpg"))
        try tests.png(64, red: 1).write(to: dir.appendingPathComponent("logo.png"))
        let source = try XCTUnwrap(AppIcon.steamLibrary(appId: "9050", cacheRoots: [root]))
        let layers = try XCTUnwrap(AppIcon.layers(from: source))
        XCTAssertEqual(AppIcon.image(layers.back)?.width, 1024)
        XCTAssertEqual(AppIcon.image(layers.front)?.height, 1024)
        XCTAssertNil(AppIcon.steamLibrary(appId: "../etc", cacheRoots: [root]))
    }
}

final class TreeTests: XCTestCase {
    let helper = RecipeTests()

    func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-tree-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    func tree(_ name: String = "game", role: RecipeTree.Role = .game, markers: [RecipeTree.Marker]) -> RecipeTree {
        RecipeTree(name: name, role: role, source: .init(kind: .user, url: nil, hint: nil), markers: markers)
    }

    func recipe(trees: [RecipeTree]) -> Recipe {
        var r = helper.recipe(files: [])
        r.trees = trees
        return r
    }

    func testTreesAreValidated() throws {
        let sha = String(repeating: "a", count: 64)
        try recipe(trees: [tree(markers: [.init(path: "bin/app", size: 3, sha256: sha)])]).validate()
        // ohne Kenndatei wäre jeder Ordner recht
        XCTAssertThrowsError(try recipe(trees: [tree(markers: [])]).validate())
        for bad in ["../x", "/etc/passwd", "a/../b", ""] {
            XCTAssertThrowsError(try recipe(trees: [tree(markers: [.init(path: bad, size: nil, sha256: sha)])]).validate(), bad)
        }
        XCTAssertThrowsError(try recipe(trees: [tree(markers: [.init(path: "a", size: nil, sha256: "kurz")])]).validate())
        XCTAssertThrowsError(try recipe(trees: [tree("../x", markers: [.init(path: "a", size: nil, sha256: sha)])]).validate())
        // Ein Ordner aus dem Netz ist ein Archiv mit Prüfsumme – ohne sie, mit http oder mit einem Ordner, der aus dem
        // Archiv hinausführt, fällt das Rezept durch.
        func fromNet(_ url: String?, _ archive: ArchiveSource?) -> RecipeTree {
            var t = tree(markers: [.init(path: "bin/app", size: 3, sha256: sha)])
            t.source = FileSource(kind: .url, url: url, hint: nil, steam: nil, archive: archive)
            return t
        }
        try recipe(trees: [fromNet("https://example.org/a.tar.gz", .init(sha256: sha, size: 10, folder: "files"))]).validate()
        try recipe(trees: [fromNet("https://example.org/a.tar.gz", .init(sha256: sha, size: nil, folder: nil))]).validate()
        for bad in [fromNet("https://example.org/a.tar.gz", nil), fromNet("http://example.org/a.tar.gz", .init(sha256: sha, size: 1, folder: nil)),
                    fromNet(nil, .init(sha256: sha, size: 1, folder: nil)), fromNet("https://example.org/a.tar.gz", .init(sha256: "kurz", size: 1, folder: nil)),
                    fromNet("https://example.org/a.tar.gz", .init(sha256: sha, size: 1, folder: "../x")),
                    fromNet("https://example.org/a.tar.gz", .init(sha256: sha, size: 1, folder: ""))] {
            XCTAssertThrowsError(try recipe(trees: [bad]).validate(), "\(bad.source)")
        }
        // jede Rolle höchstens einmal
        XCTAssertThrowsError(try recipe(trees: [tree("a", markers: [.init(path: "a", size: nil, sha256: sha)]),
                                                tree("b", markers: [.init(path: "a", size: nil, sha256: sha)])]).validate())
    }

    /// Das Abbild fürs Gerät besteht aus harten Links, und die verlassen ihr Laufwerk nicht: Liegt der Bestand auf
    /// einem anderen Laufwerk als die Toolchain, gehört das Abbild in den Bestand – sonst würde es dort zur Kopie.
    func testTheDeviceMirrorStaysOnTheVolumeOfTheLibrary() throws {
        let dir = try scratch()
        let root = dir.appendingPathComponent("toolchain")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("visionos"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("visionos/run.sh"))
        let toolchain = try Toolchain(root: root)
        let r = recipe(trees: [tree(markers: [.init(path: "bin/app", size: 3, sha256: String(repeating: "a", count: 64))])])

        let near = toolchain.mirrorDirectory(recipe: r, store: ContentStore(root: dir.appendingPathComponent("bestand")))
        XCTAssertEqual(near.path, root.appendingPathComponent("visionos/build/lxstage/demo/lx").path)
        // /dev ist immer ein eigenes Laufwerk; angelegt wird hier nichts.
        let far = toolchain.mirrorDirectory(recipe: r, store: ContentStore(root: URL(fileURLWithPath: "/dev/bestand")))
        XCTAssertEqual(far.path, "/dev/bestand/.lxstage/demo-7/lx")
    }

    func testAdoptsOnlyTheTreeTheRecipeDescribes() throws {
        let dir = try scratch()
        let fm = FileManager.default
        let right = dir.appendingPathComponent("richtig"), wrong = dir.appendingPathComponent("falsch")
        for (base, content) in [(right, "abc"), (wrong, "xyz")] {
            try fm.createDirectory(at: base.appendingPathComponent("bin"), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: base.appendingPathComponent("bin/app"))
            try Data("daten".utf8).write(to: base.appendingPathComponent("inhalt.bin"))
            try fm.createSymbolicLink(atPath: base.appendingPathComponent("verweis").path, withDestinationPath: "inhalt.bin")
        }
        let sha = try Hashing.sha256(of: right.appendingPathComponent("bin/app"))
        let r = recipe(trees: [tree(markers: [.init(path: "bin/app", size: 3, sha256: sha)])])
        let store = TreeStore(store: ContentStore(root: dir.appendingPathComponent("bestand")))

        XCTAssertEqual(store.missing(recipe: r).map(\.name), ["game"])
        XCTAssertEqual(try store.adopt(recipe: r, from: [wrong]).notFound, ["game"])
        XCTAssertEqual(store.missing(recipe: r).count, 1)

        XCTAssertEqual(try store.adopt(recipe: r, from: [wrong, right]).adopted, ["game"])
        XCTAssertTrue(store.missing(recipe: r).isEmpty)
        let target = store.url(for: r.trees![0], in: r)
        // Links bleiben Links, und das Verzeichnis zählt nur reguläre Dateien
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: target.appendingPathComponent("verweis").path), "inhalt.bin")
        XCTAssertEqual(TreeStore.listing(of: target), ["bin/app": 3, "inhalt.bin": 5])
        XCTAssertEqual(try store.adopt(recipe: r, from: [right]).alreadyPresent, ["game"])
        XCTAssertEqual(store.toolchainEnvironment(recipe: r), ["KL_LX_GAME": target.path])
        // die Quelle bleibt unberührt
        XCTAssertEqual(try String(contentsOf: right.appendingPathComponent("bin/app"), encoding: .utf8), "abc")
    }

    /// Ein Datenordner (die Spieldaten für einen freien Port) hat einen Ort auf dem Gerät; die Rollen eines
    /// Linux-Spiels haben keinen und kommen je einmal vor.
    func testADataFolderNeedsADestinationOfItsOwn() throws {
        let sha = String(repeating: "a", count: 64)
        func data(_ name: String, dest: String?, only: [String]? = nil) -> RecipeTree {
            var t = tree(name, role: .data, markers: [.init(path: "valve/halflife.wad", size: nil, sha256: sha)])
            t.dest = dest
            t.only = only
            return t
        }
        try recipe(trees: [data("a", dest: "android-files/xash", only: ["valve", "cstrike"])]).validate()
        try recipe(trees: [data("a", dest: "android-files/a"), data("b", dest: "android-files/b")]).validate()
        for bad in [nil, "", "../x", "/etc", "a//b"] {
            XCTAssertThrowsError(try recipe(trees: [data("a", dest: bad)]).validate(), bad ?? "nil")
        }
        XCTAssertThrowsError(try recipe(trees: [data("a", dest: "x"), data("b", dest: "x")]).validate())
        for bad in [[], ["a/b"], [".."], ["valve", "valve"]] {
            XCTAssertThrowsError(try recipe(trees: [data("a", dest: "x", only: bad)]).validate(), "\(bad)")
        }
        var game = tree(markers: [.init(path: "bin/app", size: nil, sha256: sha)])
        game.dest = "lx"
        XCTAssertThrowsError(try recipe(trees: [game]).validate())
        // Die Toolchain erfährt von einem Datenordner nichts: zum Bauen braucht sie ihn nicht.
        let r = recipe(trees: [data("a", dest: "android-files/xash")])
        XCTAssertTrue(TreeStore(store: ContentStore(root: try scratch())).toolchainEnvironment(recipe: r).isEmpty)
        XCTAssertEqual(TreeStore.dataTrees(of: r).map(\.name), ["a"])
        XCTAssertTrue(TreeStore.toolchainTrees(of: r).isEmpty)
    }

    /// Zeigt der Nutzer auf seinen ganzen Spielordner, kommt nur mit, was zum Baum gehört.
    func testOnlyWhatBelongsToTheTreeIsTaken() throws {
        let dir = try scratch()
        let fm = FileManager.default
        let install = dir.appendingPathComponent("Half-Life")
        for sub in ["valve", "cstrike/maps", "anderes_spiel"] { try fm.createDirectory(at: install.appendingPathComponent(sub), withIntermediateDirectories: true) }
        try Data("wad".utf8).write(to: install.appendingPathComponent("valve/halflife.wad"))
        try Data("karte".utf8).write(to: install.appendingPathComponent("cstrike/maps/a.bsp"))
        try Data("fremd".utf8).write(to: install.appendingPathComponent("anderes_spiel/x.bin"))
        try Data("programm".utf8).write(to: install.appendingPathComponent("hl.exe"))
        var t = tree("gamedata", role: .data, markers: [.init(path: "valve/halflife.wad", size: 3, sha256: try Hashing.sha256(of: install.appendingPathComponent("valve/halflife.wad")))])
        t.dest = "android-files/xash"
        t.only = ["valve", "cstrike"]
        let r = recipe(trees: [t])
        let store = TreeStore(store: ContentStore(root: dir.appendingPathComponent("bestand")))
        XCTAssertEqual(try store.adopt(recipe: r, from: [install]).adopted, ["gamedata"])
        XCTAssertEqual(TreeStore.listing(of: store.url(for: t, in: r)), ["valve/halflife.wad": 3, "cstrike/maps/a.bsp": 5])

        // Dasselbe beim Zusammensetzen aus Schichten (Steam-Depots).
        let depotA = dir.appendingPathComponent("depot_a"), depotB = dir.appendingPathComponent("depot_b")
        for sub in ["depot_a/cstrike", "depot_a/platform", "depot_b/valve", "depot_b/bin"] { try fm.createDirectory(at: dir.appendingPathComponent(sub), withIntermediateDirectories: true) }
        try Data("cs".utf8).write(to: depotA.appendingPathComponent("cstrike/liblist.gam"))
        try Data("nein".utf8).write(to: depotA.appendingPathComponent("platform/x"))
        try Data("wad".utf8).write(to: depotB.appendingPathComponent("valve/halflife.wad"))
        try Data("nein".utf8).write(to: depotB.appendingPathComponent("bin/y"))
        try Data("nein".utf8).write(to: depotB.appendingPathComponent("hl.exe"))
        let fresh = TreeStore(store: ContentStore(root: dir.appendingPathComponent("bestand2")))
        XCTAssertTrue(try fresh.assemble(t, in: r, from: [depotA, depotB]))
        XCTAssertEqual(TreeStore.listing(of: fresh.url(for: t, in: r)), ["cstrike/liblist.gam": 2, "valve/halflife.wad": 3])
    }

    /// Beim ersten Mal geht hinüber, was fehlt oder halb ankam; danach nur noch, was fehlt – was das Spiel in seinen
    /// Daten geändert hat (seine Einstellungen), bleibt.
    func testASettledDataFolderIsOnlyCompleted() {
        let local: [String: Int64] = ["valve/halflife.wad": 100, "cstrike/config.cfg": 10, "cstrike/maps/a.bsp": 50]
        let remote: [String: Int64] = ["valve/halflife.wad": 100, "cstrike/config.cfg": 37, "cstrike/.fontcache/a.bmp": 9]
        XCTAssertEqual(StagePlan.missing(ofTree: local, remote: [:], settled: false), local)
        XCTAssertEqual(StagePlan.missing(ofTree: local, remote: remote, settled: false), ["cstrike/config.cfg": 10, "cstrike/maps/a.bsp": 50])
        XCTAssertEqual(StagePlan.missing(ofTree: local, remote: remote, settled: true), ["cstrike/maps/a.bsp": 50])
        XCTAssertTrue(StagePlan.missing(ofTree: local, remote: local, settled: false).isEmpty)
    }

    /// Die Kenndatei auf dem Gerät heißt nach der Fassung des Baums: eine andere Fassung, ein anderer Name.
    func testTheDeviceStampFollowsTheMarkers() throws {
        let a = String(repeating: "a", count: 64), b = String(repeating: "b", count: 64)
        let one = tree(markers: [.init(path: "x", size: 1, sha256: a), .init(path: "y", size: nil, sha256: b)])
        let same = tree("other", markers: [.init(path: "y", size: 7, sha256: b.uppercased()), .init(path: "x", size: nil, sha256: a)])
        let newer = tree(markers: [.init(path: "x", size: 1, sha256: b), .init(path: "y", size: nil, sha256: b)])
        XCTAssertEqual(one.deviceStampName, same.deviceStampName)
        // Der Name darf sich mit keiner Fassung dieses Programms ändern: Ein Gerät, dessen Ordner als vollständig
        // gilt, sähe sonst wie neu aus, und die Einstellungen des Spielers würden ersetzt.
        XCTAssertEqual(one.deviceStampName, ".avpplay-c48fe6b4bf27b529")
        let shipped = try RecipeStore(directory: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("recipes")).load(id: "csvr")
        XCTAssertEqual(shipped.trees?.first?.deviceStampName, ".avpplay-8b42b32f44916b25")
        XCTAssertNotEqual(one.deviceStampName, newer.deviceStampName)
        XCTAssertTrue(one.deviceStampName.hasPrefix(".avpplay-"))
        XCTAssertEqual(one.deviceStampName.count, 25)
        XCTAssertTrue(Recipe.isSafeRelativePath(one.deviceStampName))
    }
}

final class LoginTests: XCTestCase {
    let token = "FRL" + String(repeating: "aB3dE6gH9", count: 19) + "xyz1"      // 178 Zeichen, frei erfunden

    func testSieveHoldsBackTheTokenButNotThePrompts() {
        var sieve = TokenSieve()
        var shown = sieve.feed(Array("Email: ".utf8))
        for c in "marcel".utf8 { shown += sieve.feed([c]) }              // Echo beim Tippen: Zeichen für Zeichen
        shown += sieve.feed(Array("@example.org\r\nPassword: \r\nAccess token: \(token)\r\n".utf8))
        shown += sieve.finish()
        let text = String(decoding: shown, as: UTF8.self)
        XCTAssertEqual(sieve.token, token)
        XCTAssertFalse(text.contains(token.prefix(12)), "kein Stück des Tokens darf durchgehen")
        XCTAssertEqual(text, "Email: marcel@example.org\r\nPassword: \r\nAccess token: \(TokenSieve.placeholder)\r\n")
    }

    func testSieveHandlesATokenSplitAcrossReadsAndAtTheVeryEnd() {
        var sieve = TokenSieve()
        let bytes = Array(token.utf8)
        var shown = sieve.feed(bytes[..<100]) + sieve.feed(bytes[100...])
        shown += sieve.finish()
        XCTAssertEqual(sieve.token, token)
        XCTAssertEqual(String(decoding: shown, as: UTF8.self), TokenSieve.placeholder)
        // lange Wörter, die kein Token sind, bleiben lesbar
        var other = TokenSieve()
        let word = String(repeating: "a", count: 40)
        XCTAssertEqual(String(decoding: other.feed(Array("\(word) fertig".utf8)) + other.finish(), as: UTF8.self), "\(word) fertig")
        XCTAssertNil(other.token)
    }

    /// Ein Attrappen-Werkzeug an Stelle von ovr-platform-util: fragt wie das echte interaktiv ab und gibt am Ende
    /// einen (erfundenen) Token aus. Geprüft wird der Weg durch das Pseudo-Terminal, nicht Metas Anmeldung.
    func testLoginRelaysInputAndReturnsOnlyTheToken() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-login-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let tool = dir.appendingPathComponent("fake-tool")
        try """
        #!/bin/bash
        [ "$1" = get-access-token ] || exit 9
        if : < /dev/tty; then echo "steuerndes Terminal vorhanden"; else echo "KEIN steuerndes Terminal"; fi
        printf 'Email: '; read -r email
        printf 'Password: '; read -rs password; echo
        [ "$email" = "user@example.org" ] && [ "$password" = "geheim" ] || { echo "falsche Eingabe"; exit 3; }
        echo "Access token: \(token)"
        """.write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)

        // Wie ein Mensch: erst tippen, wenn die Aufforderung dasteht. (Vorab Getipptes würde das Terminal
        // anzeigen, solange das Werkzeug das Echo noch nicht abgeschaltet hat – wie an jedem Terminal.)
        let keys = Pipe(), screen = Pipe()
        let result = LockedBox<Result<String, Error>?>(nil)
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            result.set(Result { try MetaLogin.run(tool: tool, input: keys.fileHandleForReading.fileDescriptor,
                                                  output: screen.fileHandleForWriting.fileDescriptor) })
            try? screen.fileHandleForWriting.close()
            done.signal()
        }
        var shown = ""
        var answered = 0
        let answers = [("Email: ", "user@example.org\n"), ("Password: ", "geheim\n")]
        while true {
            let chunk = screen.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            shown += String(decoding: chunk, as: UTF8.self)
            if answered < answers.count, shown.contains(answers[answered].0) {
                Thread.sleep(forTimeInterval: 0.3)
                keys.fileHandleForWriting.write(Data(answers[answered].1.utf8))
                answered += 1
            }
        }
        done.wait()
        let got = try XCTUnwrap(result.get()).get()
        XCTAssertEqual(got, token)
        XCTAssertTrue(shown.contains("steuerndes Terminal vorhanden"), shown)
        XCTAssertTrue(shown.contains("Email: ") && shown.contains(TokenSieve.placeholder), shown)
        XCTAssertFalse(shown.contains(token.prefix(12)), "der Token darf nicht auf dem Bildschirm erscheinen")
        XCTAssertFalse(shown.contains("geheim"), "das Passwort wird nicht angezeigt")

        // falsche Eingabe: das Werkzeug bricht ab, es gibt keinen Token
        let keys2 = Pipe(), screen2 = Pipe()
        keys2.fileHandleForWriting.write(Data("user@example.org\nfalsch\n".utf8))
        XCTAssertThrowsError(try MetaLogin.run(tool: tool, input: keys2.fileHandleForReading.fileDescriptor,
                                               output: screen2.fileHandleForWriting.fileDescriptor)) {
            XCTAssertEqual($0 as? LoginError, .toolFailed(3))
        }
    }

    func testOnlyMetaSignedToolIsAccepted() throws {
        // irgendein anderes signiertes Programm des Systems ist nicht Metas Werkzeug
        XCTAssertThrowsError(try MetaTool(url: URL(fileURLWithPath: "/bin/ls")).verify()) {
            guard case .wrongSigner = $0 as? LoginError else { return XCTFail("\($0)") }
        }
        XCTAssertThrowsError(try MetaTool(url: URL(fileURLWithPath: "/nicht/vorhanden")).verify()) {
            XCTAssertEqual($0 as? LoginError, .toolMissing("/nicht/vorhanden"))
        }
    }

    func testMetasOwnToolIsAcceptedWhereInstalled() throws {
        let tool = MetaTool(url: MetaTool.defaultURL)
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: tool.url.path), "ovr-platform-util liegt hier nicht")
        XCTAssertNoThrow(try tool.verify())
    }

    func testKeychainRoundTripWithoutTruncation() throws {
        // eigener Dienstname nur für diesen Test; der echte Eintrag wird nicht berührt
        let store = TokenStore(service: "questinstaller-selbsttest")
        defer { _ = try? store.delete(account: "probe") }
        try store.write(token: token, account: "probe")
        XCTAssertEqual(try store.read(account: "probe").count, 178)
        XCTAssertEqual(try store.read(account: "probe"), token)
        XCTAssertTrue(try store.delete(account: "probe"))
        XCTAssertThrowsError(try store.read(account: "probe"))
        XCTAssertThrowsError(try store.write(token: "zu kurz", account: "probe"))
        XCTAssertThrowsError(try store.write(token: token, account: "a b; rm"))
    }
}

final class LockedBox<T>: @unchecked Sendable {
    private var value: T
    private let lock = NSLock()
    init(_ value: T) { self.value = value }
    func set(_ new: T) { lock.lock(); value = new; lock.unlock() }
    func get() -> T { lock.lock(); defer { lock.unlock() }; return value }
}

final class JobTests: XCTestCase {
    let helper = RecipeTests()
    struct Boom: Error, CustomStringConvertible { var description: String }

    func setup() throws -> (JobStore, Job) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-jobs-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let recipe = helper.recipe(files: [helper.file("main.obb")])
        var request = InstallRequest(toolchain: "/pfad/zur/toolchain")
        request.team = "ABCDE12345"
        request.locales = ["de-DE"]
        return (JobStore(directory: dir), Job(recipe: recipe, request: request, toolchainCommit: "abc1234"))
    }

    func testRunsAllStepsInOrderAndPersistsTheResult() async throws {
        let (store, job) = try setup()
        let seen = LockedBox<[InstallStep]>([])
        let done = try await JobRunner(store: store).run(job, currentToolchain: "abc1234") { step, _ in seen.set(seen.get() + [step]) }
        XCTAssertEqual(seen.get(), [.account, .fetch, .build, .stage, .unlock])
        XCTAssertEqual(done.state, .finished)
        let saved = try store.load(job.id)
        XCTAssertEqual(saved.state, .finished)
        XCTAssertEqual(saved.completed, InstallStep.allCases)
        XCTAssertEqual(saved.request.locales, ["de-DE"])             // die Angaben des Nutzers sind eingefroren
        XCTAssertEqual(saved.recipe.files.map(\.name), ["main.obb"]) // das Rezept ebenso
        // ein abgeschlossener Auftrag läuft nicht noch einmal
        do { _ = try await JobRunner(store: store).run(saved, currentToolchain: "abc1234") { _, _ in }; XCTFail() }
        catch { XCTAssertEqual(error as? JobError, .alreadyFinished(job.id)) }
    }

    func testFailureIsRecordedAndResumeContinuesAtTheFailedStep() async throws {
        let (store, job) = try setup()
        let runner = JobRunner(store: store)
        let secret = "FRL" + String(repeating: "x", count: 120)
        do {
            _ = try await runner.run(job, currentToolchain: "abc1234") { step, _ in
                if step == .build { throw Boom(description: "Build fehlgeschlagen, access_token=\(secret)") }
            }
            XCTFail("hätte abbrechen müssen")
        } catch {}
        let stopped = try store.load(job.id)
        XCTAssertEqual(stopped.state, .failed)
        XCTAssertEqual(stopped.current, .build)
        XCTAssertEqual(stopped.completed, [.account, .fetch])
        XCTAssertFalse(try String(contentsOf: store.directory.appendingPathComponent("\(job.id).json"), encoding: .utf8).contains(secret),
                       "ein Token darf nicht in der Auftragsdatei landen")
        XCTAssertNotNil(stopped.failure)

        let seen = LockedBox<[InstallStep]>([])
        let done = try await runner.run(stopped, currentToolchain: "abc1234") { step, _ in seen.set(seen.get() + [step]) }
        XCTAssertEqual(seen.get(), [.build, .stage, .unlock], "Erledigtes wird nicht wiederholt")
        XCTAssertEqual(done.state, .finished)
        XCTAssertEqual(done.attempts, 2)
        XCTAssertNil(done.failure)
    }

    func testInterruptedJobResumesAndFrozenToolchainIsEnforced() async throws {
        let (store, job) = try setup()
        // so sieht ein Auftrag aus, dessen Programm mitten im Kopieren beendet wurde
        var interrupted = job
        interrupted.state = .running
        interrupted.current = .stage
        interrupted.completed = [.account, .fetch, .build]
        try store.save(interrupted)
        XCTAssertEqual(store.all().map(\.id), [job.id])

        do { _ = try await JobRunner(store: store).run(try store.load(job.id), currentToolchain: "fff0000") { _, _ in }; XCTFail() }
        catch { XCTAssertEqual(error as? JobError, .toolchainChanged(was: "abc1234", now: "fff0000")) }

        let seen = LockedBox<[InstallStep]>([])
        _ = try await JobRunner(store: store).run(try store.load(job.id), currentToolchain: "abc1234") { step, _ in seen.set(seen.get() + [step]) }
        XCTAssertEqual(seen.get(), [.stage, .unlock])
    }

    /// Laden geht vor allem anderen: ohne Toolchain, und auch wenn noch fehlt, was nur der Nutzer hat.
    func testADownloadOnlyJobNeedsNoToolchainAndLeavesOwnFilesOpen() async throws {
        let (store, full) = try setup()
        var own = helper.file("pak000.pk4"); own.source = FileSource(kind: .user, url: nil, hint: nil)
        let recipe = helper.recipe(files: [own])
        let content = ContentStore(root: store.directory.appendingPathComponent("bestand"))

        var request = InstallRequest(toolchain: "")
        do { try await Installer(recipe: recipe, request: request, store: content) { _ in }.perform(.fetch); XCTFail("ohne die eigene Datei wird nicht installiert") }
        catch { XCTAssertEqual(FailureKind.of(error), .ownFiles) }

        request.downloadOnly = true
        let said = LockedBox<[String]>([])
        try await Installer(recipe: recipe, request: request, store: content) { said.set(said.get() + [$0]) }.perform(.fetch)
        XCTAssertTrue(said.get().contains { $0.contains("pak000.pk4") }, "was offen bleibt, wird genannt")

        let job = Job(recipe: recipe, request: request, steps: InstallStep.download, toolchainCommit: "")
        XCTAssertTrue(job.isDownloadOnly)
        XCTAssertFalse(job.isAddonSync)
        XCTAssertFalse(full.isDownloadOnly)
        XCTAssertTrue(Job(recipe: recipe, request: request, steps: InstallStep.addonSync, toolchainCommit: "abc1234").isAddonSync)
        let seen = LockedBox<[InstallStep]>([])
        let done = try await JobRunner(store: store).run(job, currentToolchain: "unbekannt") { step, _ in seen.set(seen.get() + [step]) }
        XCTAssertEqual(seen.get(), [.account, .fetch])
        XCTAssertEqual(done.state, .finished)
    }

    func testCancelledJobDoesNotRunAndUnknownIdsAreRejected() async throws {
        let (store, job) = try setup()
        try store.save(job)
        let runner = JobRunner(store: store)
        XCTAssertEqual(try runner.cancel(job.id).state, .cancelled)
        do { _ = try await runner.run(try store.load(job.id), currentToolchain: "abc1234") { _, _ in }; XCTFail() }
        catch { XCTAssertEqual(error as? JobError, .cancelled(job.id)) }
        XCTAssertThrowsError(try store.load("../../etc/passwd")) { XCTAssertEqual($0 as? JobError, .notFound("../../etc/passwd")) }
        XCTAssertThrowsError(try store.load("gibt-es-nicht"))
    }

    // MARK: Reihenfolge der Wartenden

    /// Aufträge wie aus einem Sammelauftrag: alle in derselben Sekunde angelegt, und ihre Kennungen sortieren
    /// anders, als sie angelegt wurden. Weder Uhrzeit noch Name verraten also die Reihenfolge.
    func batch(_ suffixes: [String], like template: Job, at second: TimeInterval = 1_800_000_000) -> [Job] {
        suffixes.map {
            Job(recipe: template.recipe, request: template.request, toolchainCommit: "abc1234",
                now: Date(timeIntervalSince1970: second), suffix: $0)
        }
    }

    func testWaitingJobsAreTakenFromTheBottomOfTheListUpwards() throws {
        let (store, template) = try setup()
        let jobs = try batch(["m", "a", "z", "c"], like: template).map { try store.enqueue($0) }
        let ids = jobs.map(\.id)
        XCTAssertEqual(jobs.map(\.queuePosition), [1, 2, 3, 4])
        XCTAssertEqual(Set(jobs.map(\.created)).count, 1, "die Uhrzeit unterscheidet sie nicht")

        // Die Liste zeigt den zuerst angestellten unten; drankommen sie von dort nach oben.
        XCTAssertEqual(store.all().map(\.id), ids.reversed())
        XCTAssertEqual(JobStore.runOrder(of: ids.reversed(), in: store.all()), ids)
        XCTAssertEqual(JobStore.runOrder(of: [ids[2], ids[0], ids[3], ids[1]], in: store.all()), ids,
                       "es zählt der Platz, nicht die Reihenfolge, in der die Wartenden genannt werden")
        // Läuft der erste schon, ist der zweite der nächste.
        XCTAssertEqual(JobStore.runOrder(of: [ids[3], ids[1], ids[2]], in: store.all()).first, ids[1])
        XCTAssertEqual(JobStore.runOrder(of: [ids[1], "gibt-es-nicht"], in: store.all()), [ids[1]])
    }

    func testQueuePositionsSurviveReloadingAndRunning() async throws {
        let (store, template) = try setup()
        let ids = try batch(["m", "a", "z"], like: template).map { try store.enqueue($0).id }

        // Ein neu geöffneter Bestand – wie nach einem Neustart des Programms – nennt dieselben Plätze.
        let reopened = JobStore(directory: store.directory)
        XCTAssertEqual(reopened.all().map(\.id), ids.reversed())
        XCTAssertEqual(try ids.map { try reopened.load($0).queuePosition }, [1, 2, 3])
        XCTAssertEqual(try reopened.enqueue(batch(["b"], like: template)[0]).queuePosition, 4)

        // Wer wartete, als das Programm endete, behält beim Fortsetzen seinen Platz.
        XCTAssertEqual(try reopened.enqueue(try reopened.load(ids[1])).queuePosition, 2)

        // Der Lauf ändert am Platz nichts, obwohl er „geändert“ bei jedem Schritt neu setzt …
        do { _ = try await JobRunner(store: reopened).run(try reopened.load(ids[0]), currentToolchain: "abc1234") { step, _ in
            if step == .build { throw Boom(description: "Build fehlgeschlagen") }
        }; XCTFail("hätte abbrechen müssen") } catch {}
        let stopped = try reopened.load(ids[0])
        XCTAssertEqual(stopped.state, .failed)
        XCTAssertEqual(stopped.queuePosition, 1)
        // … aber wer schon einmal lief und fortgesetzt wird, stellt sich hinten an.
        XCTAssertEqual(try reopened.enqueue(stopped).queuePosition, 5)
        XCTAssertEqual(reopened.all().first?.id, ids[0])
        XCTAssertEqual(JobStore.runOrder(of: ids, in: reopened.all()), [ids[1], ids[2], ids[0]])
    }

    func testReorderingSwapsPlacesOnlyAmongTheNamedJobs() throws {
        let (store, template) = try setup()
        let ids = try batch(["m", "a", "z", "c", "k"], like: template).map { try store.enqueue($0).id }
        // Der erste läuft schon, der vierte wurde abgebrochen: beide stehen nicht zur Wahl.
        _ = try JobRunner(store: store).cancel(ids[3])
        let waiting = [ids[1], ids[2], ids[4]]

        try store.reorder([ids[4], ids[1], ids[2]])
        XCTAssertEqual(JobStore.runOrder(of: waiting, in: store.all()), [ids[4], ids[1], ids[2]])
        XCTAssertEqual(try ids.map { try store.load($0).queuePosition }, [1, 3, 5, 4, 2],
                       "die drei tauschen die Plätze 2, 3 und 5; die anderen behalten ihren")
        XCTAssertEqual(store.all().map(\.id), [ids[2], ids[3], ids[1], ids[4], ids[0]])

        // Die neue Reihenfolge steht in den Dateien, nicht nur im Speicher.
        let reopened = JobStore(directory: store.directory)
        XCTAssertEqual(JobStore.runOrder(of: waiting, in: reopened.all()), [ids[4], ids[1], ids[2]])

        // Was es nicht gibt oder keinen Platz hat, wird übergangen und bringt nichts durcheinander.
        let old = batch(["o"], like: template, at: 1_700_000_000)[0]
        try store.save(old)
        try store.reorder([ids[2], "gibt-es-nicht", old.id, ids[4]])
        XCTAssertNil(try store.load(old.id).queuePosition)
        XCTAssertEqual(JobStore.runOrder(of: waiting, in: store.all()), [ids[2], ids[1], ids[4]])
    }

    /// Auftragsdateien von früher kennen keinen Platz. Sie müssen sich laden lassen und fest geordnet sein.
    func testJobsStoredWithoutAPositionLoadInAStableOrder() throws {
        let (store, template) = try setup()
        let older = batch(["q"], like: template, at: 1_700_000_000)[0]
        let twins = batch(["b", "y", "f"], like: template, at: 1_700_000_500)
        for job in twins + [older] { try store.save(job) }
        let file = try String(contentsOf: store.directory.appendingPathComponent("\(older.id).json"), encoding: .utf8)
        XCTAssertFalse(file.contains("queuePosition"), "so sieht eine Datei von früher aus: ohne die Angabe")

        // Neueste zuerst; bei gleicher Sekunde entscheidet die Kennung – jedes Mal gleich.
        let expected = [twins[1].id, twins[2].id, twins[0].id, older.id]
        for _ in 0..<5 { XCTAssertEqual(store.all().map(\.id), expected) }
        XCTAssertEqual(store.all().map(\.queuePosition), [nil, nil, nil, nil])

        // Ein neuer Auftrag steht über allen von früher, obwohl sie nach der Uhr später angelegt sein könnten.
        let new = try store.enqueue(batch(["n"], like: template, at: 1_600_000_000)[0])
        XCTAssertEqual(new.queuePosition, 1)
        XCTAssertEqual(store.all().map(\.id), [new.id] + expected)
        // Wird einer von früher fortgesetzt, stellt er sich hinten an.
        XCTAssertEqual(try store.enqueue(try store.load(older.id)).queuePosition, 2)
        XCTAssertEqual(JobStore.runOrder(of: [older.id, new.id], in: store.all()), [new.id, older.id])
    }
}

final class CoverTests: XCTestCase {
    func folder() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-covers-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// Ein einfarbiges Bild in der Größe, in der die Store-Seite ihre Titelbilder liefert.
    func picture(width: Int = 2560, height: Int = 1440) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, context.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    func testStoresASmallCopyAndRemembersWhatHasNoPicture() throws {
        let cache = CoverCache(directory: folder())
        XCTAssertNil(cache.cached(appId: "123456"))
        let small = try XCTUnwrap(cache.store(appId: "123456", original: picture()))
        let size = try XCTUnwrap(StoreArt.pixelSize(small))
        XCTAssertEqual(size.width, 1024)
        XCTAssertEqual(size.height, 576)
        XCTAssertEqual(cache.cached(appId: "123456"), small)
        XCTAssertNil(cache.store(appId: "123456", original: Data("kein Bild".utf8)))
        XCTAssertNil(cache.store(appId: "../etc", original: picture()), "nur Ziffern sind eine Kennung")
        XCTAssertNil(cache.cached(appId: "../../etc/passwd"))

        XCTAssertFalse(cache.isKnownMissing(appId: "777"))
        cache.noteMissing(appId: "777")
        XCTAssertTrue(cache.isKnownMissing(appId: "777"))
        XCTAssertFalse(cache.isKnownMissing(appId: "777", now: Date().addingTimeInterval(8 * 24 * 3600)), "nach einer Woche wird wieder gefragt")

        XCTAssertGreaterThan(cache.size(), 0)
        cache.prune(maxBytes: 0)
        XCTAssertNil(cache.cached(appId: "123456"))
        cache.clear()
        XCTAssertEqual(cache.size(), 0)
    }

    func testLoaderAsksOncePerGameAndNeverMoreThanTwoAtATime() async throws {
        let cache = CoverCache(directory: folder())
        let original = picture(width: 1280, height: 720)
        let calls = LockedBox<[String]>([]), active = LockedBox<Int>(0), peak = LockedBox<Int>(0)
        let loader = CoverLoader(cache: cache, concurrent: 2) { id in
            calls.set(calls.get() + [id])
            active.set(active.get() + 1); peak.set(max(peak.get(), active.get()))
            try? await Task.sleep(for: .milliseconds(40))
            active.set(active.get() - 1)
            return id == "404" ? nil : original
        }
        // Dasselbe Spiel in Liste und Spielseite zugleich, dazu weitere.
        async let a = loader.image(appId: "1"), b = loader.image(appId: "1"), c = loader.image(appId: "2")
        async let d = loader.image(appId: "3"), e = loader.image(appId: "4"), none = loader.image(appId: "404")
        let results = await [a, b, c, d, e]
        let missing = await none
        XCTAssertTrue(results.allSatisfy { $0 != nil })
        XCTAssertNil(missing)
        XCTAssertEqual(calls.get().filter { $0 == "1" }.count, 1, "ein Abruf je Spiel")
        XCTAssertLessThanOrEqual(peak.get(), 2)

        let before = calls.get().count
        let again = await loader.image(appId: "2")
        let stillNone = await loader.image(appId: "404")
        XCTAssertNotNil(again)
        XCTAssertNil(stillNone)
        XCTAssertEqual(calls.get().count, before, "weder das Geholte noch das Fehlende wird neu gefragt")
        // Ein neuer Lader findet die Bilder auf der Platte.
        let second = CoverLoader(cache: cache) { _ in XCTFail("nicht aus dem Netz"); return nil }
        let fromDisk = await second.image(appId: "3")
        XCTAssertNotNil(fromDisk)
        let notAnId = await second.image(appId: "alyx")
        XCTAssertNil(notAnId)
    }

    /// Richie's Plank Experience: die Store-Seite zeigt öffentlich kein Bild, der Katalog nennt eins.
    func testLoaderTakesThePictureFromTheCatalogueWhenTheStorePageHasNone() async throws {
        let cache = CoverCache(directory: folder())
        let original = picture(width: 1280, height: 720)
        let store = LockedBox<[String]>([]), catalogue = LockedBox<[String]>([])
        let loader = CoverLoader(cache: cache, fromCatalog: { id in
            catalogue.set(catalogue.get() + [id])
            return id == "1642239225880682" ? original : nil
        }, fetch: { id in
            store.set(store.get() + [id])
            return id == "3634830803298285" ? original : nil
        })
        // Ohne Hinweis des Katalogs wird der Dienst nicht gefragt.
        let unnamed = await loader.image(appId: "1642239225880682")
        XCTAssertNil(unnamed)
        XCTAssertEqual(catalogue.get(), [])
        XCTAssertTrue(cache.isKnownMissing(appId: "1642239225880682"))
        // Mit Hinweis kommt es von dort – obwohl schon vermerkt ist, dass die Store-Seite nichts hat, und ohne sie neu zu fragen.
        let named = await loader.image(appId: "1642239225880682", catalogHasOne: true)
        XCTAssertNotNil(named)
        XCTAssertEqual(store.get(), ["1642239225880682"])
        XCTAssertEqual(catalogue.get(), ["1642239225880682"])
        XCTAssertFalse(cache.isKnownMissing(appId: "1642239225880682"))
        XCTAssertEqual(cache.cached(appId: "1642239225880682"), named)
        // Hat die Store-Seite ein Bild, bleibt es bei dem.
        let fromStore = await loader.image(appId: "3634830803298285", catalogHasOne: true)
        XCTAssertNotNil(fromStore)
        XCTAssertEqual(catalogue.get(), ["1642239225880682"])
        // Liefert der Dienst nichts, wird in dieser Sitzung nicht bei jedem Erscheinen der Karte neu gefragt.
        let none = await loader.image(appId: "777777", catalogHasOne: true)
        let noneAgain = await loader.image(appId: "777777", catalogHasOne: true)
        XCTAssertNil(none)
        XCTAssertNil(noneAgain)
        XCTAssertEqual(catalogue.get().filter { $0 == "777777" }.count, 1)
        XCTAssertEqual(store.get().filter { $0 == "777777" }.count, 1)
    }

    func testCatalogueEntryNamesItsPicture() throws {
        let json = #"{"appId":"1642239225880682","title":"Richie's Plank Experience","package":"com.ToastVR.RichiesPlankExperience","status":"community","cover":true,"works":0,"problems":0,"fails":0}"#
        let game = try JSONDecoder().decode(CatalogGame.self, from: Data(json.utf8))
        XCTAssertEqual(game.cover, true)
        XCTAssertTrue(game.isSane)
        let plain = try JSONDecoder().decode(CatalogGame.self, from: Data(json.replacingOccurrences(of: #""cover":true,"#, with: "").utf8))
        XCTAssertNil(plain.cover)
    }
}

final class RosettaTests: XCTestCase {
    /// So kommt SteamCMD von Valve: eine einzelne Intel-Fassung. Nach seiner Selbstaktualisierung hat es zwei.
    func testSeesWhetherAProgramHasASliceForAppleSilicon() throws {
        let intelOnly = Data([0xCF, 0xFA, 0xED, 0xFE, 0x07, 0x00, 0x00, 0x01, 0x03, 0, 0, 0])
        let armOnly = Data([0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00, 0x00, 0x01, 0x00, 0, 0, 0])
        func fat(_ cpus: [UInt32]) -> Data {
            var d = Data([0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, UInt8(cpus.count)])
            for cpu in cpus {
                d.append(contentsOf: [UInt8(cpu >> 24), UInt8(cpu >> 16 & 0xFF), UInt8(cpu >> 8 & 0xFF), UInt8(cpu & 0xFF)])
                d.append(contentsOf: [UInt8](repeating: 0, count: 16))
            }
            return d
        }
        XCTAssertEqual(Rosetta.hasArm64Slice(header: intelOnly), false)
        XCTAssertEqual(Rosetta.hasArm64Slice(header: armOnly), true)
        XCTAssertEqual(Rosetta.hasArm64Slice(header: fat([0x0100_0007, 0x0000_0007])), false)
        XCTAssertEqual(Rosetta.hasArm64Slice(header: fat([0x0100_0007, 0x0100_000C])), true)
        XCTAssertNil(Rosetta.hasArm64Slice(header: Data("#!/bin/sh\n".utf8)))
        XCTAssertEqual(Rosetta.hasArm64Slice(URL(fileURLWithPath: "/bin/ls")), true, "ein Programm von macOS selbst")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-rosetta-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tool = SteamTool(directory: dir, home: dir.appendingPathComponent("home"))
        XCTAssertFalse(tool.needsRosetta(rosettaInstalled: false), "ohne Werkzeug gibt es nichts zu verlangen")
        try intelOnly.write(to: tool.executable)
        XCTAssertTrue(tool.needsRosetta(rosettaInstalled: false))
        XCTAssertFalse(tool.needsRosetta(rosettaInstalled: true))
        try fat([0x0100_0007, 0x0100_000C]).write(to: tool.executable)
        XCTAssertFalse(tool.needsRosetta(rosettaInstalled: false), "nach Valves Aktualisierung läuft es ohne Rosetta")
    }
}

final class UntestedGameTests: XCTestCase {
    // Erfundene Kennungen im Format, das Metas Werkzeug schreibt.
    let listing = """
    {"type":"log","level":"info","message":"Logs are written to: /tmp/oc_cli.log"}
    {"type":"log","level":"info","message":"\\nThe following file(s) would be downloaded:"}
    {"type":"log","level":"info","message":"  Some Game-Android-Shipping-arm64.apk  62.7MB  [APK] 8254815691289807"}
    {"type":"log","level":"info","message":"\\nApp contains corresponding OBB file: 8254813211290055."}
    {"type":"log","level":"info","message":"  main.151047.com.example.game.obb  2.4GB  [OBB] 8254813211290055"}
      plain text line.bundle  140KB  [ASSET] 24544644515232330
      ../escape.bundle  1KB  [ASSET] 24544644515232331
      no-id.bundle  1KB  [ASSET] abc
    {"type":"log","level":"info","message":"\\nTotal time: 0m 0s.\\n"}
    """

    /// Werkzeug 211.0.0 (avp-play issue #114): die Datei als eigener Eintrag, nicht als Protokollzeile.
    func testAListingInJsonRecordsIsRead() {
        let records = """
        {"schema_version":1,"type":"log","level":"info","message":"\\nThe following file(s) would be downloaded:"}
        {"schema_version":1,"type":"asset","id":"38610271308617856","file_name":"ShapeLabLite.apk","kind":"apk","size_bytes":255639171}
        {"schema_version":1,"type":"asset","id":"8254813211290055","file_name":"main.151047.com.example.game.obb","kind":"obb","size_bytes":2576980378}
        {"schema_version":1,"type":"asset","id":"24544644515232330","file_name":"small.bundle","kind":"asset","size_bytes":143360}
        {"schema_version":1,"type":"asset","id":"24544644515232331","file_name":"../escape.bundle","kind":"asset","size_bytes":1}
        {"schema_version":1,"type":"asset","id":"abc","file_name":"no-id.bundle","kind":"asset","size_bytes":1}
        {"schema_version":1,"type":"log","level":"info","message":"\\nTotal time: 0m 5s.\\n"}
        """
        let files = MetaListing.parse(records)
        XCTAssertEqual(files.map(\.name), ["ShapeLabLite.apk", "main.151047.com.example.game.obb", "small.bundle"])
        XCTAssertEqual(files.map(\.kind), ["APK", "OBB", "ASSET"])
        XCTAssertEqual(files[0].id, "38610271308617856")
        XCTAssertEqual(files.map(\.sizeText), ["243.8MB", "2.4GB", "140KB"])
    }

    func testListingIsReadFromJsonAndPlainLines() {
        let files = MetaListing.parse(listing)
        XCTAssertEqual(files.map(\.name), ["Some Game-Android-Shipping-arm64.apk", "main.151047.com.example.game.obb", "plain text line.bundle"])
        XCTAssertEqual(files.map(\.kind), ["APK", "OBB", "ASSET"])
        XCTAssertEqual(files[1].id, "8254813211290055")
        XCTAssertEqual(files[1].sizeText, "2.4GB")
        XCTAssertEqual(MetaListing.reason(in: #"{"type":"log","level":"error","message":"Cannot find apk with ID 1"}"# + "\n"), "Cannot find apk with ID 1")
        XCTAssertEqual(MetaListing.parse("nothing here"), [])
    }

    /// Eine Zusatzdatei, die Meta dem Konto verweigert (nicht gekaufter Zusatzinhalt – Maestro), wird vermerkt und
    /// danach weder eingeplant noch vermisst. Für das Spiel selbst gilt das nie.
    func testAnAddOnFileMetaWithholdsIsRememberedAndLeftOut() throws {
        let game = CatalogGame(appId: "1921533091289407", title: "Some Game", package: "com.example.game", publisher: nil, status: "untested",
                               noteEn: nil, noteDe: nil, target: "somegame", works: 0, problems: 0, fails: 0, build: nil)
        let build = CatalogBuild(buildId: "8254815691289807", version: "1.2", versionCode: 151047, fileName: nil)
        let draft = try DraftRecipe.make(game: game, build: build, files: MetaListing.parse(listing), target: "somegame", minCommit: "abc1234")
        let (apk, obb, extra) = (draft.files[0], draft.files[1], draft.files[2])
        XCTAssertTrue(Fetcher.mayBeWithheld(extra))
        XCTAssertFalse(Fetcher.mayBeWithheld(apk), "das Programm selbst")
        XCTAssertFalse(Fetcher.mayBeWithheld(obb), "die Haupt-Datendatei")
        var proven = extra; proven.sha256 = String(repeating: "a", count: 64)
        XCTAssertFalse(Fetcher.mayBeWithheld(proven), "was ein geprüftes Rezept mit Prüfsumme nennt, gehört zum Spiel")

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("avpplay-withheld-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ContentStore(root: root)
        XCTAssertEqual(store.withheld(for: draft), [])
        try store.noteWithheld(extra, in: draft)
        try store.noteWithheld(extra, in: draft)
        XCTAssertEqual(store.withheldFiles(for: draft).map(\.name), [extra.name], "einmal vermerkt, nicht doppelt")
        XCTAssertEqual(store.withheld(for: draft), [extra.id])

        let all = FetchPlan.wantedFiles(recipe: draft, selection: FetchSelection())
        let without = FetchPlan.wantedFiles(recipe: draft, selection: FetchSelection(withheld: store.withheld(for: draft)))
        XCTAssertEqual(all.map(\.name), draft.files.map(\.name))
        XCTAssertEqual(without.map(\.name), [apk.name, obb.name])
        let plan = FetchPlan.plan(recipe: draft, selection: FetchSelection(withheld: store.withheld(for: draft))) { _ in .missing }
        XCTAssertFalse(plan.contains { $0.file.id == extra.id }, "nie wieder angefragt")
    }

    /// Ein APK ohne 64-Bit-Code (République VR: nur armeabi-v7a) kann auf der Vision Pro nie laufen.
    func testAnApkWithout64BitCodeIsRecognised() {
        let old = ["AndroidManifest.xml", "lib/armeabi-v7a/libunity.so", "lib/armeabi-v7a/libil2cpp.so", "assets/bin/Data/x.so"]
        XCTAssertEqual(ApkUnpacker.architectures(entries: old), ["armeabi-v7a"])
        XCTAssertTrue(ApkUnpacker.lacksArm64(ApkUnpacker.architectures(entries: old)))
        let both = old + ["lib/arm64-v8a/libunity.so", "lib/arm64-v8a/"]
        XCTAssertEqual(ApkUnpacker.architectures(entries: both), ["armeabi-v7a", "arm64-v8a"])
        XCTAssertFalse(ApkUnpacker.lacksArm64(ApkUnpacker.architectures(entries: both)))
        // Ohne nativen Code ist es eine andere Frage (eine Java-App) – die beantwortet die Prüfung der Einstiegsbibliothek.
        XCTAssertFalse(ApkUnpacker.lacksArm64(ApkUnpacker.architectures(entries: ["AndroidManifest.xml", "classes.dex", "lib/readme.txt"])))
        XCTAssertTrue(InstallError.wrongArchitecture("Some Game", ["armeabi-v7a"]).description.contains("armeabi-v7a"))
    }

    func testDraftRecipePlacesFilesByEngineAndIsMarkedUntested() throws {
        let game = CatalogGame(appId: "1921533091289407", title: "Some Game", package: "com.example.game", publisher: nil, status: "untested",
                               noteEn: nil, noteDe: nil, target: "somegame", works: 0, problems: 0, fails: 0, build: nil)
        let build = CatalogBuild(buildId: "8254815691289807", version: "1.2", versionCode: 151047, fileName: nil)
        let files = MetaListing.parse(listing)
        let draft = try DraftRecipe.make(game: game, build: build, files: files, target: "somegame", minCommit: "abc1234")
        XCTAssertEqual(draft.id, "store-1921533091289407")
        XCTAssertEqual(draft.status.playability, "untested")
        XCTAssertEqual(draft.files.map(\.role), ["apk", "main-obb", "content-bundle"])
        XCTAssertEqual(draft.files[0].localName, "somegame.apk")
        XCTAssertEqual(draft.files[0].id, "8254815691289807")
        XCTAssertEqual(draft.files[1].dest, DraftRecipe.obbPlaceholder, "den Ort setzt die Toolchain beim Kopieren ein")
        XCTAssertEqual(draft.files[2].dest, "android-files/Android/obb/com.example.game")
        XCTAssertTrue(draft.files.allSatisfy { $0.sha256 == nil && $0.size == nil && $0.source == nil }, "nichts als Metas Kennungen")
        XCTAssertThrowsError(try DraftRecipe.make(game: game, build: build, files: Array(files.dropFirst()), target: "somegame", minCommit: "abc1234"))

        // Kennt der Katalog den Paketnamen nicht, bleibt der Ordner der weiteren Dateien offen, bis das APK entpackt ist.
        let nameless = CatalogGame(appId: "1921533091289407", title: "Some Game", package: "", publisher: nil, status: "untested",
                                   noteEn: nil, noteDe: nil, target: "somegame", works: 0, problems: 0, fails: 0, build: nil)
        let open = try DraftRecipe.make(game: nameless, build: build, files: files, target: "somegame", minCommit: "abc1234")
        XCTAssertEqual(open.package, "")
        XCTAssertEqual(open.files[2].dest, DraftRecipe.packageFolderPlaceholder)
        XCTAssertTrue(DraftRecipe.needsPackage(open.files[2].dest))
        XCTAssertTrue(DraftRecipe.needsPackage("android-files/Android/obb/"), "ein Entwurf von vor dem Platzhalter")
        XCTAssertFalse(DraftRecipe.needsPackage(draft.files[2].dest))
        XCTAssertFalse(DraftRecipe.needsPackage(DraftRecipe.obbPlaceholder))

        // Den Namen liefert dann das entpackte APK – aber nur, wenn er als Ordnername taugt.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("avpplay-pkg-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let tree = root.appendingPathComponent("somegame", isDirectory: true)
        try FileManager.default.createDirectory(at: tree, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("visionos"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("visionos/run.sh"))
        let toolchain = try Toolchain(root: root)
        XCTAssertNil(toolchain.packageName(recipe: open), "noch nichts entpackt")
        XCTAssertEqual(toolchain.packageName(recipe: draft), "com.example.game", "ein Rezept mit Namen braucht das APK nicht")
        func manifest(_ package: String) throws {
            try "<?xml version=\"1.0\"?>\n<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" android:versionCode=\"528\" package=\"\(package)\" platformBuildVersionCode=\"32\">\n  <application android:label=\"x\" package=\"wrong.place\"/>\n</manifest>\n"
                .write(to: tree.appendingPathComponent("AndroidManifest.xml"), atomically: true, encoding: .utf8)
        }
        try manifest("com.Example.Eye_Of.Temple2")
        XCTAssertEqual(toolchain.packageName(recipe: open), "com.Example.Eye_Of.Temple2")
        for bad in ["../../etc", "com/example", "com..example", ""] {
            try manifest(bad)
            XCTAssertNil(toolchain.packageName(recipe: open), bad)
        }

        // Ein Spiel, das die Toolchain nicht kennt, bekommt einen Namen aus seiner Store-Kennung.
        let generic = DraftRecipe.genericTarget(appId: game.appId)
        XCTAssertEqual(generic, "x1921533091289407")
        XCTAssertTrue(DraftRecipe.isGeneric(generic))
        for name in ["superhot", "x", "x12", "x1921533091289407a", "xx1921533091289407"] { XCTAssertFalse(DraftRecipe.isGeneric(name), name) }
        let attempt = try DraftRecipe.make(game: game, build: build, files: files, target: generic, minCommit: "abc1234")
        XCTAssertEqual(attempt.files[0].localName, "x1921533091289407.apk")
        XCTAssertEqual(Toolchain.genericEnvironment(recipe: attempt), ["KLEPTON_GENERIC_TARGET": "x1921533091289407", "KLEPTON_GENERIC_DISPLAY": "Some Game"])
        XCTAssertEqual(Toolchain.genericEnvironment(recipe: draft), [:])
        XCTAssertEqual(Toolchain.defaultBundleId(target: generic, user: "anna"), "anna.dev.klepton.target.x1921533091289407")
    }

    func testCatalogueEntriesFromTheServerAreChecked() throws {
        func game(_ json: String) -> CatalogGame? { try? JSONDecoder().decode(CatalogGame.self, from: Data(json.utf8)) }
        let good = #"{"appId":"1921533091289407","title":"SUPERHOT VR","package":"unity.x","status":"untested","works":1,"problems":0,"fails":0,"target":"superhot","build":{"buildId":"24922928844056506","version":"1.161","versionCode":161}}"#
        XCTAssertEqual(game(good)?.isSane, true)
        XCTAssertEqual(game(good.replacingOccurrences(of: "1921533091289407", with: "19215 OR 1"))?.isSane, false)
        XCTAssertEqual(game(good.replacingOccurrences(of: "24922928844056506", with: "../../x"))?.isSane, false)
        XCTAssertEqual(game(good.replacingOccurrences(of: "superhot", with: "a b;rm"))?.isSane, false)
        XCTAssertEqual(game(good.replacingOccurrences(of: "SUPERHOT VR", with: "a\\u0007b"))?.isSane, false)
        let feedback = CatalogFeedback(appId: "1", versionCode: 1, result: .works, comment: "  " + String(repeating: "x", count: 2000), appVersion: "1", toolchain: "206", lang: "en")
        XCTAssertEqual(feedback.comment.count, 1000)
    }
}

final class AnonymizeTests: XCTestCase {
    func testPersonalDetailsAreRemovedBeforeAReportIsShared() {
        // Alle Angaben sind erfunden. Der Benutzerordner wird zusammengesetzt, damit in diesem Quelltext kein
        // Pfad steht, der wie ein echter aussieht.
        let home = "/" + "Users" + "/anna"
        let text = """
        Log: \(home)/Library/Application Support/AVPPlay/store/moss-1/.last-build.log
        Device 0000ABCD-0011223344556677, CoreDevice 01234567-89AB-CDEF-0123-456789ABCDEF
        app anna.dev.klepton.target.moss signed by ABCDE12345, token FRLabcdefghijklmnopqrstuvwxyz0123456789
        Annabelle is someone else.
        """
        let out = Redaction.anonymize(text, user: "anna", home: home, alsoHide: ["ABCDE12345"])
        XCTAssertFalse(out.contains(home))
        XCTAssertTrue(out.contains("~/Library/Application Support/AVPPlay/store/moss-1/.last-build.log"))
        XCTAssertFalse(out.contains("0000ABCD"))
        XCTAssertFalse(out.contains("01234567-89AB"))
        XCTAssertFalse(out.contains("ABCDE12345"))
        XCTAssertFalse(out.contains("FRLabc"))
        XCTAssertTrue(out.contains("<user>.dev.klepton.target.moss"))
        XCTAssertTrue(out.contains("Annabelle"), "nur der ganze Name wird ersetzt")
        XCTAssertEqual(Redaction.anonymize("/" + "Users" + "/bob/x", user: "anna", home: home), "~/x", "auch fremde Benutzerordner")
    }
}

final class UpdaterTests: XCTestCase {
    func testVersionsCompareNumberByNumber() {
        XCTAssertTrue(Updater.isNewer("1.0.1", than: "1.0.0"))
        XCTAssertTrue(Updater.isNewer("1.10", than: "1.9.9"))
        XCTAssertTrue(Updater.isNewer("2", than: "1.99.99"))
        XCTAssertFalse(Updater.isNewer("1.0", than: "1.0.0"))
        XCTAssertFalse(Updater.isNewer("1.0.0", than: "1.0.1"))
        XCTAssertFalse(Updater.isNewer("", than: "0"))
    }

    func testLatestReleaseIsReadFromGitHubsAnswer() throws {
        let json = """
        {"tag_name":"v1.2.3","html_url":"https://github.com/x/y/releases/tag/v1.2.3","body":"Notes",
         "assets":[{"name":"klepton-toolchain-204-abc.tar.gz","browser_download_url":"https://example.org/t.tar.gz","size":5},
                   {"name":"AVP-Play-1.2.3.dmg","browser_download_url":"https://example.org/a.dmg","size":42,
                    "digest":"sha256:ABCDEF"}]}
        """
        let r = try Updater.parseLatest(Data(json.utf8))
        XCTAssertEqual(r.version, "1.2.3")
        XCTAssertEqual(r.image.absoluteString, "https://example.org/a.dmg")
        XCTAssertEqual(r.imageSize, 42)
        XCTAssertEqual(r.imageSHA256, "abcdef")
        XCTAssertThrowsError(try Updater.parseLatest(Data(#"{"tag_name":"v1","html_url":"https://x","assets":[]}"#.utf8)), "kein Abbild")
        XCTAssertThrowsError(try Updater.parseLatest(Data(#"{"tag_name":"neueste","html_url":"https://x","assets":[{"name":"a.dmg","browser_download_url":"https://x/a.dmg"}]}"#.utf8)))
        XCTAssertThrowsError(try Updater.parseLatest(Data("kein json".utf8)))
    }

    func testAnAppFromAnotherDeveloperIsNeverAccepted() {
        // gültig signiert, aber weder von unserem Team noch beglaubigt im Sinne der Prüfung
        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        XCTAssertThrowsError(try Updater.verify(app: calculator, team: "ABCDE12345", bundleId: "com.apple.calculator", newerThan: "0")) {
            guard case UpdateError.notTrusted = $0 else { return XCTFail("\($0)") }
        }
        XCTAssertNil(Updater.team(of: URL(fileURLWithPath: "/nicht/vorhanden.app")))
    }

    func testADamagedDownloadIsRefusedAndRemoved() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("qi-upd-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? fm.removeItem(at: dir) }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let source = dir.appendingPathComponent("quelle.dmg")
        try Data("abbild".utf8).write(to: source)
        var release = AppRelease(version: "9.9.9", page: URL(string: "https://example.org")!, notes: "", image: source,
                                 imageSize: 6, imageSHA256: try Hashing.sha256(of: source))
        let good = try await Updater.download(release, to: dir.appendingPathComponent("updates"))
        XCTAssertEqual(try Data(contentsOf: good), Data("abbild".utf8))
        release.imageSHA256 = String(repeating: "0", count: 64)
        do { _ = try await Updater.download(release, to: dir.appendingPathComponent("updates")); XCTFail("angenommen") }
        catch { XCTAssertEqual(error as? UpdateError, .damaged) }
        XCTAssertFalse(fm.fileExists(atPath: good.path), "die beschädigte Datei bleibt nicht liegen")
        // Ein Ort, an den nicht geschrieben werden kann, wird erkannt
        XCTAssertFalse(Updater.canReplace(app: URL(fileURLWithPath: "/Volumes/AVP Play/AVP Play.app")))
        XCTAssertFalse(Updater.canReplace(app: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/1/d/AVP Play.app")))
    }
}

final class MetaToolSetupTests: XCTestCase {
    func testDownloadsAreFoundNewestFirstAndUnfinishedOnesSkipped() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("qi-dl-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? fm.removeItem(at: dir) }
        try fm.createDirectory(at: dir.appendingPathComponent("ovr-platform-util-ordner"), withIntermediateDirectories: true)
        for (name, age) in [("ovr-platform-util", 300.0), ("ovr-platform-util (1)", 10.0), ("ovr-platform-util.crdownload", 1.0),
                            ("etwas-anderes", 1.0)] {
            let url = dir.appendingPathComponent(name)
            try Data("x".utf8).write(to: url)
            try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
        }
        XCTAssertEqual(MetaTool.downloads(in: dir).map(\.lastPathComponent), ["ovr-platform-util (1)", "ovr-platform-util"])
        XCTAssertEqual(MetaTool.downloads(in: dir.appendingPathComponent("gibt-es-nicht")), [])
    }

    func testAFileThatIsNotMetasIsNeverSetUp() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("qi-tool-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? fm.removeItem(at: dir) }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent("tools/ovr-platform-util")
        // ein echtes, gültig signiertes Programm – aber nicht von Meta
        XCTAssertThrowsError(try MetaTool.adopt(from: URL(fileURLWithPath: "/bin/ls"), to: target)) {
            guard case LoginError.wrongSigner = $0 else { return XCTFail("\($0)") }
        }
        // eine Datei ohne Signatur, wie sie aus dem Browser käme (nicht ausführbar)
        let plain = dir.appendingPathComponent("ovr-platform-util")
        try Data("#!/bin/sh\necho hallo\n".utf8).write(to: plain)
        XCTAssertThrowsError(try MetaTool.adopt(from: plain, to: target)) {
            guard case LoginError.wrongSigner = $0 else { return XCTFail("\($0)") }
        }
        XCTAssertFalse(fm.fileExists(atPath: target.path), "nichts davon wurde abgelegt")
        XCTAssertFalse(fm.fileExists(atPath: target.appendingPathExtension("new").path))
    }
}

final class LegacyDataTests: XCTestCase {
    func testOldFolderIsRenamedOnceAndNeverMerged() throws {
        let fm = FileManager.default
        let support = fm.temporaryDirectory.appendingPathComponent("qi-legacy-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? fm.removeItem(at: support) }
        let old = support.appendingPathComponent("QuestInstaller/store/spiel-1", isDirectory: true)
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("inhalt".utf8).write(to: old.appendingPathComponent("datei.obb"))

        XCTAssertTrue(DataLocation.adoptLegacyData(in: support))
        let moved = support.appendingPathComponent("AVPPlay/store/spiel-1/datei.obb")
        XCTAssertEqual(try Data(contentsOf: moved), Data("inhalt".utf8))
        XCTAssertFalse(fm.fileExists(atPath: support.appendingPathComponent("QuestInstaller").path))
        XCTAssertFalse(DataLocation.adoptLegacyData(in: support), "ein zweites Mal gibt es nichts zu tun")

        // Gibt es beide Ordner, wird nichts angefasst – auch nichts zusammengeführt.
        try fm.createDirectory(at: support.appendingPathComponent("QuestInstaller/jobs"), withIntermediateDirectories: true)
        XCTAssertFalse(DataLocation.adoptLegacyData(in: support))
        XCTAssertTrue(fm.fileExists(atPath: support.appendingPathComponent("QuestInstaller/jobs").path))
        XCTAssertTrue(fm.fileExists(atPath: moved.path))
    }

    func testTokenMovesFromTheOldKeychainEntry() throws {
        let old = TokenStore(service: "avpplay-selbsttest-alt"), new = TokenStore(service: "avpplay-selbsttest-neu")
        addTeardownBlock { _ = try? old.delete(account: "umzug"); _ = try? new.delete(account: "umzug") }
        let token = String(repeating: "Ab3", count: 20)          // erfunden, kein echter Token
        try old.write(token: token, account: "umzug")
        XCTAssertEqual(try new.adoptLegacy(from: old.service, account: "umzug"), token)
        XCTAssertEqual(try new.read(account: "umzug"), token)
        XCTAssertThrowsError(try old.read(account: "umzug"), "der alte Eintrag ist danach weg")
        XCTAssertThrowsError(try new.adoptLegacy(from: old.service, account: "anderes"))
    }
}

final class FailureKindTests: XCTestCase {
    func testErrorsMapToWhatTheUserCanDoNext() {
        XCTAssertEqual(FailureKind.of(InstallError.appRunning("Moss")), .gameRunning)
        XCTAssertEqual(FailureKind.of(InstallError.notOwned("Moss")), .notOwned)
        XCTAssertEqual(FailureKind.of(InstallError.userFilesNeeded(names: ["a"], hint: nil)), .ownFiles)
        XCTAssertEqual(FailureKind.of(InstallError.teamMissing), .setup)
        XCTAssertEqual(FailureKind.of(MetaError.tokenRejected("x")), .signIn)
        XCTAssertEqual(FailureKind.of(MetaError.transport("x")), .download)
        XCTAssertEqual(FailureKind.of(TokenError.malformed), .signIn)
        XCTAssertEqual(FailureKind.of(DeviceError.noDevice), .device)
        XCTAssertEqual(FailureKind.of(ToolchainError.buildFailed(log: URL(fileURLWithPath: "/tmp/x"), hint: "")), .build)
        XCTAssertEqual(FailureKind.of(ToolchainError.syncFailed(log: URL(fileURLWithPath: "/tmp/x"), hint: "")), .copy)
        XCTAssertEqual(FailureKind.of(FetchError.checksumMismatch(name: "a")), .download)
        XCTAssertEqual(FailureKind.of(URLError(.notConnectedToInternet)), .download)
        XCTAssertEqual(FailureKind.of(CancellationError()), .other)
    }
}

final class PipelineListTests: XCTestCase {
    /// Ohne Liste in der Toolchain gibt es nichts zu bauen; mit Liste, aber ohne Werkzeug, ebenso wenig.
    func testAToolchainWithoutAListHasNone() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-pl-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("visionos/pipelines"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("tools"), withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: dir.appendingPathComponent("visionos/run.sh"), atomically: true, encoding: .utf8)
        let toolchain = try Toolchain(root: dir)
        let recipe = try RecipeStore(directory: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("recipes")).load(id: "walkabout")
        XCTAssertNil(toolchain.pipelineRecipe(recipe: recipe))
        XCTAssertNil(try toolchain.pipelineList(recipe: recipe, gameFiles: dir))
        try Data("list".utf8).write(to: dir.appendingPathComponent("visionos/pipelines/walkabout.pipelines"))
        XCTAssertNil(toolchain.pipelineRecipe(recipe: recipe), "ohne das Werkzeug nützt die Liste nichts")
        try Data().write(to: dir.appendingPathComponent("tools/unity_pipelines.py"))
        XCTAssertEqual(toolchain.pipelineRecipe(recipe: recipe)?.lastPathComponent, "walkabout.pipelines")
    }

    /// Je Stand der Liste ein Archiv: Eine geänderte Liste bekommt einen anderen Namen und wird neu gebaut.
    func testTheArchiveIsNamedAfterTheListsContent() {
        let a = Toolchain.pipelineArchiveName(target: "walkabout", recipeData: Data("one".utf8))
        let b = Toolchain.pipelineArchiveName(target: "walkabout", recipeData: Data("two".utf8))
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a, Toolchain.pipelineArchiveName(target: "walkabout", recipeData: Data("one".utf8)))
        XCTAssertTrue(a.hasPrefix("walkabout-") && a.hasSuffix(".foz") && a.count == "walkabout-".count + 16 + 4)
    }
}

final class OwnershipCacheTests: XCTestCase {
    func testAnswersAreKeptAndGoStaleAfterADay() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-own-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let cache = OwnershipCache(store: ContentStore(root: dir))
        XCTAssertEqual(cache.load(), [:])
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try cache.save(["1": .init(owned: true, checked: now), "2": .init(owned: false, checked: now)])
        XCTAssertEqual(cache.load()["1"]?.owned, true)
        XCTAssertEqual(cache.load()["2"]?.owned, false)
        XCTAssertTrue(OwnershipCache.needsCheck(nil, now: now))
        XCTAssertFalse(OwnershipCache.needsCheck(cache.load()["1"], now: now.addingTimeInterval(3600)))
        XCTAssertTrue(OwnershipCache.needsCheck(cache.load()["1"], now: now.addingTimeInterval(25 * 3600)))
        XCTAssertTrue(OwnershipCache.needsCheck(cache.load()["1"], now: now.addingTimeInterval(-60)), "eine Antwort aus der Zukunft gilt nicht")
        // Ein „Nein“ gilt eine Stunde, nicht einen Tag: das Spiel kann inzwischen gekauft sein.
        XCTAssertFalse(OwnershipCache.needsCheck(cache.load()["2"], now: now.addingTimeInterval(1800)))
        XCTAssertTrue(OwnershipCache.needsCheck(cache.load()["2"], now: now.addingTimeInterval(3700)))
        XCTAssertFalse(OwnershipCache.needsCheck(cache.load()["1"], now: now.addingTimeInterval(3700)))
        // Eine einzelne Antwort ersetzt nur ihren Eintrag und lässt die übrigen stehen.
        let later = now.addingTimeInterval(120)
        let merged = cache.record(appId: "2", owned: true, checked: later)
        XCTAssertEqual(merged["2"], .init(owned: true, checked: later))
        XCTAssertEqual(cache.load()["1"], .init(owned: true, checked: now))
        XCTAssertEqual(cache.load()["2"]?.owned, true)
        cache.clear()
        XCTAssertEqual(cache.load(), [:])
    }
}

final class BundleNamingTests: XCTestCase {
    func testPrefixAndIdentifier() {
        // As the toolchain forms it (visionos/targets.py): what is not a letter, digit or hyphen becomes a hyphen;
        // a name of which nothing is left stands for no name. Until 1.0.15 such characters were dropped here, and
        // the two sides disagreed about where the app was (issue 10).
        XCTAssertEqual(Toolchain.defaultBundlePrefix(user: "Anna Maria"), "anna-maria.dev.klepton.target")
        XCTAssertEqual(Toolchain.defaultBundlePrefix(user: "…"), "dev.klepton.target")
        XCTAssertEqual(Toolchain.bundleId(target: "moss", prefix: nil), Toolchain.defaultBundleId(target: "moss"))
        XCTAssertEqual(Toolchain.bundleId(target: "moss", prefix: ""), Toolchain.defaultBundleId(target: "moss"))
        XCTAssertEqual(Toolchain.bundleId(target: "moss", prefix: "com.example.games"), "com.example.games.moss")
        XCTAssertEqual(Toolchain.defaultBundleId(target: "moss", user: "anna"), Toolchain.defaultBundlePrefix(user: "anna") + ".moss")
        for good in ["com.example", "com.example.my-games", "a1.b2.c3"] { XCTAssertTrue(Toolchain.isValidBundlePrefix(good), good) }
        for bad in ["", "example", "com..example", ".com.example", "com.example.", "com.exa mple", "com.exämple", "com.example/x",
                    String(repeating: "a.", count: 60) + "b"] {
            XCTAssertFalse(Toolchain.isValidBundlePrefix(bad), bad)
        }
    }

    func testStatusLooksForTheAppUnderTheChosenPrefix() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-prefix-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let recipe = Recipe(schema: 1, id: "moss", title: "Moss", package: "com.x.moss", versionName: "1.0", versionCode: 7,
                            store: .init(appId: nil), toolchain: .init(target: "moss", minCommit: "abc1234"), files: [],
                            addons: nil, status: .init(playability: "untested", download: "unknown", notes: nil), icon: nil)
        let apps = [InstalledApp(bundleIdentifier: "com.example.games.moss", name: "Moss", version: "1.0", bundleVersion: "7.5")]
        let store = ContentStore(root: dir)
        XCTAssertEqual(GameStatus.of(recipe: recipe, store: store, apps: apps, toolchainVersion: 5).onDevice, .notInstalled)
        XCTAssertEqual(GameStatus.of(recipe: recipe, store: store, apps: apps, toolchainVersion: 5, bundlePrefix: "com.example.games").onDevice,
                       .current(stamp: "1.0 (7.5)"))
    }
}

final class RunningAppTests: XCTestCase {
    func testAppIsRunningWhenAProcessLivesInItsBundle() throws {
        let apps = try DeviceControl.parseApps(Data("""
        {"result":{"apps":[
          {"bundleIdentifier":"x.doom","name":"Doom 3","version":"1.4.8","bundleVersion":"48.202",
           "url":"file:///private/var/containers/Bundle/Application/AAAA/KleptonDoom3.app/"},
          {"bundleIdentifier":"x.moss","name":"Moss","url":"file:///private/var/containers/Bundle/Application/BBBB/KleptonMoss.app"},
          {"bundleIdentifier":"x.none","name":"Ohne Ort"}]}}
        """.utf8))
        let running = try DeviceControl.parseProcesses(Data("""
        {"result":{"deviceIdentifier":"D","runningProcesses":[
          {"executable":"file:///sbin/launchd","processIdentifier":1},
          {"processIdentifier":7},
          {"executable":"file:///private/var/containers/Bundle/Application/AAAA/KleptonDoom3.app/KleptonDoom3","processIdentifier":42},
          {"executable":"file:///private/var/containers/Bundle/Application/BBBB/KleptonMoss.appendix/x","processIdentifier":43}]}}
        """.utf8))
        XCTAssertEqual(running.count, 3)
        XCTAssertTrue(DeviceControl.isRunning(apps[0], executables: running))
        XCTAssertFalse(DeviceControl.isRunning(apps[1], executables: running), "ein ähnlich beginnender Pfad zählt nicht")
        XCTAssertFalse(DeviceControl.isRunning(apps[2], executables: running), "ohne bekannten Ort keine Aussage")
    }
}

final class ToolchainPackageTests: XCTestCase {
    func testAppStamp() {
        XCTAssertEqual(AppStamp.short(versionName: "1.4.8"), "1.4.8")
        XCTAssertEqual(AppStamp.short(versionName: "1.40.8_7379"), "1.40.8")
        XCTAssertEqual(AppStamp.short(versionName: "12.1.1689309"), "12.1.1689309")
        XCTAssertEqual(AppStamp.short(versionName: "1.0.3.151047"), "1.0.3")
        XCTAssertEqual(AppStamp.short(versionName: "Steam-Build 25487405"), "25487405")
        XCTAssertEqual(AppStamp.short(versionName: "beta"), "1.0")
        XCTAssertEqual(AppStamp.short(versionName: "v.."), "1.0")
        XCTAssertEqual(AppStamp.build(versionCode: 48, toolchainVersion: 199), "48.199")
        XCTAssertEqual(AppStamp.build(versionCode: -3, toolchainVersion: 5_000_000_000), "0.999999999")
    }

    func git(_ dir: URL, _ args: String...) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", dir.path, "-c", "user.name=Test", "-c", "user.email=test@example.org",
                       "-c", "commit.gpgsign=false"] + args
        p.standardOutput = Pipe(); p.standardError = Pipe()
        try p.run(); p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0, "git \(args.joined(separator: " "))")
    }

    /// Ein winziger „Fork“: versionierter Quelltext, vorgebaute Teile und etwas, das nicht ins Paket darf.
    func makeCheckout() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-fork-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        try fm.createDirectory(at: dir.appendingPathComponent("visionos"), withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: dir.appendingPathComponent("visionos/run.sh"), atomically: true, encoding: .utf8)
        try "vendor/\nvendor-moltenvk/\n/spiel/\n".write(to: dir.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        try git(dir, "init", "-q")
        try git(dir, "add", "-A")
        try git(dir, "commit", "-q", "-m", "eins")
        try "zwei\n".write(to: dir.appendingPathComponent("zwei.txt"), atomically: true, encoding: .utf8)
        try git(dir, "add", "-A")
        try git(dir, "commit", "-q", "-m", "zwei")
        for part in ["vendor/out/xros", "vendor/out/xrsim", "vendor-moltenvk/out/include",
                     "vendor-moltenvk/out/xros", "vendor-moltenvk/out/xrsim"] {
            try fm.createDirectory(at: dir.appendingPathComponent(part), withIntermediateDirectories: true)
            try Data("lib".utf8).write(to: dir.appendingPathComponent(part).appendingPathComponent("teil.bin"))
        }
        // Spielinhalte liegen in echten Arbeitsverzeichnissen daneben und sind nie versioniert
        try fm.createDirectory(at: dir.appendingPathComponent("spiel"), withIntermediateDirectories: true)
        try Data("geheim".utf8).write(to: dir.appendingPathComponent("spiel/inhalt.obb"))
        return dir
    }

    /// Nennt der Fork ein Mod-Profil, darf ohne dessen vorgebaute Teile kein Paket entstehen (Toolchain 896 ging
    /// so hinaus und baute Beat Saber ohne Mods); mit ihnen kommen sie ins Paket.
    func testPackRefusesAModsProfileWithoutItsPrebuiltParts() throws {
        let checkout = try makeCheckout()
        let fm = FileManager.default
        let mods = checkout.appendingPathComponent("ports/scotland2")
        try fm.createDirectory(at: mods, withIntermediateDirectories: true)
        try #"{"schema":1,"profiles":[{"name":"1.45.3","target":"beatsaber140","versionCode":3237,"prebuilt":"prebuilt/3237","defaultOn":true}]}"#
            .write(to: mods.appendingPathComponent("avp-profiles.json"), atomically: true, encoding: .utf8)
        try "/ports/scotland2/prebuilt/\n".write(to: mods.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        try git(checkout, "add", "-A")
        try git(checkout, "commit", "-q", "-m", "mods")
        let out = checkout.deletingLastPathComponent().appendingPathComponent("qi-pkg-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: out) }
        XCTAssertThrowsError(try ToolchainPackager.pack(checkout: checkout, to: out)) { error in
            guard case PackageError.missingPrebuilt(let part) = error else { return XCTFail("\(error)") }
            XCTAssertEqual(part, "ports/scotland2/prebuilt/3237")
        }
        let libs = mods.appendingPathComponent("prebuilt/3237/libs")
        try fm.createDirectory(at: libs, withIntermediateDirectories: true)
        try Data("mod".utf8).write(to: libs.appendingPathComponent("libsongcore.so"))
        let (archive, _) = try ToolchainPackager.pack(checkout: checkout, to: out)
        let list = try ToolchainPackager.run(["/usr/bin/tar", "-tzf", archive.path])
        XCTAssertTrue(list.contains("ports/scotland2/prebuilt/3237/libs/libsongcore.so"), list)
    }

    func testPackInstallRoundTrip() throws {
        let checkout = try makeCheckout()
        let out = checkout.deletingLastPathComponent().appendingPathComponent("qi-pkg-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: out) }
        let (archive, manifest) = try ToolchainPackager.pack(checkout: checkout, to: out.appendingPathComponent("pakete"))
        XCTAssertEqual(manifest.version, 2)
        XCTAssertEqual(manifest.appRevision, 2)
        // Ein Commit, der nur das Bauskript und einen Text ändert, hebt die Nummer, aber nicht den Stand der Spiele.
        try "#!/bin/sh\n# geändert\n".write(to: checkout.appendingPathComponent("visionos/run.sh"), atomically: true, encoding: .utf8)
        try "Hinweis\n".write(to: checkout.appendingPathComponent("LIESMICH.md"), atomically: true, encoding: .utf8)
        try git(checkout, "add", "-A")
        try git(checkout, "commit", "-q", "-m", "drei")
        let later = try ToolchainPackager.pack(checkout: checkout, to: out.appendingPathComponent("pakete-später")).1
        XCTAssertEqual(later.version, 3)
        XCTAssertEqual(later.appRevision, 2)
        XCTAssertEqual(manifest.ancestors.count, 2)
        XCTAssertEqual(manifest.ancestors.first, manifest.commit)
        XCTAssertNotNil(manifest.sha256)

        let packager = ToolchainPackager(root: out.appendingPathComponent("installiert"))
        let toolchain = try packager.install(archive: archive)
        XCTAssertEqual(toolchain.commit(), manifest.commit)
        XCTAssertEqual(toolchain.version(), 2)
        // ohne Versionsgeschichte: die Vorfahren stehen in der Beschreibung
        XCTAssertTrue(toolchain.satisfies(minCommit: manifest.ancestors.last!))
        XCTAssertFalse(toolchain.satisfies(minCommit: "0123abc"))
        let fm = FileManager.default
        XCTAssertTrue(fm.fileExists(atPath: toolchain.root.appendingPathComponent("zwei.txt").path))
        XCTAssertTrue(fm.fileExists(atPath: toolchain.root.appendingPathComponent("vendor/out/xros/teil.bin").path))
        XCTAssertFalse(fm.fileExists(atPath: toolchain.root.appendingPathComponent("spiel").path), "nichts Unversioniertes im Paket")
        XCTAssertFalse(fm.fileExists(atPath: toolchain.root.appendingPathComponent(".git").path))
        XCTAssertEqual(packager.installed().map { $0.commit() }, [manifest.commit])
        // ein zweites Mal: derselbe Stand bleibt stehen
        XCTAssertEqual(try packager.install(archive: archive).root, toolchain.root)
    }

    /// Commits, die nur einzelne Spiele betreffen, heben nur deren Schwelle; der erste ohne Angabe gilt für alle.
    func testPackRecordsWhichGamesLaterChangesAffect() throws {
        let checkout = try makeCheckout()
        let out = checkout.deletingLastPathComponent().appendingPathComponent("qi-scope-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: out) }
        let fm = FileManager.default
        try fm.createDirectory(at: checkout.appendingPathComponent("runtime"), withIntermediateDirectories: true)
        func change(_ file: String, _ message: String) throws {
            try "\(file)\n".write(to: checkout.appendingPathComponent(file), atomically: true, encoding: .utf8)
            try git(checkout, "add", "-A")
            try git(checkout, "commit", "-q", "-m", message)
        }
        try change("runtime/a.c", "drei\n\nAffects-Games: xA")                       // 3
        try git(checkout, "checkout", "-q", "-b", "seite")
        try change("runtime/b.c", "vier\n\nAffects-Games: xB, xA")                   // 4 auf dem Zweig
        try git(checkout, "checkout", "-q", "-")
        try git(checkout, "merge", "-q", "--no-ff", "-m", "fünf", "seite")            // 5: erst ab hier in der Hauptlinie
        try change("runtime/c.c", "sechs")                                             // 6, Angabe als Notiz
        try git(checkout, "notes", "--ref=affects", "add", "-m", "Affects-Games: xC", "HEAD")
        try change("LIESMICH.md", "sieben")                                            // 7, ändert kein Spiel

        let (archive, m) = try ToolchainPackager.pack(checkout: checkout, to: out.appendingPathComponent("a"))
        XCTAssertEqual(m.version, 7)
        XCTAssertEqual(m.allRevision, 2)
        XCTAssertEqual(m.gameRevisions, ["xA": 5, "xB": 5, "xC": 6])
        XCTAssertEqual(m.appRevision, 6, "ältere Fassungen der App sehen die höchste Schwelle")
        XCTAssertEqual(m.revisions.forTarget("xA"), 5)
        XCTAssertEqual(m.revisions.forTarget("anderes"), 2)

        // Dieselbe Angabe nachträglich erweitert: dasselbe Paket, neu beschrieben, ersetzt nur die Beschreibung.
        let packager = ToolchainPackager(root: out.appendingPathComponent("installiert"))
        XCTAssertEqual(try packager.install(archive: archive).manifest?.gameRevisions?["xD"], nil)
        try git(checkout, "notes", "--ref=affects", "add", "-f", "-m", "Affects-Games: xC xD", "HEAD~1")
        let (again, m2) = try ToolchainPackager.pack(checkout: checkout, to: out.appendingPathComponent("b"))
        XCTAssertTrue(m2.sameStateOtherScope(as: m))
        let reinstalled = try packager.install(archive: again)
        XCTAssertEqual(reinstalled.manifest?.gameRevisions?["xD"], 6)
        XCTAssertEqual(reinstalled.appRevisions().forTarget("xD"), 6)

        // Ein Commit ohne Angabe gilt wieder für alle.
        try change("runtime/d.c", "acht")
        let m3 = try ToolchainPackager.pack(checkout: checkout, to: out.appendingPathComponent("c")).1
        XCTAssertEqual(m3.allRevision, 8)
        XCTAssertNil(m3.gameRevisions)
        XCTAssertEqual(m3.revisions.forTarget("xA"), 8)

        XCTAssertEqual(ToolchainPackager.affectedTargets(in: "x\n\nAffects-Games: x1, x2\n"), ["x1", "x2"])
        XCTAssertNil(ToolchainPackager.affectedTargets(in: "Affects-Games:"), "eine leere Angabe gilt nicht")
        XCTAssertNil(ToolchainPackager.affectedTargets(in: "Affects-Games: x1; rm -rf"), "nur Zielnamen")
        XCTAssertNil(ToolchainPackager.affectedTargets(in: "ohne Angabe"))
        // Ältere Pakete ohne die Angabe: eine Schwelle für alle, wie bisher.
        var old = ToolchainManifest(format: 1, version: 9, commit: "abcdef0", ancestors: ["abcdef0"], created: Date())
        old.appRevision = 7
        XCTAssertEqual(old.revisions, AppRevision(all: 7))
    }

    func testPruneKeepsTheNewestAndWhatAnOpenJobHolds() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qi-prune-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let packager = ToolchainPackager(root: root)
        func plant(_ version: Int, _ commit: String) throws {
            let m = ToolchainManifest(format: 1, version: version, commit: commit, ancestors: [commit], created: Date())
            let dir = packager.directory(for: m)
            try FileManager.default.createDirectory(at: dir.appendingPathComponent("visionos"), withIntermediateDirectories: true)
            try "#!/bin/sh\n".write(to: dir.appendingPathComponent("visionos/run.sh"), atomically: true, encoding: .utf8)
            try ToolchainPackager.encoder.encode(m).write(to: dir.appendingPathComponent("toolchain.json"))
        }
        try plant(1, "aaaaaaa"); try plant(2, "bbbbbbb"); try plant(3, "ccccccc"); try plant(4, "ddddddd")
        // der offene Auftrag nennt den vollen Commit, das Paket den kurzen
        let removed = try packager.prune(keep: 1, protecting: ["bbbbbbb0123456789"])
        XCTAssertEqual(removed.map(\.version), [3, 1])
        XCTAssertEqual(packager.installed().map { $0.manifest?.version }, [4, 2])
        XCTAssertEqual(try packager.prune(keep: 0).count, 1, "das neueste bleibt immer")
        XCTAssertEqual(packager.installed().map { $0.manifest?.version }, [4])
    }

    func testAutomaticPruneWaitsForARunningBuildAndClearsUnpackingLeftovers() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qi-autoprune-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let packager = ToolchainPackager(root: root.appendingPathComponent("toolchains"))
        let lock = root.appendingPathComponent(".install.lock")
        func plant(_ version: Int, _ commit: String) throws {
            let m = ToolchainManifest(format: 1, version: version, commit: commit, ancestors: [commit], created: Date())
            let dir = packager.directory(for: m)
            try fm.createDirectory(at: dir.appendingPathComponent("visionos"), withIntermediateDirectories: true)
            try "#!/bin/sh\n".write(to: dir.appendingPathComponent("visionos/run.sh"), atomically: true, encoding: .utf8)
            try ToolchainPackager.encoder.encode(m).write(to: dir.appendingPathComponent("toolchain.json"))
        }
        try plant(1, "aaaaaaa"); try plant(2, "bbbbbbb"); try plant(3, "ccccccc")
        let stale = packager.root.appendingPathComponent(".1-aaaaaaa.new"), fresh = packager.root.appendingPathComponent(".4-ddddddd.new")
        try fm.createDirectory(at: stale, withIntermediateDirectories: true)
        try fm.createDirectory(at: fresh, withIntermediateDirectories: true)
        let now = Date().addingTimeInterval(2 * 3600)
        try fm.setAttributes([.modificationDate: now.addingTimeInterval(-60)], ofItemAtPath: fresh.path)

        // Solange ein Prozess baut oder kopiert, bleibt alles stehen.
        let building = try XCTUnwrap(ProcessLock.acquire(lock))
        XCTAssertNil(packager.pruneWhenIdle(lock: lock, now: now))
        XCTAssertEqual(packager.installed().count, 3)
        XCTAssertTrue(fm.fileExists(atPath: stale.path))
        building.release()

        // Danach: die neueste bleibt, die eines wartenden Auftrags auch; der alte Rest vom Auspacken fällt weg,
        // einer, an dem vielleicht gerade ausgepackt wird, nicht.
        XCTAssertEqual(packager.pruneWhenIdle(protecting: ["bbbbbbb"], lock: lock, now: now)?.toolchains.map(\.version), [1])
        XCTAssertEqual(packager.installed().map { $0.manifest?.version }, [3, 2])
        XCTAssertFalse(fm.fileExists(atPath: stale.path))
        XCTAssertTrue(fm.fileExists(atPath: fresh.path))
        XCTAssertFalse(ProcessLock.isHeld(lock), "die Sperre ist wieder frei")
    }

    func testBuildLeftoversGoAfterAWeekAndNothingElseDoes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qi-leftovers-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let now = Date(), day: TimeInterval = 24 * 3600
        func put(_ path: String, age: TimeInterval = 0) throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "x".write(to: url, atomically: true, encoding: .utf8)
            try fm.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: url.path)
        }
        func built(_ target: String, apk: String? = nil, daysAgo: Double) throws {
            try put("visionos/build/dd-device-\(target)/info.plist", age: daysAgo * day)
            try put("visionos/build/dd-device-\(target)/Build/Products/a.o")
            try put("visionos/build/guest/\(target)/lib.dylib")
            try put("visionos/Frameworks/\(target)/lib.dylib")
            try put("\(target)/.qi-prepared", age: daysAgo * day)
            try put("\(target)/assets/data.bin")
            try put(apk ?? "\(target).apk")
        }
        try built("old", daysAgo: 9)
        try built("oddname", apk: "odd-1.0.apk", daysAgo: 30)
        try built("fresh", daysAgo: 2)
        try built("waiting", daysAgo: 20)
        // Die Toolchain selbst, und ein Target, das heißt wie einer ihrer Ordner, aber nie von der App vorbereitet wurde.
        try put("runtime/kl_jni.c"); try put("visionos/run.sh"); try put("toolchain.json")
        try put("visionos/build/dd-device-runtime/info.plist", age: 40 * day)
        try put("visionos/Frameworks/MoltenVK.xcframework/Info.plist", age: 400 * day)
        // Ohne datierbaren Bau bleibt ein Baum stehen.
        try put("undated/assets/data.bin", age: 90 * day)

        let cleared = ToolchainPackager.removeBuildLeftovers(in: root, olderThan: 7 * day, apkNames: ["oddname": "odd-1.0.apk"],
                                                             skipping: ["waiting"], now: now)
        XCTAssertEqual(cleared, ["oddname", "old", "runtime"])
        func exists(_ path: String) -> Bool { fm.fileExists(atPath: root.appendingPathComponent(path).path) }
        for gone in ["old", "old.apk", "visionos/build/dd-device-old", "visionos/build/guest/old", "visionos/Frameworks/old",
                     "oddname", "odd-1.0.apk", "visionos/build/dd-device-oddname", "visionos/build/dd-device-runtime"] {
            XCTAssertFalse(exists(gone), gone)
        }
        for kept in ["fresh/assets/data.bin", "fresh.apk", "visionos/build/dd-device-fresh/info.plist", "visionos/Frameworks/fresh/lib.dylib",
                     "waiting/assets/data.bin", "waiting.apk", "visionos/build/dd-device-waiting/info.plist",
                     "runtime/kl_jni.c", "visionos/run.sh", "toolchain.json", "visionos/Frameworks/MoltenVK.xcframework/Info.plist",
                     "undated/assets/data.bin"] {
            XCTAssertTrue(exists(kept), kept)
        }
        XCTAssertEqual(ToolchainPackager.removeBuildLeftovers(in: root, olderThan: 7 * day, now: now), ["waiting"], "sobald der Auftrag durch ist")
    }

    func testLeftoversRightAfterInstallInEveryKeptToolchain() throws {
        // "Bau-Reste gleich nach jeder Installation entfernen": Alter 0 und jede Toolchain, die bleibt – auch eine
        // ältere, die für ein Spiel gewählt ist. Was ein laufender Auftrag baut, und die Toolchain selbst bleiben.
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("qi-afterinstall-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        let fm = FileManager.default
        let packager = ToolchainPackager(root: base.appendingPathComponent("toolchains"))
        let lock = base.appendingPathComponent("install.lock")
        let now = Date()
        func plant(_ version: Int, _ commit: String, built targets: [String]) throws {
            let m = ToolchainManifest(format: 1, version: version, commit: commit, ancestors: [commit], created: Date())
            let dir = packager.directory(for: m)
            try fm.createDirectory(at: dir.appendingPathComponent("visionos"), withIntermediateDirectories: true)
            try "#!/bin/sh\n".write(to: dir.appendingPathComponent("visionos/run.sh"), atomically: true, encoding: .utf8)
            try ToolchainPackager.encoder.encode(m).write(to: dir.appendingPathComponent("toolchain.json"))
            for t in targets {
                let plist = dir.appendingPathComponent("visionos/build/dd-device-\(t)/info.plist")
                try fm.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
                try "x".write(to: plist, atomically: true, encoding: .utf8)
                try fm.setAttributes([.modificationDate: now.addingTimeInterval(-60)], ofItemAtPath: plist.path)
            }
        }
        try plant(1, "aaaaaaa", built: ["pinned"])
        try plant(2, "bbbbbbb", built: ["justbuilt", "running"])
        // Ohne die Option: nichts von einem Bau, der eine Minute alt ist.
        XCTAssertEqual(packager.pruneWhenIdle(protecting: ["aaaaaaa"], leftoversOlderThan: 7 * 24 * 3600,
                                              busyTargets: ["running"], lock: lock, now: now)?.games, [])
        // Mit ihr: in beiden Toolchains, nur nicht, was gerade gebaut wird.
        let cleared = try XCTUnwrap(packager.pruneWhenIdle(protecting: ["aaaaaaa"], leftoversOlderThan: 0, inEveryToolchain: true,
                                                           busyTargets: ["running"], lock: lock, now: now))
        XCTAssertEqual(Set(cleared.games), ["justbuilt", "pinned"])
        XCTAssertEqual(packager.installed().map { $0.manifest?.version }, [2, 1], "die gewählte ältere Toolchain bleibt")
        let newest = try XCTUnwrap(packager.installed().first).root
        XCTAssertFalse(fm.fileExists(atPath: newest.appendingPathComponent("visionos/build/dd-device-justbuilt").path))
        XCTAssertTrue(fm.fileExists(atPath: newest.appendingPathComponent("visionos/build/dd-device-running/info.plist").path))
        XCTAssertTrue(fm.fileExists(atPath: newest.appendingPathComponent("visionos/run.sh").path))
    }

    func testCleaningUpByHandKeepsOlderToolchainsWhenTheirRemovalIsOff() throws {
        // "Jetzt einmal aufräumen" bei ausgeschaltetem automatischem Entfernen: die Bau-Reste gehen, jede Toolchain bleibt.
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("qi-byhand-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        let fm = FileManager.default
        let packager = ToolchainPackager(root: base.appendingPathComponent("toolchains"))
        for (version, commit) in [(1, "aaaaaaa"), (2, "bbbbbbb")] {
            let m = ToolchainManifest(format: 1, version: version, commit: commit, ancestors: [commit], created: Date())
            let dir = packager.directory(for: m)
            try fm.createDirectory(at: dir.appendingPathComponent("visionos/build/dd-device-game"), withIntermediateDirectories: true)
            try "x".write(to: dir.appendingPathComponent("visionos/build/dd-device-game/info.plist"), atomically: true, encoding: .utf8)
            try "#!/bin/sh\n".write(to: dir.appendingPathComponent("visionos/run.sh"), atomically: true, encoding: .utf8)
            try ToolchainPackager.encoder.encode(m).write(to: dir.appendingPathComponent("toolchain.json"))
        }
        let cleared = try XCTUnwrap(packager.pruneWhenIdle(removeOlder: false, leftoversOlderThan: 0, inEveryToolchain: true,
                                                           lock: base.appendingPathComponent("install.lock"), now: Date().addingTimeInterval(1)))
        XCTAssertTrue(cleared.toolchains.isEmpty)
        XCTAssertEqual(cleared.games, ["game"])
        XCTAssertEqual(packager.installed().map { $0.manifest?.version }, [2, 1])
        for t in packager.installed() {
            XCTAssertFalse(fm.fileExists(atPath: t.root.appendingPathComponent("visionos/build/dd-device-game").path))
        }
    }

    func testTamperedArchiveAndDirtyCheckoutAreRefused() throws {
        let checkout = try makeCheckout()
        let out = checkout.deletingLastPathComponent().appendingPathComponent("qi-pkg-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: out) }
        let (archive, _) = try ToolchainPackager.pack(checkout: checkout, to: out)
        let packager = ToolchainPackager(root: out.appendingPathComponent("installiert"))

        // ein Byte angehängt: gleiche Beschreibung, anderes Archiv
        let handle = try FileHandle(forWritingTo: archive)
        handle.seekToEndOfFile(); handle.write(Data([0])); try handle.close()
        XCTAssertThrowsError(try packager.install(archive: archive)) { XCTAssertEqual($0 as? PackageError, .sizeMismatch) }
        XCTAssertTrue(packager.installed().isEmpty)

        // ohne Beschreibung wird gar nicht erst entpackt
        try FileManager.default.removeItem(at: ToolchainPackager.sidecar(for: archive))
        XCTAssertThrowsError(try packager.install(archive: archive))

        // nicht eingecheckte Änderungen an Versioniertem: kein Paket
        try "geändert\n".write(to: checkout.appendingPathComponent("zwei.txt"), atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try ToolchainPackager.pack(checkout: checkout, to: out)) {
            guard case .uncommittedChanges = $0 as? PackageError else { return XCTFail("\($0)") }
        }
    }
}

/// Die Sprache ist eine globale Einstellung: jeder Test setzt sie selbst und stellt den vorigen Stand wieder her.
final class LocalizationTests: XCTestCase {
    func testSentenceFollowsLanguage() {
        let before = L10n.language
        defer { L10n.language = before }
        L10n.language = .en
        XCTAssertEqual(L("a", "b"), "a")
        L10n.language = .de
        XCTAssertEqual(L("a", "b"), "b")
    }

    func testSystemLanguage() {
        XCTAssertEqual(L10n.systemLanguage(preferred: ["de-DE", "en-US"]), .de)
        XCTAssertEqual(L10n.systemLanguage(preferred: ["en-US", "de-DE"]), .en)
        XCTAssertEqual(L10n.systemLanguage(preferred: []), .en)
    }

    func testErrorDescriptionInBothLanguages() {
        let before = L10n.language
        defer { L10n.language = before }
        L10n.language = .en
        let english = InstallError.teamMissing.description
        L10n.language = .de
        let german = InstallError.teamMissing.description
        XCTAssertFalse(english.isEmpty)
        XCTAssertFalse(german.isEmpty)
        XCTAssertNotEqual(english, german)
    }

    func testLocalizedTextDecodesBothForms() throws {
        let before = L10n.language
        defer { L10n.language = before }
        let texts = try JSONDecoder().decode([LocalizedText].self, from: Data(#"["x", {"en":"x","de":"y"}]"#.utf8))
        XCTAssertEqual(texts.count, 2)
        L10n.language = .en
        XCTAssertEqual(texts.map(\.text), ["x", "x"])
        L10n.language = .de
        XCTAssertEqual(texts.map(\.text), ["x", "y"])
    }
}

final class SteamTests: XCTestCase {
    let helper = RecipeTests()

    func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-steam-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    func source(_ app: String = "1007", depots: [(String, String)] = [("1006", "4559160656493359681")], folder: String? = nil) -> FileSource {
        FileSource(kind: .user, url: nil, hint: nil,
                   steam: SteamSource(app: app, depots: depots.map { .init(id: $0.0, manifest: $0.1, bytes: nil) }, folder: folder))
    }

    func testOnlyPlainIdentifiersBecomeArguments() throws {
        XCTAssertTrue(source().steam!.isSane)
        XCTAssertTrue(source(folder: "game").steam!.isSane)
        for bad in [source("9050 +quit"), source("-1"), source(""), source(depots: []), source(depots: [("9051", "")]),
                    source(depots: [("9051; rm", "1")]), source(depots: [("9051", "+login")]), source(folder: "../x"), source(folder: "a/b"), source(folder: "")] {
            XCTAssertFalse(bad.steam!.isSane, "\(bad)")
        }
        for name in ["gordon_freeman", "a.b-c", "user@example.org"] { XCTAssertTrue(SteamTool.isAccountName(name), name) }
        for name in ["", "x", "+quit", "-flag", "@NoPrompt", "two words", "name;rm", "ümlaut", String(repeating: "a", count: 65)] {
            XCTAssertFalse(SteamTool.isAccountName(name), name)
        }
        // Im Rezept: ein Steam-Eintrag braucht eine Prüfsumme, und einer mit unbrauchbaren Kennungen fällt durch.
        var file = helper.file("pak000.pk4", sha: String(repeating: "a", count: 64))
        file.source = source("9050", depots: [("9051", "8286038173018646412")])
        try helper.recipe(files: [file]).validate()
        file.sha256 = nil
        XCTAssertThrowsError(try helper.recipe(files: [file]).validate())
        file.sha256 = String(repeating: "a", count: 64)
        file.source = source("9050 +app_update 1", depots: [("9051", "1")])
        XCTAssertThrowsError(try helper.recipe(files: [file]).validate())
    }

    func testOlderProgramsStillReadARecipeWithASteamEntry() throws {
        // Der Eintrag ist ein Zusatz: „vom Nutzer bereitzustellen“ bleibt die Art, also bleibt auch der Weg über einen Ordner.
        let json = #"{"kind":"user","hint":{"en":"x","de":"y"},"steam":{"app":"9050","depots":[{"id":"9051","manifest":"8286038173018646412","bytes":1579920089}]}}"#
        let decoded = try JSONDecoder().decode(FileSource.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.kind, .user)
        XCTAssertEqual(decoded.steam?.depots.first?.bytes, 1_579_920_089)
        XCTAssertNil(try JSONDecoder().decode(FileSource.self, from: Data(#"{"kind":"user"}"#.utf8)).steam)
    }

    /// Die Sätze stammen aus Läufen von SteamCMD (anonym, 2026-10-09).
    func testReadsWhatSteamCmdSays() {
        let owned = """
        Waiting for user info...OK
        License packageID 17906:
         - State   : Active (flags 0x0) - Purchased : Fri Oct  9 00:54:42 2026 in "", None
         - Apps\t: 5, 7, 90, 1007
        Unloading Steam API...OK
        """
        XCTAssertEqual(SteamRun.licence(owned, app: "1007"), .owned)
        XCTAssertEqual(SteamRun.licence("Waiting for user info...OK\nNo active license found for appID 546560.\n", app: "546560"), .notOwned)
        // Weder das eine noch das andere: unklar, und dann wird nichts angefordert.
        XCTAssertEqual(SteamRun.licence("Waiting for user info...OK\nUnloading Steam API...OK\n", app: "9050"), .unclear)
        XCTAssertEqual(SteamRun.licence("License packageID 1:\n - State   : Expired\n", app: "9050"), .unclear)

        let refused = "Cached credentials not found.\nFAILED (No cached credentials and @NoPromptForPassword is set)\n"
        XCTAssertTrue(SteamRun.loginFailed(refused))
        XCTAssertEqual(SteamRun.failureLine(refused), "FAILED (No cached credentials and @NoPromptForPassword is set)")
        XCTAssertFalse(SteamRun.loginFailed(owned))
        XCTAssertFalse(SteamRun.storedLoginRejected(refused))
        // Die gemerkte Anmeldung gilt nicht mehr: sie wird verworfen, und die Anmeldung fragt nach dem Passwort.
        let stale = "Logging in using cached credentials.\nLogging in user 'name' […] to Steam Public...ERROR (Access Denied)\nUnloading Steam API...OK\n"
        XCTAssertTrue(SteamRun.storedLoginRejected(stale))
        XCTAssertFalse(SteamRun.storedLoginRejected("Logging in using cached credentials.\nLogging in user 'name' […] to Steam Public...OK\n"))
        // Angenommen, danach schickt Steam die Daten des Clients nicht: die Anmeldung bleibt, kein Neuanfang.
        let slow = "Logging in using cached credentials.\nLogging in user 'name' […] to Steam Public...OK\nWaiting for client config...ERROR! Info request for AppId 7 returned error Timeout.\nOK\nERROR! Failed to load platform info\nUnloading Steam API...OK\n"
        XCTAssertFalse(SteamRun.storedLoginRejected(slow))
        XCTAssertTrue(SteamRun.loggedOn(slow))
        XCTAssertEqual(SteamRun.failure(slow), .steamNotAnswering("ERROR! Failed to load platform info"))
        XCTAssertEqual(SteamRun.failure(stale), .notSignedIn("Logging in user 'name' […] to Steam Public...ERROR (Access Denied)"))

        let done = #"Depot download complete : "/x/tools/steamcmd\steamapps\content\app_1007\depot_1006" (manifest 4559160656493359681)"#
        XCTAssertTrue(SteamRun.depotComplete("Downloading depot 1006 (4 files, 35 MB) ... \n" + done, depot: "1006"))
        XCTAssertFalse(SteamRun.depotComplete(done, depot: "100"))
        XCTAssertFalse(SteamRun.depotComplete("Downloading depot 1006 (4 files, 35 MB) ... \n", depot: "1006"))
    }

    func testWhatPointsAtTheAccountIsNotShown() {
        let said = SteamTool.clean("Logging in user 'gordon' [U:1:123456789] to Steam Public...\u{1B}[0mOK 76561198000000001")
        XCTAssertFalse(said.contains("123456789"))
        XCTAssertFalse(said.contains("76561198000000001"))
        XCTAssertTrue(said.contains("to Steam Public...OK"))
    }

    func testATreeIsAssembledFromLayersWithoutOverwriting() throws {
        let dir = try scratch()
        let fm = FileManager.default
        let first = dir.appendingPathComponent("depot_a/game"), second = dir.appendingPathComponent("depot_b/game")
        try fm.createDirectory(at: first.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try fm.createDirectory(at: second.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try fm.createDirectory(at: second.appendingPathComponent("maps/deep"), withIntermediateDirectories: true)
        try Data("linux".utf8).write(to: first.appendingPathComponent("bin/app"))
        try Data("ANDERS".utf8).write(to: second.appendingPathComponent("bin/app"))       // darf die erste Schicht nicht ersetzen
        try Data("zusatz".utf8).write(to: second.appendingPathComponent("bin/extra"))
        try Data("karte".utf8).write(to: second.appendingPathComponent("maps/deep/a.vpk"))
        let sha = try Hashing.sha256(of: first.appendingPathComponent("bin/app"))
        var tree = RecipeTree(name: "game", role: .game, source: source(folder: "game"), markers: [.init(path: "bin/app", size: 5, sha256: sha)])
        var recipe = helper.recipe(files: [])
        recipe.trees = [tree]
        let store = TreeStore(store: ContentStore(root: dir.appendingPathComponent("bestand")))

        XCTAssertTrue(try store.assemble(tree, in: recipe, from: [first, second]))
        let made = store.url(for: tree, in: recipe)
        XCTAssertEqual(try String(contentsOf: made.appendingPathComponent("bin/app"), encoding: .utf8), "linux")
        XCTAssertEqual(try String(contentsOf: made.appendingPathComponent("bin/extra"), encoding: .utf8), "zusatz")
        XCTAssertEqual(try String(contentsOf: made.appendingPathComponent("maps/deep/a.vpk"), encoding: .utf8), "karte")
        XCTAssertTrue(store.missing(recipe: recipe).isEmpty)
        // Die Schichten bleiben, wie sie waren.
        XCTAssertEqual(try String(contentsOf: second.appendingPathComponent("bin/app"), encoding: .utf8), "ANDERS")

        // Passt die Kenndatei nicht, entsteht nichts – und was schon im Bestand liegt, bleibt.
        tree.markers = [.init(path: "bin/app", size: 5, sha256: String(repeating: "0", count: 64))]
        XCTAssertFalse(try store.assemble(tree, in: recipe, from: [first, second]))
        XCTAssertTrue(fm.fileExists(atPath: made.appendingPathComponent("bin/app").path))
        XCTAssertFalse(try store.assemble(tree, in: recipe, from: [dir.appendingPathComponent("gibt-es-nicht")]))
    }

    func testOnlyWhatIsMissingIsAskedOfSteam() throws {
        let dir = try scratch()
        let store = ContentStore(root: dir)
        var have = helper.file("pak000.pk4", sha: String(repeating: "a", count: 64)), lack = helper.file("pak001.pk4", sha: String(repeating: "b", count: 64))
        have.source = source("9050", depots: [("9051", "1")])
        lack.source = source("9050", depots: [("9051", "1")])
        let fromMeta = helper.file("main.obb")
        let recipe = helper.recipe(files: [have, lack, fromMeta])
        try FileManager.default.createDirectory(at: store.directory(for: recipe), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: store.url(for: have, in: recipe))
        XCTAssertTrue(SteamFetcher.usesSteam(recipe))
        XCTAssertFalse(SteamFetcher.usesSteam(helper.recipe(files: [fromMeta])))
        XCTAssertEqual(SteamFetcher.needed(recipe: recipe, store: store).files.map(\.name), ["pak001.pk4"])
    }

    func testAnOptionalFileIsAskedOfSteamOnlyWhenChosen() throws {
        let store = ContentStore(root: try scratch())
        var game = helper.file("pak000.pk4", sha: String(repeating: "a", count: 64))
        var voices = helper.file("voices.vpk", required: false, sha: String(repeating: "b", count: 64))
        game.source = source("9050", depots: [("9051", "1")])
        voices.source = source("9050", depots: [("9050", "2")])
        let recipe = helper.recipe(files: [game, voices])
        try recipe.validate()
        XCTAssertEqual(SteamFetcher.needed(recipe: recipe, store: store).files.map(\.name), ["pak000.pk4"])
        XCTAssertEqual(SteamFetcher.needed(recipe: recipe, store: store, optionalNames: ["voices.vpk"]).files.map(\.name), ["pak000.pk4", "voices.vpk"])
        // Ist sie da, wird auch eine gewählte nicht noch einmal geholt.
        try FileManager.default.createDirectory(at: store.directory(for: recipe), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: store.url(for: voices, in: recipe))
        XCTAssertEqual(SteamFetcher.needed(recipe: recipe, store: store, optionalNames: ["voices.vpk"]).files.map(\.name), ["pak000.pk4"])
    }

    /// Ein echter Durchlauf mit Valves Werkzeug, ohne Konto: SteamCMD kennt die Anmeldung „anonymous“, und die
    /// besitzt Valves frei verteilbare Steamworks-Bibliotheken (App 1007). Läuft nur, wenn `AVPPLAY_STEAM_TOOL`
    /// auf einen Ordner mit SteamCMD zeigt; geladen werden rund 100 MB.
    func testFetchesADepotAndAdoptsOnlyWhatMatches() throws {
        guard let path = ProcessInfo.processInfo.environment["AVPPLAY_STEAM_TOOL"] else { throw XCTSkip("AVPPLAY_STEAM_TOOL ist nicht gesetzt") }
        let dir = try scratch()
        // Die Depots gehen dabei nicht neben das Werkzeug, sondern über den Verweis an einen eigenen Ort – so, wie
        // wenn der Bestand auf einem anderen Laufwerk liegt.
        let landing = dir.appendingPathComponent("depots")
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: path).appendingPathComponent("steamapps"))
        addTeardownBlock { try? FileManager.default.removeItem(at: URL(fileURLWithPath: path).appendingPathComponent("steamapps")) }
        let tool = SteamTool(directory: URL(fileURLWithPath: path), home: dir.appendingPathComponent("home"), contentRoot: landing)
        try tool.verify()
        let store = ContentStore(root: dir.appendingPathComponent("bestand"))
        var file = helper.file("steamclient.so", size: 49_104_528, sha: "7cceb10c5c24beed4684803c808bb88ec9c3c29df39347bad3ca6edf666ecf8e", dest: "x")
        file.source = source()
        var recipe = helper.recipe(files: [file])
        recipe.trees = [RecipeTree(name: "runtime", role: .sysroot, source: source(folder: "linux64"),
                                   markers: [.init(path: "libsteamwebrtc.so", size: 7_817_336, sha256: "f5a85fa63b9838709fa4abd0b1287e811da810bec3e4bb4ac898beda9aed984e")])]
        try recipe.validate()

        var said: [String] = []
        let adopted = try SteamFetcher(tool: tool, store: store, account: "anonymous").fetch(recipe: recipe) { said.append($0) }
        XCTAssertEqual(Set(adopted), ["steamclient.so", "runtime"], said.joined(separator: "\n"))
        XCTAssertEqual(try Hashing.sha256(of: store.url(for: file, in: recipe)), file.sha256)
        XCTAssertTrue(TreeStore(store: store).missing(recipe: recipe).isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: TreeStore(store: store).url(for: recipe.trees![0], in: recipe).appendingPathComponent("steamclient.so").path))
        // Übernommen heißt auch: bei SteamCMD liegt es nicht noch einmal. Und es lag am gewählten Ort.
        XCTAssertFalse(FileManager.default.fileExists(atPath: tool.contentDirectory(app: "1007").path))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: tool.directory.appendingPathComponent("steamapps").path),
                       landing.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: landing.appendingPathComponent("content").path))
        XCTAssertTrue(SteamFetcher.needed(recipe: recipe, store: store).files.isEmpty)
        // Ein zweiter Lauf fragt Steam nichts mehr.
        XCTAssertEqual(try SteamFetcher(tool: tool, store: store, account: "anonymous").fetch(recipe: recipe), [])

        // Ein Spiel, das dem Konto nicht gehört: Schluss nach der Besitzfrage, es wird nichts angefordert.
        var alyx = helper.file("hlvr", sha: String(repeating: "c", count: 64))
        alyx.source = source("546560", depots: [("546564", "9198205754520568813")])
        XCTAssertThrowsError(try SteamFetcher(tool: tool, store: store, account: "anonymous").fetch(recipe: helper.recipe(files: [alyx]))) {
            XCTAssertEqual($0 as? SteamError, .notOwned("Demo"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: tool.contentDirectory(app: "546560").path))
        // Ohne gemerkte Anmeldung: klare Absage, keine Rückfrage nach einem Passwort.
        XCTAssertThrowsError(try SteamFetcher(tool: tool, store: store, account: "nobody_signed_in_here").fetch(recipe: helper.recipe(files: [alyx]))) {
            guard case SteamError.notSignedIn = $0 else { return XCTFail("\($0)") }
        }
    }
}

final class StoreLocationTests: XCTestCase {
    func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qi-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    func testTheChosenFolderIsRememberedAndCanBeUndone() throws {
        let base = try scratch()
        XCTAssertNil(StoreLocation.custom(base: base))
        XCTAssertEqual(StoreLocation.current(base: base).path, base.appendingPathComponent("store").path)

        let chosen = URL(fileURLWithPath: "/Volumes/Extern/Spiele")
        XCTAssertEqual(StoreLocation.folder(in: chosen).path, "/Volumes/Extern/Spiele/AVP Play Downloads")
        XCTAssertEqual(StoreLocation.folder(in: StoreLocation.folder(in: chosen)).path, "/Volumes/Extern/Spiele/AVP Play Downloads")
        try StoreLocation.set(StoreLocation.folder(in: chosen), base: base)
        XCTAssertEqual(StoreLocation.current(base: base).path, "/Volumes/Extern/Spiele/AVP Play Downloads")
        // Zurück zum üblichen Ort – ausdrücklich oder indem er selbst gewählt wird.
        try StoreLocation.set(nil, base: base)
        XCTAssertNil(StoreLocation.custom(base: base))
        try StoreLocation.set(chosen, base: base)
        try StoreLocation.set(StoreLocation.standard(base: base), base: base)
        XCTAssertNil(StoreLocation.custom(base: base))
        // Eine kaputte Datei ist keine Wahl.
        try Data("kein json".utf8).write(to: base.appendingPathComponent("settings.json"))
        XCTAssertNil(StoreLocation.custom(base: base))
    }

    func testAFolderOnADiskThatIsNotConnectedIsNotAvailable() throws {
        let base = try scratch()
        XCTAssertTrue(StoreLocation.isAvailable(base.appendingPathComponent("noch/nicht/da")))
        XCTAssertFalse(StoreLocation.isAvailable(URL(fileURLWithPath: "/Volumes/gibt-es-nicht-\(UUID().uuidString)/AVP Play Downloads")))
        XCTAssertTrue(StoreLocation.sameVolume(base, base.appendingPathComponent("x/y")))

        // Gewählt und erreichbar – bis derselbe Pfad auf ein anderes Laufwerk führt: Dann ist die Platte fort, auch
        // wenn es den Ordner (leer, auf dem Startlaufwerk) noch gibt.
        let chosen = base.appendingPathComponent("extern/AVP Play Downloads")
        try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
        try StoreLocation.set(chosen, base: base)
        XCTAssertTrue(StoreLocation.isAvailable(chosen, base: base))
        let file = base.appendingPathComponent("settings.json")
        var saved = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertNotNil(saved["volume"])
        saved["volume"] = "00000000-0000-0000-0000-000000000000"
        try JSONSerialization.data(withJSONObject: saved).write(to: file)
        XCTAssertFalse(StoreLocation.isAvailable(chosen, base: base))
        // Für andere Ordner gilt der Vermerk nicht.
        XCTAssertTrue(StoreLocation.isAvailable(base.appendingPathComponent("anderswo"), base: base))
    }

    func testMovingKeepsEverythingAndRemovesNothingBeforeItHasArrived() throws {
        let dir = try scratch()
        let fm = FileManager.default
        let old = dir.appendingPathComponent("alt"), new = dir.appendingPathComponent("neu")
        try fm.createDirectory(at: old.appendingPathComponent("moss-1/game/bin"), withIntermediateDirectories: true)
        try Data("apk".utf8).write(to: old.appendingPathComponent("moss-1/moss.apk"))
        try Data("programm".utf8).write(to: old.appendingPathComponent("moss-1/game/bin/app"))
        try fm.createSymbolicLink(atPath: old.appendingPathComponent("moss-1/game/verweis").path, withDestinationPath: "bin/app")
        try fm.createDirectory(at: old.appendingPathComponent("doom-2"), withIntermediateDirectories: true)
        try Data("pak".utf8).write(to: old.appendingPathComponent("doom-2/pak000.pk4"))
        try Data("{}".utf8).write(to: old.appendingPathComponent("ownership.json"))
        // Am neuen Ort liegt schon etwas unter einem der Namen: das bleibt, und das alte auch.
        try fm.createDirectory(at: new.appendingPathComponent("doom-2"), withIntermediateDirectories: true)
        try Data("anderes".utf8).write(to: new.appendingPathComponent("doom-2/pak000.pk4"))

        XCTAssertEqual(StoreMove.measure(old.appendingPathComponent("moss-1")).files, 2)
        XCTAssertThrowsError(try StoreMove.run(from: old, to: old)) { XCTAssertEqual($0 as? StoreMoveError, .sameFolder) }

        let seen = Collected()
        let result = try StoreMove.run(from: old, to: new, copying: true, progress: { seen.add($0) })
        XCTAssertEqual(result.moved, ["moss-1", "ownership.json"])
        XCTAssertEqual(result.skipped, ["doom-2"])
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("moss-1/game/bin/app"), encoding: .utf8), "programm")
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: new.appendingPathComponent("moss-1/game/verweis").path), "bin/app")
        XCTAssertFalse(fm.fileExists(atPath: old.appendingPathComponent("moss-1").path))
        XCTAssertEqual(try String(contentsOf: old.appendingPathComponent("doom-2/pak000.pk4"), encoding: .utf8), "pak")
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("doom-2/pak000.pk4"), encoding: .utf8), "anderes")
        XCTAssertEqual(seen.values.last?.done, seen.values.last?.total)
        XCTAssertFalse(try fm.contentsOfDirectory(atPath: new.path).contains { $0.hasPrefix(".moving-") })

        // Angehalten: nichts ist verloren, nichts Halbes bleibt am neuen Ort.
        try fm.createDirectory(at: old.appendingPathComponent("alyx-3"), withIntermediateDirectories: true)
        try Data("spiel".utf8).write(to: old.appendingPathComponent("alyx-3/hlvr"))
        XCTAssertThrowsError(try StoreMove.run(from: old, to: new, copying: true, shouldStop: { true })) { XCTAssertEqual($0 as? StoreMoveError, .stopped) }
        XCTAssertTrue(fm.fileExists(atPath: old.appendingPathComponent("alyx-3/hlvr").path))
        XCTAssertFalse(fm.fileExists(atPath: new.appendingPathComponent("alyx-3").path))
        // Auf demselben Laufwerk wird nur umbenannt.
        XCTAssertEqual(try StoreMove.run(from: old, to: new).moved, ["alyx-3"])
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("alyx-3/hlvr"), encoding: .utf8), "spiel")
    }

    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var values: [StoreMove.Progress] = []
        func add(_ p: StoreMove.Progress) { lock.lock(); values.append(p); lock.unlock() }
    }
}

final class SteamClientIconTests: XCTestCase {
    private func recipe(icon: Recipe.IconSource) throws -> Recipe {
        var r = try XCTUnwrap(RecipeStore(directory: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("recipes")).load(id: "jkxr-outcast"))
        r.icon = icon
        return r
    }

    func testHashIsCheckedBeforeItBecomesAnAddress() throws {
        XCTAssertNoThrow(try recipe(icon: .init(steamAppId: "6030", steamClientIcon: String(repeating: "a1", count: 20))).validate())
        XCTAssertThrowsError(try recipe(icon: .init(steamAppId: "6030", steamClientIcon: "../../x")).validate())
        XCTAssertThrowsError(try recipe(icon: .init(steamAppId: "6030", steamClientIcon: String(repeating: "A1", count: 20))).validate())
        XCTAssertThrowsError(try recipe(icon: .init(steamClientIcon: String(repeating: "a1", count: 20))).validate())
    }

    func testLargestPictureOfAnIconFile() throws {
        // two pictures in one file, as a Windows icon has them: the larger one is taken
        func png(_ side: Int) -> CGImage {
            let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.9, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
            return ctx.makeImage()!
        }
        let out = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(out, "com.microsoft.ico" as CFString, 2, nil))
        CGImageDestinationAddImage(dest, png(32), nil)
        CGImageDestinationAddImage(dest, png(256), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let picked = try XCTUnwrap(SteamArt.largestPicture(out as Data))
        XCTAssertEqual(AppIcon.image(picked)?.width, 256)
        XCTAssertNil(SteamArt.largestPicture(Data("not a picture".utf8)))
    }
}
