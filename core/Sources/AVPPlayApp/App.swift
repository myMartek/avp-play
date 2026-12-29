import AppKit
import AVPPlayCore
import SwiftUI

/// Der Einstieg: mit `--renew` ist dieses Programm der Hintergrunddienst (ohne Fenster, prüft die Signaturen und
/// endet), sonst die App.
@main
enum Launcher {
    static func main() {
        if CommandLine.arguments.contains("--renew") { RenewalAgent.run() }
        MainActor.assumeIsolated { BuildSnapshot.runIfRequested() }
        AVPPlayApp.main()
    }
}

struct AVPPlayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppDelegate.model
    @StateObject private var remote = AppDelegate.remote
    @StateObject private var assistant = AppDelegate.assistant
    @AppStorage(MenuBarPreferences.showKey) private var menuBarShow = true
    @AppStorage(MenuBarPreferences.keepRunningKey) private var menuBarKeepRunning = false

    var body: some Scene {
        Window("AVP Play", id: "main") {
            RootView()
                .environmentObject(model)
                .environmentObject(remote)
                .environmentObject(assistant)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1120, height: 760)
        .environment(\.locale, L10n.locale)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L("Export Game List …", "Spieleliste exportieren …")) { model.exportGameList() }.keyboardShortcut("e")
                Button(L("Fetch Saved Games from the Vision Pro", "Spielstände von der Vision Pro holen")) { model.fetchAllSaves() }
            }
            CommandGroup(replacing: .appInfo) {
                Button(L("About AVP Play", "Über AVP Play")) { AboutPanel.show() }
                Button(L("Check for Updates …", "Nach Updates suchen …")) {
                    Task {
                        await model.checkForUpdate(manual: true)
                        switch model.updateState {
                        case .upToDate: model.notice = L("AVP Play \(model.appVersion) is the latest version.", "AVP Play \(model.appVersion) ist die neueste Fassung.")
                        case .failed(let why): model.notice = why
                        default: break
                        }
                    }
                }
            }
            // Die Einstellungen sind eine Seite des Hauptfensters; ⌘, führt dorthin.
            CommandGroup(replacing: .appSettings) {
                Button(L("Settings …", "Einstellungen …")) { model.section = .settings }.keyboardShortcut(",")
            }
            CommandGroup(after: .toolbar) {
                Button(L("Check Again", "Neu prüfen")) { model.refresh() }.keyboardShortcut("r")
            }
            // Bleibt AVP Play in der Menüleiste, legt ⌘Q es dorthin zurück wie das Schließen des Fensters; ganz
            // beendet wird es dann über „Beenden“ in der Menüleiste.
            CommandGroup(replacing: .appTermination) {
                if menuBarShow && menuBarKeepRunning {
                    Button(L("Close to Menu Bar", "In die Menüleiste legen")) {
                        for window in NSApp.windows where AppDelegate.isMain(window) { window.close() }
                    }
                    .keyboardShortcut("q")
                } else {
                    Button(L("Quit AVP Play", "AVP Play beenden")) { NSApp.terminate(nil) }.keyboardShortcut("q")
                }
            }
            CommandGroup(replacing: .help) {
                Button(L("AVP Play on GitHub", "AVP Play auf GitHub")) {
                    NSWorkspace.shared.open(URL(string: "https://github.com/myMartek/avp-play#readme")!)
                }
                Button(L("Report a Problem …", "Ein Problem melden …")) {
                    model.reportJob = nil
                    model.showReport = true
                }
            }
        }

        MenuBarExtra(isInserted: $menuBarShow) {
            MenuBarPanel().environmentObject(model).environmentObject(remote).environment(\.locale, L10n.locale)
        } label: {
            MenuBarLabel().environmentObject(model).environmentObject(remote)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static let model = AppModel()
    @MainActor static let remote = RemoteServer()
    @MainActor static let assistant = SetupAssistant()

    /// Ob macOS das Programm bei der Anmeldung geöffnet hat (Anmeldeobjekt, auch über `SMAppService`).
    @MainActor static var launchedAtLogin = false

    /// Die Kennung „als Anmeldeobjekt geöffnet“ im Öffnen-Ereignis, solange es noch das aktuelle ist.
    private var loginMarker = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        loginMarker = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// Über `SMAppService` gestartet fehlt die Kennung (Neustart am 27.10.: Start 7 s nach dem Finder, Fenster
    /// trotzdem offen). Dann gilt als Anmeldestart: Anmeldeobjekt an und kurz nach dem Dock gestartet, das mit jeder
    /// Anmeldung neu startet. Was entschieden wurde, steht in ~/Library/Logs/AVP Play/start.txt.
    @MainActor
    private func detectLoginStart() -> Bool {
        // Die Startzeit vom System: `NSRunningApplication.launchDate` ist beim Dock leer (launchd startet es).
        func started(_ pid: pid_t) -> Double? {
            var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.size
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
            guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
            let t = info.kp_proc.p_starttime
            return Double(t.tv_sec) + Double(t.tv_usec) / 1e6
        }
        let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
            .flatMap { started($0.processIdentifier) }
        let me = started(getpid())
        let gap = dock.flatMap { d in me.map { $0 - d } }
        let login = loginMarker || (LoginItem.isOn && (gap ?? .infinity) < 90)
        let line = "\(Date()) Kennung \(loginMarker), Anmeldeobjekt \(LoginItem.isOn), "
            + "nach dem Dock \(gap.map { String(format: "%.1f s", $0) } ?? "?"), Anmeldestart \(login)\n"
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/AVP Play")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("start.txt")
        if let h = try? FileHandle(forWritingTo: file) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? Data(line.utf8).write(to: file) }
        return login
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Auch ohne Programmpaket (beim Entwickeln mit `swift run`) als normales Programm mit Fenster auftreten.
        NSApp.setActivationPolicy(.regular)
        // Beim Fotografieren der Ansichten nicht nach vorn drängen: wer gerade am Rechner arbeitet, soll weder
        // ein Fenster vor die Nase bekommen noch versehentlich hineinklicken.
        if Snapshot.directory == nil { NSApp.activate(ignoringOtherApps: true) }
        MainActor.assumeIsolated {
            AppDelegate.launchedAtLogin = detectLoginStart()
            AppDelegate.remote.attach(AppDelegate.model)
            // Bei der Anmeldung gestartet und „In der Menüleiste weiterlaufen“ an: nur das Symbol, kein Fenster.
            // Der Start läuft trotzdem, damit AVP Play Remote die Spiele sieht und Aufträge laufen können.
            if AppDelegate.launchedAtLogin, MenuBarPreferences.load().staysInMenuBar, Snapshot.directory == nil {
                NSApp.setActivationPolicy(.accessory)
                Task { @MainActor in
                    // Das Fenster legt SwiftUI erst nach diesem Aufruf an, wann genau, ist nicht zugesagt: bis zu
                    // 3 s lang jedes Hauptfenster schließen, das auftaucht.
                    Task { @MainActor in
                        for _ in 0..<30 {
                            for window in NSApp.windows where AppDelegate.isMain(window) && window.isVisible { window.close() }
                            try? await Task.sleep(for: .milliseconds(100))
                        }
                    }
                    await AppDelegate.model.startUp()
                }
            }
        }
        // Bleibt das Programm nach dem Schließen des Fensters in der Menüleiste, verschwindet es aus dem Dock und
        // kehrt dorthin zurück, sobald das Fenster wieder da ist.
        let center = NotificationCenter.default
        center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            guard AppDelegate.isMain(note.object), MenuBarPreferences.load().staysInMenuBar else { return }
            NSApp.setActivationPolicy(.accessory)
        }
        center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            guard AppDelegate.isMain(note.object), NSApp.activationPolicy() != .regular else { return }
            NSApp.setActivationPolicy(.regular)
        }
    }

    /// Das Hauptfenster; SwiftUI gibt ihm die Kennung der Szene („main“), wie `Snapshot.capture` sie sucht.
    static func isMain(_ object: Any?) -> Bool {
        (object as? NSWindow)?.identifier?.rawValue.contains("main") == true
    }

    /// Öffnet das Hauptfenster; gesetzt vom Symbol in der Menüleiste, das SwiftUIs `openWindow` kennt.
    @MainActor static var openMain: (() -> Void)?

    /// Klick aufs Programmsymbol (Dock, Finder), während AVP Play in der Menüleiste weiterläuft: Das Fenster der
    /// Szene „main“ ist dann geschlossen, und von selbst öffnet SwiftUI es nicht wieder – der Punkt unter dem
    /// Symbol erschien, ein Fenster nicht (1.5.7).
    @MainActor
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !NSApp.windows.contains(where: { AppDelegate.isMain($0) && $0.isVisible }) else { return true }
        NSApp.setActivationPolicy(.regular)
        AppDelegate.openMain?()
        NSApp.activate(ignoringOtherApps: true)
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        MenuBarPreferences.load().terminatesWithLastWindow
    }

    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppDelegate.model.runningJob != nil, Snapshot.directory == nil else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = L("A job is still running.", "Es läuft noch ein Auftrag.")
        alert.informativeText = L("If you quit now, it will be interrupted. You can resume it under “Jobs” the next time you open the app; files already downloaded are kept.", "Wenn du jetzt beendest, wird er unterbrochen. Beim nächsten Start lässt er sich unter „Aufträge“ fortsetzen; schon geladene Dateien bleiben erhalten.")
        alert.addButton(withTitle: L("Keep Running", "Weiterlaufen lassen"))
        alert.addButton(withTitle: L("Quit", "Beenden"))
        // Aus der Menüleiste beendet, läge die Rückfrage sonst hinter den Fenstern anderer Programme.
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    /// Ein laufender Auftrag wird beim Beenden unterbrochen; seine Verlaufsdatei wird vorher ordentlich geschlossen.
    @MainActor
    func applicationWillTerminate(_ notification: Notification) {
        AppDelegate.model.closeAllLogs()
        // Er räumt danach noch allein auf: nimmt das Ticket von der Vision Pro und meldet es bei Steam ab.
        AppDelegate.model.steamTicketProcess?.stop()
    }
}

/// Das Fenster „Über AVP Play“: Version, wem was gehört, und dass das Projekt zu niemandem gehört.
enum AboutPanel {
    static func show() {
        let text = L("Installs VR games you already own on your Apple Vision Pro.\n\nAVP Play is an independent open-source project (MIT licence). It is not affiliated with, endorsed by or supported by Apple, Meta or any game publisher. Games are translated with a fork of Klepton by Max Thomas (MIT); the toolchain also contains ANGLE (BSD) and MoltenVK (Apache 2.0).\n\ngithub.com/myMartek/avp-play",
                     "Installiert VR-Spiele, die dir schon gehören, auf deiner Apple Vision Pro.\n\nAVP Play ist ein unabhängiges Open-Source-Projekt (MIT-Lizenz). Es ist nicht mit Apple, Meta oder einem Spielehersteller verbunden und wird von ihnen weder unterstützt noch empfohlen. Übersetzt werden die Spiele mit einem Fork von Klepton von Max Thomas (MIT); die Toolchain enthält außerdem ANGLE (BSD) und MoltenVK (Apache 2.0).\n\ngithub.com/myMartek/avp-play")
        let credits = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
        ])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .applicationName: "AVP Play"])
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var remote: RemoteServer
    @EnvironmentObject var assistant: SetupAssistant

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { model.section }, set: { model.section = $0 ?? .games })) {
                ForEach(AppSection.allCases) { section in
                    Label(section.title, systemImage: section.symbol)
                        .badge(badge(for: section))
                        .tag(section)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 240)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    if let release = model.update { UpdateCard(release: release) }
                    if model.usesFreeTeam { FreeAccountChip() }
                    DeviceChip()
                }
                .padding(12)
            }
        } detail: {
            Group {
                switch model.section {
                case .games: GamesView()
                case .filters: FiltersView()
                case .jobs: JobsView()
                case .data: DataView()
                case .setup: SetupView()
                case .remote: RemoteControlView()
                case .settings: SettingsView()
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let notice = model.notice { NoticeBar(text: notice) }
            }
        }
        // Die Texte werden beim Zeichnen gewählt; mit der Sprache als Kennung entsteht die Ansicht neu.
        .id(model.language)
        .sheet(isPresented: $model.showReport) { ReportSheet(job: model.reportJob).environmentObject(model) }
        .sheet(isPresented: Binding(get: { assistant.isPresented }, set: { if !$0 { assistant.close() } })) {
            SetupAssistantView().environmentObject(model).environmentObject(assistant)
        }
        .task {
            // Aus der Menüleiste wieder geöffnet, entsteht diese Ansicht neu; der Start soll nur einmal laufen,
            // sonst würden Katalog, Suche und Filter neu geladen.
            guard !model.launched else { model.refresh(); return }
            await model.startUp()
            await Snapshot.runIfRequested(model: model)
            #if DEBUG
            if let test = ProcessInfo.processInfo.environment["AVPPLAY_GUIDE_TEST"] {
                let parts = test.split(separator: ",").map(String.init)
                let jobs: [String: SetupGuide.Job] = ["signIn": .signIn, "refresh": .refresh, "pair": .pair, "appStore": .appStore, "setup": .setup, "keychain": .keychain]
                if let job = jobs[parts[0]] {
                    let a = AppDelegate.assistant
                    a.model = model
                    await a.check()
                    a.guide.testHold = true
                    a.guide.testLoadingTeam = parts.contains("team")
                    a.guide.start(job)
                }
            }
            #endif
        }
    }

    /// Wie viele Punkte der Einrichtung noch offen sind bzw. wie viele Aufträge noch anstehen.
    private func badge(for section: AppSection) -> Int {
        switch section {
        case .games, .filters, .data, .settings: return 0
        // Wie viele Vision Pros gerade verbunden sind.
        case .remote: return remote.connected.count
        // Der laufende und die wartenden: es läuft immer nur einer, also sagt die Zahl, wie viele noch kommen.
        // Abgeschlossene, angehaltene, abgebrochene und unterbrochene zählen nicht mit.
        case .jobs: return model.jobs.filter { [.running, .queued].contains(model.phase(of: $0)) }.count
        case .setup:
            // Die Konten zählen nicht: Meta braucht es nur für Spiele aus dem Meta-Store, Steam nur für zwei Spiele.
            return [model.xcodeProblem != nil, model.device == nil, !model.teamValid, model.toolchainText == nil].filter { $0 }.count
        }
    }
}

struct DeviceChip: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "visionpro")
                    .foregroundStyle(model.device == nil ? Color.secondary : Color.green)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.device?.name ?? L("No Vision Pro", "Keine Vision Pro")).font(.callout.weight(.medium)).lineLimit(1)
                    Text(model.device == nil ? L("not reachable", "nicht erreichbar")
                         : model.device?.transport.map { L("connected over \($0.text)", "verbunden über \($0.text)") } ?? L("connected", "verbunden"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            // Gleich unter dem, was er neu prüft, und mit Wort: als Pfeil oben in der Werkzeugleiste war er
            // nicht als Knopf zu erkennen.
            Button { model.refresh() } label: {
                HStack(spacing: 6) {
                    if model.refreshing { ProgressView().controlSize(.mini) }
                    else { Image(systemName: "arrow.clockwise") }
                    Text(model.refreshing ? L("Checking …", "Wird geprüft …") : L("Check Again", "Neu prüfen"))
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.small)
            .disabled(model.refreshing)
            .help(L("Check the device, the library and the setup again (⌘R)", "Gerät, Bestand und Einrichtung neu prüfen (⌘R)"))
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct NoticeBar: View {
    @EnvironmentObject var model: AppModel
    let text: String

    var body: some View {
        // Keine feste Höhe nach dem Text: Die Leiste hängt am Fensterrand, und dort fragt SwiftUI auch nach der
        // Größe bei kleinster Breite. Ein langer Text meldet dann eine Höhe von vielen Bildschirmen und schiebt
        // den ganzen Fensterinhalt aus dem Bild. Stattdessen höchstens vier Zeilen; der volle Text ist markierbar.
        HStack(alignment: .top) {
            Text(text)
                .lineLimit(4)
                .truncationMode(.tail)
                .textSelection(.enabled)
                .help(text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("OK") { model.notice = nil }
        }
        .padding(12)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }
}

/// `--snapshot <Ordner>`: jede Ansicht einmal zeigen, als Bild ablegen und beenden. Damit lässt sich die
/// Oberfläche prüfen, ohne dass jemand klickt.
@MainActor
enum Snapshot {
    static var directory: URL? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1])
    }

    static func runIfRequested(model: AppModel) async {
        guard let dir = directory else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        hideWindows()
        await pause(1)
        // `--snapshot-size <Breite>x<Höhe>`: das Fenster für die Bilder auf eine feste Größe bringen (in Punkten).
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot-size"), i + 1 < CommandLine.arguments.count {
            let parts = CommandLine.arguments[i + 1].split(separator: "x").compactMap { Double($0) }
            var seen: [String] = []
            for window in NSApp.windows where window.contentView != nil && parts.count == 2 {
                seen.append("\(window.identifier?.rawValue ?? "-") \(Int(window.frame.width))x\(Int(window.frame.height)) sichtbar=\(window.isVisible) vollbild=\(window.styleMask.contains(.fullScreen))")
                guard window.isVisible, !window.styleMask.contains(.fullScreen) else { continue }
                if window.isZoomed { window.zoom(nil) }
                window.setFrame(NSRect(x: 60, y: 60, width: parts[0], height: parts[1]), display: true, animate: false)
            }
            try? seen.joined(separator: "\n").write(to: dir.appendingPathComponent("fenster.txt"), atomically: true, encoding: .utf8)
            await pause(0.8)
        }
        while model.refreshing || model.account == .checking { await pause(0.3) }
        await pause(1)
        // `--assistant`: der Einrichtungsassistent, jede Seite so, wie die Prüfungen sie gerade sehen, dazu die
        // schwebende Hilfe in einigen Zuständen; danach Ende.
        if CommandLine.arguments.contains("--assistant") {
            let assistant = AppDelegate.assistant
            assistant.model = model
            assistant.open(at: .welcome)
            await pause(4)
            for step in SetupAssistant.Step.allCases {
                assistant.go(step)
                await pause(1.2)
                let sheet = NSApp.windows.first { $0.sheetParent != nil && $0.isVisible } ?? NSApp.windows.first { $0.isSheet }
                capture("a\(step.rawValue)-assistent-\(step)", dir, window: sheet)
            }
            try? "xcode=\(assistant.xcode) version=\(assistant.xcodeVersion ?? "-") konto=\(assistant.appleAccount) teams=\(assistant.teams.count) headsets=\(assistant.headsets.map { "\($0.paired)/\($0.reachable)/\($0.developerMode)" })\n"
                .write(to: dir.appendingPathComponent("assistent.txt"), atomically: true, encoding: .utf8)
            assistant.close()
            #if DEBUG
            let bubbles: [(SetupGuide.Job, SetupGuide.Stage, String)] = [
                (.signIn, .open, "anmelden-tasten"), (.signIn, .click, "anmelden-knopf"), (.signIn, .finish, "anmelden-blatt"),
                (.refresh, .team, "team"), (.pair, .finish, "koppeln"), (.appStore, .click, "appstore"),
                (.setup, .confirm, "passwort"), (.keychain, .click, "schluesselbund"),
            ]
            for (job, stage, name) in bubbles {
                if let panel = assistant.guide.showForSnapshot(job, stage: stage) {
                    await pause(0.8)
                    capture("b-hilfe-\(name)", dir, window: panel)
                }
                assistant.guide.hideSnapshot()
            }
            #endif
            NSApp.terminate(nil)
            return
        }
        // die Besitzabfragen laufen mit Abstand; höchstens eine Minute darauf warten
        var waited = 0.0
        while model.checkingOwnership, waited < 60 { await pause(0.5); waited += 0.5 }
        capture("1-spiele", dir)
        // `--demo-filter`: einen eigenen Filter mit den ersten Spielen anlegen (nur ohne eigene Filter, für die Bilder).
        if CommandLine.arguments.contains("--demo-filter"), model.customFilters.isEmpty {
            model.section = .games
            let ids = Set(model.shownGames.prefix(4).map(\.id))
            if let filter = model.createFilter(named: "32 Bit", games: ids) { model.setFilterMode(filter.id, .hide) }
            model.createFilter(named: L("For Guests", "Für Gäste"), games: Set(model.shownGames.dropFirst(2).prefix(3).map(\.id)))
            await pause(1.2)
            capture("1-spiele-eigener-filter", dir)
        }
        model.section = .filters
        await pause(1.2)
        capture("1-filter", dir)
        model.section = .games
        await pause(0.8)
        for id in ["doom3quest", "walkabout"] where model.games.contains(where: { $0.id == id }) {
            model.gamePath = [id]
            await pause(1.2)
            capture("2-spiel-\(id)", dir)
        }
        // `--open-game <Kennung>`: die Seite eines Spiels öffnen wie per Klick – bei einem ungetesteten Spiel löst
        // das das Nachschlagen aus – und zeigen, was danach dasteht.
        // `--search <Text>`: im Katalog suchen wie über das Suchfeld – damit ein Spiel in der Liste steht, das
        // nicht auf der ersten Seite ist.
        if let i = CommandLine.arguments.firstIndex(of: "--search"), i + 1 < CommandLine.arguments.count {
            model.searchText = CommandLine.arguments[i + 1]
            model.searchCatalog()
            await pause(3)
        }
        // `--released-toolchains`: die Liste älterer Toolchains von GitHub holen, wie es der Knopf auf der Seite
        // eines Spiels täte (dort ist die Wahl der Toolchain für die Bilder aufgeklappt).
        if CommandLine.arguments.contains("--released-toolchains") {
            model.loadReleasedToolchains()
            var waited = 0.0
            while model.releasedToolchainsLoading, waited < 30 { await pause(0.5); waited += 0.5 }
        }
        if let i = CommandLine.arguments.firstIndex(of: "--open-game"), i + 1 < CommandLine.arguments.count {
            let id = CommandLine.arguments[i + 1]
            var waited = 0.0
            while model.allGames.first(where: { $0.id == id })?.catalog == nil, waited < 15 { await pause(0.5); waited += 0.5 }
            capture("1-spiele-mit-katalog", dir)
            model.gamePath = [id]
            await pause(2)
            waited = 0
            while model.preparing.contains(id) || model.refreshing, waited < 90 { await pause(0.5); waited += 0.5 }
            #if DEBUG
            // `--prepare-note <Text>`: so tun, als sei das Nachschlagen oder Laden mit diesem Hinweis stehen geblieben –
            // für Bilder der Rückmeldung eines Spiels, das sich nicht installieren lässt.
            if let n = CommandLine.arguments.firstIndex(of: "--prepare-note"), n + 1 < CommandLine.arguments.count {
                model.prepareNote[id] = CommandLine.arguments[n + 1]
            }
            #endif
            await pause(1.5)
            capture("2-spiel-\(id)", dir)
            try? "Hinweis: \(model.prepareNote[id] ?? "-")\nDateien: \(model.allGames.first { $0.id == id }?.recipe.files.map { "\($0.role) \($0.name)" } ?? [])\n"
                .write(to: dir.appendingPathComponent("nachschlagen.txt"), atomically: true, encoding: .utf8)
        }
        model.gamePath = []
        // `--load-more <Anzahl>`: so viele weitere Seiten des Katalogs nachladen, wie es das Ende der Liste täte.
        if let i = CommandLine.arguments.firstIndex(of: "--load-more"), i + 1 < CommandLine.arguments.count, let pages = Int(CommandLine.arguments[i + 1]) {
            var lines = ["Start: \(model.catalog.count) von \(model.catalogTotal.map(String.init) ?? "?") geladen, weitere: \(model.canLoadMore)"]
            for page in 0..<pages where model.canLoadMore {
                model.loadMoreCatalog()
                await pause(0.2)
                while model.loadingMore { await pause(0.2) }
                lines.append("Seite \(page + 2): \(model.catalog.count) geladen, \(model.shownGames.count) gezeigt, weitere: \(model.canLoadMore)")
            }
            capture("1-spiele-nachgeladen", dir)
            try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("nachladen.txt"), atomically: true, encoding: .utf8)
        }
        // `--install <Kennung>`: den Auftrag wirklich über die Oberfläche auslösen und bis zum Ende zeigen.
        if let i = CommandLine.arguments.firstIndex(of: "--install"), i + 1 < CommandLine.arguments.count,
           let game = model.games.first(where: { $0.id == CommandLine.arguments[i + 1] }) {
            if let why = model.blocker(for: game) { model.notice = why } else { model.install(game) }
            await pause(8)
            capture("3-auftrag-laeuft", dir)
            while model.runningJob != nil { await pause(1) }
            await pause(1.5)
        }
        // `--download <Kennung>`: nur laden, über die Oberfläche ausgelöst – auch wo Xcode, Toolchain oder Gerät fehlen.
        if let i = CommandLine.arguments.firstIndex(of: "--download"), i + 1 < CommandLine.arguments.count,
           let game = model.games.first(where: { $0.id == CommandLine.arguments[i + 1] }) {
            let before = "Installieren: \(model.blocker(for: game) ?? "frei") | Laden: \(model.downloadBlocker(for: game) ?? "frei") | zu laden: \(game.status.bytesToDownload)"
            model.section = .games
            model.gamePath = [game.id]
            await pause(1.5)
            capture("2-spiel-\(game.id)-vor-dem-laden", dir)
            model.download(game)
            await pause(3)
            while model.runningJob != nil { await pause(1) }
            await pause(1.5)
            capture("3-auftrag-nur-laden", dir)
            let job = model.jobs.first { $0.recipe.id == game.id }
            let after = "Auftrag: \(job.map { "\($0.state) \($0.steps.map(\.rawValue))" } ?? "keiner") | Hinweis: \(model.notice ?? "-")"
            try? [before, after].joined(separator: "\n").write(to: dir.appendingPathComponent("laden.txt"), atomically: true, encoding: .utf8)
        }
        // `--sync <Kennung>`: die Zusatzinhalte eines installierten Spiels über die Oberfläche abgleichen.
        if let i = CommandLine.arguments.firstIndex(of: "--sync"), i + 1 < CommandLine.arguments.count,
           let game = model.games.first(where: { $0.id == CommandLine.arguments[i + 1] }) {
            model.gamePath = [game.id]
            await pause(1.5)
            capture("2-spiel-\(game.id)-abgleich", dir)
            model.gamePath = []
            if let why = model.syncBlocker(for: game) { model.notice = why } else { model.syncAddons(game) }
            await pause(3)
            while model.runningJob != nil { await pause(1) }
            await pause(1.5)
            try? "Hinweis: \(model.notice ?? "-")\n".write(to: dir.appendingPathComponent("abgleich.txt"), atomically: true, encoding: .utf8)
        }
        model.section = .jobs
        await pause(1.2)
        capture("3-auftraege", dir)
        // `--fake-copy`: so tun, als kopiere der erste Auftrag gerade – nur für das Bild des Balkens.
        if CommandLine.arguments.contains("--fake-copy"), let job = model.jobs.first(where: { $0.current == .stage }) {
            model.selectedJob = job.id
            model.runningJob = job.id
            model.copyProgress[job.id] = InstallProgress(step: .stage, done: 12_400_000_000, total: 33_500_000_000)
            await pause(1.2)
            capture("3-auftrag-kopiert", dir)
            model.runningJob = nil
            model.copyProgress[job.id] = nil
        }
        // `--update-check`: nur nachsehen (mit `AVPPLAY_UPDATE_FEED` auch gegen eine erfundene Liste), nichts einspielen.
        if CommandLine.arguments.contains("--update-check") { await model.checkForUpdate(manual: true) }
        // Die Datenverwaltung, sobald gezählt ist. `--move-store <Ordner>`: den Bestand dorthin umziehen lassen,
        // ohne Rückfrage – gedacht für einen Lauf mit `AVPPLAY_HOME`, nie für die eigenen Daten.
        model.section = .data
        await pause(1)
        var counted = 0.0
        while model.storage == nil || model.storageScanning, counted < 120 { await pause(0.5); counted += 0.5 }
        await pause(0.8)
        capture("4-daten", dir)
        if let i = CommandLine.arguments.firstIndex(of: "--move-store"), i + 1 < CommandLine.arguments.count,
           ProcessInfo.processInfo.environment["AVPPLAY_HOME"] != nil {
            model.moveStore(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]), confirm: false)
            await pause(0.4)
            capture("4-daten-umzug", dir)
            var moving = 0.0
            while model.storeMove != nil || model.storageScanning, moving < 300 { await pause(0.3); moving += 0.3 }
            await pause(1.5)
            capture("4-daten-danach", dir)
            try? "Ort: \(model.paths.store.root.path)\nHinweis: \(model.storeMoveNote ?? "-")\nSpiele: \(model.storage?.games.map { "\($0.title) \($0.bytes)" } ?? [])\n"
                .write(to: dir.appendingPathComponent("umzug.txt"), atomically: true, encoding: .utf8)
        }
        model.section = .setup
        await pause(1.2)
        capture("4-einrichtung", dir)
        model.section = .remote
        await pause(1.2)
        capture("4-fernbedienung", dir)
        // `--update-now`: nachsehen und einspielen wie per Knopf, aber ohne Neustart; das Ergebnis als Datei.
        if CommandLine.arguments.contains("--update-now") {
            await model.checkForUpdate(manual: true)
            let found = model.update?.version ?? "keine"
            capture("4-einrichtung-update-gefunden", dir)
            await model.installUpdate(relaunch: false)
            try? "gefunden: \(found)\nkann sich ersetzen: \(model.canSelfUpdate)\nZustand danach: \(model.updateState)\n"
                .write(to: dir.appendingPathComponent("update.txt"), atomically: true, encoding: .utf8)
        }
        // `--fix-prompt <Kennung>`: den Auftrag für die KI zu einem Spiel als Datei ablegen.
        if let i = CommandLine.arguments.firstIndex(of: "--fix-prompt"), i + 1 < CommandLine.arguments.count,
           let game = model.allGames.first(where: { $0.id == CommandLine.arguments[i + 1] }) {
            try? model.fixPrompt(for: game, symptoms: [.crash, .controls], details: "It closes right after the logo.")
                .write(to: dir.appendingPathComponent("fix-auftrag.txt"), atomically: true, encoding: .utf8)
        }
        if CommandLine.arguments.contains("--report") {
            try? model.problemReport().write(to: dir.appendingPathComponent("bericht.txt"), atomically: true, encoding: .utf8)
            model.showReport = true
            await pause(1.5)
            capture("4-problem-melden", dir, window: NSApp.windows.first { $0.isSheet })
            model.showReport = false
            await pause(0.8)
        }
        // `--choose-tool <Datei>`: dieselbe Stelle, die „Choose File …“ aufruft.
        if let i = CommandLine.arguments.firstIndex(of: "--choose-tool"), i + 1 < CommandLine.arguments.count {
            model.adoptTool(from: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            await pause(2)
            capture("4-einrichtung-nach-dateiwahl", dir)
        }
        // `--notice <Text>`: einen Hinweis zeigen, wie ihn ein Fehler auslöst, und festhalten, was das Fenster tut.
        if let i = CommandLine.arguments.firstIndex(of: "--notice"), i + 1 < CommandLine.arguments.count {
            model.notice = CommandLine.arguments[i + 1]
            await pause(1.5)
            capture("4-einrichtung-mit-hinweis", dir)
            if let w = NSApp.windows.first(where: { $0.identifier?.rawValue.contains("main") == true }) {
                try? "\(Int(w.frame.width))x\(Int(w.frame.height)) min \(Int(w.contentMinSize.width))x\(Int(w.contentMinSize.height))\n"
                    .write(to: dir.appendingPathComponent("fenster.txt"), atomically: true, encoding: .utf8)
            }
            model.notice = nil
            await pause(0.5)
        }
        // `--select <Kennung>[,<Kennung>…]`: Spiele in der Übersicht anhaken und die Leiste dazu zeigen.
        if let i = CommandLine.arguments.firstIndex(of: "--select"), i + 1 < CommandLine.arguments.count {
            model.section = .games
            model.selection = Set(CommandLine.arguments[i + 1].split(separator: ",").map(String.init))
            await pause(1.2)
            capture("1-spiele-auswahl", dir)
            // Wie lange der Hauptfaden nach einem Haken beschäftigt ist: Die kurze Pause endet erst, wenn die
            // Oberfläche neu gezeichnet ist.
            var lines = ["Spiele gesamt: \(model.allGames.count), gezeigt: \(model.shownGames.count)"]
            if let first = model.shownGames.first {
                for round in 1...6 {
                    let start = CFAbsoluteTimeGetCurrent()
                    model.toggleSelection(first)
                    await pause(0.001)
                    lines.append(String(format: "Haken %d: %.0f ms", round, (CFAbsoluteTimeGetCurrent() - start) * 1000))
                    await pause(0.4)
                }
                let start = CFAbsoluteTimeGetCurrent()
                for _ in 0..<20 { _ = model.shownGames }
                lines.append(String(format: "Liste filtern und sortieren: %.1f ms je Durchgang", (CFAbsoluteTimeGetCurrent() - start) * 50))
            }
            try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("auswahl.txt"), atomically: true, encoding: .utf8)
            model.selection = []
        }
        model.section = .settings
        await pause(1.3)
        capture("5-einstellungen", dir)
        // Das Fenster der Menüleiste geht nur per Klick auf; für das Bild wird es unsichtbar abseits gezeichnet.
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.contentView = NSHostingView(rootView: MenuBarPanel().environmentObject(model).environmentObject(AppDelegate.remote)
            .background(Color(nsColor: .windowBackgroundColor)))
        panel.setContentSize(panel.contentView?.fittingSize ?? panel.frame.size)
        panel.alphaValue = 0
        panel.orderFront(nil)
        await pause(1)
        capture("5-menueleiste", dir, window: panel)
        // Ihr Abschnitt in den Einstellungen steht weit unten; für das Bild allein.
        panel.contentView = NSHostingView(rootView: Form { MenuBarSettings() }.formStyle(.grouped).frame(width: 640))
        panel.setContentSize(panel.contentView?.fittingSize ?? panel.frame.size)
        await pause(1)
        capture("5-menueleiste-einstellungen", dir, window: panel)
        panel.orderOut(nil)
        // `--switch-language`: die Sprache im laufenden Programm wechseln, beide Fenster zeigen, zurückstellen.
        if CommandLine.arguments.contains("--switch-language") {
            let before = model.languageChoice
            model.languageChoice = model.language == .de ? .en : .de
            await pause(1)
            while model.refreshing { await pause(0.3) }
            await pause(1)
            capture("6-gewechselt-einstellungen", dir)
            model.section = .setup
            await pause(0.8)
            capture("6-gewechselt-einrichtung", dir)
            model.languageChoice = before
            await pause(0.5)
        }
        NSApp.terminate(nil)
    }

    /// Macht alle Fenster unsichtbar und unklickbar; gezeichnet werden sie trotzdem.
    static func hideWindows() {
        for window in NSApp.windows {
            window.alphaValue = 0
            window.ignoresMouseEvents = true
        }
    }

    static func capture(_ name: String, _ dir: URL, window chosen: NSWindow? = nil) {
        hideWindows()
        guard let window = chosen ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && $0.identifier?.rawValue.contains("main") == true })
                ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
    }
}
