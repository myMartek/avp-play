import AppKit
import AVPPlayCore
import SwiftUI

/// Die Übersicht: jedes Spiel mit Titelbild, Stand und dem einen Knopf, der als Nächstes sinnvoll ist.
struct GamesView: View {
    @EnvironmentObject var model: AppModel

    /// Die Filter der Übersicht, als einzelne Ansichten: für eine Zeile oder zum Umbrechen.
    @ViewBuilder private var filterToggles: some View {
        Text(L("Show only:", "Nur zeigen:")).foregroundStyle(.secondary)
        Toggle(L("Verified", "Geprüft"), isOn: $model.filterVerified)
        if model.onlineCatalog {
            Toggle(L("Community Verified", "Von Nutzern bestätigt"), isOn: $model.filterCommunity)
            Toggle(L("Works Partly", "Funktioniert teilweise"), isOn: $model.filterPartial)
                .help(L("Games that run but where not everything works yet. The note on each game says what does and what does not.",
                        "Spiele, die laufen, in denen aber noch nicht alles geht. Die Notiz am Spiel sagt, was geht und was nicht."))
        }
        Toggle(L("Owned", "Im Besitz"), isOn: $model.filterOwned)
            .help(L("Games you own: in the library of your Meta account (as Meta's Horizon app shows it) or, for games that can come from Steam, in your Steam account. Needs the sign-in under “Setup”.",
                    "Spiele, die dir gehören: in der Bibliothek deines Meta-Kontos (wie Metas Horizon-App sie zeigt) oder, bei Spielen, die es auch über Steam gibt, in deinem Steam-Konto. Braucht die Anmeldung unter „Einrichtung“."))
        Toggle(L("Horizon+ Games", "Horizon+ Spiele"), isOn: $model.filterHorizonGames)
            .help(L("Games from the Horizon+ Games Catalog: a Meta Horizon+ subscription lets you download them at any time (not the monthly games). Read from Meta with your sign-in, at most once a day.",
                    "Spiele aus dem Horizon+-Spielekatalog: Ein Meta-Horizon+-Abo lässt sie jederzeit laden (nicht die Monatsspiele). Mit deiner Anmeldung bei Meta gelesen, höchstens einmal am Tag."))
        Toggle("Horizon+ Indie", isOn: $model.filterHorizonIndie)
            .help(L("Games from the Horizon+ Indie Catalog: a Meta Horizon+ subscription lets you download them at any time. Read from Meta with your sign-in, at most once a day.",
                    "Spiele aus dem Horizon+-Indie-Katalog: Ein Meta-Horizon+-Abo lässt sie jederzeit laden. Mit deiner Anmeldung bei Meta gelesen, höchstens einmal am Tag."))
        Toggle("Meta", isOn: $model.filterMeta)
            .help(L("Games from the Meta Store – also those for which Steam is chosen as the purchase source.",
                    "Spiele aus dem Meta-Store – auch solche, bei denen Steam als Kaufquelle gewählt ist."))
        Toggle("Steam", isOn: $model.filterSteam)
            .help(L("Games available on Steam: as a purchase source (also when Meta is chosen), games whose files come from a Steam purchase such as Half-Life: Alyx, and the Steam games with an Android build.",
                    "Spiele, die es bei Steam gibt: als Kaufquelle (auch wenn Meta gewählt ist), Spiele, deren Dateien aus einem Steam-Kauf kommen wie Half-Life: Alyx, und die Steam-Spiele mit Android-Fassung."))
        Toggle(L("Installed", "Installiert"), isOn: $model.filterInstalled)
        Toggle(L("Downloaded, Not Installed", "Geladen, nicht installiert"), isOn: $model.filterDownloaded)
            .help(L("Games whose files are completely on this Mac but which are not on the Vision Pro. While the Vision Pro is not reachable, every downloaded game is shown.",
                    "Spiele, deren Dateien vollständig auf diesem Mac liegen, die aber nicht auf der Vision Pro sind. Solange die Vision Pro nicht erreichbar ist, stehen hier alle geladenen Spiele."))
        Toggle(L("Favourites", "Favoriten"), isOn: $model.filterFavourites)
        Toggle(L("Favourites Not Downloaded", "Nicht geladene Favoriten"), isOn: $model.filterFavouritesMissing)
            .help(L("Favourites whose files are not completely on this Mac yet – what is still to download.",
                    "Favoriten, deren Dateien noch nicht vollständig auf diesem Mac liegen – was noch zu laden ist."))
        Toggle(L("Mixed Reality", "Mixed Reality"), isOn: $model.filterMixedReality)
            .help(L("Games with a mixed-reality mode that works with AVP Play: your own room shows around the game.",
                    "Spiele mit einem Mixed-Reality-Modus, der mit AVP Play funktioniert: Der eigene Raum ist um das Spiel herum zu sehen."))
        Toggle(L("Hand Tracking", "Hand-Tracking"), isOn: $model.filterHandTracking)
            .help(L("Games you can play with your hands on the Vision Pro, without controllers.",
                    "Spiele, die sich auf der Vision Pro mit den Händen spielen lassen, ohne Controller."))
    }

    /// Die eigenen Filter (Seite „Filter“), in einer Zeile unter den übrigen.
    @ViewBuilder private var customFilterRow: some View {
        if !model.customFilters.isEmpty {
            FlowLayout(spacing: 14, lineSpacing: 8) {
                Text(L("Your filters:", "Eigene Filter:")).foregroundStyle(.secondary)
                ForEach(model.customFilters) { CustomFilterChip(filter: $0) }
            }
        }
    }

    /// Was die Liste enthalten wird – je nachdem, ob dieser Mac sie ganz kennt, der Katalog den Rest liefert oder
    /// nur der geladene Teil des Katalogs da ist.
    private var exportHelp: String {
        let base = L("Writes the games that match the filters and the search into a text file to pass on. Only a list: no game files, nothing about your account or device.",
                     "Schreibt die Spiele, die zu den Filtern und der Suche passen, in eine Textdatei zum Weitergeben. Nur eine Liste: keine Spieldateien, nichts über dein Konto oder Gerät.")
        switch model.shownListCompletion {
        case .known:
            return base + " " + L("All of them, also favourites the overview has not loaded yet.",
                                  "Alle, auch Favoriten, die die Übersicht noch nicht geladen hat.")
        case .pages:
            return base + " " + L("All of them: what the overview has not loaded yet is fetched from the catalogue first.",
                                  "Alle: Was die Übersicht noch nicht geladen hat, wird vorher aus dem Katalog geholt.")
        case .loadedPart:
            return base + " " + L("Without a filter or a search that is the part of the catalogue loaded so far, and the list says so.",
                                  "Ohne Filter oder Suche ist das der Teil des Katalogs, der bisher geladen ist; die Liste sagt das dazu.")
        }
    }

    /// Was neben den Filtern steht: die Liste ausgeben, alles aktualisieren, und was gerade im Hintergrund läuft.
    @ViewBuilder private var listActions: some View {
        Button(L("Export List …", "Liste exportieren …")) { model.exportGameList(shownOnly: true) }
            .controlSize(.small).disabled(model.exportingList)
            .help(exportHelp)
        if model.exportingList {
            ProgressView().controlSize(.small)
            Text(L("Collecting the list …", "Liste wird zusammengestellt …")).font(.callout).foregroundStyle(.secondary)
        }
        if model.searching {
            ProgressView().controlSize(.small)
            Text(L("Searching the catalogue …", "Katalog wird durchsucht …")).font(.callout).foregroundStyle(.secondary)
        }
        let updatable = model.updatable.count
        if updatable > 1 {
            Button(L("Update All (\(updatable))", "Alle aktualisieren (\(updatable))")) { model.updateAll() }
        }
        if model.loadingLibrary {
            ProgressView().controlSize(.small)
            Text(L("Loading your Meta library …", "Deine Meta-Bibliothek wird geladen …")).font(.callout).foregroundStyle(.secondary)
        } else if model.filterOwned, let problem = model.libraryProblem {
            Label(L("Library not loaded", "Bibliothek nicht geladen"), systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.orange).help(problem)
        } else if model.filterOwned, model.account != .signedIn, !model.steamSignedIn {
            Text(L("Sign in under “Setup” to see what you own.", "Melde dich unter „Einrichtung“ an, um zu sehen, was dir gehört."))
                .font(.callout).foregroundStyle(.secondary)
        }
        if model.loadingHorizonPlus {
            ProgressView().controlSize(.small)
            Text(L("Loading the Horizon+ catalogues …", "Die Horizon+-Kataloge werden geladen …")).font(.callout).foregroundStyle(.secondary)
        } else if model.horizonPlusWanted, let problem = model.horizonPlusProblem {
            Label(L("Horizon+ catalogues not loaded", "Horizon+-Kataloge nicht geladen"), systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.orange).help(problem)
        } else if model.horizonPlusWanted, model.account != .signedIn, model.horizonPlus == nil {
            Text(L("Sign in to Meta under “Setup” to load the Horizon+ catalogues.", "Melde dich unter „Einrichtung“ bei Meta an, um die Horizon+-Kataloge zu laden."))
                .font(.callout).foregroundStyle(.secondary)
        }
        if model.loadingSteamLibrary {
            ProgressView().controlSize(.small)
            Text(L("Reading your Steam games …", "Deine Steam-Spiele werden gelesen …")).font(.callout).foregroundStyle(.secondary)
        } else if model.filterOwned || model.filterSteam, let problem = model.steamLibraryProblem {
            Label(L("Steam games not read", "Steam-Spiele nicht gelesen"), systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.orange).help(problem)
        }
        if model.checkingOwnership {
            ProgressView().controlSize(.small)
            Text(L("Checking ownership …", "Besitz wird geprüft …")).font(.callout).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        // Einmal je Neuzeichnen gefiltert und sortiert (und im Modell gemerkt, bis sich etwas ändert).
        let shown = model.shownGames
        NavigationStack(path: $model.gamePath) {
            ScrollView {
                if model.loadProblem == nil, !model.games.isEmpty {
                    // In einer Zeile, solange das Fenster breit genug ist; sonst brechen die Schalter um wie Wörter und
                    // die Knöpfe stehen darunter. Sechs Schalter mit deutschen Namen sind breiter als ein schmales Fenster.
                    VStack(alignment: .leading, spacing: 10) {
                        ViewThatFits(in: .horizontal) {
                            HStack {
                                filterToggles
                                Spacer()
                                listActions
                            }
                            VStack(alignment: .leading, spacing: 10) {
                                FlowLayout(spacing: 10, lineSpacing: 8) { filterToggles }
                                HStack {
                                    listActions
                                    Spacer()
                                }
                            }
                        }
                        customFilterRow
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 22).padding(.top, 18)
                }
                if let problem = model.loadProblem {
                    ContentUnavailableView(L("No Games", "Keine Spiele"), systemImage: "questionmark.folder", description: Text(problem))
                        .padding(.top, 80)
                } else if model.games.isEmpty {
                    ProgressView(L("Reading games …", "Spiele werden gelesen …")).padding(.top, 120)
                } else if shown.isEmpty, !model.companionShown {
                    ContentUnavailableView(model.searchText.isEmpty ? L("No Game Matches These Filters", "Kein Spiel passt zu diesen Filtern")
                                                                    : L("Nothing Found for “\(model.searchText)”", "Nichts gefunden zu „\(model.searchText)“"),
                                           systemImage: "line.3.horizontal.decrease.circle",
                                           description: Text(!model.searchText.isEmpty
                                               ? (model.catalogProblem ?? L("The catalogue knows no game by that name, or a filter above hides it.",
                                                                            "Der Katalog kennt kein Spiel mit diesem Namen, oder ein Filter oben blendet es aus."))
                                               : L("Turn off a filter above to see more.", "Schalte oben einen Filter aus, um mehr zu sehen.")))
                        .padding(.top, 80)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 18)], spacing: 18) {
                        Section {
                            // AVP Play Remote steht vor den Spielen, solange Suche und Filter sie nicht ausblenden.
                            if model.companionShown {
                                Button { model.gamePath = [CompanionApp.recipeId] } label: { CompanionCard().frame(maxHeight: .infinity, alignment: .top) }
                                    .buttonStyle(.plain)
                            }
                            ForEach(shown) { game in
                                // Alle Karten einer Zeile so hoch wie die höchste (mehr eigene Filter brechen um).
                                Button { model.gamePath = [game.id] } label: { GameCard(game: game).frame(maxHeight: .infinity, alignment: .top) }
                                    .buttonStyle(.plain)
                            }
                        } footer: {
                            if model.canLoadMore { MoreGames(shown: shown.count) }
                        }
                    }
                    .padding(22)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SelectionBarHost(picked: model.picked)
            }
            .navigationTitle(L("Games", "Spiele"))
            .searchable(text: $model.searchText, prompt: L("Search games", "Spiele suchen"))
            .onSubmit(of: .search) { model.searchCatalog() }
            // Beim Tippen sucht die Liste sofort in dem, was schon da ist; der Katalog wird erst gefragt, wenn
            // die Eingabe kurz stillsteht.
            .task(id: model.searchText) {
                try? await Task.sleep(for: .milliseconds(800))
                if !Task.isCancelled { model.searchCatalog() }
            }
            // Unter einem Filter über die Favoriten sollen alle stehen, auch die, bis zu denen der Katalog noch nicht geladen ist.
            // Ebenso unter einem eigenen Filter auf „nur diese“.
            .task(id: model.listedIds) { if !model.listedIds.isEmpty { await model.loadMissing(model.listedIds) } }
            // Unter „Im Besitz“: die Bibliothek des Meta-Kontos laden und Steam für die Spiele mit Steam-Rezept fragen.
            .onChange(of: model.filterOwned, initial: true) {
                if model.filterOwned {
                    model.loadLibrary()
                    model.loadSteamLibrary()
                    model.checkOwnership()
                }
            }
            // Unter „Horizon+“: die beiden Kataloge des Abos laden.
            .onChange(of: model.filterHorizonGames, initial: true) { if model.filterHorizonGames { model.loadHorizonPlus() } }
            .onChange(of: model.filterHorizonIndie, initial: true) { if model.filterHorizonIndie { model.loadHorizonPlus() } }
            // Unter „Steam“: welche Steam-Spiele des Kontos eine Android-Fassung haben.
            .onChange(of: model.filterSteam, initial: true) { if model.filterSteam { model.loadSteamLibrary() } }
            .navigationDestination(for: String.self) { id in
                if id == CompanionApp.recipeId { CompanionDetail() }
                else if let game = model.allGames.first(where: { $0.id == id }) { GameDetail(game: game) }
            }
        }
    }
}

/// Das Ende der Liste, solange der Katalog noch mehr kennt: lädt die nächste Seite, sobald es in Sicht kommt.
/// Es steht im Raster, das seine Zeilen erst beim Heranscrollen anlegt – so wird nachgeladen, wenn jemand
/// tatsächlich bis hierher blättert, und nicht der ganze Katalog auf einmal.
struct MoreGames: View {
    @EnvironmentObject var model: AppModel
    let shown: Int

    var body: some View {
        HStack(spacing: 10) {
            if model.loadingMore {
                ProgressView().controlSize(.small)
                Text(L("Loading more games …", "Weitere Spiele werden geladen …")).foregroundStyle(.secondary)
            } else {
                Button(L("Show More Games", "Weitere Spiele zeigen")) { model.loadMoreCatalog() }
            }
            if model.searchText.isEmpty, let total = model.catalogTotal, total > model.catalog.count {
                Text(L("\(model.catalog.count) of \(total) games in the catalogue loaded", "\(model.catalog.count) von \(total) Spielen des Katalogs geladen"))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 16)
        // Bleibt das Ende nach dem Nachladen sichtbar (großes Fenster, enger Filter), geht es von selbst weiter.
        .task(id: shown) { model.loadMoreCatalog() }
    }
}

/// Die Frage nach einer Installation: Wie läuft es? Ein Klick, auf Wunsch ein Satz dazu. Auch ohne Installation:
/// Gerade ein Spiel, das schon beim Installieren scheitert, braucht eine Meldung – auf Wunsch mit dem Fehler dazu.
struct FeedbackBox: View {
    @EnvironmentObject var model: AppModel
    let game: Game
    @State private var comment = ""
    @State private var showFix = false
    @State private var withProblem = true

    var body: some View {
        let problem = model.installProblem(game)
        GroupBox(game.installed ? L("How does it run?", "Wie läuft es?") : L("Report how it went", "Rückmeldung geben")) {
            VStack(alignment: .leading, spacing: 8) {
                if !model.canSendFeedback(game) {
                    // Sonderapps kennt der Katalog nicht, und ohne Katalog gibt es keinen Empfänger.
                    EmptyView()
                } else if game.status.builtWith?.modified == true {
                    // Die Meldungen entscheiden über das Kennzeichen des Spiels und meinen die Toolchain des Projekts.
                    Text(L("This build comes from a modified toolchain. Reports are about the toolchains the project released, so none is sent for it.",
                           "Dieser Bau stammt aus einer modifizierten Toolchain. Rückmeldungen gelten den Toolchains, die das Projekt veröffentlicht hat; für ihn wird deshalb keine gesendet."))
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let sent = model.feedbackSent(game) {
                    Label(L("You reported: \(FeedbackBox.label(sent)). Thank you.", "Du hast gemeldet: \(FeedbackBox.label(sent)). Danke."), systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                } else {
                    Text(game.installed
                         ? L("Tell everyone how this build runs on your Vision Pro – the label of a game follows these reports. Sent are the game, its build, the versions of app and toolchain, and your answer – nothing about you or your device.",
                             "Sag allen, wie dieser Build auf deiner Vision Pro läuft – das Kennzeichen eines Spiels richtet sich nach diesen Meldungen. Gesendet werden das Spiel, sein Build, die Versionen von App und Toolchain und deine Antwort – nichts über dich oder dein Gerät.")
                         : L("The game is not on your Vision Pro right now – you can report anyway: if it can't even be installed, or if you played it before. The label of a game follows these reports. Sent are the game, its build, the versions of app and toolchain, and your answer – nothing about you or your device.",
                             "Das Spiel ist gerade nicht auf deiner Vision Pro – melden kannst du trotzdem: wenn es sich schon nicht installieren lässt oder wenn du es vorher gespielt hast. Das Kennzeichen eines Spiels richtet sich nach diesen Meldungen. Gesendet werden das Spiel, sein Build, die Versionen von App und Toolchain und deine Antwort – nichts über dich oder dein Gerät."))
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    TextField(L("A sentence about it, if you like", "Ein Satz dazu, wenn du magst"), text: $comment, axis: .vertical)
                        .textFieldStyle(.roundedBorder).lineLimit(1...3)
                    if let problem {
                        Toggle(isOn: $withProblem) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("Send the last error message along", "Die letzte Fehlermeldung mitschicken"))
                                Text(problem).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                    let text = AppModel.feedbackComment(comment, problem: withProblem ? problem : nil)
                    HStack {
                        Button(L("It works", "Es läuft")) { model.sendFeedback(game, result: .works, comment: text) }
                        Button(L("It starts, with problems", "Es startet, mit Problemen")) { model.sendFeedback(game, result: .problems, comment: text) }
                        Button(game.installed ? L("It does not start", "Es startet nicht")
                                              : L("It does not install or start", "Lässt sich nicht installieren oder starten")) {
                            model.sendFeedback(game, result: .fails, comment: text)
                        }
                    }
                }
                if game.installed { fixWithAI }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
        .sheet(isPresented: $showFix) { FixSheet(game: game).environmentObject(model) }
    }

    /// Ein KI-Assistent braucht einen Bau, an dem er arbeiten kann; ohne Installation bleibt es bei der Meldung.
    @ViewBuilder private var fixWithAI: some View {
        Divider()
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Not working? Let an AI assistant try to fix it.", "Läuft nicht? Lass einen KI-Assistenten versuchen, es zu reparieren."))
                Text(L("The app writes the task for it; a working fix can go to the project for review.",
                       "Die App schreibt den Auftrag dafür; ein funktionierender Fix kann zur Prüfung an das Projekt gehen."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button(L("Fix with AI …", "Mit KI reparieren …")) { showFix = true }
        }
    }

    static func label(_ result: String) -> String {
        switch result {
        case "works": return L("it works", "es läuft")
        case "problems": return L("it starts, with problems", "es startet, mit Problemen")
        default: return L("it does not start", "es startet nicht")
        }
    }
}

/// Der Stand eines Spiels als ein Wort mit Farbe.
struct StatusBadge: View {
    let status: GameStatus
    let busy: Bool

    var body: some View {
        let (text, color, symbol) = content
        Label(text, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
    }

    private var content: (String, Color, String) {
        if busy { return (L("Installing", "Wird installiert"), .blue, "arrow.triangle.2.circlepath") }
        switch status.onDevice {
        case .current: return (L("On the Vision Pro", "Auf der Vision Pro"), .green, "checkmark.circle.fill")
        case .olderToolchain, .olderGame: return (L("Update available", "Aktualisierung möglich"), .orange, "arrow.up.circle.fill")
        case .unstamped: return (L("Installed, older build", "Installiert, älterer Stand"), .orange, "arrow.up.circle.fill")
        case .otherSource: return (L("Other purchase source installed", "Aus anderer Kaufquelle installiert"), .orange, "arrow.left.arrow.right.circle.fill")
        case .notInstalled: return (L("Not installed", "Nicht installiert"), .secondary, "circle.dashed")
        case .unknown: return (L("Device not reachable", "Gerät nicht erreichbar"), .secondary, "wifi.slash")
        }
    }
}

/// Wie weit einem Spiel zu trauen ist: vom Projekt geprüft, von Nutzern bestätigt, noch offen, oder nicht lauffähig.
struct TrustBadge: View {
    let game: Game

    var body: some View {
        let (text, symbol, color, help): (String, String, Color, String) = {
            if game.flatApp {
                return (L("2D App", "2D-App"), "rectangle.on.rectangle", .gray, InstallError.notAVRGame.description)
            }
            switch game.trust {
            case .verified:
                return (L("Verified", "Geprüft"), "checkmark.seal.fill", .blue,
                        L("Tested by the project on an Apple Vision Pro.", "Vom Projekt auf einer Apple Vision Pro geprüft."))
            case .community:
                return (L("Community Verified", "Von Nutzern bestätigt"), "person.2.fill", .green,
                        L("More users report that it runs than that it does not. The project has not tested it.",
                          "Mehr Nutzer melden, dass es läuft, als dass es nicht läuft. Das Projekt hat es nicht getestet."))
            case .partial:
                return (L("Works Partly", "Funktioniert teilweise"), "circle.lefthalf.filled", .orange,
                        L("It runs, but not everything in it works yet. The game's page says what does and what does not.",
                          "Es läuft, aber noch nicht alles darin funktioniert. Die Seite des Spiels sagt, was geht und was nicht."))
            case .incompatible:
                return (L("Incompatible", "Inkompatibel"), "xmark.octagon.fill", .red,
                        L("More users report that it does not run than that it does.", "Mehr Nutzer melden, dass es nicht läuft, als dass es läuft."))
            case .untested:
                return (L("Untested", "Ungetestet"), "questionmark.circle.fill", .gray,
                        L("Nobody has confirmed yet that this game runs.", "Noch hat niemand bestätigt, dass dieses Spiel läuft."))
            }
        }()
        TrustCapsule(text: text, symbol: symbol, color: color, help: help)
    }
}

/// Das Schild selbst – auch für Karten, die kein Spiel sind (AVP Play Remote).
struct TrustCapsule: View {
    let text: String
    let symbol: String
    let color: Color
    let help: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .foregroundStyle(.white)
            .background(color.opacity(0.92), in: Capsule())
            .help(help)
    }
}

/// Reiht seine Kinder wie Wörter in einem Absatz: Was in der Zeile keinen Platz mehr hat, beginnt eine neue.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 6

    private func rows(_ subviews: Subviews, width: CGFloat) -> [(items: [(index: Int, size: CGSize)], height: CGFloat)] {
        var rows: [(items: [(index: Int, size: CGSize)], height: CGFloat)] = [([], 0)]
        var x: CGFloat = 0
        for (i, view) in subviews.enumerated() {
            var size = view.sizeThatFits(.unspecified)
            // Breiter als die ganze Zeile: auf deren Breite gefragt, ein Text bricht dann in sich um.
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if !rows[rows.count - 1].items.isEmpty, x + size.width > width {
                rows.append(([], 0))
                x = 0
            }
            rows[rows.count - 1].items.append((i, size))
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            x += size.width + spacing
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(subviews, width: width)
        let widest = rows.map { $0.items.reduce(0) { $0 + $1.size.width } + spacing * CGFloat(max(0, $0.items.count - 1)) }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width.map { min($0, max(widest, 0)) } ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            for item in row.items {
                // In der Zeile mittig, damit ein Schalter und ein Text auf einer Linie stehen.
                subviews[item.index].place(at: CGPoint(x: x, y: y + (row.height - item.size.height) / 2),
                                           proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }
}

/// Der Stern: ein Spiel merken, um es über den Filter „Favoriten“ wiederzufinden.
struct FavouriteButton: View {
    @EnvironmentObject var model: AppModel
    let game: Game

    var body: some View {
        let on = model.isFavourite(game)
        Button { model.toggleFavourite(game) } label: {
            Image(systemName: on ? "star.fill" : "star")
                .font(.body.weight(.semibold))
                .foregroundStyle(on ? Color.yellow : Color.white)
                .padding(6)
                .background(.black.opacity(0.45), in: Circle())
        }
        .buttonStyle(.plain)
        .help(on ? L("Remove from favourites", "Aus den Favoriten entfernen") : L("Mark as favourite", "Als Favorit merken"))
    }
}

/// Wem das Spiel gehört, in einer Zeile.
struct OwnershipLabel: View {
    let owned: Owned
    let checking: Bool
    var compact = true
    /// Bei welchem Store das Spiel gekauft ist; ohne Angabe Meta.
    var source: Recipe.Source? = .meta
    /// Das Spiel fragt selbst nach seinem Konto (`Recipe.gameAccount`).
    var inGame = false

    var body: some View {
        let (text, symbol) = OwnershipLabel.describe(owned: owned, checking: checking, source: source, inGame: inGame)
        Label(text, systemImage: symbol).font(compact ? .caption : .callout).foregroundStyle(.secondary)
    }

    static func describe(owned: Owned, checking: Bool, source: Recipe.Source?, inGame: Bool = false) -> (text: String, symbol: String) {
        let store = AppModel.name(source)
        if inGame, owned == .notApplicable { return (L("Sign-in in the game", "Anmeldung im Spiel"), "person.badge.key") }
        return {
            switch owned {
            case .yes: return (L("In your \(store) account", "In deinem \(store)-Konto"), "checkmark.seal")
            case .no: return (L("Not in your \(store) account", "Nicht in deinem \(store)-Konto"), "xmark.seal")
            case .unknown: return (checking ? L("Checking ownership …", "Besitz wird geprüft …") : L("Ownership not checked", "Besitz nicht geprüft"), "seal")
            case .notApplicable: return (L("Uses your own game files", "Mit deinen eigenen Spieldateien"), "folder")
            }
        }()
    }
}

/// Besitz in einer Zeile, mit dem Knopf, der den Store jetzt noch einmal fragt – auf der Seite jedes Spiels aus
/// einem Store. Wer ein Spiel gerade gekauft hat, muss nicht warten, bis die App von selbst wieder fragt.
struct PurchaseCheck: View {
    @EnvironmentObject var model: AppModel
    let game: Game
    var trailing = false

    var body: some View {
        if let app = OwnershipCache.key(for: game.recipe) {
            let checking = model.checkingPurchase.contains(game.id)
            VStack(alignment: trailing ? .trailing : .leading, spacing: 4) {
                HStack(spacing: 10) {
                    OwnershipLabel(owned: model.owned(game), checking: checking || model.checkingOwnership, compact: false,
                                   source: game.recipe.source)
                    Button(checking ? L("Checking …", "Wird geprüft …") : L("Check Purchase", "Kauf prüfen")) { model.checkPurchase(game) }
                        .controlSize(.small)
                        .disabled(checking)
                        .help(game.sources.count > 1
                              ? L("Asks Meta now, and then Steam, whether the account you are signed in with owns this game.",
                                  "Fragt jetzt Meta und danach Steam, ob das Konto, mit dem du angemeldet bist, dieses Spiel besitzt.")
                              : L("Asks \(AppModel.name(game.recipe.source)) now whether the account you are signed in with owns this game.",
                                  "Fragt \(AppModel.name(game.recipe.source)) jetzt, ob das Konto, mit dem du angemeldet bist, dieses Spiel besitzt."))
                }
                if let note = model.purchaseNote[game.id] {
                    Text(note).font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(trailing ? .trailing : .leading)
                        .frame(maxWidth: trailing ? 280 : .infinity, alignment: trailing ? .trailing : .leading)
                } else if let record = model.ownership[app] {
                    Text(L("Asked \(record.checked.formatted(date: .abbreviated, time: .shortened))",
                           "Gefragt am \(record.checked.formatted(date: .abbreviated, time: .shortened))"))
                        .font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
    }
}

struct CoverImage: View {
    @EnvironmentObject var model: AppModel
    let game: Game
    /// Das nachgeladene Bild eines Spiels, dessen Dateien (und damit sein eigenes Bild) noch nicht auf dem Mac liegen.
    @State private var fetched: NSImage?

    var body: some View {
        Color.clear
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                if let cover = game.cover ?? fetched {
                    Image(nsImage: cover).resizable().scaledToFill().transition(.opacity)
                } else {
                    // Ohne Bild: eine ruhige Fläche mit dem Namen, damit die Karte nicht leer wirkt.
                    LinearGradient(colors: [Color(nsColor: .controlAccentColor).opacity(0.55), Color.black.opacity(0.75)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay(Text(game.recipe.title).font(.title3.bold()).foregroundStyle(.white).padding(12)
                            .multilineTextAlignment(.center))
                }
            }
            .clipped()
            .animation(.easeIn(duration: 0.25), value: fetched != nil)
            // Erst die Farbfläche, dann das Bild von der Store-Seite – nur für Karten, die gerade zu sehen sind:
            // scrollt eine aus dem Bild, endet ihre Aufgabe, und ein noch nicht begonnener Abruf entfällt.
            .task(id: game.id) {
                fetched = nil
                // Ein Steam-Spiel ohne Seite im Meta-Store bekommt sein Bild von Valve.
                let steam = game.recipe.catalogAppId == nil ? game.recipe.steamArtAppId.map { CoverCache.steamPrefix + $0 } : nil
                guard game.cover == nil, model.storePictures, let appId = game.recipe.catalogAppId ?? steam,
                      let data = await model.covers.image(appId: appId, catalogHasOne: game.catalog?.cover == true), !Task.isCancelled else { return }
                fetched = NSImage(data: data)
            }
    }
}

struct GameCard: View {
    @EnvironmentObject var model: AppModel
    let game: Game
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CoverImage(game: game)
                .overlay(alignment: .topTrailing) { TrustBadge(game: game).padding(8) }
                .overlay(alignment: .topLeading) { FavouriteButton(game: game).padding(8) }
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(game.recipe.title).font(.headline).lineLimit(1)
                    Spacer(minLength: 4)
                    SelectionMark(game: game)
                }
                StatusBadge(status: game.status, busy: model.isBusy(game.id))
                OwnershipLabel(owned: model.owned(game), checking: model.checkingOwnership, source: game.recipe.source,
                               inGame: game.recipe.gameAccount != nil)
                let filters = model.filters(containing: game.id)
                if !filters.isEmpty {
                    FlowLayout(spacing: 4, lineSpacing: 4) {
                        ForEach(filters) { CardFilterChip(name: $0.name) }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Höher gezogen, wenn eine Nachbarkarte mehr Filter trägt: Der Inhalt bleibt oben, darunter bleibt die Fläche leer.
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(SelectionBorder(picked: model.picked, id: game.id, hovering: hovering))
        .shadow(color: .black.opacity(hovering ? 0.22 : 0.1), radius: hovering ? 10 : 4, y: 2)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Ein eigener Filter, in dem das Spiel steht, als kleines Schild auf seiner Karte. Lange Namen werden nicht
/// gekürzt: Was nicht in die Zeile passt, beginnt eine neue, und ein Name breiter als die Karte bricht in sich um.
struct CardFilterChip: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.caption)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .foregroundStyle(.secondary)
            .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Der Hinweis auf eine neuere Fassung im Meta-Store, mit der Wahl zwischen ihr und der geprüften.
///
/// Er erscheint nur bei Spielen mit einem geprüften Rezept, und nur, wenn der Store etwas Neueres führt oder
/// gerade etwas Neueres gewählt ist. Gewechselt wird hier nur das Rezept; geladen und installiert wird mit dem
/// üblichen Knopf darunter.
/// Die Wahl der Kaufquelle – nur bei einem Spiel, zu dem das Projekt Rezepte für mehr als einen Store führt.
/// Eine Fassung lässt sich bei Steam nicht wählen: Steam nennt keine früheren, es gilt die des Rezepts.
struct SourceBox: View {
    @EnvironmentObject var model: AppModel
    let game: Game

    var body: some View {
        if game.sources.count > 1, let current = game.recipe.source {
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Picker(L("Purchased from", "Gekauft bei"), selection: Binding(
                        get: { current },
                        set: { model.chooseSource(game, $0) })) {
                        ForEach(game.sources, id: \.self) { source in
                            Text(source == .steam ? L("Steam", "Steam") : L("Meta Store", "Meta-Store")).tag(source)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320, alignment: .leading)
                    .disabled(model.isBusy(game.id) || model.steamBusy.contains(game.id))
                    .help(L("Where you bought this game. Ownership and add-on content are confirmed by that store, and the files are downloaded from it. Changing it changes nothing on the Vision Pro until you install.",
                            "Wo du dieses Spiel gekauft hast. Dieser Store bestätigt Besitz und Zusatzinhalte, und von ihm werden die Dateien geladen. Ein Wechsel ändert nichts auf der Vision Pro, bis du installierst."))
                    if current == .steam {
                        Text(L("The Steam version is the Android build Steam ships for its own headset: version \(game.recipe.versionName), with its own saved games. Only this version is offered – Steam does not list earlier ones.",
                               "Die Steam-Fassung ist der Android-Stand, den Steam für sein eigenes Headset ausliefert: Fassung \(game.recipe.versionName), mit eigenen Spielständen. Es gibt nur diese Fassung zur Wahl – Steam nennt keine früheren."))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if !model.steamSignedIn {
                            Label(L("Sign in to Steam under “Setup” – then the app can check your purchase and download the game.",
                                    "Melde dich unter „Einrichtung“ bei Steam an – dann kann die App deinen Kauf prüfen und das Spiel laden."),
                                  systemImage: "person.crop.circle.badge.exclamationmark").font(.callout).foregroundStyle(.orange)
                        }
                    }
                    if game.otherSourceInstalled {
                        Label(model.otherSourceText(game), systemImage: "arrow.left.arrow.right.circle")
                            .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(6)
            }
        }
    }
}

struct StoreVersionBox: View {
    @EnvironmentObject var model: AppModel
    let game: Game

    static func label(_ v: GameVersion) -> String {
        switch (v.kind, v.isDefault) {
        case (.verified, true): return L("\(v.versionName) – verified, recommended", "\(v.versionName) – geprüft, empfohlen")
        case (.verified, false): return L("\(v.versionName) – verified", "\(v.versionName) – geprüft")
        case (.store, true): return L("\(v.versionName) – newest in the store", "\(v.versionName) – neueste im Store")
        case (.store, false): return L("\(v.versionName) – untested", "\(v.versionName) – ungetestet")
        }
    }

    var body: some View {
        let newer = model.storeUpdate(for: game)
        let versions = model.versions(for: game)
        if newer != nil || game.testedVersion != nil || versions.count > 1 {
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    // Die Wahl der Fassung: oben die mit eigenem Rezept des Projekts, darunter, was der Store sonst nennt.
                    if versions.count > 1 {
                        let verified = versions.filter { $0.kind == .verified }
                        let others = versions.filter { $0.kind == .store }
                        Picker(L("Version", "Fassung"), selection: Binding(
                            get: { game.recipe.versionCode },
                            set: { model.chooseVersion(game, versionCode: $0) })) {
                            if !verified.isEmpty {
                                Section(L("Verified by the project", "Vom Projekt geprüft")) {
                                    ForEach(verified) { Text(StoreVersionBox.label($0)).tag($0.versionCode) }
                                }
                            }
                            if !others.isEmpty {
                                Section(verified.isEmpty ? L("From the Meta Store", "Aus dem Meta-Store")
                                                         : L("Other versions from the Meta Store – not tested with AVP Play",
                                                             "Weitere Fassungen aus dem Meta-Store – mit AVP Play nicht getestet")) {
                                    ForEach(others) { Text(StoreVersionBox.label($0)).tag($0.versionCode) }
                                }
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: 460, alignment: .leading)
                        .disabled(model.preparing.contains(game.id))
                        .help(L("Which version is downloaded and installed. Changing it changes nothing on the Vision Pro until you install.",
                                "Welche Fassung geladen und installiert wird. Ein Wechsel ändert nichts auf der Vision Pro, bis du installierst."))
                    }
                    if let tested = game.testedVersion {
                        Label(L("You are using version \(game.recipe.versionName) from the Meta Store – not tested with AVP Play",
                                "Du verwendest Fassung \(game.recipe.versionName) aus dem Meta-Store – mit AVP Play nicht getestet"),
                              systemImage: "exclamationmark.triangle").font(.headline).foregroundStyle(.orange)
                        Text(L("The project tested version \(tested). This one may not start, may show errors, and add-on content may stay locked. If it works, say so with the feedback buttons below – that is how others learn of it. Your saved games stay on the Vision Pro either way.",
                               "Geprüft hat das Projekt Fassung \(tested). Diese startet vielleicht nicht, zeigt vielleicht Fehler, und Zusatzinhalte bleiben vielleicht gesperrt. Wenn sie läuft, melde das mit den Knöpfen unten – so erfahren es die anderen. Deine Spielstände bleiben in beiden Fällen auf der Vision Pro."))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button(L("Go Back to Tested Version \(tested)", "Zurück zur geprüften Fassung \(tested)")) { model.useTestedVersion(game) }
                            if let newer {
                                Button(L("Switch to \(newer.version)", "Auf \(newer.version) wechseln")) { model.useNewestVersion(game) }
                                    .help(L("The Meta Store has an even newer version by now.", "Der Meta-Store führt inzwischen eine noch neuere Fassung."))
                            }
                        }
                        .disabled(model.preparing.contains(game.id))
                    } else if let newer {
                        Label(L("The Meta Store has a newer version: \(newer.version)", "Im Meta-Store gibt es eine neuere Fassung: \(newer.version)"),
                              systemImage: "arrow.up.circle").font(.headline)
                        Text(L("AVP Play installs version \(game.recipe.versionName), the one the project tested. You can use the newest one instead – it has not been tested with AVP Play: it may not start, and add-on content may stay locked. You can come back to the tested version at any time.",
                               "AVP Play installiert Fassung \(game.recipe.versionName), die das Projekt geprüft hat. Du kannst stattdessen die neueste verwenden – sie ist mit AVP Play nicht getestet: Sie startet vielleicht nicht, und Zusatzinhalte bleiben vielleicht gesperrt. Zur geprüften Fassung kommst du jederzeit zurück."))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button(L("Use Newest Version \(newer.version) (Untested)", "Neueste Fassung \(newer.version) verwenden (ungetestet)")) {
                                model.useNewestVersion(game)
                            }
                            Text(L("Tested: \(game.recipe.versionName)", "Geprüft: \(game.recipe.versionName)")).font(.callout).foregroundStyle(.secondary)
                        }
                        .disabled(model.preparing.contains(game.id))
                    }
                    if model.preparing.contains(game.id), !game.draft {
                        HStack { ProgressView().controlSize(.small); Text(model.prepareNote[game.id] ?? "").font(.callout) }
                    } else if !game.draft, let note = model.prepareNote[game.id] {
                        Label(note, systemImage: "info.circle").font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
        }
    }
}

struct GameDetail: View {
    @EnvironmentObject var model: AppModel
    let game: Game
    @State private var confirmRemove = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                CoverImage(game: game)
                    .frame(maxHeight: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                SourceBox(game: game)
                StoreVersionBox(game: game)

                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(game.recipe.title).font(.largeTitle.bold())
                        // Ein Steam-Spiel, das noch nicht geladen ist, kennt seine Fassung erst aus dem APK.
                        if !game.recipe.versionName.isEmpty {
                            Text(L("Version \(game.recipe.versionName)", "Version \(game.recipe.versionName)")).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 10) {
                            StatusBadge(status: game.status, busy: model.isBusy(game.id))
                            TrustBadge(game: game)
                            FavouriteButton(game: game)
                            GameFilterButton(game: game)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        let blocked = model.blocker(for: game)
                        Button(action: { model.install(game) }) {
                            Text(actionTitle).frame(minWidth: 150)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(blocked != nil)
                        if let why = blocked {
                            Text(why).font(.callout).foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing).frame(maxWidth: 280, alignment: .trailing)
                        } else if model.usesFreeTeam {
                            // Wer mit einem kostenlosen Konto signiert, soll es an der Stelle sehen, an der er installiert.
                            Label(model.freeAccountLine, systemImage: "person.crop.circle.badge.exclamationmark")
                                .font(.callout).foregroundStyle(.orange)
                                .multilineTextAlignment(.trailing).frame(maxWidth: 280, alignment: .trailing)
                        }
                        // Gilt das Spiel als nicht gekauft, steht der Weg, das zu ändern, gleich hier – nicht erst
                        // unten unter „Gut zu wissen“.
                        if model.owned(game) == .no { PurchaseCheck(game: game, trailing: true) }
                        // Nur laden: bei Spielen aus dem Meta Store immer angeboten, solange etwas fehlt – wer den
                        // Bestand erst füllen und später (oder an einem anderen Tag) bauen will, braucht dafür weder
                        // Toolchain noch Vision Pro. Bei allen anderen wie bisher nur, wenn allein dem Bauen etwas
                        // im Weg steht. Steht dem Laden dasselbe im Weg wie dem Installieren, sagt es der Text oben.
                        let downloadBlocked = model.downloadBlocker(for: game)
                        if model.hasDownloads(game), !model.isBusy(game.id),
                           blocked == nil ? (game.fromStore || game.steamFetchPending) : downloadBlocked != blocked {
                            Button(action: { model.download(game) }) {
                                Text(game.partsToBuild ? L("Build Parts Only", "Nur Spielteile bauen") : L("Download Only", "Nur herunterladen")).frame(minWidth: 150)
                            }
                            .controlSize(.large)
                            .disabled(downloadBlocked != nil)
                            let size = model.downloadSizeText(game)
                            Text(downloadBlocked
                                 ?? (game.partsToBuild
                                     ? L("Downloads and builds the game's parts on this Mac; nothing is installed yet. The Vision Pro is not needed for it.",
                                         "Lädt und baut die Spielteile auf diesem Mac; installiert wird noch nichts. Die Vision Pro wird dafür nicht gebraucht.")
                                     : blocked == nil
                                     ? L("\(size) – fetches the files to this Mac; nothing is built or installed.",
                                         "\(size) – holt die Dateien auf diesen Mac; gebaut und installiert wird nichts.")
                                     : L("\(size) – this already works; building and installing follow later.",
                                         "\(size) – das geht schon jetzt; gebaut und installiert wird später.")))
                                .font(.callout).foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing).frame(maxWidth: 280, alignment: .trailing)
                        }
                    }
                }

                if game.draft { untestedBox }
                // Was aus dem Steam-Kauf kommt, holen „Installieren“ und „Nur herunterladen“ selbst; einen Kasten, in
                // dem man es selbst bereitstellt, gibt es dafür nicht.
                if !game.status.userProvidedMissing.isEmpty, !game.steamProvidesOwnFiles { ownFiles }
                if let account = game.recipe.gameAccount { gameAccountBox(account) }
                if let builder = game.recipe.builder { builderBox(builder) }

                GroupBox(L("On This Mac", "Auf diesem Mac")) {
                    VStack(alignment: .leading, spacing: 6) {
                        if game.status.filesRequired > 0 {
                            row(L("Files", "Dateien"), L("\(game.status.filesPresent) of \(game.status.filesRequired) present", "\(game.status.filesPresent) von \(game.status.filesRequired) vorhanden"))
                        }
                        if game.status.treesRequired > 0 {
                            row(L("Folders", "Ordner"), L("\(game.status.treesPresent) of \(game.status.treesRequired) present", "\(game.status.treesPresent) von \(game.status.treesRequired) vorhanden"))
                        }
                        if game.steamFolderBytes > 0 {
                            row(L("Still to download", "Noch zu laden"),
                                L("\(Installer.gigabytes(game.steamFolderBytes)) from your Steam purchase", "\(Installer.gigabytes(game.steamFolderBytes)) aus deinem Steam-Kauf"))
                        } else if game.status.bytesToDownload > 0 {
                            row(L("Still to download", "Noch zu laden"), Installer.gigabytes(game.status.bytesToDownload))
                        } else if !game.prepared, let app = model.steamDraftApp(game) {
                            row(L("Still to download", "Noch zu laden"), L("\(Installer.gigabytes(app.bytes)) from Steam", "\(Installer.gigabytes(app.bytes)) von Steam"))
                        } else if !game.prepared {
                            row(L("Files", "Dateien"), game.recipe.source == .steam ? L("not downloaded yet", "noch nicht geladen") : L("not looked up yet", "noch nicht nachgeschlagen"))
                        } else if game.status.filesPresent < game.status.filesRequired {
                            row(L("Still to download", "Noch zu laden"),
                                game.status.filesRequired - game.status.filesPresent == 1
                                    ? L("one file, size not known in advance", "eine Datei, Größe vorab nicht bekannt")
                                    : L("\(game.status.filesRequired - game.status.filesPresent) files, size not known in advance",
                                        "\(game.status.filesRequired - game.status.filesPresent) Dateien, Größe vorab nicht bekannt"))
                        } else if game.status.stockComplete, game.status.parts == nil {
                            row("Download", L("nothing left to download", "nichts mehr zu laden"))
                        }
                        if game.steamFolders, !game.needsSteamAccount {
                            row(L("Source", "Quelle"), L("your own Steam purchase", "dein eigener Steam-Kauf"))
                        }
                        if let parts = game.status.parts { row(L("Game parts", "Spielteile"), AppModel.partsText(parts)) }
                        if game.storeBytes > 0 {
                            HStack {
                                Text(L("Space used", "Belegter Platz")).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
                                Text(Installer.gigabytes(game.storeBytes))
                                Spacer()
                                Button(L("Show in Finder", "Im Finder zeigen")) { model.showFiles(game) }
                                    .controlSize(.small)
                                Button(L("Remove from This Mac …", "Von diesem Mac entfernen …")) { confirmRemove = true }
                                    .controlSize(.small)
                                    .disabled(model.isBusy(game.id))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                }

                GroupBox(L("On the Vision Pro", "Auf der Vision Pro")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.deviceText(game))
                        if let signing = model.signingText(game) {
                            Label(signing.text, systemImage: signing.urgent ? "exclamationmark.triangle.fill" : "clock")
                                .foregroundStyle(signing.urgent ? .orange : .secondary)
                                .font(.callout)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                }

                // Erst wenn feststeht, woraus das Spiel besteht, und es etwas zu bauen gibt.
                if game.prepared, model.toolchainText != nil { ToolchainBox(game: game) }

                if model.offersCoreMods(game) { CoreModsBox(game: game) }
        if model.gameMods(game) != nil { GameModsBox(game: game) }

                if model.hasSaves(game), game.installed || model.saveSnapshots[game.id] != nil { SavesBox(game: game) }

                if game.installed { GameLogsBox(game: game) }

                if !languageFiles.isEmpty || game.recipe.addons != nil || !extras.isEmpty { optionalContent }

                if game.recipe.workshop != nil, game.prepared { WorkshopBox(game: game) }

                if SteamTicketHelper.applies(to: game.recipe), game.installed { SteamTicketBox(game: game) }

                if game.recipe.servers != nil { ServerListBox(game: game) }

                if game.recipe.source != nil { OfflineBox(game: game) }

                // Auch ohne Installation: Wer schon beim Installieren scheitert, soll das melden können.
                if game.installed || model.canSendFeedback(game) { FeedbackBox(game: game) }

                GroupBox(L("Good to Know", "Gut zu wissen")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(game.needsSteamAccount
                             ? L("Before anything is downloaded, Steam is asked whether you own this game – by Valve’s own tool, with your sign-in. Without a purchase, nothing is downloaded.", "Vor dem Laden wird bei Steam geprüft, dass du dieses Spiel gekauft hast – mit Valves eigenem Werkzeug und deiner Anmeldung. Ohne Kauf wird nichts geladen.")
                             : game.needsMetaAccount
                             ? L("Before anything is downloaded, Meta is asked whether you own this game. Without a purchase, nothing is downloaded.", "Vor dem Laden wird bei Meta geprüft, dass du dieses Spiel gekauft hast. Ohne Kauf wird nichts geladen.")
                             : game.recipe.gameAccount != nil
                             ? AppModel.gameAccountSentence
                             : game.steamFolders
                             ? L("This game does not come from the Meta Store. Its game files come from your own Steam purchase: with your Steam sign-in under “Setup”, Steam is first asked whether you own it, and Valve’s own tool downloads them. Without a purchase, nothing is downloaded.", "Dieses Spiel kommt nicht aus dem Meta-Store. Seine Spieldateien stammen aus deinem eigenen Steam-Kauf: Mit deiner Steam-Anmeldung unter „Einrichtung“ wird zuerst bei Steam geprüft, dass du es gekauft hast, und Valves eigenes Werkzeug lädt sie. Ohne Kauf wird nichts geladen.")
                             : L("This game does not come from the Meta Store. The game files come from your own purchase and are never downloaded.", "Dieses Spiel kommt nicht aus dem Meta-Store. Die Spieldateien stammen aus deinem eigenen Kauf und werden nie geladen."))
                        if game.fromStore {
                            PurchaseCheck(game: game)
                        } else {
                            OwnershipLabel(owned: model.owned(game), checking: model.checkingOwnership, compact: false,
                                           inGame: game.recipe.gameAccount != nil)
                        }
                        if let app = game.recipe.store.appId, let page = URL(string: "https://www.meta.com/experiences/\(app)/") {
                            Link(L("View in the Meta Store", "Im Meta-Store ansehen"), destination: page)
                        } else if game.recipe.source == .steam, let app = game.recipe.store.steamAppId,
                                  let page = URL(string: "https://store.steampowered.com/app/\(app)/") {
                            Link(L("View on Steam", "Bei Steam ansehen"), destination: page)
                        }
                        Text(model.playabilityText(game))
                        if let app = game.recipe.catalogAppId, let catalogue = model.horizonPlus?.catalogue(of: app) {
                            Label(catalogue == .indie
                                  ? L("In the Horizon+ Indie Catalog: with a Meta Horizon+ subscription it can be downloaded without buying it.",
                                      "Im Horizon+-Indie-Katalog: Mit einem Meta-Horizon+-Abo lässt es sich ohne Kauf laden.")
                                  : L("In the Horizon+ Games Catalog: with a Meta Horizon+ subscription it can be downloaded without buying it.",
                                      "Im Horizon+-Spielekatalog: Mit einem Meta-Horizon+-Abo lässt es sich ohne Kauf laden."),
                                  systemImage: "sparkles")
                        }
                        if let notes = game.recipe.status.notes, !notes.isEmpty {
                            DisclosureGroup(L("Notes on This Recipe", "Anmerkungen zu diesem Rezept")) {
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(notes, id: \.self) { Text("• \($0.text)").foregroundStyle(.secondary) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                            }
                        }
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                }
            }
            .padding(24)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(game.recipe.title)
        // Erst wenn jemand die Seite eines ungetesteten Spiels öffnet, wird nachgeschlagen, woraus es besteht.
        // Sagt der Katalog erst danach, unter welchem Namen die Toolchain das Spiel kennt, wird noch einmal geprüft –
        // ebenso, wenn Meta dem Konto einen anderen neuesten Build nennt als bisher bekannt.
        .task(id: "\(game.id) \(game.catalog?.target ?? "") \(model.storeBuildLists[game.id]?.first?.versionCode ?? 0)") { model.prepare(game) }
        .task(id: game.id) { model.checkStoreVersions(only: game) }
        .task(id: "\(game.id) \(game.recipe.source?.rawValue ?? "")") { model.purchaseOnOpen(game) }
        .confirmationDialog(L("Remove the files of \(game.recipe.title) from this Mac?", "Die Dateien von \(game.recipe.title) von diesem Mac entfernen?"),
                            isPresented: $confirmRemove) {
            Button(L("Remove \(Installer.gigabytes(game.storeBytes))", "\(Installer.gigabytes(game.storeBytes)) entfernen"), role: .destructive) { model.removeFiles(game) }
        } message: {
            Text(model.removeWarning(game))
        }
    }

    /// Was über ein ungetestetes Spiel zu sagen ist: dass es ein Versuch ist, was gerade nachgeschlagen wird, was
    /// andere melden und was das Projekt dazu notiert hat.
    private var untestedBox: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Label(game.incompatible ? L("This game is reported not to work at the moment", "Dieses Spiel läuft nach den Meldungen derzeit nicht")
                      : game.partial ? L("This game works partly", "Dieses Spiel funktioniert teilweise")
                      : game.trust == .community ? L("Users report that this game works", "Nutzer melden, dass dieses Spiel läuft")
                      : L("Nobody has tested this game yet", "Dieses Spiel hat noch niemand getestet"),
                      systemImage: game.incompatible ? "xmark.octagon" : game.partial ? "circle.lefthalf.filled" : game.trust == .community ? "person.2" : "flask")
                    .font(.headline)
                Text(game.partial
                     ? L("It starts and much of it can be played, but not everything works yet. The note below says what does and what does not. Say afterwards how it went.",
                         "Es startet und vieles lässt sich spielen, aber noch nicht alles funktioniert. Die Notiz unten sagt, was geht und was nicht. Sag danach, wie es lief.")
                     : L("You can try it. Each of the verified games needed its own adjustments before it ran, so a game the project has not tested may well not start. Afterwards, say how it went: when more people report that a game works than that it does not, it becomes “Community Verified”, the other way round “Incompatible”.",
                       "Du kannst es versuchen. Jedes der geprüften Spiele brauchte eigene Anpassungen, bevor es lief – ein vom Projekt nicht getestetes startet also womöglich nicht. Sag danach, wie es lief: Melden mehr Leute, dass ein Spiel läuft, als dass es nicht läuft, wird es „Von Nutzern bestätigt“, umgekehrt „Inkompatibel“."))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // Für die Steam-Fassung zählen die Meldungen und Notizen ihres Eintrags in der Steam-Liste.
                let reports: (works: Int, problems: Int, fails: Int)? = game.recipe.source == .steam
                    ? game.steamCatalog.map { ($0.works, $0.problems, $0.fails) } : game.catalog.map { ($0.works, $0.problems, $0.fails) }
                if let c = reports, c.works + c.problems + c.fails > 0 {
                    Text(L("Reports from users: \(c.works) say it works, \(c.problems) report problems, \(c.fails) say it does not start.",
                           "Meldungen von Nutzern: \(c.works) sagen, es läuft, \(c.problems) melden Probleme, \(c.fails) sagen, es startet nicht."))
                        .font(.callout)
                }
                if let note = game.recipe.source == .steam ? game.steamCatalog?.note : game.catalog?.note {
                    Label(note, systemImage: "text.bubble").font(.callout)
                }
                if !game.incompatible { PrognosisRow(game: game) }
                if game.prepared, DraftRecipe.isGeneric(game.recipe.toolchain.target) {
                    Label(L("The toolchain has no entry of its own for this game. It is built with general settings for its engine – the least certain kind of attempt.",
                            "Die Toolchain hat für dieses Spiel keinen eigenen Eintrag. Es wird mit allgemeinen Einstellungen für seine Engine gebaut – die unsicherste Art von Versuch."),
                          systemImage: "wand.and.stars").font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                if game.recipe.source == .steam, !game.prepared, !model.preparing.contains(game.id) {
                    steamPrepare
                }
                if model.preparing.contains(game.id) {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(model.prepareNote[game.id] ?? "").font(.callout)
                        if game.recipe.source == .steam {
                            Spacer()
                            Button(L("Stop", "Anhalten")) { model.stopSteam(game) }.controlSize(.small)
                        }
                    }
                } else if let note = model.prepareNote[game.id] {
                    Label(note, systemImage: "info.circle").font(.callout).fixedSize(horizontal: false, vertical: true)
                } else if game.prepared, game.recipe.source == .steam {
                    Label(game.recipe.files.count == 1
                            ? L("Version \(game.recipe.versionName): one file (the APK), from Steam's Android build.",
                                "Fassung \(game.recipe.versionName): eine Datei (das APK), aus Steams Android-Fassung.")
                            : L("Version \(game.recipe.versionName): \(game.recipe.files.count) files, from Steam's Android build.",
                                "Fassung \(game.recipe.versionName): \(game.recipe.files.count) Dateien, aus Steams Android-Fassung."),
                          systemImage: "checkmark.circle").font(.callout)
                } else if game.prepared {
                    Label(game.recipe.files.count == 1
                            ? L("Build \(game.recipe.versionName): one file (the APK), as Meta's tool lists it.",
                                "Build \(game.recipe.versionName): eine Datei (das APK), wie Metas Werkzeug sie nennt.")
                            : L("Build \(game.recipe.versionName): \(game.recipe.files.count) files, as Meta's tool lists them.",
                                "Build \(game.recipe.versionName): \(game.recipe.files.count) Dateien, wie Metas Werkzeug sie nennt."),
                          systemImage: "checkmark.circle").font(.callout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }

    /// Für ein Steam-Spiel ohne Rezept: was „Installieren“ und „Nur herunterladen“ hier tun. Was dem im Weg steht
    /// (nicht im Konto, noch nicht gelesen), steht unter den Knöpfen oben.
    private var steamPrepare: some View {
        Text(L("Steam ships an Android build of this game for its own headset. “Install” downloads it from your Steam account, checks what arrived, writes an untested recipe from it and then builds and installs it; “Download Only” stops after the download.",
               "Steam liefert für sein eigenes Headset eine Android-Fassung dieses Spiels aus. „Installieren“ lädt sie aus deinem Steam-Konto, prüft, was ankommt, schreibt daraus ein ungetestetes Rezept und baut und installiert es dann; „Nur herunterladen“ hört nach dem Laden auf."))
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }


    private var actionTitle: String {
        switch game.status.onDevice {
        case .current: return L("Reinstall", "Neu installieren")
        case .olderToolchain, .olderGame, .unstamped: return L("Update", "Aktualisieren")
        case .notInstalled, .unknown, .otherSource: return L("Install", "Installieren")
        }
    }




    /// Wählbare Dateien, die zu einer Sprache gehören (Sprachausgabe, Sprachpakete), nach Sprache geordnet.
    private var languageFiles: [(locale: String, bytes: Int64?)] { GameDetail.languageFiles(of: game.recipe) }

    static func languageFiles(of recipe: Recipe) -> [(locale: String, bytes: Int64?)] {
        let files = recipe.files.filter { !$0.required && $0.locale != nil }
        return Set(files.compactMap(\.locale)).sorted().map { locale in
            let sizes = files.filter { $0.locale == locale }.map(\.size)
            return (locale, sizes.contains(where: { $0 == nil }) ? nil : sizes.compactMap { $0 }.reduce(0, +))
        }
    }

    /// Workshop-Items haben einen eigenen Abschnitt (`WorkshopBox`).
    private var extras: [RecipeFile] { AppModel.extras(of: game.recipe).filter { $0.role != Workshop.role } }

    static func languageName(_ locale: String) -> String {
        L10n.locale.localizedString(forIdentifier: locale) ?? locale
    }

    private var optionalContent: some View {
        let chosen = model.options(for: game)
        return GroupBox(L("Optional Content", "Wählbare Inhalte")) {
            VStack(alignment: .leading, spacing: 8) {
                if !languageFiles.isEmpty {
                    Text(L("Languages – each one is an extra download.", "Sprachen – jede ist ein zusätzlicher Download."))
                        .font(.callout).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(languageFiles, id: \.locale) { entry in
                            Toggle(isOn: Binding(
                                get: { chosen.locales.contains(entry.locale) },
                                set: { on in
                                    var next = chosen
                                    next.locales = on ? (chosen.locales + [entry.locale]).sorted() : chosen.locales.filter { $0 != entry.locale }
                                    model.setOptions(next, for: game)
                                })) {
                                Text(GameDetail.languageName(entry.locale) + (entry.bytes.map { " · \(Installer.gigabytes($0))" } ?? ""))
                            }
                        }
                    }
                }
                ForEach(extras, id: \.name) { file in
                    if file.name != extras.first?.name || !languageFiles.isEmpty { Divider() }
                    ExtraContentRow(game: game, file: file)
                }
                if game.recipe.addons != nil {
                    if !extras.isEmpty { Divider() }
                    Toggle(isOn: Binding(get: { chosen.addons }, set: { on in
                        var next = chosen
                        next.addons = on
                        model.setOptions(next, for: game)
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Add-on content you have purchased", "Zusatzinhalte, die du gekauft hast"))
                            Text(L("Only what \(AppModel.name(game.recipe.source)) confirms as purchased is downloaded and unlocked.",
                                   "Geladen und freigeschaltet wird nur, was \(AppModel.name(game.recipe.source)) als gekauft bestätigt."))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if game.installed {
                        Divider()
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("Bought something new?", "Etwas Neues gekauft?"))
                                Text(model.syncBlocker(for: game)
                                     ?? L("Asks \(AppModel.name(game.recipe.source)) again what you have purchased, downloads what is missing and adds it to the installed game – without building it again.",
                                          "Fragt \(AppModel.name(game.recipe.source)) neu, was du gekauft hast, lädt das Fehlende und legt es zum installierten Spiel – ohne es neu zu bauen."))
                                    .font(.callout).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Button(L("Sync DLCs", "DLCs abgleichen")) { model.syncAddons(game) }
                                .disabled(model.syncBlocker(for: game) != nil)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }

    /// Für ein Spiel, das selbst nach seinem Konto fragt: was man braucht und wo man sich anmeldet – oben auf der
    /// Seite, weil AVP Play es vor der Installation nicht prüft.
    private func gameAccountBox(_ account: Recipe.GameAccount) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Label(account.title.text, systemImage: "person.badge.key").font(.headline)
                ForEach(account.notes, id: \.self) { Text($0.text).font(.callout).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }

    /// Für ein Spiel, dessen Teile auf diesem Mac gebaut werden: was der Bau braucht und was man dabei sieht – bevor
    /// jemand „Installieren“ wählt. Sind die Teile gebaut, steht es als eine Zeile da.
    private func builderBox(_ builder: PartsBuilder) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Label(L("Built on This Mac", "Wird auf diesem Mac gebaut"), systemImage: "hammer").font(.headline)
                if case .built? = game.status.parts {
                    Text(L("The game's parts are built. Installing again does not build them again.",
                           "Die Spielteile sind gebaut. Eine weitere Installation baut sie nicht noch einmal."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(builder.notes, id: \.self) { Text($0.text).font(.callout).fixedSize(horizontal: false, vertical: true) }
                }
                Text(AppModel.builderSourceText(builder, local: GameParts.usesLocalBuilder(game.recipe)))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }

    private var ownFiles: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Label(L("You Provide These Files Yourself", "Diese Dateien stellst du selbst bereit"), systemImage: "folder.badge.questionmark").font(.headline)
                ForEach(game.status.userProvidedMissing, id: \.self) { Text("• \($0)").font(.callout) }
                Button(L("Choose Folder …", "Ordner auswählen …")) {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.message = L("Choose the folder that contains the files. They are copied into this app’s library.", "Ordner wählen, in dem die Dateien liegen. Sie werden in den Bestand dieses Programms kopiert.")
                    if panel.runModal() == .OK, let url = panel.url { model.adopt(game, from: url) }
                }
                if SteamFetcher.usesSteam(game.recipe) {
                    Divider()
                    SteamFetchRow(game: game)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
            Text(value)
        }
    }
}

/// Eine wählbare Datei mit eigenem Namen – etwa eine Sprachausgabe von Fans: der Haken, und darunter, was noch zu
/// tun bleibt, bis sie auf der Vision Pro liegt.
struct ExtraContentRow: View {
    @EnvironmentObject var model: AppModel
    let game: Game
    let file: RecipeFile

    /// Lässt sich die Datei zum installierten Spiel legen, ohne es neu zu bauen? Bei einer Datei, die das Spiel selbst
    /// liest (ein Workshop-Item), mit jeder Fassung; sonst nur mit einer, die zum Stand der App passt.
    private var canCopy: Bool {
        if case .current = game.status.onDevice { return true }
        return file.role == Workshop.role && game.installed
    }

    var body: some View {
        let chosen = model.options(for: game)
        let on = chosen.optionalNames.contains(file.name)
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { on }, set: { want in
                var next = chosen
                next.optionalNames = want ? Set(chosen.optionalNames + [file.name]).sorted() : chosen.optionalNames.filter { $0 != file.name }
                model.setOptions(next, for: game)
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text((file.title?.text ?? file.name) + (file.size.map { " · \(Installer.gigabytes($0))" } ?? ""))
                    if let hint = file.source?.hint?.text {
                        Text(hint).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Group { if on { next } else { leftovers } }.padding(.leading, 20)
        }
    }

    /// Ohne Haken: was von der Datei noch herumliegt, und wie man es loswird.
    @ViewBuilder private var leftovers: some View {
        if model.inLibrary(file, of: game) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Still on this Mac\(file.size.map { " (\(Installer.gigabytes($0)))" } ?? "").",
                       "Liegt noch auf diesem Mac\(file.size.map { " (\(Installer.gigabytes($0)))" } ?? "")."))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(L("Remove from This Mac", "Von diesem Mac entfernen")) { model.removeFromLibrary(file, of: game) }
                    .controlSize(.small)
                    .disabled(model.isBusy(game.id) || model.steamBusy.contains(game.id))
            }
        }
        if file.clearable == true, game.installed {
            if canCopy {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.extrasBlocker(for: game)
                         ?? L("If it is on the Vision Pro, “Remove from Vision Pro” frees its space there; the game clears away the rest the next time it starts.",
                              "Liegt sie auf der Vision Pro, gibt „Von der Vision Pro entfernen“ ihren Platz dort frei; den Rest räumt das Spiel beim nächsten Start weg."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(L("Remove from Vision Pro", "Von der Vision Pro entfernen")) { model.syncExtras(game) }
                        .controlSize(.small)
                        .disabled(model.extrasBlocker(for: game) != nil)
                }
            } else {
                Text(L("If it is on the Vision Pro, “Update” above takes it off there as well.",
                       "Liegt sie auf der Vision Pro, nimmt „Aktualisieren“ oben sie auch dort wieder weg."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Was nach dem Haken kommt: holen, dann aufs Gerät.
    @ViewBuilder private var next: some View {
        if model.inLibrary(file, of: game) {
            if canCopy {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.extrasBlocker(for: game)
                         ?? L("On this Mac. “Copy to Vision Pro” adds it to the installed game without building it again.",
                              "Liegt auf diesem Mac. „Auf die Vision Pro kopieren“ legt sie zum installierten Spiel, ohne es neu zu bauen."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(L("Copy to Vision Pro", "Auf die Vision Pro kopieren")) { model.syncExtras(game) }
                        .disabled(model.extrasBlocker(for: game) != nil)
                }
            } else {
                Text(game.installed
                     ? L("On this Mac. “Update” above builds the game again and brings it along.",
                         "Liegt auf diesem Mac. „Aktualisieren“ oben baut das Spiel neu und bringt sie mit.")
                     : L("On this Mac. It is copied to the Vision Pro when the game is installed.",
                         "Liegt auf diesem Mac. Beim Installieren des Spiels kommt sie mit auf die Vision Pro."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } else if file.source?.kind == .user {
            if file.source?.steam != nil, !game.status.userProvidedMissing.isEmpty {
                // Die Dateien des Spiels fehlen auch noch: ein Abruf holt beides, und der Knopf dafür steht oben.
                Text(L("Not on this Mac yet. “Install” or “Download Only” above fetches it together with the game.",
                       "Liegt noch nicht auf diesem Mac. „Installieren“ oder „Nur herunterladen“ oben holt sie zusammen mit dem Spiel."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if file.source?.steam != nil {
                SteamFetchRow(game: game, headline: L("Not on this Mac yet.", "Liegt noch nicht auf diesem Mac."))
            }
            // Aus dem Steam-Kauf kommt sie von selbst; von Hand nur, was keinen Weg über Steam hat.
            if file.source?.steam == nil {
                Button(L("Choose Folder …", "Ordner auswählen …")) {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.message = L("Choose the folder that contains “\(file.name)”. It is copied into this app’s library.",
                                      "Ordner wählen, in dem „\(file.name)“ liegt. Die Datei wird in den Bestand dieses Programms kopiert.")
                    if panel.runModal() == .OK, let url = panel.url { model.adopt(game, from: url) }
                }
                .controlSize(.small)
            }
        }
    }
}

// MARK: Was die Seite eines Spiels sagt – auch für die Fernbedienung

extension AppModel {
    func playabilityText(_ game: Game) -> String {
        switch game.trust {
        case .verified: return L("Verified: the project has tested this game on an Apple Vision Pro.", "Geprüft: Das Projekt hat dieses Spiel auf einer Apple Vision Pro getestet.")
        case .community: return L("Community Verified: more users report that it runs than that it does not. The project has not tested it.", "Von Nutzern bestätigt: Mehr Nutzer melden, dass es läuft, als dass es nicht läuft. Das Projekt hat es nicht getestet.")
        case .incompatible: return L("Incompatible: more users report that it does not run than that it does.", "Inkompatibel: Mehr Nutzer melden, dass es nicht läuft, als dass es läuft.")
        case .partial: return L("Works partly: it runs, but not everything in it works yet – the note says what does and what does not.", "Funktioniert teilweise: Es läuft, aber noch nicht alles darin funktioniert – die Notiz sagt, was geht und was nicht.")
        case .untested: return L("Untested: nobody has confirmed yet that this game runs. You can try it.", "Ungetestet: Noch hat niemand bestätigt, dass dieses Spiel läuft. Du kannst es versuchen.")
        }
    }

    func deviceText(_ game: Game) -> String {
        switch game.status.onDevice {
        case .unknown: return L("The Vision Pro is not reachable right now.", "Die Vision Pro ist gerade nicht erreichbar.")
        case .notInstalled: return L("Not installed yet.", "Noch nicht installiert.")
        case .otherSource(let stamp): return L("On the Vision Pro from the other purchase source (\(stamp)).", "Auf der Vision Pro aus der anderen Kaufquelle (\(stamp)).")
        case .current:
            // Wo eine Toolchain gewählt ist oder der Bau aus einer bearbeiteten Arbeitskopie stammt, steht sie dabei.
            if let pin = toolchainChoices.games[game.id] {
                let named = game.recipe.toolchainName(pin.name)
                return L("Installed, built with toolchain \(named), which is chosen for this game.", "Installiert, gebaut mit Toolchain \(named), die für dieses Spiel gewählt ist.")
            }
            if let built = game.status.builtWith, built.modified {
                return L("Installed, built with toolchain \(game.recipe.toolchainName(Toolchain.name(version: built.toolchain, modified: true))).", "Installiert, gebaut mit Toolchain \(game.recipe.toolchainName(Toolchain.name(version: built.toolchain, modified: true))).")
            }
            return L("Installed and up to date.", "Installiert und auf dem neuesten Stand.")
        case .olderToolchain:
            if let pin = toolchainChoices.games[game.id] {
                let named = game.recipe.toolchainName(pin.name)
                return L("Installed, but not built with toolchain \(named), which is chosen for this game – “Update” builds it with that one; saved games and data are kept.",
                         "Installiert, aber nicht mit Toolchain \(named) gebaut, die für dieses Spiel gewählt ist – „Aktualisieren“ baut es mit ihr; Spielstände und Daten bleiben.")
            }
            if let built = game.status.builtWith, let wanted = metalFXExpected, built.metalFX != wanted,
               built.toolchain >= (toolchainRevision?.forTarget(game.recipe.toolchain.target) ?? 0) {
                return wanted
                    ? L("Installed, without the MetalFX upscaling the setting asks for – “Update” builds it with upscaling on from the start; saved games and data are kept.",
                        "Installiert, ohne das MetalFX-Hochskalieren, das die Einstellung verlangt – „Aktualisieren“ baut es mit von Anfang an eingeschaltetem Hochskalieren; Spielstände und Daten bleiben.")
                    : L("Installed with MetalFX upscaling on from the start; the setting is off now – “Update” builds it without; saved games and data are kept.",
                        "Installiert mit von Anfang an eingeschaltetem MetalFX-Hochskalieren; die Einstellung ist jetzt aus – „Aktualisieren“ baut es ohne; Spielstände und Daten bleiben.")
            }
            if let built = game.status.builtWith, built.modified {
                return L("Installed, built with toolchain \(game.recipe.toolchainName(Toolchain.name(version: built.toolchain, modified: true))). “Update” replaces this build with one from the newest toolchain, without the changes of the modified one (see “Toolchain” below); saved games and data are kept.",
                         "Installiert, gebaut mit Toolchain \(game.recipe.toolchainName(Toolchain.name(version: built.toolchain, modified: true))). „Aktualisieren“ ersetzt diesen Bau durch einen aus der neuesten Toolchain, ohne die Änderungen der modifizierten (siehe unten unter „Toolchain“); Spielstände und Daten bleiben.")
            }
            if let own = game.recipe.ownToolchainTitle, let source = game.recipe.toolchain.source {
                return L("Installed. Its own toolchain has a newer state (\(own) \(source.version)) – “Update” builds the game with it; saved games and data are kept.",
                         "Installiert. Seine eigene Toolchain hat einen neueren Stand (\(own) \(source.version)) – „Aktualisieren“ baut das Spiel damit; Spielstände und Daten bleiben.")
            }
            return L("Installed. The current toolchain produces a newer build – “Update” builds it; saved games and data are kept.", "Installiert. Mit der jetzigen Toolchain gibt es eine neuere Fassung – „Aktualisieren“ baut sie; Spielstände und Daten bleiben.")
        case .olderGame(let stamp): return L("Installed in an older version of the game (\(stamp)). This app now has version \(game.recipe.versionName) – “Update” downloads what is new and installs it; saved games and data are kept.",
                                             "Installiert in einer älteren Fassung des Spiels (\(stamp)). Dieses Programm hat jetzt Fassung \(game.recipe.versionName) – „Aktualisieren“ lädt, was neu ist, und installiert sie; Spielstände und Daten bleiben erhalten.")
        case .unstamped: return L("Installed, but as an older build that was not made by this app. “Update” replaces it; saved games and data are kept.", "Installiert, aber in einer älteren Fassung, die nicht von diesem Programm stammt. „Aktualisieren“ ersetzt sie; Spielstände und Daten bleiben.")
        }
    }

    /// Bis wann sich die Installation öffnen lässt. Bei einem kostenlosen Team immer gezeigt (sieben Tage sind
    /// kurz), bei einem bezahlten erst, wenn der Ablauf näher rückt.
    func signingText(_ game: Game) -> (text: String, urgent: Bool)? {
        guard game.installed, let record = SigningRecord.load(store: paths.store, recipe: game.recipe),
              let expires = record.expires else { return nil }
        let now = Date()
        let urgent = record.remindFrom.map { now >= $0 } ?? false
        guard record.free || urgent else { return nil }
        let day = DateFormatter.localizedString(from: expires, dateStyle: .medium, timeStyle: .short)
        if now >= expires {
            return (L("The signature ran out on \(day): the game no longer opens. “Update” or “Install” signs it again; saved games and data are kept.",
                      "Die Signatur ist am \(day) abgelaufen: Das Spiel lässt sich nicht mehr öffnen. „Aktualisieren“ oder „Installieren“ signiert es neu; Spielstände und Daten bleiben."), true)
        }
        return (record.free
                ? L("Signed with a free Apple team: opens until \(day). Install it again before then to renew it; saved games and data are kept.",
                    "Mit einem kostenlosen Apple-Team signiert: lässt sich bis \(day) öffnen. Installiere es vorher erneut, um es zu erneuern; Spielstände und Daten bleiben.")
                : L("The signature runs out on \(day). Install the game again before then; saved games and data are kept.",
                    "Die Signatur läuft am \(day) ab. Installiere das Spiel vorher erneut; Spielstände und Daten bleiben."), urgent)
    }

    /// Was beim Entfernen verloren geht – bei Sonderapps auch Dateien, die sich nicht neu laden lassen.
    /// Was über ein Spiel zu sagen ist, das selbst nach seinem Konto fragt, wo andere ihren Store nennen.
    static var gameAccountSentence: String {
        L("This game comes neither from the Meta Store nor from Steam, and AVP Play does not check whether you own it: the game asks for your account itself, on the Vision Pro (see above).",
          "Dieses Spiel kommt weder aus dem Meta-Store noch aus Steam, und AVP Play prüft nicht, ob es dir gehört: Das Spiel fragt auf der Vision Pro selbst nach deinem Konto (siehe oben).")
    }

    /// Der Stand der Spielteile, die auf diesem Mac gebaut werden, als Wert einer Zeile.
    static func partsText(_ parts: GameParts.State) -> String {
        switch parts {
        case .missing: return L("not built yet – the first install builds them", "noch nicht gebaut – die erste Installation baut sie")
        case .built(let date, let bytes):
            let when = date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: L10n.locale))
            return L("built on \(when) (\(Installer.gigabytes(bytes)))", "gebaut am \(when) (\(Installer.gigabytes(bytes)))")
        }
    }

    /// Woher das Bauwerkzeug für die Spielteile kommt: der Stand, den das Rezept nennt, oder ein von Hand gewählter Ordner.
    static func builderSourceText(_ builder: PartsBuilder, local: Bool) -> String {
        local ? L("A builder folder on this Mac is chosen for this game (avpplay builder use); the recipe's is \(builder.source.repository), state \(builder.source.version) (\(builder.source.shortCommit)).",
                  "Für dieses Spiel ist ein Bauwerkzeug-Ordner auf diesem Mac gewählt (avpplay builder use); das des Rezepts ist \(builder.source.repository), Stand \(builder.source.version) (\(builder.source.shortCommit)).")
              : L("The builder comes from \(builder.source.repository), state \(builder.source.version) (\(builder.source.shortCommit)); AVP Play fetches exactly this state.",
                  "Das Bauwerkzeug kommt von \(builder.source.repository), Stand \(builder.source.version) (\(builder.source.shortCommit)); AVP Play holt genau diesen Stand.")
    }

    func removeWarning(_ game: Game) -> String {
        let device = L("The game on your Vision Pro is not touched.", "Das Spiel auf deiner Vision Pro bleibt unberührt.")
        if game.recipe.builder != nil {
            return L("This deletes the game's parts built on this Mac and the builder's working folder. For the next update they have to be built again, which takes as long as the first time. ",
                     "Dabei werden die auf diesem Mac gebauten Spielteile und der Arbeitsordner des Baus gelöscht. Für die nächste Aktualisierung müssen sie neu gebaut werden, und das dauert so lange wie beim ersten Mal. ") + device
        }
        if game.fromStore {
            return L("Everything this app downloaded for the game is deleted. For the next update it has to be downloaded again. ",
                     "Alles, was dieses Programm für das Spiel geladen hat, wird gelöscht. Für die nächste Aktualisierung muss es neu geladen werden. ") + device
        }
        return L("This also deletes the copies of your own game files that this app keeps. For the next update you have to choose the folder with them again. ",
                 "Dabei werden auch die Kopien deiner eigenen Spieldateien gelöscht, die dieses Programm aufbewahrt. Für die nächste Aktualisierung musst du den Ordner damit neu auswählen. ") + device
    }
}

/// Der Schalter für die Mods eines Spiels (Beat Saber: eigene Songs). Aus, bis man ihn einschaltet; für eine Fassung,
/// für die die Mods noch nicht portiert sind, ausgegraut – das Spiel wird dann ohne sie gebaut.
/// Dieses eine Spiel ohne Meta und Steam installieren.
private struct OfflineBox: View {
    @EnvironmentObject var model: AppModel
    let game: Game

    var body: some View {
        GroupBox(L("Offline", "Offline")) {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: Binding(get: { model.isOffline(game) }, set: { on in
                    var next = model.options(for: game)
                    next.offline = on ? true : nil
                    model.setOptions(next, for: game)
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Install without \(AppModel.name(game.recipe.source))", "Ohne \(AppModel.name(game.recipe.source)) installieren"))
                        Text(L("\(AppModel.name(game.recipe.source)) is not asked and nothing is downloaded: its last answer counts, and the game is built from what is on this Mac. New versions and purchases wait until this is off again.",
                               "\(AppModel.name(game.recipe.source)) wird nicht gefragt und es wird nichts geladen: Es gilt die letzte Antwort, und das Spiel wird aus dem gebaut, was auf diesem Mac liegt. Neue Versionen und Käufe warten, bis das wieder aus ist."))
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .disabled(model.offlineMode)
                if model.offlineMode {
                    Text(L("Offline is on for all games (see “Settings”).", "Offline ist für alle Spiele an (siehe „Einstellungen“)."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }
}

/// The mods a game's own toolchain can build it with (`GameMods`): a switch per set, and the player's key for the
/// site the files come from.
private struct GameModsBox: View {
    @EnvironmentObject var model: AppModel
    let game: Game
    @State private var keyText = ""
    @State private var keyStored = false
    @State private var keyNote: String?

    var body: some View {
        if let mods = model.gameMods(game) {
            let chosen = model.gameModSets(game)
            GroupBox(L("Mods", "Mods")) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(mods.sets) { set in
                        Toggle(isOn: Binding(get: { chosen.contains(set.id) }, set: { model.setGameModSet(set.id, on: $0, for: game) })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(set.title.text)
                                if let about = set.about?.text {
                                    Text(about).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                }
                                if let list = set.mods, !list.isEmpty {
                                    Text(list.map { $0.name + ($0.version.map { " \($0)" } ?? "") }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    if let about = mods.about?.text {
                        Text(about).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(L("Switching mods on or off is an update of the game: install it again afterwards. Your saved games stay.",
                           "Mods ein- oder auszuschalten ist ein Update des Spiels: Installiere es danach erneut. Deine Spielstände bleiben."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let source = mods.source, let key = source.key {
                        Divider()
                        Toggle(isOn: Binding(get: { model.modsKeyOn && keyStored }, set: { model.modsKeyOn = $0 })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("Download with my \(source.name) key", "Mit meinem \(source.name)-Schlüssel laden"))
                                Text(key.premiumOnly == true
                                     ? L("With a paid \(source.name) account (Premium) the files download by themselves. Without it, or with this off, AVP Play opens each download page in your browser.",
                                         "Mit einem bezahlten \(source.name)-Konto (Premium) laden die Dateien von selbst. Ohne, oder wenn das hier aus ist, öffnet AVP Play jede Download-Seite in deinem Browser.")
                                     : L("The files download by themselves with your key. With this off, AVP Play opens each download page in your browser.",
                                         "Mit deinem Schlüssel laden die Dateien von selbst. Wenn das hier aus ist, öffnet AVP Play jede Download-Seite in deinem Browser."))
                                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .disabled(!keyStored)
                        HStack {
                            SecureField(keyStored ? L("A key is stored", "Ein Schlüssel ist hinterlegt") : L("Your personal API key", "Dein persönlicher API-Schlüssel"), text: $keyText)
                                .textFieldStyle(.roundedBorder)
                            Button(L("Save", "Sichern")) {
                                do {
                                    try ModsKeyStore().write(key: keyText, variable: key.variable)
                                    keyText = ""; keyStored = true; keyNote = nil
                                    model.modsKeyOn = true
                                } catch {
                                    keyNote = L("That does not look like a key, or the keychain did not take it.", "Das sieht nicht nach einem Schlüssel aus, oder der Schlüsselbund hat ihn nicht angenommen.")
                                }
                            }
                            .disabled(keyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            if keyStored {
                                Button(L("Remove", "Entfernen")) {
                                    ModsKeyStore().delete(variable: key.variable)
                                    keyStored = false; model.modsKeyOn = false
                                }
                            }
                        }
                        if let keyNote { Text(keyNote).font(.callout).foregroundStyle(.red) }
                        if let hint = key.hint?.text {
                            Text(hint).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        HStack(spacing: 12) {
                            if let page = key.page, let url = URL(string: page) {
                                Link(L("Where the key is made", "Wo der Schlüssel entsteht"), destination: url)
                            }
                            if let account = source.account, let url = URL(string: account) {
                                Link(L("Create a free \(source.name) account", "Kostenloses \(source.name)-Konto anlegen"), destination: url)
                            }
                        }
                        .font(.callout)
                        Text(L("The key stays in your Mac's keychain and is only handed to the download step.",
                               "Der Schlüssel bleibt im Schlüsselbund deines Macs und geht nur an den Download-Schritt."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(6)
            }
            .task(id: game.id) {
                if let variable = mods.source?.key?.variable {
                    let stored = await Task.detached { ModsKeyStore().has(variable: variable) }.value
                    keyStored = stored
                }
            }
        }
    }
}

private struct CoreModsBox: View {
    @EnvironmentObject var model: AppModel
    let game: Game

    var body: some View {
        let profile = model.coreModsProfile(game)
        let chosen = model.coreModsOn(game)
        GroupBox(L("Mods (custom songs)", "Mods (eigene Songs)")) {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: Binding(get: { chosen && profile != nil }, set: { model.setCoreMods($0, for: game) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Build with mods", "Mit Mods bauen"))
                        Text(L("Brings SongCore, BetterSongSearch and SongDownloader into the game: you search and download songs from BeatSaver in the game. Off: the game as before. Switching is an update of the same app; saves stay.",
                               "Bringt SongCore, BetterSongSearch und SongDownloader ins Spiel: Songs suchst und lädst du im Spiel von BeatSaver. Aus: das Spiel wie bisher. Umschalten ist ein Update derselben App; Spielstände bleiben."))
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .disabled(profile == nil)
                if profile == nil {
                    let versions = model.coreModsVersions(game).joined(separator: ", ")
                    Label(L("The mods are not ported to \(game.recipe.versionName) yet (they exist for \(versions)). The game is built without them\(chosen ? "; your choice stays for a version that has them" : "").",
                            "Die Mods sind für \(game.recipe.versionName) noch nicht portiert (es gibt sie für \(versions)). Das Spiel wird ohne sie gebaut\(chosen ? "; deine Wahl bleibt für eine Fassung mit Mods stehen" : "")."),
                          systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }
}
