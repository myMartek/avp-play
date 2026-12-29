import AVPPlayCore
import SwiftUI

extension AppModel {
    /// Ab dieser Toolchain liest das gebaute Spiel das Ticket.
    static let steamTicketToolchain = 999

    /// Was dem Start des Helfers im Weg steht.
    func steamTicketBlocker(for game: Game) -> String? {
        if device == nil { return deviceProblem ?? L("The Vision Pro is not reachable.", "Die Vision Pro ist nicht erreichbar.") }
        if isBusy(game.id) || steamBusy.contains(game.id) { return L("A job for this game is running.", "Für dieses Spiel läuft gerade ein Auftrag.") }
        if let built = game.status.builtWith, built.toolchain < Self.steamTicketToolchain {
            return L("Update the game on the Vision Pro first: the installed version cannot use the Steam sign-in yet.",
                     "Aktualisiere erst das Spiel auf der Vision Pro: Die installierte Fassung kann die Steam-Anmeldung noch nicht nutzen.")
        }
        return nil
    }

    func startSteamTicket(_ game: Game) {
        guard steamTicketProcess == nil, steamTicketBlocker(for: game) == nil else { return }
        let id = game.id, recipe = game.recipe, paths = paths
        guard let root = toolchain(for: game)?.root, let script = SteamTicketHelper.script(in: root) else {
            steamTicket = (id, .failed(L("The chosen toolchain is too old for this. Choose the newest one on this page.",
                                         "Die gewählte Toolchain ist dafür zu alt. Wähle auf dieser Seite die neueste.")))
            return
        }
        guard let library = SteamTicketHelper.steamLibrary() else {
            steamTicket = (id, .failed(L("The Mac version of the game was not found. Install Escape Simulator on this Mac with Steam; it brings the part of Steam that is needed here.",
                                         "Die Mac-Fassung des Spiels wurde nicht gefunden. Installiere Escape Simulator mit Steam auf diesem Mac; sie bringt den Teil von Steam mit, der hier gebraucht wird.")))
            return
        }
        let helper = SteamTicketProcess()
        steamTicketProcess = helper
        steamTicket = (id, .starting)
        let prefix = bundlePrefix == Toolchain.defaultBundlePrefix() ? nil : bundlePrefix
        let preferred = chosenDevice.isEmpty ? nil : chosenDevice
        Task.detached(priority: .userInitiated) {
            do {
                let control = DeviceControl()
                let device = try control.pick(udid: preferred)
                let apps = try control.apps(device: device)
                guard let bundle = SaveSync.installedBundle(recipe: recipe, store: paths.store, prefix: prefix, apps: apps) else {
                    throw InstallError.appNotInstalled(recipe.title)
                }
                await MainActor.run { self.run(helper, id: id, script: script, library: library, device: device.udid, bundle: bundle) }
            } catch {
                await MainActor.run { self.endSteamTicket(L("That did not work: \(Redaction.redact("\(error)"))", "Das ging nicht: \(Redaction.redact("\(error)"))")) }
            }
        }
    }

    private func run(_ helper: SteamTicketProcess, id: String, script: URL, library: URL, device: String, bundle: String) {
        // Inzwischen angehalten: gar nicht erst starten.
        guard steamTicket?.state == .starting else { return endSteamTicket(nil) }
        let last = LastLine()
        do {
            try helper.start(SteamTicketHelper.arguments(script: script, device: device, bundle: bundle),
                             environment: ["STEAM_API_LIB": library.path, "STEAM_APP_ID": SteamTicketHelper.appId],
                             line: { line in
                                 last.set(line)
                                 guard let state = SteamTicketHelper.state(from: line) else { return }
                                 DispatchQueue.main.async { MainActor.assumeIsolated {
                                     if self.steamTicket?.state != .stopping { self.steamTicket = (id, state) }
                                 } }
                             },
                             ended: {
                                 DispatchQueue.main.async { MainActor.assumeIsolated {
                                     self.endSteamTicket(SteamTicketHelper.endedUnexpectedly(last.value))
                                 } }
                             })
        } catch {
            endSteamTicket(SteamTicketHelper.endedUnexpectedly("\(error)"))
        }
    }

    /// Der Helfer ist zu Ende: auf Wunsch angehalten, mit einem schon genannten Grund, oder mit `why`.
    private func endSteamTicket(_ why: String?) {
        steamTicketProcess = nil
        guard let now = steamTicket else { return }
        if now.state == .stopping { steamTicket = nil } else if now.state.running { steamTicket = why.map { (now.game, .failed($0)) } }
    }

    func stopSteamTicket() {
        guard let now = steamTicket, now.state.running, steamTicketProcess != nil else { return }
        steamTicket = (now.game, .stopping)
        steamTicketProcess?.stop()
    }

    private final class LastLine: @unchecked Sendable {
        private let lock = NSLock()
        private var line: String?
        func set(_ s: String) { lock.lock(); line = s; lock.unlock() }
        var value: String? { lock.lock(); defer { lock.unlock() }; return line }
    }
}

/// Knopf auf der Seite von Escape Simulator: die Steam-Anmeldung dieses Macs fürs Spielen mit anderen weiterreichen.
struct SteamTicketBox: View {
    @EnvironmentObject var model: AppModel
    let game: Game

    var body: some View {
        let state = model.steamTicket?.game == game.id ? model.steamTicket?.state : nil
        GroupBox(L("Play Together: Steam Sign-In", "Zusammen spielen: Steam-Anmeldung")) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("To host a room yourself, the game needs a Steam sign-in. This Mac can pass on yours while you play. You need the Mac version of the game, installed with Steam.\n1. Open Steam on this Mac and sign in. If AVP Play has just installed a Steam game, quit and reopen Steam.\n2. Quit the game on the Vision Pro and click “Start”.\n3. Start the game once “Ready” appears here, and leave AVP Play open while you play.",
                       "Um selbst einen Raum zu eröffnen, braucht das Spiel eine Steam-Anmeldung. Dieser Mac kann deine weiterreichen, während du spielst. Dafür muss die Mac-Fassung des Spiels mit Steam installiert sein.\n1. Öffne Steam auf diesem Mac und melde dich an. Hat AVP Play gerade ein Steam-Spiel installiert, beende Steam und öffne es neu.\n2. Beende das Spiel auf der Vision Pro und klicke auf „Starten“.\n3. Starte das Spiel, sobald hier „Bereit“ steht, und lass AVP Play beim Spielen offen."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline) {
                    if let state, state.running {
                        Button(L("Stop", "Anhalten")) { model.stopSteamTicket() }.disabled(state == .stopping)
                    } else {
                        Button(L("Start", "Starten")) { model.startSteamTicket(game) }
                            .disabled(model.steamTicketProcess != nil || model.steamTicketBlocker(for: game) != nil)
                    }
                    status(state)
                }
                Text(L("The sign-in goes only to the game on your Vision Pro and is withdrawn when you stop.",
                       "Die Anmeldung geht nur an das Spiel auf deiner Vision Pro und wird beim Anhalten zurückgezogen."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }

    @ViewBuilder private func status(_ state: SteamTicketHelper.State?) -> some View {
        switch state {
        case .starting:
            ProgressView().controlSize(.small)
            Text(L("Getting the sign-in from Steam …", "Hole die Anmeldung von Steam …")).font(.callout).foregroundStyle(.secondary)
        case .ready:
            Label(L("Ready. Start the game now.", "Bereit. Starte jetzt das Spiel."), systemImage: "checkmark.circle.fill")
                .font(.callout).foregroundStyle(.green)
        case .stopping:
            ProgressView().controlSize(.small)
            Text(L("Withdrawing the sign-in; this can take half a minute …", "Ziehe die Anmeldung zurück; das kann eine halbe Minute dauern …"))
                .font(.callout).foregroundStyle(.secondary)
        case .retrying(let why):
            ProgressView().controlSize(.small)
            Text(why).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        case .failed(let why):
            Text(why).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        case nil:
            if let why = model.steamTicketBlocker(for: game) {
                Text(why).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
