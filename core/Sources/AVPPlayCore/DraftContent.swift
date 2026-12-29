import Foundation

/// What a draft cannot tell from Meta's file list but the project knows from a community fix. Only games named here
/// are touched, and only while they have no recipe of their own.
extension DraftRecipe {
    /// Games that unlock what was bought by the account's purchase list alone. Without one the toolchain answers
    /// "nothing bought". RC Pilot Trainer: its aircraft (community fix 142).
    static let purchaseListGames: Set<String> = ["8142055429181651"]

    static let puzzlingPlaces = "3931148300302917"
    static let puzzleSuffix = "_Motif.obb"

    /// Puzzling Places: the puzzles of the base game. Meta lists about 400 packs for the build, over 40 GB, one file
    /// each; the game runs with these fifteen (community fix 143).
    static let puzzlingPlacesBase: Set<String> = Set([
        "The Upper Vestibule", "Kushi Yaki Restaurant", "Karashibori Furisode Kimono", "Le Mont-Saint-Michel",
        "Blue Temple", "Wazir Khan Day and Night", "Dance of the Damned", "Tiny Glade - Summer to Winter",
        "Pedley Street Arch", "The Royal Wedding", "Persian Garden", "Return to Hrad Valdstejn",
        "The Football Night", "Visiting Wat Arun", "A lively Christmas on Fell Street",
    ].map { $0 + puzzleSuffix })

    /// The same draft with that knowledge added. Anything else comes back unchanged, and so does a draft that already
    /// has it. Also used when a draft is read, so one looked up by an older version gets it too.
    static func withKnownContent(_ recipe: Recipe) -> Recipe {
        guard let app = appId(of: recipe.id), recipe.store.appId == app, recipe.status.playability == "untested" else { return recipe }
        var result = recipe
        if purchaseListGames.contains(app), result.addons == nil {
            result.addons = Addons(kind: .purchaseList, dest: "android-files", items: nil, steamApps: nil)
        }
        // A list that lacks one of the fifteen belongs to a build with other names: then everything stays required.
        if app == puzzlingPlaces, puzzlingPlacesBase.isSubset(of: Set(result.files.map(\.name))) {
            result.files = result.files.map { file in
                var file = file
                if file.name.hasSuffix(puzzleSuffix), !puzzlingPlacesBase.contains(file.name) { file.required = false }
                return file
            }
        }
        return result
    }
}
