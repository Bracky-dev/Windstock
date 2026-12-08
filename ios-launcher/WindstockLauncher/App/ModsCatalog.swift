import Foundation

/// One switch in the mods menu.
struct ModDescriptor: Identifiable, Hashable {
    let key: String
    let title: String
    let blurb: String
    let defaultOn: Bool
    /// Keys this mod needs; shown as "needs X" and greyed out when X is off.
    let requires: [String]

    init(_ key: String, _ title: String, _ blurb: String,
         defaultOn: Bool = true, requires: [String] = []) {
        self.key = key
        self.title = title
        self.blurb = blurb
        self.defaultOn = defaultOn
        self.requires = requires
    }

    var id: String { key }
}

struct ModSection: Identifiable, Hashable {
    let title: String
    let mods: [ModDescriptor]
    var id: String { title }
}

/// The catalog mirrors the gates in work/mods/ios-tweak-035/Tweak.mm. A key
/// here with no matching ws_mod() call in the tweak does nothing, so the two
/// lists have to be changed together.
///
/// Raids and the storage IV percentage are #define'd to 0 in the tweak and
/// are deliberately absent -- a switch that cannot do anything is worse than
/// no switch. Weather (3D fog, rain, snow, wind) is shelved again since tweak
/// v150 (WEATHER_FX 0): its switches are gone, the tweak keeps its code.
enum ModsCatalog {
    static let sections: [ModSection] = [
        ModSection(title: "Gameplay", mods: [
            ModDescriptor("quick_catch", "Quick Catch",
                          "Keeps the Run button on screen for the whole throw, so you can leave the encounter mid-catch."),
            ModDescriptor("mass_transfer", "Mass Transfer",
                          "Long-press in storage to select and transfer pokemon."),
            ModDescriptor("appraisal_ivs", "IVs in Appraise",
                          "Puts the Attack/Defense/Stamina numbers in the appraisal text.",
                          requires: ["mass_transfer"]),
            ModDescriptor("shiny", "Shinies",
                          "Shiny encounters, sparkles on the map and in storage. Beta, there is a known isuue with sparkles showing up on details screens.",
                          requires: ["mass_transfer"]),
            ModDescriptor("research", "Research",
                          "Binoculars button on the map and the research screens.",
                          requires: ["mass_transfer"]),
            ModDescriptor("launcher_button", "Back to Launcher",
                          "A Back to Launcher option at the bottom of the game's Settings that pauses the game and opens the launcher.",
                          requires: ["mass_transfer"]),
        ]),
        ModSection(title: "Presentation", mods: [
            ModDescriptor("night_music", "Night Music",
                          "Swaps the map music after dark. Hours set below."),
            ModDescriptor("sound_packs", "Sound Packs",
                          "Plays your own music and effect files from the pack folder."),
            ModDescriptor("fps60", "60 FPS",
                          "Unlocks the frame rate because the game caps at 30. Smoother, but older phones get hot and can stutter.",
                          defaultOn: false),
        ]),
    ]

    /// Mods that exist for the 0.71 game (work/mods/ios-trust/WSMods071.m). Shinies are
    /// vanilla there, so that switch never shows. Grows as each mod is ported.
    /// "research" (Research + Windstock Hub + Friends, work/mods/ios-trust/WSResearch071.mm)
    /// needs no mass_transfer there: sections(for:) drops requirements that aren't ported.
    /// 2026-11-20: mods back on 0.71; Quick Catch + Back to Launcher ported. Mass Transfer is
    /// vanilla there (0.67 multi-select; server071 releases every id).
    static let ported071: Set<String> = ["fps60", "research", "quick_catch", "launcher_button",
                                         "appraisal_ivs", "night_music", "sound_packs",
                                         "keep_ball071", "weather_tint"]

    /// Switches only the 0.71 game has (0.35 keeps Keep Ball as a Settings row in the game and
    /// its weather tint is not a switch there).
    static let only071: [ModSection] = [
        ModSection(title: "Gameplay", mods: [
            ModDescriptor("keep_ball071", "Keep Ball",   // own key: 0.35 reads "keep_ball" (default on) for its Settings row
                          "The ball you threw last (say an Ultra Ball) is still picked in the next encounter.",
                          defaultOn: false),
        ]),
        ModSection(title: "Presentation", mods: [
            ModDescriptor("weather_tint", "Weather Colours",
                          "The ground, sky and catch backdrop take the weather's colour."),
        ]),
    ]

    /// The sections for the game the launcher will start.
    static func sections(for game: String) -> [ModSection] {
        guard game == "071" else { return sections }
        return sections.compactMap { sec in
            let mods = sec.mods.filter { ported071.contains($0.key) }.map {
                ModDescriptor($0.key, $0.title, $0.blurb, defaultOn: $0.defaultOn,
                              requires: $0.requires.filter { ported071.contains($0) })
            }
            let extra = only071.first { $0.title == sec.title }?.mods ?? []
            let all = mods + extra
            return all.isEmpty ? nil : ModSection(title: sec.title, mods: all)
        }
    }

    static let all: [ModDescriptor] = sections.flatMap(\.mods)

    /// Switches kept out of the Mods screen -- only in the Dev menu (10 taps on Version).
    static let freeCamera = "free_camera"
    static let hidden: [ModDescriptor] = [
        ModDescriptor(freeCamera, "Free Camera", "Camera button on every screen: joysticks to fly the camera.",
                      defaultOn: false),
    ]
    /// Everything the tweak may read, shown or not.
    static let allKnown: [ModDescriptor] = all + hidden + only071.flatMap(\.mods)

    static func descriptor(for key: String) -> ModDescriptor? {
        allKnown.first { $0.key == key }
    }

    /// Tunables the tweak reads out of the "values" section.
    static let nightStartHour = "night_start_hour"
    static let nightEndHour = "night_end_hour"
}
