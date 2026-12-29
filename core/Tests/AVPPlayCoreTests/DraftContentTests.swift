import XCTest
@testable import AVPPlayCore

final class DraftContentTests: XCTestCase {
    private let build = CatalogBuild(buildId: "29499265069731222", version: "2.19", versionCode: 922, fileName: nil)

    private func draft(_ app: String, extra: [String]) throws -> Recipe {
        var files = [ListedFile(name: "game.apk", id: "29499265069731222", kind: "APK", sizeText: "1GB")]
        for (i, name) in extra.enumerated() { files.append(ListedFile(name: name, id: "\(1000 + i)", kind: "ASSET", sizeText: "100MB")) }
        return try DraftRecipe.make(appId: app, title: "Game", package: "com.example.game", build: build, files: files,
                                    target: "x\(app)", minCommit: "abc1234")
    }

    func testPuzzlingPlacesNeedsOnlyTheBaseGamesPuzzles() throws {
        let base = DraftRecipe.puzzlingPlacesBase
        XCTAssertEqual(base.count, 15)
        let recipe = try draft(DraftRecipe.puzzlingPlaces, extra: base.sorted() + ["Bought Pack_Motif.obb", "other.bin"])
        XCTAssertEqual(Set(recipe.files.filter(\.required).map(\.name)), base.union(["game.apk", "other.bin"]))
        XCTAssertFalse(FetchPlan.wantedFiles(recipe: recipe, selection: FetchSelection()).contains { $0.name == "Bought Pack_Motif.obb" })
        XCTAssertTrue(FetchPlan.wantedFiles(recipe: recipe, selection: FetchSelection(optionalNames: ["Bought Pack_Motif.obb"]))
            .contains { $0.name == "Bought Pack_Motif.obb" })
    }

    func testAListWithoutTheBasePuzzlesStaysAsItIs() throws {
        let recipe = try draft(DraftRecipe.puzzlingPlaces, extra: ["Renamed_Motif.obb", "Another_Motif.obb"])
        XCTAssertTrue(recipe.files.allSatisfy(\.required))
    }

    func testRCPilotTrainerGetsThePurchaseListAlsoInAnOlderDraft() throws {
        var recipe = try draft("8142055429181651", extra: [])
        XCTAssertEqual(recipe.addons?.kind, .purchaseList)
        XCTAssertEqual(recipe.addons?.dest, "android-files")
        recipe.addons = nil
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("avpplay-draft-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try JSONEncoder().encode(recipe).write(to: folder.appendingPathComponent("\(recipe.id).json"))
        XCTAssertEqual(try RecipeStore(directory: folder).loadAll().first?.addons?.kind, .purchaseList)
    }

    func testEveryOtherGameIsLeftAlone() throws {
        let recipe = try draft("1921533091289407", extra: ["Bought Pack_Motif.obb"])
        XCTAssertNil(recipe.addons)
        XCTAssertTrue(recipe.files.allSatisfy(\.required))
    }
}
