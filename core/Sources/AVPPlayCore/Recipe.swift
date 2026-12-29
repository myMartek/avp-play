import Foundation

/// Ein Rezept beschreibt ein Spiel in einer bestimmten Version: woran es zu erkennen ist, welche Dateien
/// dazugehören und wie Zusatzinhalte freigeschaltet werden. Es ist rein deklarativ – ein Rezept führt nie
/// Code aus. Alles Spielspezifische, das Code braucht, lebt in der Toolchain (`toolchain.target`).
public struct Recipe: Codable, Sendable, Identifiable {
    public var schema: Int
    public var id: String
    public var title: String
    public var package: String
    public var versionName: String
    public var versionCode: Int
    public var store: StoreInfo
    public var toolchain: Toolchain
    public var files: [RecipeFile]
    public var addons: Addons?
    public var status: Status
    /// Woher das App-Icon kommt, wenn es keinen Store-Eintrag bei Meta gibt.
    public var icon: IconSource?
    /// Ganze Verzeichnisbäume für Spiele, die kein APK sind (siehe `RecipeTree`).
    public var trees: [RecipeTree]?
    /// Versteht das Spiel eine Liste eigener Server (Adressen, Admin-Zugang)? Dann steht hier, wohin sie gehört.
    public var servers: ServerListSupport?
    /// Hat das Spiel einen Mixed-Reality-Modus, der hier funktioniert (der eigene Raum ist zu sehen)? Die
    /// Übersicht kann danach filtern. Fehlt die Angabe, gilt sie als nein.
    public var mixedReality: Bool?
    /// Asset packs that lie on the device as files of their own, for the list the toolchain's runtime reads
    /// (`AssetFilesList`). Without it, no list is written; one AVP Play wrote earlier is emptied, any other left alone.
    public var assetFiles: [AssetFileEntry]?
    /// Hat das Spiel einen Steam Workshop, dessen Inhalte das Spiel als lokale Add-ons liest? Dann lassen sich Items
    /// daraus auswählen; jedes wird zu einer wählbaren Datei (siehe `WorkshopList`).
    public var workshop: WorkshopSupport?
    /// A game that asks for its owner itself: neither Meta nor Steam confirms ownership to AVP Play, the game's own
    /// program does, on the headset (Minecraft asks for a Microsoft account in its start window). What the player has
    /// to know about that stands here and is shown on the game's page, on the Mac and on the Remote, where other
    /// games name their store. Absent for every other game.
    public var gameAccount: GameAccount?
    /// A game whose program parts are built on the user's own Mac before the toolchain builds its app (Minecraft: the
    /// client comes from Mojang's servers and is compiled here). Names the builder and says what the build asks of
    /// the Mac (`PartsBuilder`). Absent for every other game.
    public var builder: PartsBuilder?

    public struct GameAccount: Codable, Sendable, Equatable {
        /// The heading: what is needed, in a few words.
        public var title: LocalizedText
        /// The sentences below it, one paragraph each: what counts, where the sign-in happens, where it is kept.
        public var notes: [LocalizedText]

        public init(title: LocalizedText, notes: [LocalizedText]) {
            self.title = title
            self.notes = notes
        }
    }

    public struct IconSource: Codable, Sendable, Equatable {
        /// Steam-App-ID: Hintergrund und Logo aus dem lokalen Bildspeicher des Steam-Clients des Nutzers.
        public var steamAppId: String?
        /// Store-App-ID bei Meta, wenn das Rezept selbst nicht aus dem Meta-Store kommt, das Spiel dort aber eine
        /// Seite hat: Von ihr stammen dann Titelbild und Icon, und unter ihr führt der Katalog des Projekts das Spiel.
        public var metaAppId: String?
        /// Pictures that lie inside the archive of game parts built on this Mac (`Recipe.builder`, `GameParts`), for a
        /// game that has neither a store page nor a Steam entry: the picture of the tile and the game's page is made
        /// from them, on this Mac, once the parts are built (`ArchiveArt`). Nothing of it is part of the project.
        public var archive: ArchivePictures?
        /// The game's client icon on Valve's image server (`clienticon` in the app's Steam entry, a hash): the square
        /// picture Steam itself shows for the game, up to 256 pixels. For an older Steam game whose library has no
        /// background and logo to make an icon from; fetched on this Mac at install, from Valve, like the other pictures.
        public var steamClientIcon: String?

        public init(steamAppId: String? = nil, metaAppId: String? = nil, archive: ArchivePictures? = nil, steamClientIcon: String? = nil) {
            self.steamAppId = steamAppId
            self.metaAppId = metaAppId
            self.archive = archive
            self.steamClientIcon = steamClientIcon
        }
    }

    /// Where two pictures lie inside the archive of the game's parts (a zip). Each is the path of an entry below the folder of the
    /// app in it, as it ends: `klepton-payload/…/objects/f0/f006…` names the one entry whose path is that or ends in
    /// `/` and that, so the name of the folders above does not matter.
    public struct ArchivePictures: Codable, Sendable, Equatable {
        /// The game's own icon (square; any format the system reads, `.icns` too).
        public var icon: String
        /// A picture of the game that goes behind the icon. Without it the icon stands on a plain ground.
        public var background: String?
        /// Where the same two files can be fetched before the parts are built, so that the game has its picture from
        /// the start: an `https` address under which the game's own publisher serves them by content. Each entry's
        /// last path component must then be the SHA-1 of the file (40 hex digits); it is fetched from
        /// `<origin>/<its first two digits>/<it>` and kept only when its SHA-1 is that name.
        public var origin: String?

        public init(icon: String, background: String? = nil, origin: String? = nil) {
            self.icon = icon
            self.background = background
            self.origin = origin
        }
    }

    public struct StoreInfo: Codable, Sendable {
        /// Store-App-ID für Besitz- und Kaufabfrage. Fehlt sie, kann der Besitz nicht geprüft werden.
        public var appId: String?
        /// Das Spiel bleibt bei der Fassung dieses Rezepts: eine neuere aus dem Store wird nicht angeboten.
        /// Für Spiele, deren neuere Fassungen bekanntermaßen nicht laufen (Beat Saber).
        public var pinned: Bool?
        /// Steam-App-ID, wenn dieses Rezept das Spiel aus einem Steam-Kauf beschreibt (die Android-Fassung, die
        /// Steam ausliefert). Besitz und Zusatzinhalte bestätigt dann Steam, nicht Meta; `appId` fehlt.
        public var steamAppId: String?

        public init(appId: String?, pinned: Bool? = nil, steamAppId: String? = nil) {
            self.appId = appId
            self.pinned = pinned
            self.steamAppId = steamAppId
        }
    }

    /// Woher ein Spiel gekauft ist – und wer deshalb Besitz und Zusatzinhalte bestätigt.
    public enum Source: String, Codable, Sendable, CaseIterable {
        case meta, steam
    }

    /// Unter welcher Meta-Store-App das Spiel im Katalog und im Store zu finden ist – auch wenn dieses Rezept es
    /// aus einer anderen Kaufquelle beschreibt.
    public var catalogAppId: String? { store.appId ?? icon?.metaAppId }

    /// Die Steam-App, deren Bilder (Bibliotheksbild, Logo, Titelbild) das Spiel bekommt: die Kaufquelle, oder bei
    /// einer Sonderapp, die ihre Spieldaten aus einem Steam-Kauf nimmt (Counter-Strike, Portal), die App des Kaufs.
    public var steamArtAppId: String? { store.steamAppId ?? icon?.steamAppId }

    /// Die Kaufquelle dieses Rezepts; `nil` bei einer Sonderapp, die zu keinem Store-Titel gehört.
    public var source: Source? {
        if store.appId != nil { return .meta }
        if store.steamAppId != nil { return .steam }
        return nil
    }
    public struct Toolchain: Codable, Sendable {
        public var target: String
        public var minCommit: String
        /// Which kind of toolchain builds this game, where it is not the usual one (Klepton): a game that is neither
        /// an Android nor a Linux program needs a toolchain of its own (`vxruntime`: a Windows game recompiled ahead of
        /// time). The game is then only ever built with a toolchain that says it is of this kind, and such a toolchain
        /// builds nothing else. Absent for every Klepton game.
        public var kind: String?
        /// For a game with a toolchain of its own: where that comes from (`ToolchainSource`). The app fetches it as
        /// part of the game's first job. Without it the toolchain has to be chosen by hand.
        public var source: ToolchainSource?
        /// For a game with a toolchain of its own: what that toolchain is called where the app names it (“VXRuntime”).
        /// Its state numbers count something else than Klepton's, so they are never shown without this name. Absent:
        /// the `kind` stands there.
        public var title: String?

        public init(target: String, minCommit: String, kind: String? = nil, source: ToolchainSource? = nil, title: String? = nil) {
            self.target = target
            self.minCommit = minCommit
            self.kind = kind
            self.source = source
            self.title = title
        }
    }
    public struct Status: Codable, Sendable {
        public var playability: String
        public var download: String
        public var notes: [LocalizedText]?
    }
}

public struct RecipeFile: Codable, Sendable, Hashable {
    public var name: String
    public var role: String
    /// Datei-ID im Store (Binär- oder Asset-ID). Über sie wird gezielt geladen.
    public var id: String
    public var size: Int64?
    public var sha256: String?
    public var required: Bool
    /// Zielordner unterhalb von `Documents/` im Datencontainer der App; `nil` = wird nicht kopiert.
    public var dest: String?
    /// Abweichender Dateiname am Ziel (das APK heißt im Store anders, als die Toolchain es erwartet).
    public var localName: String?
    public var locale: String?
    /// Woher die Datei kommt. Fehlt die Angabe, ist es der Meta-Store (Download per `id`).
    public var source: FileSource?
    /// Wie eine wählbare Datei dem Nutzer angeboten wird (etwa eine Sprachausgabe von Fans). Eine wählbare Datei
    /// ohne Sprache und ohne diesen Namen wird nicht angeboten; sie lässt sich dann nur mit Namen wählen.
    public var title: LocalizedText?
    /// Ist die Datei nicht (mehr) gewählt, wird sie auf dem Gerät durch eine leere ersetzt. Löschen lässt sich im
    /// Datenbereich einer App von außen nichts, überschreiben schon – und das gibt den Platz frei. Nur für Dateien,
    /// bei denen das Programm des Spiels eine leere Datei wie eine fehlende behandelt und selbst wegräumt.
    public var clearable: Bool?
}

/// Quellen für „Sonderapps“, deren Dateien nicht aus dem Meta-Store stammen.
public struct FileSource: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable {
        /// Öffentlich und frei ladbar (z. B. ein quelloffener Port). Eine Prüfsumme im Rezept ist Pflicht.
        case url
        /// Vom Nutzer bereitzustellen (z. B. Dateien aus seinem eigenen Steam-Kauf). Wird nie geladen.
        case user
    }
    public var kind: Kind
    public var url: String?
    /// Hinweis für den Nutzer, woher er die Datei bekommt.
    public var hint: LocalizedText?
    /// Wo die Datei bei Steam liegt, falls sie aus einem Steam-Kauf stammt. Dann kann Valves eigenes Werkzeug
    /// sie mit dem Konto des Nutzers holen – und tut das nur für ein Spiel, das diesem Konto gehört.
    public var steam: SteamSource?
    /// Für einen Ordnerbestand mit freier Adresse: Die Adresse führt zu einem Archiv, aus dem der Ordner entsteht.
    public var archive: ArchiveSource?
}

/// Ein Archiv (tar, auch gepackt), aus dem ein Ordnerbestand entsteht. Angenommen wird es nur mit genau dieser
/// Prüfsumme – was darin steht, ist danach so festgelegt wie eine einzelne Datei mit Prüfsumme.
public struct ArchiveSource: Codable, Sendable, Hashable {
    public var sha256: String
    public var size: Int64?
    /// Der Ordner im Archiv, der den Bestand bildet; fehlt er, ist es die oberste Ebene des Archivs.
    public var folder: String?
}

/// Ein Stand eines Steam-Spiels: die App, und die Depots in genau der Fassung, für die das Rezept gilt.
public struct SteamSource: Codable, Sendable, Hashable {
    public struct Depot: Codable, Sendable, Hashable {
        public var id: String
        /// Die Fassung des Depots (Manifest). Ohne sie käme, was Valve gerade ausliefert.
        public var manifest: String
        /// Größe laut Valve, für die Fortschrittsanzeige.
        public var bytes: Int64?
    }
    public var app: String
    /// In dieser Reihenfolge; bei einem Ordnerbestand überschreibt ein späteres Depot nichts aus einem früheren.
    public var depots: [Depot]
    /// Nur für Ordnerbestände: der Ordner im Depot, der den Bestand bildet.
    public var folder: String?

    /// Kennungen sind Ziffern, Ordner ein schlichter relativer Name – was im Rezept steht, wird zu Argumenten
    /// eines fremden Werkzeugs und zu Pfaden auf der Platte.
    public var isSane: Bool {
        func digits(_ s: String) -> Bool { (1...24).contains(s.count) && s.allSatisfy { $0.isASCII && $0.isNumber } }
        return digits(app) && !depots.isEmpty && depots.allSatisfy { digits($0.id) && digits($0.manifest) }
            && (folder ?? "x").allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") } && folder != ""
    }
}

public struct Addons: Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Die Dateien bekommt jeder Besitzer; freigeschaltet wird über die vom Store bestätigte Kaufliste.
        case purchaseList = "purchase-list"
        /// Der Store liefert nur Gekauftes aus; gemeldet wird, was vorhanden ist.
        case deliveredAssets = "delivered-assets"
    }
    public var kind: Kind
    public var dest: String?
    public var items: [AddonItem]?
    /// Für ein Spiel aus Steam: die App-IDs seiner Zusatzinhalte. Für jede wird Steam gefragt, ob das Konto sie
    /// besitzt; die bestätigten bilden die Kaufliste.
    public var steamApps: [String]?
}

public struct AddonItem: Codable, Sendable, Hashable {
    public var sku: String
    public var name: String
    public var id: String
    public var size: Int64?
    public var sha256: String?
    public var group: String?

    /// Ein Zusatzinhalt wird wie eine wählbare Datei behandelt, sobald der Kauf bestätigt ist.
    public func asFile(dest: String?) -> RecipeFile {
        RecipeFile(name: name, role: "addon", id: id, size: size, sha256: sha256, required: false,
                   dest: dest, localName: nil, locale: nil, source: nil)
    }
}

public enum RecipeError: Error, CustomStringConvertible, Equatable {
    case unsupportedSchema(Int)
    case invalid(String)

    public var description: String {
        switch self {
        case .unsupportedSchema(let v): return L("Recipe schema \(v) is not supported.", "Rezeptschema \(v) wird nicht unterstützt.")
        case .invalid(let why): return L("Invalid recipe: \(why)", "Ungültiges Rezept: \(why)")
        }
    }
}

extension Recipe {
    public static let supportedSchema = 1

    /// What the game's own toolchain is called, for a game that is not built with Klepton: its title, else its kind.
    public var ownToolchainTitle: String? { toolchain.kind.map { toolchain.title ?? $0 } }

    /// How a state of this game's toolchain is named in sentences and lists: the plain number for Klepton
    /// (“891”), and with the toolchain's name in front for a game with a toolchain of its own (“VXRuntime 434”) –
    /// that number counts another project's states and must not read as one of AVP Play's.
    public func toolchainName(_ name: String) -> String { ownToolchainTitle.map { "\($0) \(name)" } ?? name }

    /// Prüft, was ein Rezept aus fremder Hand nicht dürfen soll: Pfade nach außen, uneindeutige Namen,
    /// IDs, die keine sind. Wird beim Laden immer ausgeführt.
    public func validate() throws {
        guard schema == Recipe.supportedSchema else { throw RecipeError.unsupportedSchema(schema) }
        guard Recipe.isSafeName(id) else { throw RecipeError.invalid(L("identifier '\(id)'", "Kennung '\(id)'")) }
        // A toolchain of another kind is named plainly, and one that is fetched is fetched from a sane place – and
        // only for a game that says which kind it is, so that nothing fetched ever stands in for Klepton.
        if let kind = toolchain.kind {
            guard Recipe.isSafeName(kind), kind != AVPPlayCore.Toolchain.kleptonKind, kind.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber) }) else {
                throw RecipeError.invalid(L("toolchain kind '\(kind)'", "Toolchain-Art '\(kind)'"))
            }
        }
        if let title = toolchain.title {
            guard toolchain.kind != nil, (1...40).contains(title.count), title == title.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) else {
                throw RecipeError.invalid(L("toolchain title", "Name der Toolchain"))
            }
        }
        if let source = toolchain.source {
            guard toolchain.kind != nil, source.isSane, toolchain.minCommit.count >= 7, source.commit.hasPrefix(toolchain.minCommit) else {
                throw RecipeError.invalid(L("toolchain source", "Quelle der Toolchain"))
            }
        }
        // Steam-Kennungen werden zu Argumenten für Valves Werkzeug: nur Ziffern. Und ein Rezept hat eine Kaufquelle.
        func steamId(_ s: String) -> Bool { (1...24).contains(s.count) && s.allSatisfy { $0.isASCII && $0.isNumber } }
        if let steam = store.steamAppId {
            guard steamId(steam), store.appId == nil else { throw RecipeError.invalid(L("Steam app ID", "Steam-App-ID")) }
        }
        guard (addons?.steamApps ?? []).allSatisfy(steamId) else {
            throw RecipeError.invalid(L("Steam add-on IDs", "Steam-Kennungen der Zusatzinhalte"))
        }
        var names = Set<String>()
        let addonFiles = (addons?.items ?? []).map { $0.asFile(dest: addons?.dest) }
        for f in files + addonFiles {
            guard Recipe.isSafeName(f.name) else { throw RecipeError.invalid(L("file name '\(f.name)'", "Dateiname '\(f.name)'")) }
            if let l = f.localName, !Recipe.isSafeName(l) { throw RecipeError.invalid(L("destination name '\(l)'", "Zielname '\(l)'")) }
            switch f.source?.kind {
            case nil:
                guard !f.id.isEmpty, f.id.allSatisfy(\.isNumber) else { throw RecipeError.invalid(L("file ID of '\(f.name)'", "Datei-ID von '\(f.name)'")) }
            case .url:
                // Ein freier Download ist nur mit https und mit Prüfsumme zulässig: sonst wüsste niemand, was ankommt.
                guard let raw = f.source?.url, let url = URL(string: raw), url.scheme == "https", url.host != nil else {
                    throw RecipeError.invalid(L("address of '\(f.name)'", "Adresse von '\(f.name)'"))
                }
                guard f.sha256 != nil else {
                    throw RecipeError.invalid(L("'\(f.name)': public download without a checksum", "'\(f.name)': freier Download ohne Prüfsumme"))
                }
            case .user:
                break
            }
            // Ein Steam-Eintrag wird zu Argumenten für Valves Werkzeug; und was daher kommt, muss sich an einer
            // Prüfsumme messen lassen.
            if let steam = f.source?.steam {
                guard steam.isSane, steam.folder == nil else { throw RecipeError.invalid(L("Steam entry of '\(f.name)'", "Steam-Eintrag von '\(f.name)'")) }
                guard f.sha256 != nil else {
                    throw RecipeError.invalid(L("'\(f.name)': from Steam without a checksum", "'\(f.name)': aus Steam ohne Prüfsumme"))
                }
            }
            guard names.insert(f.name).inserted else {
                throw RecipeError.invalid(L("file name '\(f.name)' appears twice", "Dateiname '\(f.name)' kommt doppelt vor"))
            }
            if let d = f.dest, !Recipe.isSafeRelativePath(d) { throw RecipeError.invalid(L("destination folder '\(d)'", "Zielordner '\(d)'")) }
            if let h = f.sha256, !(h.count == 64 && h.allSatisfy { $0.isHexDigit }) {
                throw RecipeError.invalid(L("checksum of '\(f.name)'", "Prüfsumme von '\(f.name)'"))
            }
            if let s = f.size, s < 0 { throw RecipeError.invalid(L("size of '\(f.name)'", "Größe von '\(f.name)'")) }
        }
        var roles = Set<RecipeTree.Role>()
        var dataDestinations = Set<String>()
        for t in trees ?? [] {
            guard Recipe.isSafeName(t.name), names.insert(t.name).inserted else {
                throw RecipeError.invalid(L("folder name '\(t.name)'", "Ordnername '\(t.name)'"))
            }
            if t.role == .data {
                // Ein Datenordner braucht einen Ort auf dem Gerät, und zwar einen eigenen: zwei Bäume am selben Ort
                // würden einander für unvollständig halten.
                guard let d = t.dest, !d.isEmpty, Recipe.isSafeRelativePath(d), dataDestinations.insert(d).inserted else {
                    throw RecipeError.invalid(L("destination folder of '\(t.name)'", "Zielordner von '\(t.name)'"))
                }
            } else {
                // Die Rollen eines Linux-Spiels gibt es je einmal; wohin sie gehören, weiß die Toolchain.
                guard roles.insert(t.role).inserted else {
                    throw RecipeError.invalid(L("folder role '\(t.role.rawValue)' appears twice", "Ordnerrolle '\(t.role.rawValue)' kommt doppelt vor"))
                }
                guard t.dest == nil else {
                    throw RecipeError.invalid(L("'\(t.name)': only a data folder has a destination", "'\(t.name)': einen Zielordner hat nur ein Datenordner"))
                }
            }
            if let only = t.only {
                guard !only.isEmpty, only.allSatisfy(Recipe.isSafeName), Set(only).count == only.count else {
                    throw RecipeError.invalid(L("contents of '\(t.name)'", "Inhalt von '\(t.name)'"))
                }
            }
            // Ohne Kenndatei wäre jeder beliebige Ordner „der richtige“.
            guard !t.markers.isEmpty else { throw RecipeError.invalid(L("'\(t.name)': no marker file", "'\(t.name)': keine Kenndatei")) }
            for m in t.markers {
                guard !m.path.isEmpty, Recipe.isSafeRelativePath(m.path) else {
                    throw RecipeError.invalid(L("marker file '\(m.path)'", "Kenndatei '\(m.path)'"))
                }
                guard m.sha256.count == 64, m.sha256.allSatisfy({ $0.isHexDigit }) else {
                    throw RecipeError.invalid(L("checksum of '\(m.path)'", "Prüfsumme von '\(m.path)'"))
                }
                if let s = m.size, s < 0 { throw RecipeError.invalid(L("size of '\(m.path)'", "Größe von '\(m.path)'")) }
            }
            if t.source.kind == .url {
                guard let raw = t.source.url, let url = URL(string: raw), url.scheme == "https", url.host != nil else {
                    throw RecipeError.invalid(L("address of '\(t.name)'", "Adresse von '\(t.name)'"))
                }
                // Ein Ordner aus dem Netz ist ein Archiv, und ein Archiv ohne Prüfsumme könnte alles enthalten.
                guard let archive = t.source.archive, archive.sha256.count == 64, archive.sha256.allSatisfy({ $0.isHexDigit }),
                      (archive.size ?? 0) >= 0, archive.folder.map({ !$0.isEmpty && Recipe.isSafeRelativePath($0) }) ?? true else {
                    throw RecipeError.invalid(L("archive of '\(t.name)'", "Archiv von '\(t.name)'"))
                }
            }
            if let steam = t.source.steam, !steam.isSane {
                throw RecipeError.invalid(L("Steam entry of '\(t.name)'", "Steam-Eintrag von '\(t.name)'"))
            }
        }
        if let app = store.appId, !(app.allSatisfy(\.isNumber) && !app.isEmpty) {
            throw RecipeError.invalid(L("store app ID", "Store-App-ID"))
        }
        if let servers {
            guard Recipe.isSafeRelativePath(servers.dest), Recipe.isSafeName(servers.file),
                  servers.defaultPort.map({ (1...65535).contains($0) }) ?? true else {
                throw RecipeError.invalid(L("server list", "Serverliste"))
            }
            for server in servers.builtin ?? [] {
                guard GameServerStore.normalize(server.address, defaultPort: servers.defaultPort ?? 27015) != nil,
                      !server.name.isEmpty, GameServerStore.cleanName(server.name) == server.name else {
                    throw RecipeError.invalid(L("built-in server '\(server.address)'", "eingebauter Server '\(server.address)'"))
                }
            }
        }
        if let steam = icon?.steamAppId, !(steam.allSatisfy(\.isNumber) && !steam.isEmpty) {
            throw RecipeError.invalid(L("Steam app ID", "Steam-App-ID"))
        }
        // The client icon's hash becomes part of an address: 40 hex digits, and only with the game's Steam app ID.
        if let hash = icon?.steamClientIcon {
            guard icon?.steamAppId != nil, hash.count == 40, hash.allSatisfy({ $0.isHexDigit && ($0.isNumber || $0.isLowercase) }) else {
                throw RecipeError.invalid(L("Steam client icon", "Steam-Client-Icon"))
            }
        }
        // What builds the game's parts is fetched and run on this Mac: a sane, pinned place, and plain sentences.
        if let builder {
            guard builder.source.isSane, (1...8).contains(builder.notes.count), builder.notes.allSatisfy({ Recipe.isPlainText($0, upTo: 600) }) else {
                throw RecipeError.invalid(L("builder of the game's parts", "Bauwerkzeug für die Spielteile"))
            }
        }
        // Paths of pictures inside the parts archive become arguments of a system tool: plain relative paths, no patterns.
        if let pictures = icon?.archive {
            guard builder != nil, ([pictures.icon] + [pictures.background].compactMap { $0 }).allSatisfy(Recipe.isArchiveEntry),
                  pictures.origin.map({ ArchiveArt.originBase($0) != nil
                      && ([pictures.icon] + [pictures.background].compactMap { $0 }).allSatisfy { ArchiveArt.contentName($0) != nil } }) ?? true else {
                throw RecipeError.invalid(L("pictures in the archive of the game's parts", "Bilder im Archiv der Spielteile"))
            }
        }
        if let gameAccount {
            guard Recipe.isPlainText(gameAccount.title, upTo: 80), (1...6).contains(gameAccount.notes.count),
                  gameAccount.notes.allSatisfy({ Recipe.isPlainText($0, upTo: 600) }) else {
                throw RecipeError.invalid(L("note on the game's own account", "Hinweis zum eigenen Konto des Spiels"))
            }
        }
        if let assetFiles { try AssetFilesList.validate(assetFiles, recipe: self) }
        if let workshop, !workshop.isSane {
            throw RecipeError.invalid(L("Steam Workshop entry", "Eintrag für den Steam Workshop"))
        }
    }

    static func isSafeName(_ s: String) -> Bool {
        !s.isEmpty && s != "." && s != ".." && !s.contains("/") && !s.contains("\\") && !s.contains("\0")
            && !s.hasPrefix(".")
    }

    /// Whether the game brings its data inside its app: its parts are built on this Mac and packed into the app, and
    /// nothing in the recipe belongs into the app's data folder on the device. Then there is nothing to copy after
    /// the install.
    public var carriesItsData: Bool {
        builder != nil && (trees ?? []).isEmpty && addons == nil && servers == nil && assetFiles == nil
            && files.allSatisfy { $0.dest == nil }
    }

    /// A sentence a recipe shows the user: something in every language it names, of a sane length, on one line.
    static func isPlainText(_ text: LocalizedText, upTo limit: Int) -> Bool {
        !text.values.isEmpty && text.values.values.allSatisfy { value in
            (1...limit).contains(value.count) && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        }
    }

    /// A path of an entry inside an archive, as a recipe may name it: relative, without `.`/`..`, and without the
    /// characters the system's unzip reads as a pattern or an option.
    static func isArchiveEntry(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 400 && isSafeRelativePath(s) && !s.hasPrefix("-")
            && !s.contains(where: { "*?[]\\".contains($0) || $0.isNewline })
    }

    static func isSafeRelativePath(_ s: String) -> Bool {
        if s.isEmpty { return true }
        if s.hasPrefix("/") || s.contains("\\") || s.contains("\0") { return false }
        return s.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}

/// Lädt Rezepte aus einem Ordner. Ein Rezept, das die Prüfung nicht besteht, wird nicht geladen.
/// Unter welchen Versionscodes dasselbe Spiel aus einer anderen Kaufquelle installiert wäre – gefragt von allem,
/// was eine Installation auf dem Gerät einem Rezept zuordnet (Spielstände holen und zurückspielen): Beide
/// Fassungen liegen unter derselben Kennung auf dem Gerät, gehören aber nicht zusammen.
///
/// App, Kommandozeile und Hintergrunddienst nennen einmal den Ordner der mitgelieferten Rezepte; ohne ihn gilt
/// nichts als fremd, wie vor den Kaufquellen.
public enum OtherSources {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var directory: URL?
    nonisolated(unsafe) private static var cache: [String: Set<Int>] = [:]

    public static func use(recipes: URL?) {
        lock.lock(); defer { lock.unlock() }
        guard directory != recipes else { return }
        directory = recipes
        cache = [:]
    }

    public static func builds(of recipe: Recipe) -> Set<Int> {
        lock.lock(); defer { lock.unlock() }
        guard let directory, let source = recipe.source else { return [] }
        let key = "\(recipe.id)/\(source.rawValue)"
        if let known = cache[key] { return known }
        let store = RecipeStore(directory: directory)
        let family = ((try? store.load(id: recipe.id)).map { [$0] } ?? [])
            + store.loadVariants().filter { $0.id == recipe.id } + store.loadSources().filter { $0.id == recipe.id }
        let codes = Set(family.filter { $0.source != source }.map(\.versionCode))
        cache[key] = codes
        return codes
    }

    /// Stammt die installierte App aus der anderen Kaufquelle? Ihr Stempel ist „<Versionscode>.<Toolchain>“.
    public static func owns(_ app: InstalledApp, insteadOf recipe: Recipe) -> Bool {
        guard let parts = app.bundleVersion?.split(separator: "."), parts.count == 2, let code = Int(parts[0]),
              code != recipe.versionCode else { return false }
        return builds(of: recipe).contains(code)
    }
}

public struct RecipeStore: Sendable {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }

    public func loadAll() throws -> [Recipe] {
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try urls.map(load(url:))
    }

    public func load(id: String) throws -> Recipe {
        guard Recipe.isSafeName(id) else { throw RecipeError.invalid(L("identifier '\(id)'", "Kennung '\(id)'")) }
        return try load(url: directory.appendingPathComponent("\(id).json"))
    }

    public func load(url: URL) throws -> Recipe {
        let recipe = DraftRecipe.withKnownContent(try JSONDecoder().decode(Recipe.self, from: Data(contentsOf: url)))
        try recipe.validate()
        return recipe
    }

    /// Der Unterordner mit Rezepten für eine andere Kaufquelle: `sources/<Kennung>.steam.json`.
    public static let sourcesFolder = "sources"

    /// Rezepte für dasselbe Spiel aus einer anderen Kaufquelle als der des Rezepts im Ordner selbst – bisher nur
    /// Steam. Ein Rezept hier trägt die Kennung seines Spiels, nennt die Steam-App und heißt nach Kennung und
    /// Quelle; was dazu nicht passt oder sich nicht lesen lässt, zählt nicht.
    public func loadSources() -> [Recipe] {
        let folder = directory.appendingPathComponent(RecipeStore.sourcesFolder, isDirectory: true)
        let urls = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
        return urls.compactMap { url -> Recipe? in
            guard let recipe = try? load(url: url), let source = recipe.source, source != .meta,
                  url.deletingPathExtension().lastPathComponent == "\(recipe.id).\(source.rawValue)" else { return nil }
            return recipe
        }
        .sorted { $0.id < $1.id }
    }

    /// Der Unterordner mit weiteren geprüften Fassungen: `versions/<Kennung>-<Versionscode>.json`.
    public static let variantsFolder = "versions"

    /// Weitere Fassungen, zu denen das Projekt ein eigenes Rezept führt – neben der einen im Ordner selbst, die
    /// ohne Wahl gilt. Ein Rezept hier trägt die Kennung seines Spiels und heißt nach Kennung und Versionscode;
    /// was dazu nicht passt oder sich nicht lesen lässt, zählt nicht. Die neueste Fassung zuerst.
    public func loadVariants() -> [Recipe] {
        let folder = directory.appendingPathComponent(RecipeStore.variantsFolder, isDirectory: true)
        let urls = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
        return urls.compactMap { url -> Recipe? in
            guard let recipe = try? load(url: url),
                  url.deletingPathExtension().lastPathComponent == "\(recipe.id)-\(recipe.versionCode)" else { return nil }
            return recipe
        }
        .sorted { ($0.id, $1.versionCode) < ($1.id, $0.versionCode) }
    }
}
