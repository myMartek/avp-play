import AppKit
import AVPPlayCore
import Combine
import Network
import SwiftUI
import UserNotifications

/// Ein Spiel in der Übersicht: sein Rezept, sein Stand und sein Titelbild.
struct Game: Identifiable {
    let recipe: Recipe
    var status: GameStatus
    var cover: NSImage?
    /// Was das Spiel auf diesem Mac belegt.
    var storeBytes: Int64 = 0
    /// Was der Online-Katalog über das Spiel sagt, soweit er es kennt.
    var catalog: CatalogGame?
    /// Was die Steam-Liste des Katalogs über die Steam-Fassung sagt – für ein Spiel, dessen Kaufquelle Steam ist.
    var steamCatalog: SteamCatalogGame?
    /// Kein mitgeliefertes Rezept, sondern ein Entwurf aus Katalog und Metas Werkzeug – oder erst ein Platzhalter.
    var draft = false
    /// Gesetzt, wenn statt einer geprüften Fassung eine ungetestete aus dem Store gewählt ist: der Name der Fassung,
    /// die ohne Wahl gilt.
    var testedVersion: String?
    /// Die Fassungen, zu denen das Projekt ein eigenes Rezept führt: zuerst die, die ohne Wahl gilt, dann weitere.
    /// Leer bei einem Spiel ohne mitgeliefertes Rezept.
    var verifiedVersions: [GameVersion] = []
    /// Die Kaufquellen, zwischen denen bei diesem Spiel gewählt werden kann – die des mitgelieferten Rezepts zuerst.
    /// Leer, wenn es nur eine gibt.
    var sources: [Recipe.Source] = []
    /// Die Versionscodes, unter denen dasselbe Spiel aus einer anderen Kaufquelle installiert wäre.
    var otherSourceBuilds: [Int] = []
    /// Unter welchen Schlüsseln (`OwnershipCache.key`) das Spiel bei seinen Kaufquellen geführt wird – bei Meta und,
    /// wo es ein Rezept dafür gibt, bei Steam. Leer bei einem Platzhalter aus dem Katalog: dann gilt sein Rezept.
    var ownershipKeys: [String] = []
    /// Ein Versuch, dessen APK sich als 2D-App herausgestellt hat (`FlatApp`), kein VR-Spiel.
    var flatApp = false
    var id: String { recipe.id }
    /// Sind die Dateien des Spiels bekannt? Bei einem Platzhalter noch nicht.
    var prepared: Bool { !draft || !recipe.files.isEmpty }
    /// Mixed-Reality-Modus, der hier funktioniert: sagt das Rezept oder der Katalog.
    var mixedReality: Bool { recipe.mixedReality == true || catalog?.mixedReality == true || steamCatalog?.mixedReality == true }
    /// Mit den Händen spielbar, ohne Controller: sagt der Katalogdienst, für den Meta- oder den Steam-Eintrag.
    var handTracking: Bool { catalog?.handTracking == true || steamCatalog?.handTracking == true }
    /// Wie weit dem Spiel zu trauen ist. Was der Katalog sagt, gilt – dort legt das Projekt fest oder zählen die
    /// Meldungen. Ohne Katalog (kein Netz, abgeschaltet, Sonderapp) gilt das mitgelieferte Rezept.
    var trust: Trust {
        // Geprüft ist eine Fassung, nicht ein Name: die neuere aus dem Store hat das Projekt nicht gesehen.
        if testedVersion != nil { return .untested }
        // Für die Steam-Fassung gilt, was die Steam-Liste des Katalogs sagt – ihr eigenes Urteil, nicht das des Meta-Stores.
        if recipe.source == .steam, let steam = steamCatalog?.status {
            switch steam {
            case "verified": return .verified
            case "community": return .community
            case "partial": return .partial
            case "incompatible": return .incompatible
            default: return .untested
            }
        }
        // Ebenso eine Kaufquelle: Was der Katalog sagt, gilt der Fassung aus dem Meta-Store. Die aus Steam ist ein
        // anderer Stand des Spiels und trägt ihr eigenes Urteil im Rezept.
        if recipe.source == .steam, !sources.isEmpty, recipe.status.playability != "verified" { return .untested }
        switch catalog?.status {
        case "verified": return .verified
        case "community": return .community
        case "partial": return .partial
        case "incompatible": return .incompatible
        case "untested": return .untested
        default:
            if draft { return .untested }
            switch recipe.status.playability {
            case "verified": return .verified
            case "partial": return .partial
            default: return .untested
            }
        }
    }
    var incompatible: Bool { trust == .incompatible }
    var partial: Bool { trust == .partial }
    /// Sonderapps kommen nicht aus dem Meta-Store; für sie wird kein Meta-Konto gebraucht.
    var needsMetaAccount: Bool { recipe.store.appId != nil }
    /// Aus dem eigenen Steam-Kauf: Besitz und Zusatzinhalte bestätigt Steam, geladen wird mit Valves Werkzeug.
    var needsSteamAccount: Bool { recipe.source == .steam }
    /// Kommen Ordner des Spiels aus dem eigenen Steam-Kauf (Skyrim VR, Vice City, die beiden JKXR-Spiele)?
    var steamFolders: Bool { (recipe.trees ?? []).contains { $0.source.steam != nil } }
    /// Kommt alles, was der Nutzer sonst selbst bereitstellt, aus seinem Steam-Kauf? Dann holt es ein Auftrag selbst
    /// (`SteamFetcher.jobFetches`), und „Installieren“ lädt erst und installiert dann – wie bei einem Spiel aus dem
    /// Meta-Store. Am Rezept entschieden, nicht am Bestand: das Prüfen der Kenndateien hieße Gigabytes lesen.
    var steamProvidesOwnFiles: Bool {
        guard SteamFetcher.fetchesInJob(recipe) else { return false }
        let trees = (recipe.trees ?? []).filter { $0.source.kind == .user }
        let files = recipe.files.filter { $0.source?.kind == .user }
        return !(trees.isEmpty && files.isEmpty) && trees.allSatisfy { $0.source.steam != nil } && files.allSatisfy { $0.source?.steam != nil }
    }
    /// Fehlt etwas, das ein Auftrag aus dem Steam-Kauf holt?
    var steamFetchPending: Bool { steamProvidesOwnFiles && !status.userProvidedMissing.isEmpty }
    /// Was davon noch von Steam zu laden ist, nach Valves Angabe für die Depots; 0, wenn alle Ordner da sind.
    var steamFolderBytes: Int64 {
        guard status.treesPresent < status.treesRequired else { return 0 }
        return Set((recipe.trees ?? []).compactMap(\.source.steam).flatMap(\.depots)).reduce(0) { $0 + ($1.bytes ?? 0) }
    }
    /// Gibt es das Spiel im Meta-Store – als geltende Kaufquelle oder als wählbare andere?
    var fromMeta: Bool { recipe.store.appId != nil || sources.contains(.meta) }
    /// Gibt es das Spiel bei Steam – als Kaufquelle (auch als wählbare andere), oder kommen seine Dateien aus einem
    /// Steam-Kauf (Half-Life: Alyx, Doom 3, Counter-Strike)?
    var fromSteam: Bool {
        recipe.store.steamAppId != nil || sources.contains(.steam) || recipe.icon?.steamAppId != nil || SteamFetcher.usesSteam(recipe)
    }
    /// Kommt das Spiel aus einem Store, bei dem das Programm den Kauf prüft und die Dateien selbst lädt?
    var fromStore: Bool { recipe.source != nil }
    /// Vom Projekt selbst auf einer Vision Pro geprüft.
    var verified: Bool { trust == .verified }
    var installed: Bool {
        switch status.onDevice {
        case .current, .olderToolchain, .olderGame, .unstamped: return true
        // Was aus der anderen Kaufquelle auf dem Gerät liegt, ist nicht diese Installation.
        case .notInstalled, .unknown, .otherSource: return false
        }
    }
    /// Liegt dasselbe Spiel aus der anderen Kaufquelle auf dem Gerät?
    var otherSourceInstalled: Bool {
        if case .otherSource = status.onDevice { return true }
        return false
    }
    /// Liegt alles, woraus das Spiel gebaut wird, vollständig auf diesem Mac?
    var downloaded: Bool { prepared && (status.filesRequired + status.treesRequired > 0 || status.parts != nil) && status.stockComplete }
    /// Werden die Teile dieses Spiels auf diesem Mac gebaut (`Recipe.builder`), und fehlen sie noch?
    var partsToBuild: Bool { status.parts == .missing }
}

/// Die letzten Zeilen eines Verlaufs (höchstens `AppModel.logLinesKept` und ein Schub) und wie viele es insgesamt sind.
struct LogTail: Equatable {
    var lines: [String] = []
    var total = 0
}

/// Vom Projekt geprüft, von Nutzern bestätigt, noch offen, oder von Nutzern als nicht lauffähig gemeldet.
/// In this order in the list: `partial` runs, but not everything in it works yet (the note says what).
enum Trust: Int { case verified, community, partial, untested, incompatible }

/// Gehört das Spiel dem angemeldeten Konto? Sonderapps haben keinen Store-Titel; bei ihnen stellt sich die Frage nicht.
enum Owned { case notApplicable, unknown, yes, no }

/// Was der Nutzer für ein Spiel zusätzlich gewählt hat.
struct GameOptions: Codable, Equatable {
    /// Sprachen, deren wählbare Dateien mitkommen (Kürzel wie im Rezept).
    var locales: [String] = []
    /// Weitere wählbare Dateien, mit Namen.
    var optionalNames: [String] = []
    /// Gekaufte Zusatzinhalte laden und freischalten.
    var addons = true
    /// Beim Installieren die Spielstände vom Mac zurückspielen, wenn das Spiel auf dem Gerät noch keine hat.
    /// Wählbar und nicht fest, weil ältere gespeicherte Angaben den Eintrag nicht kennen; ohne Angabe: ja.
    var restoreSaves: Bool?
    /// Das Spiel mit seinen Mods bauen (Beat Saber: eigene Songs). Ohne Angabe: wie das Mod-Profil der Fassung sagt
    /// (`defaultOn`, bisher nur bei Beat Saber an). Gilt nur für eine Fassung, für die die Toolchain Mods hat; für jede
    /// andere wird ohne sie gebaut, und die Wahl bleibt für später stehen.
    var coreMods: Bool?
    /// The mod sets of the game's own toolchain to build with (`GameMods`; the "Mods" box). Without a choice: the sets
    /// the toolchain's description switches on by default (so far none).
    var gameMods: [String]?
    /// Dieses Spiel ohne Meta und Steam installieren (`InstallRequest.offline`). Ohne Angabe: wie für alle Spiele
    /// eingestellt (`AppModel.offlineMode`).
    var offline: Bool?
}

/// Die in der Übersicht angehakten Spiele – ein eigener, kleiner Zustand (siehe `AppModel.picked`).
@MainActor
final class GameSelection: ObservableObject {
    @Published var ids: Set<String> = []
}

enum AccountState: Equatable {
    case unknown, checking, signedOut, signedIn
    /// Ein Token liegt im Schlüsselbund, Meta nimmt ihn aber nicht (mehr) an – oder ist nicht erreichbar.
    case problem(String)
}

enum AppSection: String, CaseIterable, Identifiable {
    /// Die Einstellungen stehen als letzter Punkt in der Seitenleiste, nicht in einem eigenen Fenster.
    case games, filters, jobs, data, setup, remote, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .games: return L("Games", "Spiele")
        case .filters: return L("Filters", "Filter")
        case .jobs: return L("Jobs", "Aufträge")
        case .data: return L("Data", "Datenverwaltung")
        case .setup: return L("Setup", "Einrichtung")
        case .remote: return L("Remote Control", "Fernbedienung")
        case .settings: return L("Settings", "Einstellungen")
        }
    }
    var symbol: String {
        switch self {
        case .games: return "square.grid.2x2"
        case .filters: return "line.3.horizontal.decrease.circle"
        case .jobs: return "list.bullet.clipboard"
        case .data: return "externaldrive"
        case .setup: return "checklist"
        case .remote: return "visionpro"
        case .settings: return "gearshape"
        }
    }
}

/// Der Zustand der Oberfläche. Alles, was länger dauert (Gerät fragen, laden, bauen), läuft außerhalb des
/// Hauptfadens; hier landen nur die Ergebnisse.
@MainActor
final class AppModel: ObservableObject {
    @Published var section: AppSection = .games
    /// Das geöffnete Spiel in der Übersicht (leer: das Raster).
    @Published var gamePath: [String] = []
    @Published var games: [Game] = [] { didSet { if !replacingOne { rebuildAllGames() } } }
    /// Gesetzt, während ein einzelnes Spiel ersetzt wird (`replace`): Die Liste aller Spiele ist dann schon nachgeführt.
    var replacingOne = false
    @Published var loadProblem: String?
    @Published var device: Device?
    @Published var devices: [Device] = []
    /// Das gewählte Headset, wenn mehrere erreichbar sind; leer heißt: das einzige.
    @AppStorage("deviceUDID") var chosenDevice = ""
    @Published var deviceProblem: String?
    @Published var refreshing = false
    /// Ob der Start (Katalog, Watcher, Update-Check) schon gelaufen ist; das Fenster kann aus der Menüleiste neu entstehen.
    var launched = false

    /// Was beim Start einmal geschieht – aus dem Fenster heraus oder, bei einem Start nur in der Menüleiste, ohne es.
    func startUp() async {
        guard !launched else { return }
        launched = true
        #if DEBUG
        // Test der Listenausgabe (siehe `debugExportShownList`): nur der Katalog, kein Konto, kein Dienst.
        if ProcessInfo.processInfo.environment["AVPPLAY_TEST_EXPORT"] != nil {
            refresh()
            loadCatalog()
            debugExportShownList()
            return
        }
        #endif
        installBundledToolchainIfNewer()
        Task.detached(priority: .background) { CoverCache().prune() }
        refresh()
        checkAccount()
        loadCatalog()
        reconcileBackgroundService()
        startSaveWatch()
        startDeviceWatch()
        startNetworkWatch()
        AppDelegate.assistant.model = self
        AppDelegate.assistant.startKeychainWatch()
        await checkForUpdate(manual: false)
    }

    // MARK: Ohne Netz gestartet

    /// Bei der Anmeldung am Mac startet AVP Play oft, bevor das Netz steht (Neustart am 27.10.: „Meta nicht
    /// angemeldet“, obwohl der Zugang gültig war). Ein Verbindungsfehler ist kein Urteil über den Zugang: Die Prüfung
    /// läuft dann nach 3, 10, 30, 60 und 120 s noch einmal und zusätzlich, sobald macOS das Netz als verfügbar meldet.
    /// Der Katalog wird dabei mit nachgeladen.
    private var pathMonitor: NWPathMonitor?
    private(set) var accountOffline = false
    @Published var sealedAnswers: [String: Bool] = [:]
    private var offlineRetries = 0
    private static let offlineDelays: [Double] = [3, 10, 30, 60, 120]

    private func startNetworkWatch() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in self?.retryAfterOffline() }
        }
        monitor.start(queue: DispatchQueue(label: "avpplay.network", qos: .utility))
        pathMonitor = monitor
    }

    private func retryAfterOffline() {
        if accountOffline { checkAccount() }
        if onlineCatalog, catalogProblem != nil { loadCatalog() }
    }

    func scheduleOfflineRetry() {
        guard offlineRetries < Self.offlineDelays.count else { return }
        let delay = Self.offlineDelays[offlineRetries]
        offlineRetries += 1
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            if self.accountOffline || self.catalogProblem != nil { self.retryAfterOffline() }
        }
    }
    @Published var toolchainText: String?
    @Published var account: AccountState = .unknown
    @Published var toolPresent = false
    @Published var xcodeText: String?
    @Published var xcodeProblem: String?
    @Published var xcodeWarning: String?
    @Published var newerXcode: DeveloperTools.OtherXcode?
    @Published var jobs: [Job] = []
    @Published var selectedJob: String?
    @Published var runningJob: String?
    @Published var queued: [String] = []
    @Published var logs: [String: LogTail] = [:]
    /// Die offenen Verlaufsdateien laufender Aufträge (siehe `closeLog`).
    private let logFiles = JobLogFiles()
    @Published var notice: String?
    @Published var teamCandidates: [Probe.Team] = []
    /// Metas letzte Antworten auf die Besitzfrage, je Store-App.
    @Published var ownership: [String: OwnershipRecord] = [:]
    @Published var checkingOwnership = false
    /// Die zuletzt geladene Bibliothek des Meta-Kontos (für „Im Besitz“), ihre Kennungen, und ob sie gerade geladen wird.
    @Published var library: MetaLibrary? { didSet { libraryIds = library?.appIds ?? [] } }
    private(set) var libraryIds: Set<String> = []
    @Published var loadingLibrary = false
    @Published var libraryProblem: String?
    /// Die zuletzt geladenen Horizon+-Kataloge (für den Filter „Horizon+“), ihre Kennungen, und ob gerade geladen wird.
    @Published var horizonPlus: HorizonPlusCatalog? {
        didSet {
            horizonPlusIds = horizonPlus?.appIds ?? []
            horizonGamesIds = horizonPlus?.appIds(in: .games) ?? []
            horizonIndieIds = horizonPlus?.appIds(in: .indie) ?? []
        }
    }
    private(set) var horizonPlusIds: Set<String> = []
    private(set) var horizonGamesIds: Set<String> = []
    private(set) var horizonIndieIds: Set<String> = []
    @Published var loadingHorizonPlus = false
    @Published var horizonPlusProblem: String?
    var askedHorizonPlus: Set<String> = []
    /// Die zuletzt gelesenen Steam-Spiele mit Android-Fassung, ihre Schlüssel (`steam:<App>`), und ob gerade gelesen wird.
    @Published var steamLibrary: SteamLibrary? {
        didSet {
            steamLibraryIds = Set((steamLibrary?.apps ?? []).map { "steam:\($0.appId)" })
            if steamLibrary != oldValue { rebuildAllGames() }
        }
    }
    private(set) var steamLibraryIds: Set<String> = []
    @Published var loadingSteamLibrary = false
    /// Die Steam-Liste des Katalogdienstes: alle Steam-Spiele mit Android-Fassung, die das Projekt führt, mit Einstufung.
    @Published var steamCatalog: [SteamCatalogGame] = [] { didSet { if steamCatalog != oldValue { rebuildAllGames() } } }
    @Published var steamLibraryProblem: String?
    /// Spiele, für die gerade einzeln bei Meta nachgefragt wird („Kauf prüfen“), und was dabei zuletzt zu sagen war.
    @Published var checkingPurchase: Set<String> = []
    @Published var purchaseNote: [String: String] = [:]
    /// Was zuletzt beim Einrichten von Metas Werkzeug herauskam – steht in der Karte „Meta-Konto“.
    @Published var toolNote: String?
    /// Der Dialog „Ein Problem melden“ ist offen; `reportJob` nennt den Auftrag, um den es geht.
    @Published var showReport = false
    @Published var reportJob: Job?
    @Published var lookingForTool = false
    /// Während AVP Play Metas Werkzeug selbst von Metas Server lädt: wie weit es ist.
    @Published var toolDownload: MetaToolFetch.Progress?
    private var toolDownloadTask: Task<Void, Never>?
    private var toolWatch: Task<Void, Never>?
    @Published var freeBytes: Int64?
    /// Der Online-Katalog: was der Dienst des Projekts über weitere Spiele sagt.
    @Published var catalog: [CatalogGame] = [] { didSet { rebuildAllGames() } }
    /// Alle Spiele der Übersicht: die mit dem Programm gelieferten und schon nachgeschlagenen, ergänzt um das,
    /// was vom Katalog bisher geladen ist. Wird neu gebaut, wenn sich eine der beiden Seiten ändert.
    @Published var allGames: [Game] = []
    @Published var catalogProblem: String?
    /// Wie viele Spiele der Katalog insgesamt kennt, und ob nach den geladenen Seiten noch welche kommen.
    @Published var catalogTotal: Int?
    @Published var catalogMore = false
    @Published var loadingMore = false
    /// Eine Liste der Übersicht wird gerade zusammengestellt (der Katalog liefert noch Seiten dafür).
    @Published var exportingList = false
    var catalogNextPage = 0
    /// Nach welchen eigenen Spielen der Katalog schon gezielt gefragt wurde.
    var askedOwn: Set<String> = []
    /// Dasselbe für die laufende Suche.
    @Published var searchedQuery = ""
    @Published var searchMore = false
    var searchNextPage = 0
    @AppStorage("filterCommunity") var filterCommunity = false
    @AppStorage("filterPartial") var filterPartial = false
    /// Steam: der Kontoname (kein Geheimnis; Passwort und Code sieht dieses Programm nie), ob Valves Werkzeug da
    /// ist und für welches Konto die Anmeldung zuletzt gelang.
    @AppStorage("steamAccount") var steamAccount = ""
    @AppStorage("steamSignedInAs") var steamSignedInAs = ""
    @Published var steamToolPresent = SteamTool().isInstalled
    @Published var steamSettingUp = false
    /// Valves Werkzeug liegt als Intel-Programm da, und dem Mac fehlt Rosetta.
    @Published var steamNeedsRosetta = SteamTool().needsRosetta()
    @Published var rosettaInstalling = false
    @Published var steamNote: String?
    /// Je Spiel: läuft gerade ein Abruf bei Steam, wie weit ist er, und was hat er zuletzt gesagt.
    @Published var steamBusy: Set<String> = []
    @Published var steamProgress: [String: SteamProgress] = [:]
    @Published var steamSaid: [String: String] = [:]
    let steamStops = StopFlags()
    @Published var searchText = ""
    @Published var searching = false
    @Published var preparing: Set<String> = []
    /// Steam-Spiele, die nach dem Laden von Steam gleich installiert werden sollen – sobald ihr Entwurf gelesen ist.
    var installAfterSteam: Set<String> = []
    @Published var prepareNote: [String: String] = [:]
    @Published var favourites: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "favourites") ?? [])
    /// Die eigenen Filter (Seite „Filter“) und wie jeder gerade in der Übersicht wirkt; was nicht drinsteht, ist aus.
    @Published var customFilters: [CustomFilter] = CustomFilters.decode(UserDefaults.standard.string(forKey: "customFilters")) {
        didSet { UserDefaults.standard.set(CustomFilters.encode(customFilters), forKey: "customFilters") }
    }
    @Published var customFilterModes: [String: CustomFilterMode] = CustomFilters.modes(
        from: UserDefaults.standard.dictionary(forKey: "customFilterModes") as? [String: String],
        filters: CustomFilters.decode(UserDefaults.standard.string(forKey: "customFilters"))) {
        didSet { UserDefaults.standard.set(customFilterModes.mapValues(\.rawValue), forKey: "customFilterModes") }
    }
    @Published var sentFeedback: [String: String] = UserDefaults.standard.dictionary(forKey: "sentFeedback") as? [String: String] ?? [:]
    @AppStorage("onlineCatalog") var onlineCatalog = true
    /// Dem Katalog sagen, dass die App in Gebrauch ist und welche Spiele installiert wurden – ohne Kennung.
    @AppStorage("usageCounts") var usageCounts = true
    /// Fingerabdrücke geladener Spiele mit dem Projekt teilen (nur Namen); aus, solange niemand es einschaltet.
    @AppStorage("shareFingerprints") var shareFingerprints = false
    /// Titelbilder für Spiele, die noch nicht geladen sind, von deren öffentlicher Store-Seite holen.
    @AppStorage("storePictures") var storePictures = true
    /// Der aktuelle Build geprüfter Store-Spiele, wie der Katalog ihn kennt (Kennung des Rezepts → Build).
    @Published var storeBuilds: [String: CatalogBuild] = [:]
    /// Alle Fassungen, die der Store zu einem Spiel des Kontos nennt, die neueste zuerst (Kennung des Rezepts →
    /// Builds). Nur wo Meta selbst gefragt wurde; sonst kennt die App nur den einen Build des Katalogs.
    @Published var storeBuildLists: [String: [CatalogBuild]] = [:]
    /// Für welche Spiele die neueste Fassung aus dem Store statt der geprüften gewählt ist.
    @Published var latestChoices = StoreUpdate.Choices.load()
    /// Ältere Toolchains von selbst entfernen, sobald eine neuere installiert ist und nichts mehr mit ihnen baut.
    @AppStorage("autoRemoveOldToolchains") var autoRemoveOldToolchains = true
    /// Bau-Reste gleich nach jedem Auftrag entfernen statt nach einer Woche, in jeder behaltenen Toolchain (nur mit
    /// `autoRemoveOldToolchains`). Spart Gigabytes, jeder spätere Bau eines Spiels dauert dafür länger.
    @AppStorage("removeBuildLeftoversAfterInstall") var removeBuildLeftoversAfterInstall = false
    /// Initial controller mode for newly built games; the headset preference wins later.
    @AppStorage(ControllerMode.preferenceKey) var controllerMode: ControllerMode = .standard
    @AppStorage(ControllerMode.supportKey) var surrealSupport = true
    /// „Raum vermessen“ in Spielen, die gebaut werden (`InstallDefaults.roomMeasuring`) – in einer Datei, nicht in den
    /// Einstellungen der App, damit die Kommandozeile und das Erneuern der Signaturen dasselbe bauen.
    @Published var roomMeasuringForNewGames = InstallDefaults.roomMeasuring() {
        didSet {
            guard roomMeasuringForNewGames != oldValue else { return }
            try? InstallDefaults.setRoomMeasuring(roomMeasuringForNewGames)
        }
    }
    /// Offline für alle Spiele (`InstallDefaults.offline`) – in einer Datei, damit auch die Kommandozeile und das
    /// Erneuern der Signaturen Meta und Steam in Ruhe lassen.
    @Published var offlineMode = InstallDefaults.offline() {
        didSet {
            guard offlineMode != oldValue else { return }
            try? InstallDefaults.setOffline(offlineMode)
            checkAccount()
        }
    }
    /// Die Sprache, mit der Spiele beim Installieren oder Neubauen beginnen (`InstallDefaults.gameLanguage`; leer:
    /// keine Vorgabe). In derselben Datei wie die Raumvermessung, aus demselben Grund.
    @Published var gameLanguageForNewGames = InstallDefaults.gameLanguage() ?? "" {
        didSet {
            guard gameLanguageForNewGames != oldValue else { return }
            try? InstallDefaults.setGameLanguage(gameLanguageForNewGames.isEmpty ? nil : gameLanguageForNewGames)
        }
    }
    /// MetalFX: In jedem Spiel, das installiert oder aktualisiert wird, ist das Hochskalieren des Compositors von
    /// Anfang an eingeschaltet (`Toolchain.metalFXSwitch`, Klepton PR #2). Aus ist das bisherige Verhalten: Das Spiel
    /// startet mit dem linearen Strecken, und der Schalter im Spiel entscheidet. Ein Bau, der es anders hält, gilt
    /// als aktualisierbar.
    @AppStorage(AppModel.metalFXKey) var metalFXUpscaling = false
    nonisolated static let metalFXKey = "metalFXUpscaling"
    /// Die Auflösung in Prozent, mit der ein Spiel bei eingeschaltetem MetalFX beginnt (`MetalFXResolution`).
    @AppStorage("metalFXResolution") var metalFXResolution = MetalFXResolution.full
    /// Der Wert von vor dem Einschalten; 0: keiner.
    @AppStorage("metalFXResolutionBefore") private var metalFXResolutionBefore = 0
    /// Den MetalFX-Schalter umlegen: Ein belegt die Auflösung mit 75 % vor, aus stellt die von davor wieder her.
    func setMetalFXUpscaling(_ on: Bool) {
        let state = MetalFXResolution.switched(metalFX: on, was: metalFXUpscaling,
                                               state: .init(resolution: metalFXResolution,
                                                            before: metalFXResolutionBefore > 0 ? metalFXResolutionBefore : nil))
        metalFXResolution = state.resolution
        metalFXResolutionBefore = state.before ?? 0
        metalFXUpscaling = on
    }
    /// Was `GameStatus` von einem aktuellen Bau zum MetalFX-Hochskalieren erwartet; `nil` ohne eine Toolchain, die es
    /// kann.
    nonisolated static func metalFXExpected(toolchain: Toolchain?) -> Bool? {
        guard let toolchain, toolchain.supportsMetalFX else { return nil }
        return UserDefaults.standard.bool(forKey: metalFXKey)
    }
    /// Für welche Spiele eine andere Toolchain als die neueste gewählt ist (siehe `ToolchainChoices`).
    @Published var toolchainChoices = ToolchainChoices.load()
    /// Die Pakete früherer Veröffentlichungen auf GitHub; `nil`, solange niemand danach gefragt hat.
    @Published var releasedToolchains: [ReleasedToolchain]?
    @Published var releasedToolchainsLoading = false
    /// Je Spiel die Nummer des Pakets, das gerade für es geladen wird.
    @Published var toolchainArriving: [String: ReleasedToolchain] = [:]
    @Published var toolchainNote: [String: String] = [:]
    /// Games whose own toolchain (`Recipe.Toolchain.source`) is being fetched for their page, and what went wrong.
    @Published var ownToolchainFetching: Set<String> = []
    @Published var ownToolchainProblem: [String: String] = [:]
    /// Besorgt diese Bilder: zwei Abrufe zugleich, mit Zwischenspeicher.
    let covers = CoverLoader()
    @AppStorage("filterFavourites") var filterFavourites = false
    /// Was das Gerät zuletzt als installiert gemeldet hat, und ab welcher Toolchain-Nummer ein Bau aktuell ist.
    /// Nicht `@Published`, fließt aber in `derived` ein – daher verwirft jede Änderung es selbst.
    var installedApps: [InstalledApp]? { didSet { invalidateDerived() } }
    var toolchainRevision: AppRevision? { didSet { invalidateDerived() } }
    /// Was ein aktueller Bau vom MetalFX-Hochskalieren tragen soll; `nil`, solange keine Toolchain da ist, die das
    /// kann – dann wird nicht verglichen.
    var metalFXExpected: Bool? { didSet { invalidateDerived() } }
    /// Wie weit das Kopieren aufs Gerät im laufenden Auftrag ist.
    @Published var copyProgress: [String: InstallProgress] = [:]
    /// Prognosen für ungetestete Spiele (Kennung → Prognose) und welche gerade gerechnet werden.
    @Published var prognoses: [String: Prognosis] = [:]
    @Published var prognosisRunning: Set<String> = []
    /// Die Namen, die eine Toolchain kennt, je Ordner der Toolchain – einmal gelesen.
    var runtimeInterfaces: [String: RuntimeInterface] = [:]
    /// Eine neuere veröffentlichte Fassung, falls es eine gibt.
    @Published var update: AppRelease?
    /// Die neueste Fassung von AVP Play Remote auf GitHub (siehe `Companion.swift`) und was ihrer Suche im Weg stand.
    @Published var companionRelease: CompanionApp.Release?
    @Published var companionProblem: String?
    var companionChecked: Date?
    @Published var updateState: UpdateState = .idle
    @AppStorage("autoUpdateCheck") var autoUpdateCheck = true
    @AppStorage("lastUpdateCheck") var lastUpdateCheck: Double = 0
    /// Das Entwicklerteam, das dieses Programm signiert hat; `nil` bei einem Bau ohne Identität.
    let ownTeam: String? = Bundle.main.bundleIdentifier == nil ? nil : Updater.team(of: Bundle.main.bundleURL)
    private var awake: NSObjectProtocol?
    /// While a job of a game whose parts are built on this Mac runs: the display stays awake (see `pump`).
    private var displayAwake: NSObjectProtocol?
    @Published private var options: [String: GameOptions] = [:]
    /// Die Filter der Übersicht; mehrere zugleich engen weiter ein.
    @AppStorage("filterVerified") var filterVerified = false
    @AppStorage("filterInstalled") var filterInstalled = false
    /// Nur Spiele, deren Dateien vollständig auf dem Mac liegen, die aber nicht auf der Vision Pro sind.
    @AppStorage("filterDownloaded") var filterDownloaded = false
    /// Nur gemerkte Spiele, deren Dateien noch nicht vollständig auf dem Mac liegen: was von den Favoriten noch zu
    /// laden ist. Das Gegenstück zu „Geladen, nicht installiert“ eine Stufe früher.
    @AppStorage("filterFavouritesMissing") var filterFavouritesMissing = false
    /// Nur Spiele mit einem Mixed-Reality-Modus, der mit AVP Play funktioniert.
    @AppStorage("filterMixedReality") var filterMixedReality = false
    /// Nur Spiele, die sich mit den Händen spielen lassen, ohne Controller.
    @AppStorage("filterHandTracking") var filterHandTracking = false
    /// Nur Spiele, die dem Nutzer gehören: in der Bibliothek seines Meta-Kontos oder von Steam bestätigt.
    @AppStorage("filterOwned") var filterOwned = false
    /// Nur Spiele, die ein Horizon+-Abo jederzeit laden lässt (nicht die Monatsspiele): aus dem Spielekatalog, aus dem
    /// Indie-Katalog; beide zusammen ergänzen einander.
    @AppStorage("filterHorizonGames") var filterHorizonGames = false
    @AppStorage("filterHorizonIndie") var filterHorizonIndie = false
    /// Ob einer der beiden Horizon+-Filter gesetzt ist – dann werden die Kataloge gebraucht.
    var horizonPlusWanted: Bool { filterHorizonGames || filterHorizonIndie }
    /// Nur Spiele aus dem Meta-Store oder nur die aus Steam (gleich, welche Kaufquelle gewählt ist); beide zusammen
    /// ergänzen einander.
    @AppStorage("filterMeta") var filterMeta = false
    @AppStorage("filterSteam") var filterSteam = false
    /// Ob ein Filter gesetzt ist, der die Favoriten braucht – dann sollen alle dastehen, auch die, bis zu denen der
    /// Katalog noch nicht geladen ist.
    var favouritesWanted: Bool { filterFavourites || filterFavouritesMissing }
    /// Ob ein eigener Filter auf „nur diese“ steht: Auch dann ist die Liste auf diesem Mac vollständig bekannt.
    var customOnlyWanted: Bool { customFilterModes.values.contains(.only) }
    private var routed = false
    @AppStorage("teamId") var teamId = ""
    /// Die Sprache, in der das Programm gerade spricht. Ansichten hängen daran und bauen sich beim Wechsel neu.
    @Published private(set) var language: Language = .en
    @AppStorage("language") private var languageRaw = LanguageChoice.system.rawValue
    /// Vom Nutzer gesetztes Präfix der App-Kennungen; leer heißt Standard.
    @AppStorage("bundlePrefix") var customBundlePrefix = ""

    /// Vor allem anderen: Daten aus der Zeit vor dem Namen „AVP Play“ übernehmen (der Ordner wird umbenannt).
    /// Neu gesetzt wird das nur, wenn der Ordner für Downloads gewechselt hat (siehe `moveStore`).
    @Published var paths: Paths = {
        DataLocation.adoptLegacyData()
        return Paths()
    }()
    /// Die Datenverwaltung: was auf dem Mac liegt, und ein laufender Umzug des Ordners für Downloads.
    @Published var storage: StorageOverview?
    @Published var storageScanning = false
    @Published var storeMove: StoreMove.Progress?
    @Published var storeMoveNote: String?
    let storeMoveStop = StopFlags()
    private var runningTask: Task<Void, Never>?
    private var stopRequested: Set<String> = []
    /// Die in der Übersicht angehakten Spiele, und ob gerade ein Sammelauftrag für sie vorbereitet wird.
    /// Nicht `@Published`: Hinge die Auswahl am Zustand der ganzen Oberfläche, würde jeder Haken die Übersicht neu
    /// filtern, sortieren und jede schon gezeichnete Karte samt Bild neu aufbauen – bei vielen geladenen Spielen
    /// spürbar träge. So hören nur die Haken, die Rahmen und die Leiste auf sie.
    let picked = GameSelection()
    var selection: Set<String> {
        get { picked.ids }
        set { picked.ids = newValue }
    }
    @Published var bulkBusy = false
    /// Der Hintergrunddienst, der ablaufende Signaturen erneuert: ob er eingetragen sein soll, in welchem Abstand
    /// er prüft, und was der letzte Lauf ergab.
    @AppStorage("renewInBackground") var renewInBackground = false
    @AppStorage("renewIntervalHours") var renewIntervalHours = BackgroundService.defaultInterval
    @Published var renewalReport: RenewalReport? = RenewalReport.load()
    @Published var renewalNote: String?
    @Published var renewing = false
    /// Spielstände: ob sie von selbst von der Vision Pro geholt werden, wann zuletzt alle Spiele dran waren, der
    /// neueste Stand je Spiel (nach Kennung des Rezepts), für welche Spiele gerade geholt oder zurückgespielt wird
    /// und was dabei zuletzt herauskam.
    @AppStorage("syncSaves") var syncSaves = true
    @AppStorage("lastSaveRound") var lastSaveRound: Double = 0
    @Published var saveSnapshots: [String: SaveSnapshot] = [:]
    @Published var savesBusy: Set<String> = []
    @Published var savesNote: [String: String] = [:]
    /// Der Helfer, der Steam-Tickets zum Spiel auf der Vision Pro bringt: für welches Spiel, und wie weit er ist.
    @Published var steamTicket: (game: String, state: SteamTicketHelper.State)?
    var steamTicketProcess: SteamTicketProcess?
    @Published var logsBusy: Set<String> = []
    @Published var logsNote: [String: String] = [:]
    @Published var logsZip: [String: URL] = [:]
    /// Welche Spiele bei der letzten Nachfrage auf dem Headset liefen – endet eines, werden seine Spielstände geholt.
    var runningGames: Set<String> = []
    var saveWatch: Task<Void, Never>?
    var saveTicks = 0

    /// Was aus dem übrigen Zustand folgt und teuer zu bestimmen ist, gemerkt bis zur nächsten Änderung: Jede
    /// Änderung an einer veröffentlichten Eigenschaft verwirft es, dieselbe, die die Oberfläche neu zeichnen lässt.
    /// Einstellungen (`@AppStorage`) melden sich dabei ebenso, auch wenn sie direkt in `UserDefaults` geändert
    /// werden. Was keine solche Meldung kennt, verwirft es selbst (`invalidateDerived`): die nicht veröffentlichten
    /// Angaben zum Gerät und zur Toolchain, und was sich außerhalb des Programms ändert – Toolchains, die die
    /// Kommandozeile installiert oder entfernt (beim Zurückkehren ins Programm), und ein- oder ausgehängte Platten.
    /// Nicht `@Published` – das Merken selbst ist keine Änderung.
    struct Derived {
        /// Doppelt optional: außen „noch nicht bestimmt“, innen „keine Toolchain“.
        var toolchain: Toolchain??
        var updatable: [Game]?
        var shownGames: [Game]?
    }
    var derived = Derived()
    private var derivedReset: AnyCancellable?
    private var derivedObservers: [NSObjectProtocol] = []

    init() {
        applyLanguage()
        if let data = UserDefaults.standard.data(forKey: "gameOptions"),
           let saved = try? JSONDecoder().decode([String: GameOptions].self, from: data) { options = saved }
        derivedReset = objectWillChange.sink { [weak self] _ in
            MainActor.assumeIsolated { self?.invalidateDerived() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for (center, name) in [(NotificationCenter.default, NSApplication.didBecomeActiveNotification),
                               (workspace, NSWorkspace.didMountNotification),
                               (workspace, NSWorkspace.didUnmountNotification),
                               (workspace, NSWorkspace.didRenameVolumeNotification)] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.invalidateDerived()
                    // Wer zurück ins Fenster kommt, hat vielleicht gerade das Kabel eingesteckt oder das Headset aufgesetzt.
                    if name == NSApplication.didBecomeActiveNotification { Task { await self?.checkDevice() } }
                }
            }
            derivedObservers.append(token)
        }
    }

    /// Verwirft, was in `derived` gemerkt ist; beim nächsten Fragen wird es neu bestimmt. Zeichnet nichts neu.
    func invalidateDerived() {
        derived = Derived()
    }

    // MARK: Besitz

    func owned(_ game: Game) -> Owned {
        guard let key = OwnershipCache.key(for: game.recipe) else { return .notApplicable }
        // Ohne eigene Antwort sagt die Bibliothek des Meta-Kontos, ob es dazugehört – nur ja, nie nein.
        guard let record = ownership[key] else {
            if libraryIds.contains(key) || steamLibraryIds.contains(key) { return .yes }
            // Ein Steam-Spiel aus der Liste des Katalogs, das in den gelesenen Steam-Spielen des Kontos fehlt, gehört ihm nicht.
            if game.draft, !game.prepared, game.recipe.source == .steam, steamLibrary != nil { return .no }
            return .unknown
        }
        return record.owned ? .yes : .no
    }

    /// Gehört das Spiel dem Nutzer, gleich bei welcher Kaufquelle? Für den Filter „Im Besitz“.
    ///
    /// Je Quelle gilt die eigene Antwort auf die Besitzfrage – dieselbe, die vor jedem Laden gestellt wird. Wo es keine
    /// gibt, gilt die Bibliothek des Meta-Kontos. Sie führt auch Apps, die Meta auf die einzelne Frage nicht bestätigt
    /// (gesehen 2026-10-17 bei einer kostenlosen Beta); die stünden sonst unter „Im Besitz“ und ließen sich nicht laden.
    /// Steht das Spiel in einem der gewählten Horizon+-Kataloge? Nach der Store-Kennung des Meta-Spiels – auch wenn
    /// Steam als Kaufquelle gewählt ist: Das Abo gilt für die Meta-Fassung.
    func inChosenHorizonPlus(_ game: Game) -> Bool {
        guard let app = game.recipe.catalogAppId else { return false }
        return (filterHorizonGames && horizonGamesIds.contains(app)) || (filterHorizonIndie && horizonIndieIds.contains(app))
    }

    func ownedAnywhere(_ game: Game) -> Bool {
        let keys = game.ownershipKeys.isEmpty ? OwnershipCache.key(for: game.recipe).map { [$0] } ?? [] : game.ownershipKeys
        return keys.contains { ownership[$0]?.owned ?? (libraryIds.contains($0) || steamLibraryIds.contains($0)) }
    }

    /// Das Rezept eines Spiels für eine Kaufquelle: das geltende, das mitgelieferte oder das aus `recipes/sources`.
    func recipe(of game: Game, source: Recipe.Source) -> Recipe? {
        if game.recipe.source == source { return game.recipe }
        guard !game.draft, let recipes = paths.recipes else { return nil }
        let store = RecipeStore(directory: recipes)
        if let shipped = try? store.load(id: game.id), shipped.source == source { return shipped }
        return store.loadSources().first { $0.id == game.id && $0.source == source }
    }

    /// Der Name einer Kaufquelle, wie er in Sätzen steht.
    static func name(_ source: Recipe.Source?) -> String { source == .steam ? "Steam" : "Meta" }

    /// Warum nichts geladen wird, wenn das Konto das Spiel nicht besitzt.
    func notOwnedText(_ game: Game) -> String {
        let store = AppModel.name(game.recipe.source)
        return L("This game is not in your \(store) account, so nothing is downloaded.",
                 "Dieses Spiel gehört nicht zu deinem \(store)-Konto. Es wird nichts geladen.")
    }

    /// Soll für dieses Spiel weder Meta noch Steam gefragt werden?
    func isOffline(_ game: Game) -> Bool { offlineMode || options[game.id]?.offline == true }

    /// Warum offline nichts zu holen ist.
    var offlineText: String {
        offlineMode ? L("Offline is on (see “Settings”), so Meta and Steam are not asked.", "Offline ist an (siehe „Einstellungen“), Meta und Steam werden nicht gefragt.")
                    : L("Offline is on for this game, so Meta and Steam are not asked.", "Offline ist für dieses Spiel an, Meta und Steam werden nicht gefragt.")
    }

    /// Warum Meta sich gerade nicht fragen lässt, obwohl ein Konto angemeldet ist.
    var metaNotAnsweringText: String {
        L("Meta is not answering right now. AVP Play tries again by itself.", "Meta antwortet gerade nicht. AVP Play versucht es von selbst noch einmal.")
    }

    /// Die Antworten des Stores, die auf diesem Mac für die angemeldeten Konten versiegelt sind (`OwnershipSeal`), je
    /// Schlüssel (`OwnershipCache.key`) ob das Spiel dazugehört. Nur sie gelten, wenn der Store nicht gefragt wird.
    func refreshSeals() {
        let meta = OwnershipSeal.meta()
        let steam = OwnershipSeal.steam(account: steamAccount)
        var found: [String: Bool] = [:]
        for key in Set(games.flatMap { $0.ownershipKeys.isEmpty ? [OwnershipCache.key(for: $0.recipe)].compactMap { $0 } : $0.ownershipKeys }) {
            found[key] = (key.hasPrefix("steam:") ? steam : meta)?.read(key: key)?.owned
        }
        if found != sealedAnswers { sealedAnswers = found }
    }

    /// Ist auf diesem Mac für das angemeldete Konto bestätigt, dass das Spiel dazugehört? Ein Spiel ohne Kaufquelle
    /// braucht das nicht.
    func confirmedHere(_ game: Game) -> Bool {
        OwnershipCache.key(for: game.recipe).map { sealedAnswers[$0] == true } ?? true
    }

    /// Offline lässt sich nur bauen, was schon auf diesem Mac liegt und hier einmal bestätigt wurde.
    func offlineBlocker(for game: Game) -> String? {
        guard isOffline(game) else { return nil }
        if let key = OwnershipCache.key(for: game.recipe), sealedAnswers[key] == nil {
            let store = AppModel.name(game.recipe.source)
            return offlineText + " " + L("This game has not been confirmed for your current \(store) account on this Mac yet. Let \(store) answer once.",
                                         "Dieses Spiel ist für dein aktuelles \(store)-Konto auf diesem Mac noch nicht bestätigt. Lass \(store) einmal antworten.")
        }
        guard (game.draft && !game.prepared) || hasDownloads(game) else { return nil }
        return offlineText + " " + L("Files of this game are not on this Mac yet.", "Dateien dieses Spiels liegen noch nicht auf diesem Mac.")
    }

    /// Was fehlt, damit das Konto gefragt werden kann, bei dem das Spiel gekauft ist. Offline wird es nicht gefragt.
    /// Antwortet Meta gerade nicht, gilt die letzte Antwort; nur wo es keine gibt und etwas zu laden wäre, geht es nicht.
    func accountBlocker(for game: Game) -> String? {
        if isOffline(game) { return nil }
        if game.needsSteamAccount, !steamSignedIn { return L("Sign in to Steam first (see “Setup”).", "Erst bei Steam anmelden (siehe „Einrichtung“).") }
        if game.needsMetaAccount, account != .signedIn {
            guard accountOffline else { return L("Sign in to Meta first (see “Setup”).", "Erst bei Meta anmelden (siehe „Einrichtung“).") }
            if !confirmedHere(game) {
                return L("Meta is not answering right now, and this game has not been confirmed for your account on this Mac yet. AVP Play tries again by itself.",
                         "Meta antwortet gerade nicht, und dieses Spiel ist für dein Konto auf diesem Mac noch nicht bestätigt. AVP Play versucht es von selbst noch einmal.")
            }
        }
        return nil
    }

    /// Wählt, aus welchem Kauf ein Spiel geladen und installiert wird. Auf der Vision Pro ändert das nichts, bis
    /// installiert wird – und über die Fassung der anderen Quelle wird nicht installiert.
    func chooseSource(_ game: Game, _ source: Recipe.Source) {
        guard source != game.recipe.source, game.sources.contains(source) else { return }
        guard !isBusy(game.id), !steamBusy.contains(game.id) else {
            purchaseNote[game.id] = L("A job for this game is running. Switch the purchase source when it has finished.",
                                      "Für dieses Spiel läuft gerade ein Auftrag. Wechsle die Kaufquelle, wenn er fertig ist.")
            return
        }
        var choices = StoreUpdate.Choices.load()
        choices.choose(source: source, for: game.id, shipped: game.sources.first ?? .meta)
        try? choices.save()
        latestChoices = choices
        // Wer selbst gewählt hat, bei dem wird nicht mehr von selbst gewechselt.
        UserDefaults.standard.set(true, forKey: AppModel.sourceLookedKey(game.id))
        purchaseNote[game.id] = nil
        // Nur dieses Spiel wird neu bestimmt, mit dem, was über das Gerät schon bekannt ist. Alles neu zu laden
        // (Gerät fragen, jeden Ordner im Bestand zählen) dauert Sekunden und ändert an den anderen Spielen nichts.
        let id = game.id, catalog = game.catalog
        let paths = paths, apps = installedApps, revision = toolchainRevision, prefix = bundlePrefix, drafts = draftsDirectory
        let pin = toolchainChoices.pin(for: game.recipe), metalFX = metalFXExpected
        let modProfiles = toolchain(for: game)?.coreModsProfiles ?? []
        Task.detached(priority: .userInitiated) {
            var fresh: Game?
            if let recipes = paths.recipes {
                let store = RecipeStore(directory: recipes)
                if let tested = try? store.load(id: id) {
                    let variants = store.loadVariants(), sources = store.loadSources()
                    let active = StoreUpdate.resolve([tested], variants: variants, sources: sources, drafts: drafts, choices: choices).first ?? tested
                    fresh = Probe.game(active, draft: false, tested: tested, variants: variants, sources: sources, paths: paths,
                                       apps: apps, toolchainRevision: revision, pin: pin, bundlePrefix: prefix,
                                       metalFX: metalFX, coreModProfiles: modProfiles)
                    fresh?.catalog = catalog
                }
            }
            let result = fresh
            await MainActor.run {
                guard let result else { self.refresh(); return }
                self.replace(result)
                // Für die neue Quelle steht der Besitz vielleicht noch nicht fest: gleich fragen, wenn das Konto da ist.
                if self.owned(result) == .unknown, self.accountBlocker(for: result) == nil { self.checkPurchase(result, quiet: true) }
            }
        }
    }

    /// Setzt ein einzelnes Spiel in beiden Listen neu ein, ohne die ganze Übersicht neu aufzubauen.
    func replace(_ game: Game) {
        if let i = allGames.firstIndex(where: { $0.id == game.id }) { allGames[i] = game }
        if let i = games.firstIndex(where: { $0.id == game.id }) {
            replacingOne = true
            games[i] = game
            replacingOne = false
        }
    }

    static func sourceLookedKey(_ id: String) -> String { "sourceLooked.\(id)" }

    /// Beim Öffnen der Seite eines Spiels. Gibt es das Spiel aus zwei Kaufquellen, wird beim ersten Mal bei beiden
    /// nachgesehen (siehe `checkPurchase`); danach gilt, was sonst gilt: ein älteres „Nein“ wird noch einmal erfragt.
    func purchaseOnOpen(_ game: Game) {
        let key = AppModel.sourceLookedKey(game.id)
        guard game.sources.contains(.steam), game.recipe.source == .meta, !UserDefaults.standard.bool(forKey: key) else {
            // Steam ist gewählt und noch nie gefragt worden (der tägliche Durchgang fragt nur Meta): jetzt fragen.
            if game.recipe.source == .steam, owned(game) == .unknown, steamSignedIn { checkPurchase(game, quiet: true) }
            else { recheckPurchaseIfStale(game) }
            return
        }
        // Gehört das Spiel dem Meta-Konto, bleibt es dabei; gefragt wird Steam dann nicht.
        if owned(game) == .yes { UserDefaults.standard.set(true, forKey: key); return }
        // Kurz nach dem Start steht noch nicht fest, ob ein Meta-Konto angemeldet ist. Dann wird jetzt nicht
        // entschieden, sondern beim nächsten Öffnen der Seite.
        if account == .unknown || account == .checking { return }
        checkPurchase(game, quiet: true, firstOpen: true)
    }

    /// Die Spiele, die zu den gesetzten Filtern passen.
    /// Gemerkt bis zur nächsten Änderung am Zustand (siehe `derived`): Die Übersicht fragt mehrmals je Neuzeichnen.
    var shownGames: [Game] {
        if let known = derived.shownGames { return known }
        let fresh = visible(allGames)
        derived.shownGames = fresh
        return fresh
    }

    /// Aus einer Menge von Spielen die, die zu den gesetzten Filtern passen, in der Reihenfolge der Übersicht.
    func visible(_ games: [Game]) -> [Game] {
        let words = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Die eigenen Filter nur, wenn einer gesetzt ist.
        let custom = customFilterModes.isEmpty ? [] : customFilters
        // Was Filter und Sortierung brauchen, einmal je Spiel – nicht bei jedem Vergleich des Sortierens.
        let keyed = games.compactMap { game -> (game: Game, rank: Int, works: Int)? in
            let trust = game.trust, installed = game.installed, downloaded = game.downloaded
            let favourite = isFavourite(game)
            // „Geprüft“, „Von Nutzern bestätigt“ und „Funktioniert teilweise“ ergänzen einander; alle anderen Filter
            // engen weiter ein.
            guard ((!filterVerified && !filterCommunity && !filterPartial) || (filterVerified && trust == .verified)
                    || (filterCommunity && trust == .community) || (filterPartial && trust == .partial))
                && (!filterInstalled || installed)
                && (!filterDownloaded || (downloaded && !installed))
                && (!filterFavourites || favourite)
                && (!filterFavouritesMissing || (favourite && !downloaded))
                && (!filterMixedReality || game.mixedReality)
                && (!filterHandTracking || game.handTracking)
                && (!filterOwned || ownedAnywhere(game))
                && (!horizonPlusWanted || inChosenHorizonPlus(game))
                && ((!filterMeta && !filterSteam) || (filterMeta && game.fromMeta) || (filterSteam && game.fromSteam))
                && (custom.isEmpty || CustomFilters.passes(game.id, filters: custom, modes: customFilterModes))
                && (words.isEmpty || game.recipe.title.lowercased().contains(words) || game.recipe.package.lowercased().contains(words))
            else { return nil }
            // Geprüftes zuerst, dann schon Nachgeschlagenes, dann was Nutzer bestätigen, das Ungetestete, zuletzt
            // was nicht läuft – jeweils nach der Zahl derer, die sagen, es läuft, dann nach Namen. So reiht auch
            // der Katalog, damit eine nachgeladene Seite unten anschließt.
            let rank = trust == .verified ? 0 : (game.prepared && trust != .incompatible ? 1 : trust.rawValue + 1)
            return (game, rank, (game.recipe.source == .steam ? game.steamCatalog?.works : game.catalog?.works) ?? 0)
        }
        return keyed.sorted { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.works != b.works { return a.works > b.works }
            return a.game.recipe.title.localizedCaseInsensitiveCompare(b.game.recipe.title) == .orderedAscending
        }.map(\.game)
    }

    /// Fragt für jedes Store-Spiel, ob das Konto es besitzt – höchstens einmal am Tag je Spiel. Beim ersten
    /// unerwarteten Ergebnis ist Schluss; was bis dahin beantwortet ist, bleibt stehen.
    ///
    /// Meta: eine dokumentierte Abfrage je Spiel, mit Abstand dazwischen. Steam: für die Spiele, bei denen Steam als
    /// Kaufquelle gewählt ist, ein Lauf von Valves Werkzeug mit der Anmeldung des Nutzers, der alle auf einmal fragt.
    func checkOwnership(force: Bool = false) {
        // Der Besitzstand liegt beim Bestand. Fehlt dessen Platte, wird nicht für jedes Spiel neu gefragt, nur
        // weil der gemerkte Stand gerade nicht lesbar ist – und nichts an den verwaisten Pfad geschrieben.
        guard !checkingOwnership, !games.isEmpty, storeBlocker == nil else { return }
        let cache = OwnershipCache(store: paths.store)
        let known = cache.load()
        ownership = known
        refreshSeals()
        guard !offlineMode else { return }
        let games = games.filter { !isOffline($0) }
        // Fällig ist auch, was auf diesem Mac noch nicht versiegelt ist.
        let sealed = sealedAnswers
        let due = account == .signedIn
            ? games.compactMap { $0.recipe.store.appId }.filter { force || OwnershipCache.needsCheck(known[$0]) || sealed[$0] == nil } : []
        let withAddons = Set(games.filter { $0.recipe.addons != nil }.compactMap { $0.recipe.store.appId })
        // Steam: die Spiele, bei denen Steam gewählt ist – und mit „Im Besitz“ jedes, für das es ein Steam-Rezept gibt.
        let steamApps = filterOwned
            ? games.flatMap(\.ownershipKeys).filter { $0.hasPrefix("steam:") }.map { String($0.dropFirst("steam:".count)) }
            : games.filter { $0.recipe.source == .steam }.compactMap { $0.recipe.store.steamAppId }
        let steamDue = steamSignedIn
            ? Array(Set(steamApps)).sorted().filter { force || OwnershipCache.needsCheck(known["steam:\($0)"]) || sealed["steam:\($0)"] == nil } : []
        guard !due.isEmpty || !steamDue.isEmpty else { return }
        checkingOwnership = true
        let steamAccount = steamAccount
        Task.detached {
            if !due.isEmpty {
                let gate = RequestGate()
                do {
                    let client = MetaClient(token: try TokenStore().read())
                    let user = try await client.me()
                    let seal = OwnershipSeal.meta()
                    for app in due {
                        try await gate.waitForTurn()
                        let owned = try await client.ownsApp(appId: app, userId: user)
                        await gate.requestFinished()
                        let now = cache.record(appId: app, owned: owned)
                        await MainActor.run { self.ownership = now }
                        // Die Zusatzinhalte gleich mit: Antwortet Meta beim nächsten Auftrag nicht, fehlte sonst ihre Liste.
                        var skus: [String]?
                        if owned, withAddons.contains(app) {
                            try await gate.waitForTurn()
                            skus = try? await client.purchases(appId: app)
                            await gate.requestFinished()
                        }
                        seal?.record(key: app, owned: owned, skus: skus)
                    }
                } catch {}
            }
            if !steamDue.isEmpty {
                // Was Steam nicht klar beantwortet, bleibt, wie es war.
                var signedOut = false
                do {
                    let answers = try SteamLicences(account: steamAccount).owned(apps: steamDue)
                    let seal = OwnershipSeal.steam(account: steamAccount)
                    for app in steamDue {
                        guard let owned = answers[app] else { continue }
                        let now = cache.record(appId: "steam:\(app)", owned: owned)
                        seal?.record(key: "steam:\(app)", owned: owned)
                        await MainActor.run { self.ownership = now }
                    }
                } catch {
                    if case SteamError.notSignedIn = error { signedOut = true }
                }
                if signedOut { await MainActor.run { self.steamSignedInAs = "" } }
            }
            await MainActor.run {
                self.checkingOwnership = false
                self.refreshSeals()
            }
        }
    }

    /// „Kauf prüfen“: fragt jetzt für dieses eine Spiel, ob das Konto es besitzt, und trägt die Antwort ein. Für
    /// jemanden, der ein Spiel gerade gekauft hat und es hier noch als „nicht in deinem Konto“ sieht.
    ///
    /// Gibt es das Spiel aus zwei Kaufquellen, wird erst Meta gefragt (dieselbe dokumentierte Abfrage wie im
    /// täglichen Durchgang, nach `/me`) und dann Steam (Valves Werkzeug, mit der Anmeldung des Nutzers). Gehört es
    /// dem Meta-Konto, bleibt die Quelle Meta und Steam wird nicht gefragt. Gehört es nur dem Steam-Konto, wird
    /// auf Steam gewechselt. Gehört es keinem, bleibt es bei Meta. Zurück zu Meta wird nie von selbst gewechselt.
    func checkPurchase(_ game: Game, quiet: Bool = false, firstOpen: Bool = false) {
        guard let current = game.recipe.source, !checkingPurchase.contains(game.id) else { return }
        if let why = storeBlocker { purchaseNote[game.id] = why; return }
        if isOffline(game) {
            if !quiet { purchaseNote[game.id] = offlineText }
            return
        }
        let metaApp = recipe(of: game, source: .meta)?.store.appId
        let steamApp = recipe(of: game, source: .steam)?.store.steamAppId
        let metaReady = account == .signedIn && metaApp != nil
        let steamReady = steamSignedIn && steamApp != nil
        // Zu Steam gewechselt wird nur, wenn feststeht, dass Meta das Spiel nicht bestätigt: Meta hat „nein“ gesagt,
        // oder es ist gar kein Meta-Konto angemeldet. Solange die Anmeldung noch geprüft wird oder Meta gerade
        // nicht antwortet, bleibt die Quelle, wie sie ist.
        let metaAbsent = account == .signedOut
        // Ohne das Konto der geltenden Quelle – und ohne ein anderes, das gefragt werden könnte – gibt es nichts zu fragen.
        if current == .steam, !steamReady {
            if !quiet { purchaseNote[game.id] = L("Sign in to Steam under “Setup” first.", "Melde dich zuerst unter „Einrichtung“ bei Steam an.") }
            return
        }
        if current == .meta, !metaReady, !steamReady {
            if !quiet { purchaseNote[game.id] = accountOffline ? metaNotAnsweringText : L("Sign in to Meta under “Setup” first.", "Melde dich zuerst unter „Einrichtung“ bei Meta an.") }
            return
        }
        checkingPurchase.insert(game.id)
        purchaseNote[game.id] = nil
        let cache = OwnershipCache(store: paths.store)
        let id = game.id
        let steamAccount = steamAccount
        Task.detached {
            var note: String?
            var metaOwned: Bool?
            var steamOwned: Bool?
            var steamSignedOut = false
            if let metaApp, metaReady {
                do {
                    let client = MetaClient(token: try TokenStore().read())
                    let user = try await client.me()
                    let answer = try await client.ownsApp(appId: metaApp, userId: user)
                    metaOwned = answer
                    let now = cache.record(appId: metaApp, owned: answer)
                    OwnershipSeal.meta()?.record(key: metaApp, owned: answer)
                    await MainActor.run { self.ownership = now }
                } catch {
                    if !quiet, current == .meta { note = L("Meta could not be asked: \(Redaction.redact("\(error)"))", "Meta ließ sich nicht fragen: \(Redaction.redact("\(error)"))") }
                }
            }
            // Steam: wo es die geltende Quelle ist, und sonst nur, wenn Meta das Spiel nicht bestätigt hat.
            if let steamApp, steamReady, current == .steam || metaOwned != true {
                do {
                    if let answer = try SteamLicences(account: steamAccount).owned(apps: [steamApp])[steamApp] {
                        steamOwned = answer
                        let now = cache.record(appId: "steam:\(steamApp)", owned: answer)
                        OwnershipSeal.steam(account: steamAccount)?.record(key: "steam:\(steamApp)", owned: answer)
                        await MainActor.run { self.ownership = now }
                    } else if !quiet, current == .steam {
                        note = "\(SteamError.unclearOwnership)"
                    }
                } catch {
                    if case SteamError.notSignedIn = error { steamSignedOut = true }
                    if !quiet, current == .steam { note = "\(error)" }
                }
            }
            let toSteam = current == .meta && steamOwned == true && (metaOwned == false || (metaOwned == nil && metaAbsent))
            if toSteam {
                note = L("This game is not in your Meta account, but it is in your Steam account. The purchase source is now Steam.",
                         "Dieses Spiel gehört nicht zu deinem Meta-Konto, aber zu deinem Steam-Konto. Die Kaufquelle ist jetzt Steam.")
            } else if note == nil, !quiet {
                // Ungefragt (beim Öffnen der Seite) wird ein weiteres „Nein“ nicht eigens erläutert.
                if current == .meta, metaOwned == false {
                    note = L("Meta says this game is not in the account you are signed in with. A new purchase can take a few minutes to show up; a game bought with another Meta account needs that account under “Setup”.",
                             "Meta sagt, dass dieses Spiel nicht zu dem Konto gehört, mit dem du angemeldet bist. Ein neuer Kauf kann ein paar Minuten brauchen, bis er sichtbar ist; ein Spiel, das mit einem anderen Meta-Konto gekauft wurde, braucht dieses Konto unter „Einrichtung“.")
                    if steamApp != nil {
                        note! += steamOwned == false
                            ? L(" Steam does not have it in your account either.", " Auch bei Steam gehört es nicht zu deinem Konto.")
                            : L(" If you bought it on Steam, sign in to Steam under “Setup” and check again.", " Hast du es bei Steam gekauft, melde dich unter „Einrichtung“ bei Steam an und prüfe noch einmal.")
                    }
                } else if current == .steam, steamOwned == false {
                    note = L("Steam says this game is not in the account you are signed in with. A game bought with another Steam account needs that account under “Setup”.",
                             "Steam sagt, dass dieses Spiel nicht zu dem Konto gehört, mit dem du angemeldet bist. Ein Spiel, das mit einem anderen Steam-Konto gekauft wurde, braucht dieses Konto unter „Einrichtung“.")
                }
            }
            let final = note
            let bought = metaOwned == true
            let settled = metaOwned == true || (steamOwned != nil && (metaOwned == false || metaAbsent))
            let lost = steamSignedOut
            await MainActor.run {
                self.checkingPurchase.remove(id)
                self.purchaseNote[id] = final
                self.refreshSeals()
                if lost { self.steamSignedInAs = "" }
                if firstOpen, settled { UserDefaults.standard.set(true, forKey: AppModel.sourceLookedKey(id)) }
                guard let game = self.allGames.first(where: { $0.id == id }) else { return }
                if toSteam {
                    self.chooseSource(game, .steam)
                    self.purchaseNote[id] = final
                }
                // Ein ungetestetes Spiel, das nun doch zum Konto gehört: gleich nachschlagen, woraus es besteht.
                if bought, game.draft, !game.prepared { self.prepare(game) }
            }
        }
    }

    /// Beim Öffnen der Seite eines Spiels: Ein „Nein“, das älter als zehn Minuten ist, wird noch einmal erfragt.
    /// Nicht bei einem ungetesteten Spiel, das noch nachgeschlagen wird – dort stellt `prepare` dieselbe Frage.
    func recheckPurchaseIfStale(_ game: Game) {
        guard let key = OwnershipCache.key(for: game.recipe), let record = ownership[key], !record.owned,
              Date().timeIntervalSince(record.checked) > 600, accountBlocker(for: game) == nil, !(game.draft && !game.prepared) else { return }
        checkPurchase(game, quiet: true)
    }

    // MARK: Auswahl je Spiel

    func options(for game: Game) -> GameOptions {
        options[game.id] ?? AppModel.defaultOptions(recipe: game.recipe, store: paths.store)
    }

    func setOptions(_ value: GameOptions, for game: Game) {
        options[game.id] = value
        if let data = try? JSONEncoder().encode(options) { UserDefaults.standard.set(data, forKey: "gameOptions") }
    }

    // MARK: Mods

    /// Ob die Toolchain dieses Spiels Mods dafür hat, in irgendeiner Fassung – dann steht der Schalter auf der Seite.
    func offersCoreMods(_ game: Game) -> Bool {
        toolchain(for: game)?.offersCoreMods(for: game.recipe) == true
    }

    /// Die Mods für die Fassung, die gerade gilt; `nil`, wenn sie für diese Fassung (noch) nicht portiert sind.
    func coreModsProfile(_ game: Game) -> Toolchain.CoreModsProfile? {
        toolchain(for: game)?.coreModsProfile(for: game.recipe)
    }

    /// Die Fassungen, für die es die Mods gibt, für den Hinweis bei einer anderen.
    func coreModsVersions(_ game: Game) -> [String] {
        (toolchain(for: game)?.coreModsProfiles ?? []).filter { $0.target == game.recipe.toolchain.target }.map(\.versionName)
    }

    /// Ob dieses Spiel mit Mods gebaut wird: die eigene Wahl, sonst die Vorgabe des Profils seiner Fassung.
    func coreModsOn(_ game: Game) -> Bool {
        options(for: game).coreMods ?? (coreModsProfile(game)?.defaultOn == true)
    }

    /// Die Mod-Liste für Einstellungen › Verwendete Software: aus der Toolchain eines Spiels mit Mods, sonst der neuesten.
    var modCredits: ModCredits? {
        let games = allGames.filter { offersCoreMods($0) }
        return (games.map { toolchain(for: $0) } + [toolchain]).lazy.compactMap { $0?.modCredits }.first
    }

    // MARK: Mods of a game's own toolchain (`GameMods`)

    /// The mods the game's toolchain offers; nil when it has none (or the toolchain is not on this Mac yet).
    func gameMods(_ game: Game) -> GameMods? {
        toolchain(for: game)?.gameMods()
    }

    /// The sets this game is built with: the player's choice, else the description's defaults.
    func gameModSets(_ game: Game) -> [String] {
        guard let mods = gameMods(game) else { return [] }
        return mods.known(options(for: game).gameMods ?? mods.defaultSets)
    }

    func setGameModSet(_ id: String, on: Bool, for game: Game) {
        guard let mods = gameMods(game) else { return }
        var sets = Set(gameModSets(game))
        if on { sets.insert(id) } else { sets.remove(id) }
        var next = options(for: game)
        next.gameMods = mods.known(Array(sets))
        setOptions(next, for: game)
        refreshStatus(of: game.id)
    }

    /// What a current build should carry of them: the choice, where the toolchain has such mods; else nil (not compared).
    nonisolated static func gameModsExpected(recipe: Recipe, mods: GameMods?) -> [String]? {
        guard let mods else { return nil }
        let stored = UserDefaults.standard.data(forKey: "gameOptions").flatMap { try? JSONDecoder().decode([String: GameOptions].self, from: $0) }
        return mods.known(stored?[recipe.id]?.gameMods ?? mods.defaultSets)
    }

    /// Whether the player's key for the mods' site is used for the downloads (their own choice, for all games).
    var modsKeyOn: Bool {
        get { UserDefaults.standard.bool(forKey: "modsKeyOn") }
        set { UserDefaults.standard.set(newValue, forKey: "modsKeyOn"); objectWillChange.send() }
    }

    func setCoreMods(_ on: Bool, for game: Game) {
        var next = options(for: game)
        next.coreMods = on
        setOptions(next, for: game)
        refreshStatus(of: game.id)
    }

    /// Was ein aktueller Bau an Mods tragen soll: die Wahl des Spiels, wo es für seine Fassung Mods gibt; sonst `nil`
    /// (nicht vergleichen). Liest die gespeicherte Wahl selbst, damit auch die Übersicht im Hintergrund sie kennt.
    nonisolated static func coreModsExpected(recipe: Recipe, profiles: [Toolchain.CoreModsProfile]) -> Bool? {
        guard let profile = profiles.first(where: { $0.target == recipe.toolchain.target && $0.versionCode == recipe.versionCode }) else { return nil }
        let stored = UserDefaults.standard.data(forKey: "gameOptions").flatMap { try? JSONDecoder().decode([String: GameOptions].self, from: $0) }
        return stored?[recipe.id]?.coreMods ?? profile.defaultOn
    }

    /// Bestimmt den Stand eines Spiels neu, mit dem, was gerade bekannt ist (Gerät, Toolchain, Einstellungen).
    func refreshStatus(of id: String) {
        guard var fresh = allGames.first(where: { $0.id == id }) ?? games.first(where: { $0.id == id }) else { return }
        fresh.status = GameStatus.of(recipe: fresh.recipe, store: paths.store, apps: installedApps, toolchainVersion: toolchainRevision?.forTarget(fresh.recipe.toolchain.target),
                                     pin: toolchainChoices.pin(for: fresh.recipe), bundlePrefix: bundlePrefix,
                                     otherSourceBuilds: Set(fresh.otherSourceBuilds),
                                     metalFX: metalFXExpected,
                                     coreMods: toolchain(for: fresh).flatMap { AppModel.coreModsExpected(recipe: fresh.recipe, profiles: $0.coreModsProfiles) },
                                     gameMods: AppModel.gameModsExpected(recipe: fresh.recipe, mods: toolchain(for: fresh)?.gameMods()))
        replace(fresh)
    }

    /// Wählbare Dateien, die das Rezept unter eigenem Namen anbietet – etwa eine Sprachausgabe von Fans.
    nonisolated static func extras(of recipe: Recipe) -> [RecipeFile] {
        recipe.files.filter { !$0.required && $0.locale == nil && $0.title != nil }
    }

    func inLibrary(_ file: RecipeFile, of game: Game) -> Bool {
        if case .present(let size) = paths.store.state(of: file, in: game.recipe) { return file.size == nil || file.size == size }
        return false
    }

    /// Angehakt, vom Nutzer bereitzustellen (oder aus seinem Steam-Konto zu holen), und noch nicht im Bestand.
    func missingExtras(for game: Game) -> [RecipeFile] {
        let extras = AppModel.extras(of: game.recipe)
        guard !extras.isEmpty else { return [] }
        let chosen = Set(options(for: game).optionalNames)
        return extras.filter { chosen.contains($0.name) && $0.source?.kind == .user && !inLibrary($0, of: game) }
    }

    /// Ohne eigene Wahl: was schon im Bestand liegt, bleibt gewählt; sonst die Sprache des Systems, wenn es
    /// dafür Dateien gibt. Englisch braucht bei Sprachpaketen nichts – es ist die Fassung des Spiels selbst.
    nonisolated static func defaultOptions(recipe: Recipe, store: ContentStore,
                                           preferred: [String] = Locale.preferredLanguages) -> GameOptions {
        let optional = recipe.files.filter { !$0.required }
        func present(_ f: RecipeFile) -> Bool { if case .present = store.state(of: f, in: recipe) { return true }; return false }
        var result = GameOptions()
        var locales = Set(optional.filter(present).compactMap(\.locale))
        let available = Set(optional.compactMap(\.locale))
        if locales.isEmpty {
            for language in preferred {
                let code = language.split(separator: "-").first.map(String.init) ?? language
                if let match = available.first(where: { $0 == language }) ?? available.sorted().first(where: { $0 == code || $0.hasPrefix(code + "-") }) {
                    locales.insert(match)
                    break
                }
                if code == "en" { break }
            }
        }
        result.locales = locales.sorted()
        result.optionalNames = optional.filter { $0.locale == nil && present($0) }.map(\.name).sorted()
        return result
    }

    /// Wie weit der Download eines Auftrags ist: vorhandene und angefangene Bytes gegen die bekannte Summe.
    func downloadProgress(_ job: Job) -> (done: Int64, total: Int64)? {
        var selection = FetchSelection(locales: Set(job.request.locales), optionalNames: Set(job.request.optionalNames),
                                       withheld: paths.store.withheld(for: job.recipe))
        if job.recipe.addons?.kind == .deliveredAssets, job.request.addons,
           let purchases = PurchaseRecord.load(store: paths.store, recipe: job.recipe) { selection.ownedSKUs = Set(purchases.skus) }
        var done: Int64 = 0, total: Int64 = 0
        for file in FetchPlan.wantedFiles(recipe: job.recipe, selection: selection) where file.source?.kind != .user {
            guard let size = file.size else { continue }
            total += size
            switch paths.store.state(of: file, in: job.recipe) {
            case .present(let have), .partial(let have): done += min(have, size)
            case .missing: break
            }
        }
        return total > 0 ? (done, total) : nil
    }

    var languageChoice: LanguageChoice {
        get { LanguageChoice(rawValue: languageRaw) ?? .system }
        set {
            languageRaw = newValue.rawValue
            applyLanguage()
            // Was schon als Satz im Zustand liegt (Gerät, Xcode, Toolchain), entsteht beim Prüfen neu.
            refresh()
        }
    }

    /// Stellt die Sprache ein: die gewählte, sonst die erste bevorzugte des Systems. Eine feste Wahl wird
    /// auch als `AppleLanguages` dieses Programms hinterlegt, damit die Menüs von macOS beim nächsten Start
    /// dieselbe Sprache haben.
    private func applyLanguage() {
        let choice = LanguageChoice(rawValue: languageRaw) ?? .system
        let chosen: Language
        if choice == .system {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            let system = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication,
                                                kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
            chosen = L10n.systemLanguage(preferred: system ?? Locale.preferredLanguages)
        } else {
            chosen = Language(rawValue: choice.rawValue) ?? .en
            UserDefaults.standard.set([chosen.rawValue], forKey: "AppleLanguages")
        }
        L10n.language = chosen
        language = chosen
    }

    /// Das Präfix, unter dem die Spiele installiert werden: das gewählte, sonst der Standard.
    var bundlePrefix: String {
        customBundlePrefix.isEmpty ? Toolchain.defaultBundlePrefix(freeTeam: team?.free == true ? teamId : nil) : customBundlePrefix
    }

    var teamValid: Bool { teamId.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil }
    /// Das gewählte Team, soweit Xcode es kennt.
    var team: Probe.Team? { teamCandidates.first { $0.id == teamId } }
    /// Gemerkt bis zur nächsten Änderung am Zustand (siehe `derived`): Die Übersicht fragt bei jedem Neuzeichnen
    /// danach, und jedes Mal den Ordner der Toolchains zu lesen kostet.
    var toolchain: Toolchain? {
        if let known = derived.toolchain { return known }
        let fresh = paths.toolchain()
        derived.toolchain = .some(fresh)
        return fresh
    }

    /// Das Xcode, das nur gewählt werden muss: Die Prüfung fand gar keins, oder das gewählte ist zu alt.
    var xcodeToChoose: DeveloperTools.OtherXcode? {
        xcodeText == nil || (xcodeProblem == nil && xcodeWarning != nil) ? newerXcode : nil
    }

    /// Was einer Installation im Weg steht, als Satz mit der nächsten Handlung – oder `nil`.
    func blocker(for game: Game) -> String? {
        if let why = storeBlocker { return why }
        if xcodeProblem != nil { return L("Xcode is missing. “Setup” tells you what to do.", "Xcode fehlt. Unter „Einrichtung“ steht, was zu tun ist.") }
        if toolchain == nil { return L("The toolchain is not installed yet (see “Setup”).", "Die Toolchain ist noch nicht installiert (siehe „Einrichtung“).") }
        if !teamValid { return L("The Apple team ID is still missing (see “Setup”).", "Die Apple-Team-ID fehlt noch (siehe „Einrichtung“).") }
        if device == nil { return deviceProblem ?? L("The Vision Pro is not reachable.", "Die Vision Pro ist nicht erreichbar.") }
        if let why = offlineBlocker(for: game) { return why }
        if game.draft, !game.prepared {
            // Ein Steam-Spiel des Kontos lädt „Installieren“ selbst von Steam; was dem im Weg steht, sagt `steamDraftBlocker`.
            if game.recipe.source == .steam {
                if let why = steamDraftBlocker(for: game) { return why }
            } else {
                return prepareNote[game.id] ?? L("The files of this game have not been looked up yet.", "Die Dateien dieses Spiels sind noch nicht nachgeschlagen.")
            }
        }
        if let why = accountBlocker(for: game) { return why }
        if owned(game) == .no { return notOwnedText(game) }
        if game.otherSourceInstalled { return otherSourceText(game) }
        if let why = freeAccountBlocker(for: game) { return why }
        if game.steamFetchPending {
            // Der Auftrag lädt sie selbst von Steam; es braucht nur die Anmeldung dort.
            if let why = steamBlocker(for: game) { return why }
        } else if !game.status.userProvidedMissing.isEmpty {
            return L("Files that you provide yourself are missing (see below).", "Es fehlen Dateien, die du selbst bereitstellst (siehe unten).")
        }
        if let extra = missingExtras(for: game).first {
            let name = extra.title?.text ?? extra.name
            return L("“\(name)” is ticked but not on this Mac yet (see “Optional Content”).",
                     "„\(name)“ ist angehakt, liegt aber noch nicht auf diesem Mac (siehe „Wählbare Inhalte“).")
        }
        // Ist für das Spiel eine Toolchain gewählt, wird mit keiner anderen gebaut – auch nicht, wenn sie fehlt.
        let pin = toolchainChoices.pin(for: game.recipe)
        // The game's own toolchain, named by its recipe and not fetched yet, is no obstacle: the job fetches it.
        let fetchedByJob = toolchainChoices.usesRecipeToolchain(game.recipe)
        if let arriving = toolchainArriving[game.id] {
            return L("Toolchain \(arriving.version) is being downloaded for this game.", "Toolchain \(arriving.version) wird für dieses Spiel geladen.")
        }
        if ownToolchainFetching.contains(game.id) {
            return L("This game's own toolchain is being fetched – a moment.", "Die eigene Toolchain dieses Spiels wird gerade geholt – einen Moment.")
        }
        if let pin, !fetchedByJob, paths.packager.toolchain(for: pin) == nil {
            let named = game.recipe.toolchainName(pin.name)
            return L("Toolchain \(named), chosen for this game, is no longer on this Mac. Choose one under “Toolchain” below.",
                     "Toolchain \(named), für dieses Spiel gewählt, liegt nicht mehr auf diesem Mac. Wähle unten unter „Toolchain“ eine.")
        }
        // A game with a toolchain of its own is never built with another one.
        if let t = toolchain(for: game), !t.builds(game.recipe) {
            return pin == nil ? L("This game is built with a toolchain of its own (\(game.recipe.ownToolchainTitle ?? Toolchain.kleptonKind)), which is not set up on this Mac yet.",
                                  "Dieses Spiel wird mit einer eigenen Toolchain gebaut (\(game.recipe.ownToolchainTitle ?? Toolchain.kleptonKind)), die auf diesem Mac noch nicht eingerichtet ist.")
                              : L("The toolchain chosen for this game is not the kind it is built with (see “Toolchain” below).",
                                  "Die für dieses Spiel gewählte Toolchain ist nicht die Art, mit der es gebaut wird (siehe unten unter „Toolchain“).")
        }
        // Ein Entwurf, der ohne Toolchain nachgeschlagen wurde, nennt noch keinen Mindeststand; der wird beim Anlegen
        // des Auftrags eingesetzt.
        if let t = toolchain(for: game), !game.recipe.toolchain.minCommit.isEmpty, !t.satisfies(minCommit: game.recipe.toolchain.minCommit) {
            return pin == nil ? L("This game needs a newer toolchain than the one installed.", "Dieses Spiel braucht eine neuere Toolchain als die installierte.")
                              : L("This game needs a newer toolchain than the one chosen for it (see “Toolchain” below).",
                                  "Dieses Spiel braucht eine neuere Toolchain als die dafür gewählte (siehe unten unter „Toolchain“).")
        }
        if isBusy(game.id) { return L("A job for this game is already running.", "Für dieses Spiel läuft schon ein Auftrag.") }
        // Platz für den Download, mit zwei Gigabyte Luft für Bau und Zwischenstände.
        let toLoad = game.status.bytesToDownload + game.steamFolderBytes
        if let free = freeBytes, toLoad > 0, toLoad + 2_000_000_000 > free {
            return L("Not enough free space on this Mac: \(Installer.gigabytes(toLoad)) to download, \(Installer.gigabytes(free)) free.",
                     "Auf diesem Mac ist zu wenig Platz: \(Installer.gigabytes(toLoad)) zu laden, \(Installer.gigabytes(free)) frei.")
        }
        return nil
    }

    func isBusy(_ recipeId: String) -> Bool {
        jobs.contains { $0.recipe.id == recipeId && ($0.id == runningJob || queued.contains($0.id)) }
    }

    // MARK: Lage feststellen

    /// Asked for while a check was running: that check may have read the state from before the change
    /// (a toolchain installed just now, a job just finished), so one more follows it.
    private var refreshAgain = false

    func refresh() {
        // Not dropped: the toolchain that comes with an update is unpacked while the first check after the start
        // is still running, and that check read the old one. Dropping the request left every game without its
        // "Update" until the next start of the app.
        guard !refreshing else { refreshAgain = true; return }
        // Auf der Seite der Datenverwaltung heißt „neu laden“ auch: neu zählen.
        if section == .data { scanStorage() }
        refreshing = true
        runProbe()
    }

    private func runProbe() {
        refreshAgain = false
        let paths = paths
        let prefix = bundlePrefix
        let wanted = chosenDevice.isEmpty ? nil : chosenDevice
        Task.detached(priority: .userInitiated) {
            let snapshot = Probe.run(paths: paths, bundlePrefix: prefix, preferredDevice: wanted)
            await MainActor.run {
                self.apply(snapshot)
                // `refreshing` stays set through the follow-up, so whoever waits for it sees the newest state.
                if self.refreshAgain { self.runProbe() } else { self.refreshing = false }
            }
        }
    }

    private var fetchingOwnPictures = false

    /// A game whose picture comes out of its own files (Minecraft) gets it from the files' origin before its parts
    /// are built – once; afterwards the list is read again so the tile shows it.
    func fetchOwnPictures() {
        guard !fetchingOwnPictures else { return }
        let store = paths.store
        let wanted = games.map(\.recipe).filter { $0.icon?.archive?.origin != nil && ArchiveArt.hero(recipe: $0, store: store) == nil }
        guard !wanted.isEmpty else { return }
        fetchingOwnPictures = true
        Task.detached(priority: .utility) {
            var made = false
            for recipe in wanted where await ArchiveArt.fetchFromOrigin(recipe: recipe, store: store) { made = true }
            let any = made
            await MainActor.run {
                self.fetchingOwnPictures = false
                if any { self.refresh() }
            }
        }
    }

    var deviceWatch: Task<Void, Never>?
    private var checkingDevice = false
    static let deviceWatchInterval: Duration = .seconds(10)

    /// Schaut regelmäßig nach, ob das Headset gekommen, gegangen oder auf einen anderen Weg (Kabel, WLAN)
    /// gewechselt ist. Sonst bliebe bis zum nächsten „Neu prüfen“ stehen, was beim Start galt.
    func startDeviceWatch() {
        guard deviceWatch == nil, Snapshot.directory == nil else { return }
        deviceWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: AppModel.deviceWatchInterval)
                await self?.checkDevice()
            }
        }
    }

    /// Fragt nur die Geräteliste ab (`devicectl list devices`, kein Gespräch mit dem Headset selbst). Ist ein
    /// anderes Headset da, eines dazugekommen oder weggefallen, folgt die volle Prüfung, denn dann gelten auch die
    /// installierten Spiele nicht mehr; ändert sich nur der Weg, wird nur der neu angezeigt.
    func checkDevice() async {
        guard !refreshing, !checkingDevice else { return }
        checkingDevice = true
        defer { checkingDevice = false }
        let wanted = chosenDevice.isEmpty ? nil : chosenDevice
        guard let listed = await Task.detached(priority: .utility, operation: { try? DeviceControl().devices() }).value,
              !refreshing else { return }
        let usable = listed.filter { $0.paired && $0.reachable }
        let found = usable.first { $0.udid == wanted } ?? (usable.count == 1 ? usable[0] : nil)
        if found?.udid != device?.udid || found?.developerMode != device?.developerMode
            || Set(usable.map(\.udid)) != Set(devices.map(\.udid)) {
            refresh()
            return
        }
        if found != device { device = found }
        if usable != devices { devices = usable }
    }

    private func apply(_ s: Probe.Snapshot) {
        // Vor den Spielen: daraus wird die Liste aller Spiele gebaut, und die braucht den neuen Stand des Geräts.
        installedApps = s.apps
        toolchainRevision = s.toolchainRevision
        metalFXExpected = s.metalFXExpected
        toolchainChoices = s.toolchainChoices
        games = s.games
        fetchOwnPictures()
        loadOwnCatalogEntries()
        checkStoreVersions()
        loadProblem = s.loadProblem
        device = s.device
        devices = s.devices
        deviceProblem = s.deviceProblem
        toolchainText = s.toolchainText
        toolPresent = s.toolPresent
        xcodeText = s.xcodeText
        xcodeProblem = s.xcodeProblem
        xcodeWarning = s.xcodeWarning
        newerXcode = s.newerXcode
        teamCandidates = s.teamCandidates
        freeBytes = s.freeBytes
        // Genau ein bezahltes Team: das ist es. Sonst entscheidet der Nutzer.
        let paid = s.teamCandidates.filter { !$0.free }
        if teamId.isEmpty, paid.count == 1 { teamId = paid[0].id }
        saveSnapshots = s.saves
        reloadJobs()
        ownership = OwnershipCache(store: paths.store).load()
        refreshSeals()
        installPreparedSteamGames()
        if account != .signedOut { library = MetaLibraryCache(store: paths.store).load() }
        if horizonPlus == nil { horizonPlus = HorizonPlusCache(store: paths.store).load() }
        if steamLibrary == nil { steamLibrary = SteamLibraryCache(store: paths.store).load() }
        checkOwnership()
        if filterOwned { loadLibrary() }
        if horizonPlusWanted { loadHorizonPlus() }
        if filterOwned || filterSteam { loadSteamLibrary() }
        // Beim ersten Start dorthin, wo etwas zu tun ist. Ein ausgeschaltetes Headset zählt nicht dazu.
        if device != nil || !devices.isEmpty { UserDefaults.standard.set(true, forKey: SetupAssistant.headsetSeenKey) }
        if !routed {
            routed = true
            if xcodeProblem != nil || !teamValid || toolchainText == nil { section = .setup }
            // Beim ersten Start (oder solange Grundlegendes fehlt) führt der Assistent Schritt für Schritt hindurch.
            AppDelegate.assistant.model = self
            AppDelegate.assistant.offerAtStart()
        }
    }

    func reloadJobs() {
        jobs = paths.jobs.all()
        // Wer wartet, kommt in der Reihenfolge der Liste dran, von unten nach oben – so gilt auch, was der Nutzer
        // dort umstellt, und nicht, in welcher Reihenfolge angeklickt wurde.
        let order = JobStore.runOrder(of: queued, in: jobs)
        if order != queued { queued = order }
        if selectedJob == nil || !jobs.contains(where: { $0.id == selectedJob }) { selectedJob = jobs.first?.id }
    }

    /// Fragt Meta, ob der hinterlegte Token gilt. Eine einzige Abfrage; gezeigt wird nie mehr als ja oder nein.
    func checkAccount() {
        guard account != .checking else { return }
        account = .checking
        let offlineMode = offlineMode
        Task.detached {
            let state: AccountState
            let offline: Bool
            do {
                let token = try TokenStore().read()
                if offlineMode {
                    state = .problem(L("Offline is on (see “Settings”), so Meta is not asked.", "Offline ist an (siehe „Einstellungen“), Meta wird nicht gefragt."))
                    offline = false
                } else {
                    do {
                        _ = try await MetaClient(token: token).me()
                        state = .signedIn
                        offline = false
                    } catch MetaError.transport(let why) {
                        state = .problem(L("No connection to Meta yet (\(why)). AVP Play tries again by itself.",
                                           "Noch keine Verbindung zu Meta (\(why)). AVP Play versucht es von selbst noch einmal."))
                        offline = true
                    } catch MetaError.tokenRejected(let why) {
                        state = .problem(Redaction.redact("\(MetaError.tokenRejected(why))"))
                        offline = false
                    } catch let error as MetaError {
                        // Ein Ausfall bei Meta ist keine Abmeldung: Der Token bleibt, und es wird wieder gefragt.
                        state = .problem(L("Meta is not answering properly right now. AVP Play tries again by itself.",
                                           "Meta antwortet gerade nicht richtig. AVP Play versucht es von selbst noch einmal.")
                                         + " (\(Redaction.redact("\(error)")))")
                        offline = true
                    } catch {
                        state = .problem(Redaction.redact("\(error)"))
                        offline = false
                    }
                }
            } catch {
                state = .signedOut
                offline = false
            }
            await MainActor.run {
                self.accountOffline = offline
                if offline { self.scheduleOfflineRetry() } else { self.offlineRetries = 0 }
                self.account = state
                self.checkOwnership()
                if self.filterOwned { self.loadLibrary() }
                if self.horizonPlusWanted { self.loadHorizonPlus() }
            }
        }
    }

    func signOut() {
        _ = try? TokenStore().delete()
        account = .signedOut
        OwnershipCache(store: paths.store).clear()
        ownership = [:]
        OwnershipSeal.forgetAll()
        sealedAnswers = [:]
        MetaLibraryCache(store: paths.store).clear()
        library = nil
    }

    // MARK: Metas Werkzeug

    static let toolPage = URL(string: "https://developers.meta.com/horizon/resources/publish-reference-platform-command-line-utility/")!

    /// Ein Klick: lädt das Werkzeug von Metas eigenem Server (`MetaToolFetch`, dieselbe Datei wie auf Metas Seite),
    /// prüft Metas Signatur und richtet es ein. Mitgebracht wird es nicht; ohne diesen Klick lädt die App nichts.
    func downloadTool() {
        guard toolDownload == nil else { return }
        toolWatch?.cancel()
        lookingForTool = false
        toolNote = nil
        toolDownload = MetaToolFetch.Progress(received: 0, total: MetaToolFetch.expectedBytes)
        toolDownloadTask = Task { [weak self] in
            do {
                try await MetaToolFetch.fetchAndAdopt { [weak self] p in
                    Task { @MainActor [weak self] in if self?.toolDownload != nil { self?.toolDownload = p } }
                }
                self?.toolDownload = nil
                self?.finishToolSetup(ok: true, note: nil)
            } catch is CancellationError {
                self?.toolDownload = nil
            } catch {
                self?.toolDownload = nil
                self?.finishToolSetup(ok: false, note: "\(error)")
            }
        }
    }

    func cancelToolDownload() {
        toolDownloadTask?.cancel()
        toolDownloadTask = nil
        toolDownload = nil
    }

    /// Der Ausweg, wenn der Download nicht geht: Metas Seite im Browser öffnen und danach eine Weile im Ordner
    /// „Downloads“ Ausschau halten. Sobald die Datei dort liegt, richtet die App sie ein.
    func openToolPage() {
        NSWorkspace.shared.open(AppModel.toolPage)
        toolNote = L("Download the macOS version on Meta’s page. AVP Play picks it up from your Downloads folder as soon as it is there.",
                     "Lade auf Metas Seite die Fassung für macOS. AVP Play übernimmt sie aus deinem Ordner „Downloads“, sobald sie dort liegt.")
        toolWatch?.cancel()
        lookingForTool = true
        toolWatch = Task { [weak self] in
            for _ in 0..<450 {                      // 15 Minuten
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled, !self.toolPresent else { break }
                if await self.adoptToolFromDownloads(quiet: true) { break }
            }
            self?.lookingForTool = false
        }
    }

    /// Sucht jetzt im Ordner „Downloads“ und sagt, was dabei herauskam.
    func findTool() {
        Task { await adoptToolFromDownloads(quiet: false) }
    }

    @discardableResult
    private func adoptToolFromDownloads(quiet: Bool) async -> Bool {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let outcome: (ok: Bool, note: String?) = await Task.detached {
            // macOS fragt beim ersten Zugriff auf „Downloads“ um Erlaubnis. Wurde sie verweigert, lässt sich
            // der Ordner nicht lesen – dann bleibt die Dateiauswahl, die diese Erlaubnis nicht braucht.
            guard (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil else {
                return (false, quiet ? nil : L("AVP Play is not allowed to look into your Downloads folder. Use “Choose File …” instead, or allow it under System Settings › Privacy & Security › Files and Folders.",
                                               "AVP Play darf nicht in deinen Ordner „Downloads“ sehen. Nimm stattdessen „Datei auswählen …“, oder erlaube es unter Systemeinstellungen › Datenschutz & Sicherheit › Dateien und Ordner."))
            }
            let candidates = MetaTool.downloads(in: folder)
            guard !candidates.isEmpty else {
                return (false, quiet ? nil : L("There is no file named “ovr-platform-util” in your Downloads folder yet.",
                                               "In deinem Ordner „Downloads“ liegt noch keine Datei namens „ovr-platform-util“."))
            }
            var problem = ""
            for file in candidates {
                do {
                    try MetaTool.adopt(from: file)
                    return (true, nil)
                } catch { problem = "\(error)" }
            }
            return (false, problem)
        }.value
        finishToolSetup(ok: outcome.ok, note: outcome.note)
        return outcome.ok
    }

    /// Richtet eine vom Nutzer gewählte Datei ein.
    func adoptTool(from file: URL) {
        Task {
            let problem: String? = await Task.detached {
                do { try MetaTool.adopt(from: file); return nil } catch { return "\(error)" }
            }.value
            finishToolSetup(ok: problem == nil, note: problem)
        }
    }

    private func finishToolSetup(ok: Bool, note: String?) {
        if ok {
            toolWatch?.cancel()
            lookingForTool = false
            toolPresent = true
            toolNote = L("Meta’s tool is set up. You can sign in now.", "Metas Werkzeug ist eingerichtet. Du kannst dich jetzt anmelden.")
        } else if let note {
            toolNote = note
        }
    }

    // MARK: Dateien des Nutzers übernehmen

    /// Sucht in einem vom Nutzer gewählten Ordner nach den Dateien und Ordnern, die das Rezept verlangt.
    func adopt(_ game: Game, from folder: URL) {
        let paths = paths
        notice = L("Searching the folder …", "Ordner wird durchsucht …")
        Task.detached {
            var found: [String] = []
            var problem: String?
            do {
                let r = try Adopter(store: paths.store).adopt(recipe: game.recipe, from: [folder])
                found += r.adopted
                if !r.mismatched.isEmpty { problem = L("Not the expected version: \(r.mismatched.joined(separator: ", "))", "Nicht die erwartete Fassung: \(r.mismatched.joined(separator: ", "))") }
                if !(game.recipe.trees ?? []).isEmpty {
                    found += try TreeStore(store: paths.store).adopt(recipe: game.recipe, from: [folder]).adopted
                }
            } catch {
                problem = "\(error)"
            }
            let text = problem ?? (found.isEmpty ? L("Nothing matching was found in this folder.", "In diesem Ordner wurde nichts Passendes gefunden.")
                                                 : L("Added: \(found.joined(separator: ", "))", "Übernommen: \(found.joined(separator: ", "))"))
            await MainActor.run {
                self.notice = text
                self.refresh()
            }
        }
    }

    // MARK: Toolchain

    /// Das Programmpaket bringt eine Toolchain mit. Ist keine installiert oder nur eine ältere, wird die
    /// mitgelieferte installiert – geprüft wie jedes andere Paket (Größe, Prüfsumme, Inhalt).
    func installBundledToolchainIfNewer() {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("toolchain", isDirectory: true),
              let archive = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
                  .first(where: { $0.lastPathComponent.hasSuffix(".tar.gz") }) else { return }
        let paths = paths
        Task.detached {
            guard let bundled = Paths.manifest(beside: archive) else { return }
            // Derselbe Stand mit neuer Angabe, welche Spiele er betrifft, wird übernommen (nur die Beschreibung).
            if let installed = paths.packager.installed().first?.manifest, installed.version >= bundled.version,
               !installed.sameStateOtherScope(as: bundled) {
                await MainActor.run { self.removeOlderToolchainsAutomatically() }
                return
            }
            let text: String
            do {
                let t = try paths.packager.install(archive: archive)
                text = L("Toolchain version \(t.version()) has been installed.", "Toolchain Version \(t.version()) wurde installiert.")
            } catch {
                text = L("The toolchain that comes with this app could not be installed: \(error)",
                         "Die mitgelieferte Toolchain konnte nicht installiert werden: \(error)")
            }
            await MainActor.run {
                self.notice = text
                self.refresh()
                self.removeOlderToolchainsAutomatically()
            }
        }
    }

    /// Räumt ältere Toolchains weg, ohne dass jemand darum bitten muss: nach dem Start, nach dem Installieren einer
    /// neueren und nach jedem Auftrag. In der neuesten fällt dabei weg, was Spiele beim Bauen hinterlassen haben,
    /// deren letzter Bau über eine Woche her ist. Eine Toolchain wächst mit jedem gebauten Spiel um Gigabytes, und gebaut wird
    /// immer mit der neuesten – die älteren braucht nur noch ein Auftrag, der gerade wartet oder läuft. Baut oder
    /// kopiert gerade irgendein AVP-Play-Prozess (auch der Hintergrunddienst), passiert nichts; der nächste Anlass
    /// holt es nach.
    nonisolated static let buildLeftoverAge: TimeInterval = 7 * 24 * 3600

    func removeOlderToolchainsAutomatically() {
        guard autoRemoveOldToolchains, runningJob == nil else { return }
        let right = removeBuildLeftoversAfterInstall
        tidyToolchains(leftoversAge: right ? 0 : AppModel.buildLeftoverAge, everyToolchain: right, removeOlder: true, manual: false)
    }

    /// The button "Clean up once now" under the toolchain settings: the build leftovers of every game in every kept
    /// toolchain, at once, whatever the options say. Older toolchains go too only while their automatic removal is on
    /// (whoever turned it off keeps them on purpose). Says what happened, also when there was nothing to do.
    func cleanUpBuildLeftoversNow() {
        guard runningJob == nil else {
            notice = L("A job is running; clean up once it is done.", "Ein Auftrag läuft; räume auf, wenn er fertig ist.")
            return
        }
        tidyToolchains(leftoversAge: 0, everyToolchain: true, removeOlder: autoRemoveOldToolchains, manual: true)
    }

    private func tidyToolchains(leftoversAge: TimeInterval, everyToolchain: Bool, removeOlder: Bool, manual: Bool) {
        let paths = paths
        let active = jobs.filter { $0.state == .waiting || $0.state == .running }
        // Was für ein Spiel gewählt ist oder gerade für eines geladen wird, bleibt wie das, womit ein Auftrag begann.
        let open = Set(active.map(\.toolchainCommit)).union(keptToolchainCommits), busy = Set(active.map(\.recipe.toolchain.target))
        // Die Kopie des APK heißt nicht bei jedem Spiel wie sein Target; den Namen kennt das Rezept.
        var apkNames: [String: String] = [:]
        for recipe in games.map(\.recipe) + jobs.map(\.recipe) {
            if let name = recipe.files.first(where: { $0.role == "apk" })?.localName { apkNames[recipe.toolchain.target] = name }
        }
        if manual { notice = L("Cleaning up the toolchains …", "Toolchains werden aufgeräumt …") }
        Task.detached(priority: manual ? .userInitiated : .utility) {
            guard let cleared = paths.packager.pruneWhenIdle(protecting: open, removeOlder: removeOlder,
                                                             leftoversOlderThan: leftoversAge,
                                                             inEveryToolchain: everyToolchain,
                                                             apkNames: apkNames, busyTargets: busy) else {
                if manual {
                    await MainActor.run {
                        self.notice = L("Another AVP Play process is building or copying right now; clean up once it is done.",
                                        "Ein anderer AVP-Play-Prozess baut oder kopiert gerade; räume auf, wenn er fertig ist.")
                    }
                }
                return
            }
            guard !cleared.isEmpty else {
                if manual {
                    await MainActor.run {
                        self.notice = L("Nothing to clean up: no toolchain holds build leftovers.",
                                        "Nichts aufzuräumen: Keine Toolchain hält Bau-Reste.")
                        self.scanStorage()
                    }
                }
                return
            }
            var parts: [String] = []
            if !cleared.toolchains.isEmpty {
                let names = cleared.toolchains.map { String($0.version) }.joined(separator: ", ")
                parts.append(cleared.toolchains.count == 1
                    ? L("an older toolchain (version \(names))", "eine ältere Toolchain (Version \(names))")
                    : L("\(cleared.toolchains.count) older toolchains (versions \(names))", "\(cleared.toolchains.count) ältere Toolchains (Versionen \(names))"))
            }
            if !cleared.games.isEmpty, leftoversAge == 0 {
                parts.append(cleared.games.count == 1
                    ? L("the build leftovers of one game", "die Bau-Reste eines Spiels")
                    : L("the build leftovers of \(cleared.games.count) games", "die Bau-Reste von \(cleared.games.count) Spielen"))
            } else if !cleared.games.isEmpty {
                parts.append(cleared.games.count == 1
                    ? L("the build leftovers of one game built more than a week ago", "die Bau-Reste eines Spiels, das vor über einer Woche gebaut wurde")
                    : L("the build leftovers of \(cleared.games.count) games built more than a week ago", "die Bau-Reste von \(cleared.games.count) Spielen, die vor über einer Woche gebaut wurden"))
            }
            let what = parts.joined(separator: L(" and ", " und "))
            await MainActor.run {
                self.notice = L("Tidied up: \(what) removed from this Mac. Nothing on the Vision Pro or among the downloads was touched.",
                                "Aufgeräumt: \(what) von diesem Mac entfernt. Vision Pro und Downloads sind unberührt.")
                self.scanStorage()
            }
        }
    }

    func installToolchain(archive: URL) {
        let paths = paths
        notice = L("Checking and unpacking the toolchain package …", "Toolchain-Paket wird geprüft und entpackt …")
        Task.detached {
            let text: String
            do {
                let t = try paths.packager.install(archive: archive)
                text = L("Toolchain version \(t.version()) is installed.", "Toolchain Version \(t.version()) ist installiert.")
            } catch {
                text = "\(error)"
            }
            await MainActor.run {
                self.notice = text
                self.refresh()
            }
        }
    }

    /// Warum nicht installiert wird, solange dasselbe Spiel aus der anderen Kaufquelle auf dem Gerät liegt.
    func otherSourceText(_ game: Game) -> String {
        let new = AppModel.name(game.recipe.source), old = game.recipe.source == .steam ? "Meta" : "Steam"
        return L("The \(old) version of this game is on the Vision Pro. The \(new) version is a different build with its own files and its own saved games and cannot be installed over it. Remove the game on the headset first (press and hold its icon, “Remove App”). Note: removing the app also deletes the saved games of the \(old) version on the headset. Copies of them that this app has already fetched stay on this Mac.",
                 "Auf der Vision Pro liegt die \(old)-Fassung dieses Spiels. Die \(new)-Fassung ist ein anderer Stand mit eigenen Dateien und eigenen Spielständen und lässt sich nicht darüber installieren. Entferne das Spiel zuerst auf dem Headset (Symbol gedrückt halten, „App entfernen“). Achtung: Beim Entfernen löscht das Headset auch die Spielstände der \(old)-Fassung. Kopien davon, die diese App schon geholt hat, bleiben auf diesem Mac.")
    }

    // MARK: Aufträge

    func install(_ game: Game) {
        guard blocker(for: game) == nil else { return }
        // Ein Steam-Spiel, dessen Dateien noch nicht von Steam geladen sind: erst laden und den Entwurf schreiben, dann
        // – sobald er gelesen ist – wie jedes andere Spiel bauen und installieren.
        if steamDraftApp(game) != nil { prepareFromSteam(game, thenInstall: true); return }
        enqueue(game, steps: InstallStep.allCases)
    }

    /// Was dem bloßen Laden im Weg steht. Es braucht nur, was mit den Dateien zu tun hat: den Ordner für Downloads,
    /// das Konto, bei dem das Spiel gekauft ist, und Platz. Xcode, Toolchain, Apple-Team und Vision Pro spielen
    /// keine Rolle – wer die noch nicht hat, kann schon laden und später bauen.
    func downloadBlocker(for game: Game) -> String? {
        if let why = storeBlocker { return why }
        if isOffline(game) { return offlineText }
        if game.draft, !game.prepared {
            if game.recipe.source == .steam {
                if let why = steamDraftBlocker(for: game) { return why }
            } else {
                return prepareNote[game.id] ?? L("The files of this game have not been looked up yet.", "Die Dateien dieses Spiels sind noch nicht nachgeschlagen.")
            }
        }
        if let why = accountBlocker(for: game) { return why }
        if game.steamFetchPending, let why = steamBlocker(for: game) { return why }
        if owned(game) == .no { return notOwnedText(game) }
        if isBusy(game.id) { return L("A job for this game is already running.", "Für dieses Spiel läuft schon ein Auftrag.") }
        let toLoad = game.status.bytesToDownload + game.steamFolderBytes
        if let free = freeBytes, toLoad + 2_000_000_000 > free {
            return L("Not enough free space on this Mac: \(Installer.gigabytes(toLoad)) to download, \(Installer.gigabytes(free)) free.",
                     "Auf diesem Mac ist zu wenig Platz: \(Installer.gigabytes(toLoad)) zu laden, \(Installer.gigabytes(free)) frei.")
        }
        return nil
    }

    /// Ob es für das Spiel etwas gibt, das das Programm selbst laden kann und das noch fehlt. Gezählt werden die
    /// Dateien, nicht ihre Größe: bei einem nachgeschlagenen Spiel aus dem Meta-Store kennt die vorab niemand.
    func hasDownloads(_ game: Game) -> Bool {
        game.status.filesToDownload > 0 || game.status.bytesToDownload > 0 || steamDraftApp(game) != nil || game.partsToBuild
            || game.steamFetchPending
    }

    /// Wie viel für das Spiel noch zu laden ist, in Worten – bei einem Steam-Spiel, das noch nicht geladen ist, die
    /// Größe seiner Android-Fassung laut Steam.
    func downloadSizeText(_ game: Game) -> String {
        if let app = steamDraftApp(game) { return Installer.gigabytes(app.bytes) }
        if game.status.bytesToDownload + game.steamFolderBytes > 0 {
            return Installer.gigabytes(game.status.bytesToDownload + game.steamFolderBytes)
        }
        if game.steamFetchPending { return L("From your Steam purchase", "Aus deinem Steam-Kauf") }
        // Spielteile, die hier gebaut werden: Ihre Größe kennt vorab niemand; was der Bau braucht, sagt die Seite des Spiels.
        if game.partsToBuild, game.status.filesToDownload == 0 { return L("Game parts, built on this Mac", "Spielteile, auf diesem Mac gebaut") }
        return game.status.filesToDownload == 1 ? L("One file", "Eine Datei") : L("\(game.status.filesToDownload) files", "\(game.status.filesToDownload) Dateien")
    }

    /// Lädt die Dateien des Spiels, ohne es zu bauen oder zu installieren.
    func download(_ game: Game) {
        guard hasDownloads(game), downloadBlocker(for: game) == nil else { return }
        if steamDraftApp(game) != nil { prepareFromSteam(game, thenInstall: false); return }
        enqueue(game, steps: InstallStep.download)
    }

    /// Was dem Abgleich der Zusatzinhalte im Weg steht. Anders als eine Installation braucht er kein Xcode und
    /// kein Apple-Team – aber das Spiel muss schon auf dem Gerät sein.
    func syncBlocker(for game: Game) -> String? {
        if let why = storeBlocker { return why }
        if toolchain == nil { return L("The toolchain is not installed yet (see “Setup”).", "Die Toolchain ist noch nicht installiert (siehe „Einrichtung“).") }
        if device == nil { return deviceProblem ?? L("The Vision Pro is not reachable.", "Die Vision Pro ist nicht erreichbar.") }
        if !game.installed { return L("Install the game first – this only adds to a game that is on the Vision Pro.", "Erst das Spiel installieren – das hier ergänzt nur ein Spiel, das schon auf der Vision Pro ist.") }
        if isOffline(game) { return offlineText }
        if game.needsSteamAccount ? !steamSignedIn : account != .signedIn {
            return game.needsSteamAccount ? L("Sign in to Steam first (see “Setup”).", "Erst bei Steam anmelden (siehe „Einrichtung“).")
                                          : L("Sign in to Meta first (see “Setup”).", "Erst bei Meta anmelden (siehe „Einrichtung“).")
        }
        if owned(game) == .no { return notOwnedText(game) }
        if isBusy(game.id) { return L("A job for this game is already running.", "Für dieses Spiel läuft schon ein Auftrag.") }
        return nil
    }

    /// Fragt Meta neu, welche Zusatzinhalte gekauft sind, lädt die fehlenden und legt sie zum installierten Spiel –
    /// ohne es neu zu bauen.
    func syncAddons(_ game: Game) {
        guard game.recipe.addons != nil, syncBlocker(for: game) == nil else { return }
        enqueue(game, steps: InstallStep.addonSync, addons: true)
    }

    /// Was dem Nachreichen gewählter Inhalte im Weg steht. Wie beim Abgleich der Zusatzinhalte braucht es weder Xcode
    /// noch ein Apple-Team – aber das Spiel muss schon auf dem Gerät sein.
    func extrasBlocker(for game: Game) -> String? {
        if let why = storeBlocker { return why }
        if toolchain == nil { return L("The toolchain is not installed yet (see “Setup”).", "Die Toolchain ist noch nicht installiert (siehe „Einrichtung“).") }
        if device == nil { return deviceProblem ?? L("The Vision Pro is not reachable.", "Die Vision Pro ist nicht erreichbar.") }
        if !game.installed { return L("Install the game first – this only adds to a game that is on the Vision Pro.", "Erst das Spiel installieren – das hier ergänzt nur ein Spiel, das schon auf der Vision Pro ist.") }
        if isBusy(game.id) { return L("A job for this game is already running.", "Für dieses Spiel läuft schon ein Auftrag.") }
        return nil
    }

    /// Löscht eine wählbare Datei aus dem Bestand auf diesem Mac. Auf dem Gerät ändert das nichts.
    func removeFromLibrary(_ file: RecipeFile, of game: Game) {
        guard !isBusy(game.id), !steamBusy.contains(game.id) else { return }
        do {
            try FileManager.default.removeItem(at: paths.store.url(for: file, in: game.recipe))
            notice = L("“\(file.title?.text ?? file.name)” has been removed from this Mac.", "„\(file.title?.text ?? file.name)“ wurde von diesem Mac entfernt.")
        } catch {
            notice = "\(error.localizedDescription)"
        }
        refresh()
    }

    /// Gleicht die wählbaren Inhalte mit dem installierten Spiel ab, ohne es neu zu bauen: Gewähltes, das im Bestand
    /// liegt, wird kopiert; Abgewähltes, das sich vom Gerät nehmen lässt, wird dort geleert.
    func syncExtras(_ game: Game) {
        guard extrasBlocker(for: game) == nil, missingExtras(for: game).isEmpty else { return }
        enqueue(game, steps: InstallStep.contentSync)
    }

    /// - Parameter show: zur Seite „Aufträge“ wechseln und den neuen Auftrag zeigen. Ein Sammelauftrag tut das
    ///   einmal am Ende, nicht für jedes Spiel.
    func enqueue(_ game: Game, steps: [InstallStep], addons: Bool? = nil, show: Bool = true) {
        // A draft whose files have not been looked up (a Steam game not loaded from Steam yet) has no APK and no
        // target: its job could only stop at the build. Whoever gets here with one has skipped the lookup (avp-play #144).
        guard game.prepared else {
            notice = L("\(game.recipe.title): its files have not been looked up yet, so it cannot be queued.",
                       "\(game.recipe.title): Die Dateien sind noch nicht nachgeschlagen, deshalb lässt es sich nicht einreihen.")
            return
        }
        // Nur wer baut oder aufs Gerät kopiert, braucht die Toolchain.
        let downloadOnly = steps == InstallStep.download
        let toolchain = toolchain(for: game)
        // The game's own toolchain may not be on this Mac yet; the job fetches it to this place.
        let ownToolchain = toolchainChoices.usesRecipeToolchain(game.recipe) ? ExternalToolchains().directory(for: game.recipe)?.path : nil
        guard toolchain != nil || ownToolchain != nil || downloadOnly else { return }
        // Ein Entwurf, der ohne Toolchain nachgeschlagen wurde: Jetzt, wo gebaut wird, steht fest, mit welchem Stand.
        var recipe = game.recipe
        if game.draft, recipe.toolchain.minCommit.isEmpty, !downloadOnly, let toolchain {
            recipe = DraftRecipe.retargeted(recipe, target: recipe.toolchain.target, minCommit: toolchain.commit())
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            try? encoder.encode(recipe).write(to: draftsDirectory.appendingPathComponent("\(recipe.id).json"), options: .atomic)
        }
        var request = InstallRequest(toolchain: toolchain?.root.path ?? ownToolchain ?? "")
        if downloadOnly { request.downloadOnly = true }
        request.team = teamId
        request.device = device?.udid
        // Ein Spiel aus Steam: Valves Werkzeug fragt und lädt mit der Anmeldung dieses Kontos. Eine Sonderapp mit
        // Spieldaten aus Steam (Portal) lädt so, was ihr fehlt – gefragt wird dort nichts.
        if SteamFetcher.fetchesInJob(recipe), !steamAccount.isEmpty { request.steamAccount = steamAccount }
        // A builder folder chosen by hand for this game's parts (`avpplay builder use`), instead of the recipe's.
        if recipe.builder != nil { request.builder = BuilderChoices.load().games[recipe.id] }
        if !game.otherSourceBuilds.isEmpty { request.otherSourceBuilds = game.otherSourceBuilds }
        let chosen = options(for: game)
        request.locales = chosen.locales
        request.optionalNames = chosen.optionalNames
        request.addons = addons ?? chosen.addons
        request.offline = chosen.offline
        // Nur eine Installation spielt Spielstände zurück; ein Abgleich von Inhalten rührt sie nicht an.
        if steps.contains(.build) { request.restoreSaves = chosen.restoreSaves ?? true }
        if steps.contains(.build) {
            request.controllerMode = surrealSupport ? controllerMode : .standard
            if !surrealSupport { request.surrealSupport = false }
        }
        // Die Mods: wie für das Spiel gewählt. Gibt es sie für diese Fassung nicht, baut der Auftrag ohne sie und sagt es.
        if steps.contains(.build), chosen.coreMods ?? (coreModsProfile(game)?.defaultOn == true) { request.coreMods = true }
        // The mod sets of the game's own toolchain, and whether the player's key fetches their files.
        if steps.contains(.build), gameMods(game) != nil {
            request.gameMods = gameModSets(game)
            if modsKeyOn { request.modsKey = true }
        }
        if steps.contains(.build), metalFXUpscaling {
            request.metalFX = true
            request.resolution = metalFXResolution
        }
        // Ein eigenes Präfix oder das eines kostenlosen Teams: dann steht die Kennung im Auftrag.
        let prefix = bundlePrefix
        if prefix != Toolchain.defaultBundlePrefix() { request.bundleId = "\(prefix).\(game.recipe.toolchain.target)" }
        // Was dieses Programm installiert, ist immer die eigentliche Installation – auch nach einem neuen Präfix.
        request.live = true
        do {
            // Eingefroren wird der Stand, mit dem der Auftrag beginnt. Seinen Platz in der Reihe bekommt er dabei.
            // A game's own toolchain that the job has yet to fetch is in the state the recipe pins.
            let frozen = toolchain?.commit() ?? Job.toolchainCommit(recipe: recipe, toolchain: request.toolchain) ?? ""
            let job = try paths.jobs.enqueue(Job(recipe: recipe, request: request, steps: steps, toolchainCommit: frozen))
            queued.append(job.id)
            reloadJobs()
            if show {
                selectedJob = job.id
                section = .jobs
            }
            pump()
        } catch {
            notice = "\(error)"
        }
    }

    /// Spiele, für die es eine neuere Fassung gibt und denen nichts im Weg steht.
    /// Gemerkt bis zur nächsten Änderung am Zustand (siehe `derived`).
    var updatable: [Game] {
        if let known = derived.updatable { return known }
        let fresh = games.filter { game in
            // Ein Bau aus einer bearbeiteten Arbeitskopie, die für das Spiel nicht gewählt ist, wird nicht im
            // Sammelauftrag ersetzt: Das entscheidet der Nutzer auf der Seite des Spiels.
            if game.status.builtWith?.modified == true, toolchainChoices.pin(for: game.recipe) == nil { return false }
            switch game.status.onDevice {
            case .olderToolchain, .olderGame, .unstamped: return blocker(for: game) == nil
            case .current, .notInstalled, .unknown, .otherSource: return false
            }
        }
        derived.updatable = fresh
        return fresh
    }

    /// Legt für jedes aktualisierbare Spiel einen Auftrag an; sie laufen nacheinander.
    func updateAll() {
        let list = updatable
        for game in list { install(game) }
        if let first = list.first, let job = jobs.first(where: { $0.recipe.id == first.id }) { selectedJob = job.id }
    }

    /// Löscht, was dieses Programm für ein Spiel auf dem Mac abgelegt hat. Auf dem Gerät ändert sich nichts.
    func removeFiles(_ game: Game) {
        guard !isBusy(game.id) else { return }
        let directory = paths.store.directory(for: game.recipe)
        // Bei einem Spiel, dessen Teile hier gebaut werden, auch der Arbeitsordner des Baus: Er ist der größere Teil.
        let builders = PartsBuilders()
        let buildFolders = game.recipe.builder == nil ? [] : [builders.work(for: game.recipe), builders.root.appendingPathComponent("out/\(game.recipe.id)", isDirectory: true)]
        notice = L("Removing files …", "Dateien werden entfernt …")
        Task.detached {
            let problem: String?
            do {
                for folder in buildFolders { try? FileManager.default.removeItem(at: folder) }
                if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
                problem = nil
            } catch {
                problem = "\(error.localizedDescription)"
            }
            await MainActor.run {
                self.notice = problem ?? L("The files of \(game.recipe.title) have been removed from this Mac.",
                                           "Die Dateien von \(game.recipe.title) wurden von diesem Mac entfernt.")
                self.refresh()
            }
        }
    }

    func resume(_ job: Job) {
        guard job.id != runningJob, !queued.contains(job.id) else { return }
        // Fortsetzen heißt sich anstellen. Der Platz steht im Auftrag selbst, damit Liste und Ablauf dasselbe sagen.
        // Offline gilt, wie es jetzt eingestellt ist: Wer es ausschaltet, damit Fehlendes geladen wird, setzt danach fort.
        if var stored = try? paths.jobs.load(job.id) {
            stored.request.offline = options[stored.recipe.id]?.offline
            _ = try? paths.jobs.enqueue(stored)
        }
        queued.append(job.id)
        reloadJobs()
        pump()
    }

    /// Hält einen Auftrag an. Läuft gerade ein Schritt, endet der Auftrag danach; Downloads brechen sofort ab.
    /// Geladene Dateien und Daten auf dem Gerät bleiben in jedem Fall erhalten.
    func cancel(_ job: Job) {
        if job.id == runningJob {
            stopRequested.insert(job.id)
            runningTask?.cancel()
            append(job.id, L("Cancel requested – the current step will finish first.", "Abbruch angefordert – der laufende Schritt wird noch beendet."))
        } else {
            queued.removeAll { $0 == job.id }
            _ = try? JobRunner(store: paths.jobs).cancel(job.id)
            closeLog(job.id)
            reloadJobs()
        }
    }

    /// Wie viele Zeilen eines Verlaufs im Speicher bleiben. Gezeigt werden ohnehin nur die letzten (siehe
    /// `LogView`); vollständig steht er in der Datei.
    static let logLinesKept = 1000

    func log(for id: String) -> [String] { logTail(for: id).lines }

    /// Das Ende des Verlaufs eines Auftrags und wie viele Zeilen er insgesamt hat.
    func logTail(for id: String) -> LogTail {
        if let tail = logs[id] { return tail }
        let text = (try? String(contentsOf: paths.logURL(job: id), encoding: .utf8)) ?? ""
        let lines = text.split(separator: "\n")
        return LogTail(lines: lines.suffix(AppModel.logLinesKept).map(String.init), total: lines.count)
    }

    private func append(_ id: String, _ line: String) {
        let clean = Redaction.redact(line)
        var tail = logTail(for: id)
        tail.lines.append(clean)
        tail.total += 1
        // In Schüben kürzen, nicht bei jeder Zeile.
        if tail.lines.count > AppModel.logLinesKept + 200 { tail.lines.removeFirst(tail.lines.count - AppModel.logLinesKept) }
        logs[id] = tail
        // Die Datei bleibt offen, solange der Auftrag läuft (siehe `closeLog`).
        logFiles.write(clean, id: id, to: paths.logURL(job: id))
    }

    /// Schließt die Verlaufsdatei eines Auftrags, falls sie offen ist – am Ende des Laufs, und vorsorglich überall,
    /// wo ein Auftrag aus dem Lauf oder der Liste verschwindet. Mehrfach zu rufen schadet nicht.
    func closeLog(_ id: String) {
        logFiles.close(id)
    }

    /// Beim Beenden des Programms: alle Verlaufsdateien schließen.
    func closeAllLogs() {
        logFiles.closeAll()
    }

    /// Nach einer Zeile, die einen neuen Schritt meldet: nur diesen Auftrag neu lesen, nicht alle.
    private func reloadJob(_ id: String) {
        guard let fresh = try? paths.jobs.load(id), let i = jobs.firstIndex(where: { $0.id == id }) else { return reloadJobs() }
        if jobs[i] != fresh { jobs[i] = fresh }
    }

    /// Es läuft immer nur ein Auftrag: alle bauen im selben Toolchain-Ordner und sprechen dasselbe Gerät an.
    func pump() {
        guard runningTask == nil, let id = queued.first else { return }
        queued.removeFirst()
        guard let job = try? paths.jobs.load(id) else { closeLog(id); return pump() }
        runningJob = id
        // Der Mac soll nicht einschlafen, während geladen, gebaut oder kopiert wird.
        if awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .suddenTerminationDisabled],
                                                          reason: "Installing a game on Apple Vision Pro")
        }
        // A game whose parts are built on this Mac runs the game itself for a few minutes of that build, and it
        // cannot while the screen is locked. Keeping the display awake keeps the idle lock away for the whole job
        // (a lock by hand still happens; the builder then waits for the unlock).
        if job.recipe.builder != nil, displayAwake == nil {
            displayAwake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
                                                                 reason: "Building a game's parts: the game runs on this Mac for a moment")
        }
        askForNotifications()
        let paths = paths
        let (lines, feed) = AsyncStream<String>.makeStream()
        let reader = Task { @MainActor in
            for await line in lines {
                self.append(id, line)
                if line.hasPrefix("[") { self.reloadJob(id) }
            }
        }
        let metaTool = Probe.metaToolURL
        let drafts = draftsDirectory
        // AVP Play Remote baut sich aus ihrem Quellcode, nicht mit der Toolchain.
        let companion = CompanionApp.isCompanion(job.recipe)
            ? CompanionInstaller(recipe: job.recipe, request: job.request, report: { feed.yield("    " + $0) }) : nil
        runningTask = Task.detached {
            var installer = Installer(recipe: job.recipe, request: job.request, store: paths.store,
                                      progress: { p in Task { @MainActor in
                                          // Die Verbindungsart kommt einmal am Anfang; die Meldungen danach tragen sie nicht.
                                          var p = p
                                          if p.via == nil { p.via = self.copyProgress[id]?.via }
                                          self.copyProgress[id] = p
                                      } },
                                      report: { feed.yield("    " + $0) })
            installer.metaTool = metaTool
            let now = companion != nil ? job.toolchainCommit : job.currentToolchainCommit() ?? L("unknown", "unbekannt")
            do {
                _ = try await JobRunner(store: paths.jobs).run(job, currentToolchain: now, log: { feed.yield($0) }) { step, _ in
                    try Task.checkCancellation()
                    if let companion { try await companion.perform(step) } else { try await installer.perform(step) }
                }
                feed.yield(job.isDownloadOnly
                    ? L("Done: the files of \(job.recipe.title) are on this Mac. Once everything under “Setup” is in place, “Install” builds the game and puts it on the Vision Pro – without downloading again.",
                        "Fertig: Die Dateien von \(job.recipe.title) liegen auf diesem Mac. Sobald unter „Einrichtung“ alles beisammen ist, baut „Installieren“ das Spiel und bringt es auf die Vision Pro – ohne noch einmal zu laden.")
                    : job.isAddonSync
                    ? L("Done: the add-on content of \(job.recipe.title) is up to date. If the game is running, quit it and start it again so that it sees the new content.",
                        "Fertig: Die Zusatzinhalte von \(job.recipe.title) sind auf dem Stand. Läuft das Spiel gerade, beende es und starte es neu, damit es die neuen Inhalte sieht.")
                    : L("Done: \(job.recipe.title) is ready on the device.", "Fertig: \(job.recipe.title) ist auf dem Gerät bereit."))
            } catch is CancellationError {
                feed.yield(L("Stopped.", "Angehalten."))
            } catch {
                feed.yield(L("Stopped: \(error)", "Angehalten: \(error)"))
                if AccountBuild.isNotEntitled(error) {
                    await self.retryWithAccountBuild(job, tool: metaTool, drafts: drafts, log: { feed.yield($0) })
                }
            }
            feed.finish()
            await reader.value
            await MainActor.run { self.finished(id) }
        }
    }

    /// Ein Entwurf, dessen Build Metas Werkzeug mit „Not entitled to download“ ablehnt: Nennt Meta dem Konto einen
    /// anderen Build, wird der Entwurf für ihn neu geschrieben und ein neuer Auftrag mit denselben Schritten angelegt.
    /// Höchstens einmal je Build – der neue Auftrag lädt den Build des Kontos, für den es keinen anderen mehr gibt.
    nonisolated private func retryWithAccountBuild(_ job: Job, tool: URL, drafts: URL, log: @escaping @Sendable (String) -> Void) async {
        guard job.recipe.source != .steam, DraftRecipe.appId(of: job.recipe.id) != nil else { return }
        do {
            let token = try TokenStore().read(account: job.request.account)
            guard let recipe = try await AccountBuild.redraft(job.recipe, tool: tool, token: token, client: MetaClient(token: token),
                                                              say: { log("    " + $0) }) else {
                log(L("Meta names no other build of \(job.recipe.title) for your account.",
                      "Meta nennt deinem Konto keinen anderen Build von \(job.recipe.title)."))
                return
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            try encoder.encode(recipe).write(to: drafts.appendingPathComponent("\(recipe.id).json"), options: .atomic)
            try await MainActor.run {
                let next = try self.paths.jobs.enqueue(Job(recipe: recipe, request: job.request, steps: job.steps, toolchainCommit: job.toolchainCommit))
                self.queued.append(next.id)
                self.reloadJobs()
            }
            log(L("Build \(job.recipe.versionName) isn't delivered to your account. A new job for build \(recipe.versionName), the one Meta names for your account, is queued.",
                  "Build \(job.recipe.versionName) wird deinem Konto nicht ausgeliefert. Ein neuer Auftrag für Build \(recipe.versionName), den Meta deinem Konto nennt, ist angelegt."))
        } catch {
            log(L("Looking up the build of your account didn't work: \(Redaction.redact("\(error)"))",
                  "Den Build deines Kontos nachzuschlagen hat nicht geklappt: \(Redaction.redact("\(error)"))"))
        }
    }

    private func finished(_ id: String) {
        let cancelled = stopRequested.remove(id) != nil
        if cancelled { _ = try? JobRunner(store: paths.jobs).cancel(id) }
        closeLog(id)
        if let token = displayAwake {
            ProcessInfo.processInfo.endActivity(token)
            displayAwake = nil
        }
        runningTask = nil
        runningJob = nil
        copyProgress[id] = nil
        if !cancelled, let job = try? paths.jobs.load(id) {
            notify(job)
            if job.state == .finished, !job.isDownloadOnly, !job.isAddonSync, !CompanionApp.isCompanion(job.recipe) { reportInstall(job.recipe) }
        }
        reportUsage()
        refresh()
        pump()
        removeOlderToolchainsAutomatically()
        if runningJob == nil, let token = awake {
            ProcessInfo.processInfo.endActivity(token)
            awake = nil
        }
    }

    // MARK: Mitteilungen

    /// Mitteilungen gibt es nur für das Programmpaket; ohne Paket (beim Entwickeln) kennt macOS den Absender nicht.
    private var canNotify: Bool { Bundle.main.bundleIdentifier != nil && Snapshot.directory == nil }

    private func askForNotifications() {
        guard canNotify else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Sagt Bescheid, wenn ein Auftrag fertig ist oder hängt – aber nur, wenn das Programm nicht vorn ist.
    private func notify(_ job: Job) {
        guard canNotify, !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = job.recipe.title
        switch job.state {
        case .finished: content.body = job.isDownloadOnly ? L("The files are downloaded.", "Die Dateien sind geladen.")
                                     : job.isAddonSync ? L("Add-on content is up to date.", "Zusatzinhalte sind auf dem Stand.")
                                                       : L("Ready on your Vision Pro.", "Auf deiner Vision Pro bereit.")
        case .failed: content.body = job.isDownloadOnly ? L("The download has stopped and needs your attention.", "Der Download ist angehalten und braucht dich.")
                                                        : L("The installation has stopped and needs your attention.", "Die Installation ist angehalten und braucht dich.")
        default: return
        }
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: job.id, content: content, trigger: nil))
    }
}

/// Wo Rezepte, Bestand, Aufträge und Toolchains liegen.
struct Paths: Sendable {
    let recipes: URL?
    let store: ContentStore
    let jobs: JobStore
    let packager: ToolchainPackager
    /// Die Spielstände: neben dem Ordner für Downloads, wenn einer gewählt ist, sonst bei den Daten des Programms.
    var saves: SaveStore { SaveStore(root: SaveStore.root(forStore: store.root)) }

    init() {
        let env = ProcessInfo.processInfo.environment
        func dir(_ key: String) -> URL? { env[key].map { URL(fileURLWithPath: $0) } }
        store = ContentStore(root: dir("AVPPLAY_STORE") ?? ContentStore.defaultRoot)
        jobs = JobStore(directory: dir("AVPPLAY_JOBS") ?? JobStore.defaultDirectory)
        packager = ToolchainPackager(root: dir("AVPPLAY_TOOLCHAINS") ?? ToolchainPackager.defaultRoot)
        recipes = dir("AVPPLAY_RECIPES") ?? Paths.findRecipes()
    }

    /// Im Programmpaket liegen die Rezepte unter `Resources/recipes`; beim Entwickeln neben dem Quelltext.
    private static func findRecipes() -> URL? {
        let fm = FileManager.default
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("recipes", isDirectory: true),
           fm.fileExists(atPath: bundled.path) { return bundled }
        var starts = [Bundle.main.bundleURL, URL(fileURLWithPath: fm.currentDirectoryPath)]
        // Von Xcode gestartet liegt das Programm in DerivedData und das Arbeitsverzeichnis irgendwo – beides führt
        // nicht zum Quelltext. Der Pfad dieser Datei tut es. Nur in Entwickler-Builds: `#filePath` schreibt den Pfad
        // des bauenden Rechners samt Benutzernamen ins Programm, und in einem Release hat der nichts zu suchen
        // (dort liegen die Rezepte ohnehin im Programmpaket).
        #if DEBUG
        starts.append(URL(fileURLWithPath: #filePath))
        #endif
        for start in starts {
            var dir = start
            for _ in 0..<6 {
                let candidate = dir.appendingPathComponent("recipes", isDirectory: true)
                if fm.fileExists(atPath: candidate.path) { return candidate }
                dir.deleteLastPathComponent()
            }
        }
        return nil
    }

    /// Das neueste installierte Paket; beim Entwickeln ersatzweise das Arbeitsverzeichnis neben den Rezepten.
    func toolchain() -> Toolchain? {
        if let env = ProcessInfo.processInfo.environment["AVPPLAY_TOOLCHAIN"] { return try? Toolchain(root: URL(fileURLWithPath: env)) }
        if let installed = packager.installed().first { return installed }
        guard let recipes else { return nil }
        return try? Toolchain(root: recipes.deletingLastPathComponent().appendingPathComponent("klepton-fork-test"))
    }

    /// Die Beschreibung, die neben einem Toolchain-Archiv liegt.
    static func manifest(beside archive: URL) -> ToolchainManifest? {
        guard let data = try? Data(contentsOf: ToolchainPackager.sidecar(for: archive)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ToolchainManifest.self, from: data)
    }

    func logURL(job id: String) -> URL {
        try? FileManager.default.createDirectory(at: jobs.directory, withIntermediateDirectories: true)
        return jobs.directory.appendingPathComponent("\(id).log")
    }
}
