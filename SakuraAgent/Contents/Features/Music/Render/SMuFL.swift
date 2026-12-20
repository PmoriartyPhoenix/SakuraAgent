import Foundation
import CoreGraphics
import CoreText

/// Code points from SMuFL (the Standard Music Font Layout), which the
/// bundled Bravura font follows, plus the sizes that go with them.
nonisolated enum SMuFL {
    static let fontFileName = "Bravura"
    static let fontFileExtension = "otf"

    // Clefs
    static let gClef: UInt32 = 0xE050
    static let cClef: UInt32 = 0xE05C
    static let fClef: UInt32 = 0xE062
    // Time signature digits start at 0xE080 ("0") ... 0xE089 ("9")
    static let timeSigZero: UInt32 = 0xE080
    // Noteheads
    static let noteheadWhole: UInt32 = 0xE0A2
    static let noteheadHalf: UInt32 = 0xE0A3
    static let noteheadBlack: UInt32 = 0xE0A4
    // Augmentation dot, brace
    static let augmentationDot: UInt32 = 0xE1E7
    static let brace: UInt32 = 0xE000
    static let repeatDots: UInt32 = 0xE044
    // Accidentals
    static let accidentalFlat: UInt32 = 0xE260
    static let accidentalNatural: UInt32 = 0xE261
    static let accidentalSharp: UInt32 = 0xE262
    static let accidentalDoubleSharp: UInt32 = 0xE263
    static let accidentalDoubleFlat: UInt32 = 0xE264
    // Rests
    static let restWhole: UInt32 = 0xE4E3
    static let restHalf: UInt32 = 0xE4E4
    static let restQuarter: UInt32 = 0xE4E5
    static let rest8th: UInt32 = 0xE4E6
    static let rest16th: UInt32 = 0xE4E7
    static let rest32nd: UInt32 = 0xE4E8
    static let rest64th: UInt32 = 0xE4E9
    // Flags (up = stem up). Each next value is the same flag, stem down.
    static let flag8thUp: UInt32 = 0xE240
    static let flag16thUp: UInt32 = 0xE242
    static let flag32ndUp: UInt32 = 0xE244
    static let flag64thUp: UInt32 = 0xE246

    // Sizes in staff spaces, from Bravura's engraving defaults.
    static let staffLineThickness = 0.13
    static let stemThickness = 0.12
    static let barlineThickness = 0.16
    static let thickBarlineThickness = 0.5
    static let beamThickness = 0.5
    static let beamSpacing = 0.25
    static let ledgerLineThickness = 0.16
    static let blackNoteheadWidth = 1.18
    static let wholeNoteheadWidth = 1.688
    static let ledgerLineExtension = 0.4
    static let defaultStemLength = 3.5
}

/// Vector outlines of Bravura's glyphs, in staff spaces with the baseline
/// origin at (0, 0) and y pointing up (flip when drawing). The font is read
/// straight from the app bundle, so it needs no installation or registration.
nonisolated final class MusicFontGlyphs: @unchecked Sendable {
    static let shared = MusicFontGlyphs()

    /// Bravura is designed so that one em is four staff spaces.
    private static let fontSizeInStaffSpaces: CGFloat = 4

    private let lock = NSLock()
    private var font: CTFont?
    private var didTryToLoadFont = false
    private var cachedPaths: [UInt32: CGPath] = [:]

    /// `true` when the bundled font was found and loaded.
    var isAvailable: Bool { loadedFont() != nil }

    /// The glyph's outline, or `nil` when the font or the glyph is missing.
    func path(for codepoint: UInt32) -> CGPath? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cachedPaths[codepoint] { return cached }
        guard let font = loadedFontLocked(),
              let scalar = Unicode.Scalar(codepoint) else { return nil }
        var characters = Array(String(Character(scalar)).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        guard CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count),
              let glyphPath = CTFontCreatePathForGlyph(font, glyphs[0], nil) else { return nil }
        cachedPaths[codepoint] = glyphPath
        return glyphPath
    }

    private func loadedFont() -> CTFont? {
        lock.lock()
        defer { lock.unlock() }
        return loadedFontLocked()
    }

    private func loadedFontLocked() -> CTFont? {
        if didTryToLoadFont { return font }
        didTryToLoadFont = true
        guard let url = Bundle.main.url(forResource: SMuFL.fontFileName, withExtension: SMuFL.fontFileExtension),
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let descriptor = descriptors.first else { return nil }
        font = CTFontCreateWithFontDescriptor(descriptor, Self.fontSizeInStaffSpaces, nil)
        return font
    }
}
