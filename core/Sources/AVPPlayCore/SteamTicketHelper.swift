import Foundation

/// Der Steam-Ticket-Helfer der Toolchain (`tools/steam_ticket_relay.sh`): Er holt beim Steam-Programm dieses Macs
/// Tickets und legt sie zum Spiel auf die Vision Pro. Damit kann das Spiel dort selbst Räume eröffnen.
///
/// Das Ticket ist ein Zugang. Es läuft nie durch dieses Programm: Der Helfer reicht es weiter und meldet nur, wie
/// weit er ist. Endet er, nimmt er es wieder von der Vision Pro und erklärt es bei Steam für ungültig.
public enum SteamTicketHelper {
    /// Escape Simulator. Der Leser in der Toolchain nimmt nur Tickets dieses Spiels.
    public static let appId = "1435790"

    public static func applies(to recipe: Recipe) -> Bool {
        recipe.source == .steam && recipe.toolchain.target == "x\(appId)"
    }

    public static func script(in toolchain: URL) -> URL? {
        let url = toolchain.appendingPathComponent("tools/steam_ticket_relay.sh")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static let libraryInGame = "steamapps/common/Escape Simulator/EscapeSimulator.app/Contents/PlugIns/steam_api.bundle/Contents/MacOS/libsteam_api.dylib"

    /// Valves Bibliothek aus der Mac-Fassung des Spiels, in Steams eigenem Ordner oder in einer weiteren Bibliothek
    /// (auch auf einem anderen Laufwerk).
    public static func steamLibrary(steam: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Steam", isDirectory: true)) -> URL? {
        let list = (try? String(contentsOf: steam.appendingPathComponent("steamapps/libraryfolders.vdf"), encoding: .utf8)) ?? ""
        let folders = [steam] + libraryFolders(list).map { URL(fileURLWithPath: $0, isDirectory: true) }
        return folders.map { $0.appendingPathComponent(libraryInGame) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Die `"path"`-Einträge aus Steams `libraryfolders.vdf`.
    static func libraryFolders(_ vdf: String) -> [String] {
        vdf.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false)
            guard parts.count >= 5, parts[1] == "path" else { return nil }
            return parts[3...].dropLast().joined(separator: "\"").replacingOccurrences(of: "\\\\", with: "\\")
        }
    }

    /// Der Aufruf. Die Hülle sorgt für zweierlei: Ist AVP Play weg, auch nach einem Absturz, endet der Helfer von
    /// selbst; und ohne Leser bricht ihn keine Meldung ab, bevor er das Ticket zurückgenommen hat.
    /// Nach `exec` hat er die Prozessnummer der Hülle: SIGTERM erreicht ihn direkt.
    public static func arguments(script: URL, device: String, bundle: String, owner: Int32 = getpid()) -> [String] {
        let shell = """
        trap '' PIPE
        owner=$1; me=$$; shift
        ( while kill -0 $me 2>/dev/null; do kill -0 $owner 2>/dev/null || { kill -TERM $me; exit; }; sleep 2; done ) </dev/null >/dev/null 2>&1 &
        exec /bin/bash "$@"
        """
        return ["/bin/bash", "-c", shell, "steam-ticket", "\(owner)", script.path, device, bundle]
    }

    public enum State: Sendable, Equatable {
        case starting, ready, stopping
        /// Der Helfer versucht es von selbst weiter.
        case retrying(String)
        /// Der Helfer ist zu Ende.
        case failed(String)

        public var running: Bool { if case .failed = self { return false }; return true }
    }

    /// Was eine Zeile des Helfers bedeutet; `nil` für Zeilen, die am Stand nichts ändern.
    public static func state(from line: String) -> State? {
        if line.hasPrefix("Ticket is on the headset.") { return .ready }
        if line.hasPrefix("Could not copy the ticket") {
            return .retrying(L("The sign-in could not be copied to the Vision Pro. Is it on, unlocked and near this Mac? Trying again …",
                               "Die Anmeldung ließ sich nicht auf die Vision Pro kopieren. Ist sie an, entsperrt und in der Nähe dieses Macs? Neuer Versuch …"))
        }
        if line.hasPrefix("Steam gave no ticket") {
            return .retrying(L("Steam did not hand out a sign-in. Trying again …", "Steam gab keine Anmeldung heraus. Neuer Versuch …"))
        }
        if line.hasPrefix("Steam did not answer") {
            return .failed(L("Steam did not answer. Open Steam on this Mac, sign in with the account that owns the game, and start again. If Steam is already open, quit and reopen it: installing a Steam game with AVP Play signs it out.",
                             "Steam hat nicht geantwortet. Öffne Steam auf diesem Mac, melde dich mit dem Konto an, dem das Spiel gehört, und starte noch einmal. Ist Steam schon offen, beende es und öffne es neu: Wenn AVP Play ein Steam-Spiel installiert, wird es dort abgemeldet."))
        }
        if line.hasPrefix("Steam is not signed in") {
            return .failed(L("Steam is not signed in or is offline. Quit Steam on this Mac, reopen it, sign in and start again.",
                             "Steam ist nicht angemeldet oder offline. Beende Steam auf diesem Mac, öffne es neu, melde dich an und starte noch einmal."))
        }
        return nil
    }

    public static func endedUnexpectedly(_ lastLine: String?) -> String {
        let detail = lastLine.map { " (\(Redaction.redact($0)))" } ?? ""
        return L("The Steam sign-in helper stopped\(detail).", "Der Helfer für die Steam-Anmeldung wurde beendet\(detail).")
    }
}

/// Ein laufender Helfer. Meldungen kommen auf einer Hintergrund-Queue.
public final class SteamTicketProcess: @unchecked Sendable {
    private let process = Process()

    public init() {}

    /// Startet den Aufruf und liest bis zum Ende mit; `ended` kommt genau einmal, nach der letzten Zeile.
    public func start(_ arguments: [String], environment: [String: String] = [:],
                      line: @escaping @Sendable (String) -> Void, ended: @escaping @Sendable () -> Void) throws {
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: arguments[0])
        process.arguments = Array(arguments.dropFirst())
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let process = process
        DispatchQueue.global(qos: .utility).async {
            var rest = Data()
            while case let data = pipe.fileHandleForReading.availableData, !data.isEmpty {
                rest.append(data)
                while let end = rest.firstIndex(of: 10) {
                    line(String(decoding: rest[rest.startIndex..<end], as: UTF8.self))
                    rest = Data(rest[rest.index(after: end)...])
                }
            }
            if !rest.isEmpty { line(String(decoding: rest, as: UTF8.self)) }
            process.waitUntilExit()
            ended()
        }
    }

    /// Bittet den Helfer aufzuhören. Er nimmt erst das Ticket zurück; das kann eine halbe Minute dauern.
    public func stop() { if process.isRunning { kill(process.processIdentifier, SIGTERM) } }
}
