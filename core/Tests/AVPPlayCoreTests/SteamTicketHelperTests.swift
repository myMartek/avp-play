import XCTest
@testable import AVPPlayCore

final class SteamTicketHelperTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ticket \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func put(_ text: String, _ path: String) throws -> URL {
        let url = dir.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testFindsTheLibraryInAFurtherSteamFolder() throws {
        let steam = dir.appendingPathComponent("Steam"), other = dir.appendingPathComponent("Disk/SteamLibrary")
        XCTAssertNil(SteamTicketHelper.steamLibrary(steam: steam))
        _ = try put("\"libraryfolders\"\n{\n\t\"0\"\n\t{\n\t\t\"path\"\t\t\"\(steam.path)\"\n\t}\n\t\"1\"\n\t{\n\t\t\"path\"\t\t\"\(other.path)\"\n\t\t\"label\"\t\t\"\"\n\t}\n}\n",
                    "Steam/steamapps/libraryfolders.vdf")
        XCTAssertNil(SteamTicketHelper.steamLibrary(steam: steam))
        let library = try put("", "Disk/SteamLibrary/" + SteamTicketHelper.libraryInGame)
        XCTAssertEqual(SteamTicketHelper.steamLibrary(steam: steam)?.path, library.path)
        let own = try put("", "Steam/" + SteamTicketHelper.libraryInGame)
        XCTAssertEqual(SteamTicketHelper.steamLibrary(steam: steam)?.path, own.path)
    }

    func testLinesBecomeStates() {
        XCTAssertEqual(SteamTicketHelper.state(from: "Ticket is on the headset. Start the game now; keep this running while you play. Ctrl-C ends it."), .ready)
        XCTAssertNil(SteamTicketHelper.state(from: "Profile picture copied (184x184)."))
        XCTAssertNil(SteamTicketHelper.state(from: "Stopped; all tickets cancelled."))
        XCTAssertEqual(SteamTicketHelper.state(from: "Could not copy the ticket to the headset (…)")?.running, true)
        XCTAssertEqual(SteamTicketHelper.state(from: "Steam gave no ticket (result 2). Trying again.")?.running, true)
        XCTAssertEqual(SteamTicketHelper.state(from: "Steam did not answer: x")?.running, false)
        XCTAssertEqual(SteamTicketHelper.state(from: "Steam is not signed in (or offline).")?.running, false)
    }

    /// Ein Helfer wie der echte: räumt bei SIGTERM erst auf.
    private func fake() throws -> URL {
        try put("""
        echo "$1|$2|$STEAM_API_LIB"
        trap 'sleep 0.3; echo cleaning; echo done > "\(dir.path)/cleaned"; exit 0' TERM
        while :; do sleep 0.1; done
        """, "tools/steam_ticket_relay.sh")
    }

    func testStopLetsTheHelperCleanUp() throws {
        let script = try fake()
        XCTAssertEqual(SteamTicketHelper.script(in: dir)?.path, script.path)
        let lines = Lines(), started = expectation(description: "started"), ended = expectation(description: "ended")
        let helper = SteamTicketProcess()
        try helper.start(SteamTicketHelper.arguments(script: script, device: "device 1", bundle: "com.example.game"),
                         environment: ["STEAM_API_LIB": "/a b/lib"],
                         line: { if lines.add($0) == 1 { started.fulfill() } }, ended: { ended.fulfill() })
        wait(for: [started], timeout: 10)
        usleep(300_000)
        helper.stop()
        wait(for: [ended], timeout: 10)
        XCTAssertEqual(lines.all, ["device 1|com.example.game|/a b/lib", "cleaning"])
    }

    func testHelperEndsCleanlyWhenTheAppIsGone() throws {
        let owner = Process()
        owner.executableURL = URL(fileURLWithPath: "/bin/sleep")
        owner.arguments = ["60"]
        try owner.run()
        let ended = expectation(description: "ended")
        try SteamTicketProcess().start(SteamTicketHelper.arguments(script: try fake(), device: "d", bundle: "b", owner: owner.processIdentifier),
                                       line: { _ in }, ended: { ended.fulfill() })
        usleep(500_000)
        owner.terminate()
        owner.waitUntilExit()
        wait(for: [ended], timeout: 15)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("cleaned").path))
    }

    private final class Lines: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [String] = []
        func add(_ s: String) -> Int { lock.lock(); defer { lock.unlock() }; list.append(s); return list.count }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return list }
    }
}
