import XCTest
@testable import AVPPlayCore

final class GameLogsTests: XCTestCase {
    func testExecutableFromAppURL() {
        let app = InstalledApp(bundleIdentifier: "x.dev.klepton.target.alyx", name: "Half-Life Alyx", version: nil, bundleVersion: nil,
                               url: "file:///private/var/containers/Bundle/Application/ABC/KleptonAlyx.app/")
        XCTAssertEqual(GameLogs.executable(of: app), "KleptonAlyx")
        let none = InstalledApp(bundleIdentifier: "b", name: "b", version: nil, bundleVersion: nil, url: nil)
        XCTAssertNil(GameLogs.executable(of: none))
    }

    func testReportsOnlyThisAppNewestFirst() {
        func f(_ p: String, _ t: TimeInterval, dir: Bool = false) -> RemoteFile {
            RemoteFile(relativePath: p, size: 1, isDirectory: dir, modified: Date(timeIntervalSince1970: t))
        }
        let files = [f("KleptonAlyx-2026-12-11-222853.ips", 3), f("KleptonAlyx-2026-12-07-003501.ips", 1),
                     f("KleptonAlyxOther-2026-12-11.ips", 9), f("JetsamEvent-2026-12-11-014450.ips", 9),
                     f("Retired/KleptonAlyx-2026-12-01.ips", 9), f("KleptonAlyx-2026-12-10.txt", 9),
                     f("KleptonAlyx-2026-12-09-120000.ips", 2)]
        XCTAssertEqual(GameLogs.reports(files, executable: "KleptonAlyx").map(\.relativePath),
                       ["KleptonAlyx-2026-12-11-222853.ips", "KleptonAlyx-2026-12-09-120000.ips", "KleptonAlyx-2026-12-07-003501.ips"])
        let many = (0..<8).map { f("KleptonAlyx-\($0).ips", TimeInterval($0)) }
        XCTAssertEqual(GameLogs.reports(many, executable: "KleptonAlyx").count, GameLogs.reportLimit)
    }

    func testCleanTakesOutWhatPointsToAPerson() {
        let raw = """
        {"crashReporterKey" : "0a1b2c3d4e5f60718293a4b5c6d7e8f901234567", "bundleID":"janedoe.dev.klepton.target.alyx"}
        home /Users/janedoe/x steam 76561198000000001 mail jane.doe@example.com device 00001111-000222233334444A
        token FRLabcdefghijklmnopqrstuvwxyz0123 user janedoe
        [hb] 00:05:09  phase=linux process  foot=7239M avail=952M
        """
        let out = GameLogs.clean(raw, bundle: "janedoe.dev.klepton.target.alyx", user: "janedoe", home: "/Users/janedoe")
        for gone in ["janedoe", "0a1b2c3d", "76561198000000001", "example.com", "00001111-000222233334444A", "FRLabc"] {
            XCTAssertFalse(out.contains(gone), gone)
        }
        XCTAssertTrue(out.contains("[hb] 00:05:09  phase=linux process  foot=7239M avail=952M"))
    }
}
