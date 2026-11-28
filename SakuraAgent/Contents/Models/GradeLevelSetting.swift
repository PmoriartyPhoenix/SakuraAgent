import Foundation

/// What the user picks in Settings → Grade level. One choice drives both the
/// kanji used in Japanese replies and the math level Homework Helper teaches
/// at. `.auto` picks neither up front: the kanji the student types set the
/// kanji grade, and the math problem sets the math level.
///
/// Raw values 1–7 match the old kanji-only setting (7 was "no restriction"),
/// so a stored choice from before this existed keeps its meaning.
nonisolated enum GradeLevelSetting: Int, CaseIterable, Sendable, Equatable {
    case grade1 = 1
    case grade2 = 2
    case grade3 = 3
    case grade4 = 4
    case grade5 = 5
    case grade6 = 6
    case middleSchool = 8
    case highSchool = 9
    case allLevels = 7
    case auto = 10

    var displayName: String {
        switch self {
        case .grade1: String(localized: "Grade 1")
        case .grade2: String(localized: "Grade 2")
        case .grade3: String(localized: "Grade 3")
        case .grade4: String(localized: "Grade 4")
        case .grade5: String(localized: "Grade 5")
        case .grade6: String(localized: "Grade 6")
        case .middleSchool: String(localized: "Middle school")
        case .highSchool: String(localized: "High school")
        case .allLevels: String(localized: "All levels")
        case .auto: String(localized: "Auto")
        }
    }

    /// The kanji limit this choice sets. Middle school and up read the full
    /// jōyō set, so nothing is restricted; `nil` for `.auto`, which waits for
    /// the student's typing.
    var kanjiGrade: KanjiGradeLevel? {
        switch self {
        case .grade1: .grade1
        case .grade2: .grade2
        case .grade3: .grade3
        case .grade4: .grade4
        case .grade5: .grade5
        case .grade6: .grade6
        case .middleSchool, .highSchool, .allLevels: .juniorHighAndAbove
        case .auto: nil
        }
    }

    /// `detectedKanjiGrade` is what the student's typed kanji suggested so
    /// far; only `.auto` uses it.
    func mathTarget(detectedKanjiGrade: KanjiGradeLevel?) -> MathTarget {
        switch self {
        case .grade1: .elementary(.grade1)
        case .grade2: .elementary(.grade2)
        case .grade3: .elementary(.grade3)
        case .grade4: .elementary(.grade4)
        case .grade5: .elementary(.grade5)
        case .grade6: .elementary(.grade6)
        case .middleSchool: .middleSchool
        case .highSchool: .highSchool
        case .allLevels: .unrestricted
        case .auto: .auto(detectedKanjiGrade: detectedKanjiGrade)
        }
    }
}

/// How high Homework Helper may go on the math ladder.
nonisolated enum MathTarget: Equatable, Sendable {
    case elementary(KanjiGradeLevel)
    case middleSchool
    case highSchool
    /// No ceiling; the problem alone decides.
    case unrestricted
    /// No ceiling either, but the student's own level counts: the kanji grade
    /// her typing suggested, when there is one.
    case auto(detectedKanjiGrade: KanjiGradeLevel?)
}
