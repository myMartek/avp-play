import AppKit
import AVPPlayCore
import SwiftUI

/// Die Protokolle eines Spiels von der Vision Pro holen, als Zip-Datei im Download-Ordner (GameLogs).
extension AppModel {
    func fetchGameLogs(_ game: Game) {
        guard !logsBusy.contains(game.id) else { return }
        logsBusy.insert(game.id)
        logsNote[game.id] = nil
        let paths = paths, recipe = game.recipe, version = appVersion
        let prefix = bundlePrefix == Toolchain.defaultBundlePrefix() ? nil : bundlePrefix
        let preferred = chosenDevice.isEmpty ? nil : chosenDevice
        let toolchain = toolchain(for: game).map { String($0.version()) }
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        Task.detached(priority: .userInitiated) {
            var zip: URL?
            let note: String
            do {
                let r = try GameLogs.collect(recipe: recipe, store: paths.store, prefix: prefix, preferredDevice: preferred,
                                             appVersion: version, toolchain: toolchain, into: downloads)
                zip = r.zip
                note = L("Saved as \(r.zip.lastPathComponent) in Downloads (\(r.files.count) files). Attach it to your report.",
                         "Gesichert als \(r.zip.lastPathComponent) im Download-Ordner (\(r.files.count) Dateien). Hänge sie an deinen Bericht.")
            } catch {
                note = L("Fetching the log did not work: \(Redaction.redact("\(error)"))",
                         "Das Protokoll ließ sich nicht holen: \(Redaction.redact("\(error)"))")
            }
            let made = zip
            await MainActor.run {
                self.logsBusy.remove(recipe.id)
                self.logsNote[recipe.id] = note
                if let made { self.logsZip[recipe.id] = made; NSWorkspace.shared.activateFileViewerSelecting([made]) }
            }
        }
    }
}

struct GameLogsBox: View {
    @EnvironmentObject var model: AppModel
    let game: Game

    var body: some View {
        let busy = model.logsBusy.contains(game.id)
        GroupBox(L("Game Log", "Spielprotokoll")) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("When the game crashes, closes or shows something wrong: quit it and fetch its log here right away – the headset keeps only the last two starts. You get one zip file in your Downloads folder to attach to a report or issue. It holds the game's log and the crash reports visionOS kept for this game. Names, accounts and device identifiers are taken out.",
                       "Wenn das Spiel abstürzt, sich schließt oder etwas falsch zeigt: beende es und hol hier gleich sein Protokoll – das Headset hebt nur die letzten zwei Starts auf. Du bekommst eine Zip-Datei im Download-Ordner, die du an einen Bericht oder ein Issue hängen kannst. Darin sind das Protokoll und die Absturzberichte, die visionOS für dieses Spiel aufgehoben hat. Namen, Konten und Gerätekennungen werden herausgenommen."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let note = model.logsNote[game.id] {
                    Label(note, systemImage: "info.circle").font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button(L("Save Game Log …", "Spielprotokoll sichern …")) { model.fetchGameLogs(game) }
                        .disabled(busy || model.device == nil)
                        .help(model.device == nil ? (model.deviceProblem ?? L("The Vision Pro is not reachable.", "Die Vision Pro ist nicht erreichbar.")) : "")
                    if let zip = model.logsZip[game.id] {
                        Button(L("Show in Finder", "Im Finder zeigen")) { NSWorkspace.shared.activateFileViewerSelecting([zip]) }
                    }
                    if busy { ProgressView().controlSize(.small) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }
}
