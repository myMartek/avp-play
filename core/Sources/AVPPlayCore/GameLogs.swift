import Foundation

/// Die Protokolle eines Spiels von der Vision Pro, als eine Zip-Datei zum Mitschicken (2026-12-15, nach dem Bericht
/// eines Spielers, der nach Abstürzen von Half-Life: Alyx kein Protokoll fand). Darin: was Klepton im Datencontainer
/// des Spiels schreibt (`klepton-boot.log` vom letzten Start, `.prev.log` vom Start davor, `klepton-crash.log`) und
/// die Absturzberichte, die visionOS für genau dieses Spiel abgelegt hat. Berichte über den Speicher des ganzen
/// Geräts (JetsamEvent) bleiben draußen: sie nennen jede App, die gerade lief. Auf dem Gerät ändert sich nichts.
/// Die Datei landet oft in einem öffentlichen Issue: `clean` nimmt vorher heraus, was auf eine Person, ihr Konto oder
/// ihr Gerät zeigt.
public enum GameLogs {
    public static let containerFiles = ["Documents/klepton-boot.log", "Documents/klepton-boot.prev.log", "Documents/klepton-crash.log"]
    /// So viele der neuesten Absturzberichte des Spiels kommen mit.
    public static let reportLimit = 5

    public struct Result: Sendable {
        public let zip: URL
        public let files: [String]
    }

    public enum LogError: Error, CustomStringConvertible {
        case running(String), nothing(String)
        public var description: String {
            switch self {
            case .running(let game):
                return L("\(game) is running. Quit it on the Vision Pro first – while it runs, the headset does not hand out its files.",
                         "\(game) läuft gerade. Beende es zuerst auf der Vision Pro – solange es läuft, gibt das Headset seine Dateien nicht heraus.")
            case .nothing(let game):
                return L("\(game) has written no log on the Vision Pro yet. Start it once, then try again.",
                         "\(game) hat auf der Vision Pro noch kein Protokoll geschrieben. Starte es einmal und versuche es dann noch einmal.")
            }
        }
    }

    /// Der Name der Programmdatei, wie visionOS ihn den Absturzberichten voranstellt: das Programmpaket ohne `.app`.
    public static func executable(of app: InstalledApp) -> String? {
        guard let url = app.url?.trimmingCharacters(in: CharacterSet(charactersIn: "/")), !url.isEmpty else { return nil }
        let last = (url as NSString).lastPathComponent
        guard last.hasSuffix(".app") else { return nil }
        return String(last.dropLast(4))
    }

    /// Die neuesten Absturzberichte dieses Programms: `<Programm>-<Zeit>.ips`, nicht in einem Unterordner.
    public static func reports(_ files: [RemoteFile], executable: String) -> [RemoteFile] {
        files.filter { f in
            !f.isDirectory && !f.relativePath.contains("/") && f.relativePath.hasPrefix(executable + "-") && f.relativePath.hasSuffix(".ips")
        }
        .sorted { ($0.modified ?? .distantPast, $0.relativePath) > ($1.modified ?? .distantPast, $1.relativePath) }
        .prefix(reportLimit).map { $0 }
    }

    /// Nimmt Zugangsdaten, Namen, Konten und Gerätekennungen heraus. Die Kennung der installierten App gehört dazu: ihr
    /// Anfang ist der Benutzername auf dem Mac.
    public static func clean(_ text: String, bundle: String, user: String = NSUserName(), home: String = NSHomeDirectory()) -> String {
        var out = Redaction.anonymize(text.replacingOccurrences(of: bundle, with: "<app>"), user: user, home: home)
        for (pattern, with) in [(#"("crashReporterKey"\s*:\s*")[^"]*"#, "$1<hidden>"),
                                (#"\b7656119[0-9]{10}\b"#, "<steam-id>"),
                                (#"[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}"#, "<mail>")] {
            out = out.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        return out
    }

    /// Schreibt eine geholte Datei bereinigt zurück. Gelingt das nicht, kommt sie nicht mit.
    private static func clean(file: URL, bundle: String) -> Bool {
        guard let data = try? Data(contentsOf: file) else { return false }
        let text = clean(String(decoding: data, as: UTF8.self), bundle: bundle)
        do { try Data(text.utf8).write(to: file) } catch { try? FileManager.default.removeItem(at: file); return false }
        return true
    }

    /// Holt alles und legt die Zip-Datei in `folder` ab.
    public static func collect(recipe: Recipe, store: ContentStore, prefix: String?, preferredDevice: String?,
                               appVersion: String, toolchain: String?, into folder: URL, now: Date = Date()) throws -> Result {
        let control = DeviceControl()
        let device = try control.pick(udid: preferredDevice)
        let apps = try control.apps(device: device)
        guard let bundle = SaveSync.installedBundle(recipe: recipe, store: store, prefix: prefix, apps: apps),
              let app = apps.first(where: { $0.bundleIdentifier == bundle }) else { throw InstallError.appNotInstalled(recipe.title) }
        if DeviceControl.isRunning(app, executables: (try? control.runningExecutables(device: device)) ?? []) {
            throw LogError.running(recipe.title)
        }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("avpplay-logs-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: work) }
        let name = "AVP-Play-Logs-\(recipe.id)-\(SaveSync.stampName(now).replacingOccurrences(of: " ", with: "_"))"
        let dir = work.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var got: [String] = []
        for source in containerFiles {
            let local = dir.appendingPathComponent((source as NSString).lastPathComponent)
            if (try? control.copy(from: device, bundle: bundle, source: source, to: local)) != nil, clean(file: local, bundle: bundle) {
                got.append(local.lastPathComponent)
            }
        }
        guard !got.isEmpty else { throw LogError.nothing(recipe.title) }
        if let exe = executable(of: app) {
            for r in reports((try? control.crashReports(device: device)) ?? [], executable: exe) {
                let local = dir.appendingPathComponent("crash-reports", isDirectory: true).appendingPathComponent(r.relativePath)
                if (try? control.copyCrashReport(from: device, name: r.relativePath, to: local)) != nil, clean(file: local, bundle: bundle) {
                    got.append("crash-reports/" + r.relativePath)
                }
            }
        }
        // Was zu den Protokollen gehört, ohne Namen von Gerät oder Person.
        let info = """
        AVP Play \(appVersion)
        Game: \(recipe.title) (\(recipe.id))
        App: \(recipe.toolchain.target) \(app.version ?? "") (\(app.bundleVersion ?? ""))
        Toolchain: \(toolchain ?? "–")
        Fetched: \(ISO8601DateFormatter().string(from: now))
        Files: \(got.joined(separator: ", "))

        """
        try info.write(to: dir.appendingPathComponent("info.txt"), atomically: true, encoding: .utf8)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var zip = folder.appendingPathComponent(name + ".zip")
        var n = 2
        while fm.fileExists(atPath: zip.path) { zip = folder.appendingPathComponent("\(name)-\(n).zip"); n += 1 }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--norsrc", "--noextattr", "--keepParent", dir.path, zip.path]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw DeviceError.tool("ditto \(p.terminationStatus)") }
        return Result(zip: zip, files: got)
    }
}
