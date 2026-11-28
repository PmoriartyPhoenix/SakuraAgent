import Foundation

/// What math level Homework Helper teaches at. The target comes from the
/// shared grade setting (Settings → Grade level): grades 1–6 are the
/// elementary school math of that year, middle school and high school cap
/// the ladder there, "all levels" has no ceiling, and "auto" has none either
/// but pays attention to the student's own level.
nonisolated enum MathLevelGuide {
    /// Corner badge text in the Homework Helper area.
    static func badgeText(for setting: GradeLevelSetting, detectedKanjiGrade: KanjiGradeLevel?) -> String {
        guard setting == .auto else { return setting.displayName }
        guard let detectedKanjiGrade, detectedKanjiGrade != .juniorHighAndAbove else { return setting.displayName }
        return String(localized: "Auto · Grade \(detectedKanjiGrade.rawValue)")
    }

    /// Settings caption under the shared grade picker.
    static var settingsCaption: String {
        String(localized: "The grade sets the kanji used in Japanese replies and the math level Homework Helper teaches at. A problem that needs harder math is still taught with the math it needs. Auto goes by the kanji you type and the problem you ask.")
    }

    /// The part of the Homework Helper prompt about level: how far up the
    /// ladder it may go, and the rule against reaching past the problem.
    static func promptSection(for target: MathTarget, language: SupportedLanguage) -> String {
        switch language {
        case .english: return englishSection(for: target)
        case .japanese: return japaneseSection(for: target)
        }
    }

    // MARK: - English

    private static func englishSection(for target: MathTarget) -> String {
        """
        Math level. The levels, from easiest: arithmetic, pre-algebra, algebra, geometry, trigonometry, \
        pre-calculus, calculus. \(englishTarget(target)) First decide what level the problem itself is from \
        its notation and wording (a ? or a blank to fill is pre-algebra; x and y with equations is algebra; \
        angles, areas and proofs are geometry; sin, cos and tan are trigonometry; limits, derivatives and \
        integrals are calculus). Teach with the methods of that level, or an easier one that works. Never use \
        a method from a higher level than the problem needs: no calculus for an algebra problem, no algebra \
        for plain arithmetic that counting or place value solves, no trigonometric identities for a \
        right-triangle problem the Pythagorean theorem solves. If the problem is above her target level, \
        teach it with the math it genuinely needs and keep the steps small. Do not mention or suggest topics \
        beyond the problem's level or beyond what she has covered, such as "later you will learn derivatives."
        """
    }

    private static func englishTarget(_ target: MathTarget) -> String {
        switch target {
        case .elementary(let grade):
            "Her target level is elementary school grade \(grade.rawValue) math: \(englishTopics(for: grade))"
        case .middleSchool:
            "Her target level is middle school math: negative numbers, algebraic expressions, linear equations and functions, proportion, simultaneous equations, square roots, quadratic equations, the Pythagorean theorem, similarity, plane and solid geometry, probability."
        case .highSchool:
            "Her target level is high school math: quadratics and other functions, sequences, trigonometry, exponents and logarithms, vectors, probability and statistics, and, in the later years, limits, derivatives and integrals."
        case .unrestricted:
            "She has no grade ceiling set, so the problem alone decides the level."
        case .auto(let detected):
            if let detected, detected != .juniorHighAndAbove {
                "Her grade is on Auto. The kanji she types suggest about elementary school grade \(detected.rawValue), so keep your explanations at that level unless the problem needs more: \(englishTopics(for: detected))"
            } else {
                "Her grade is on Auto, so judge her level from the problem and from how she writes and what steps she shows, and teach at that level."
            }
        }
    }

    private static func englishTopics(for grade: KanjiGradeLevel) -> String {
        switch grade {
        case .grade1: "numbers to 100, adding and subtracting, counting, comparing lengths, telling time, simple shapes."
        case .grade2: "adding and subtracting in columns, the multiplication tables, numbers to 10,000, simple fractions like 1/2 and 1/4, units of length, squares, rectangles and triangles."
        case .grade3: "multiplying by 2 and 3 digits, division, decimals to tenths, basic fractions, circles and spheres, bar graphs, time, weight."
        case .grade4: "large numbers, division with remainders, decimals and fractions, angles, area of squares and rectangles, parallelograms and trapezoids, line graphs, rounding."
        case .grade5: "fractions with different denominators, multiplying and dividing decimals, averages, percentages, area of triangles and parallelograms, volume, circumference, simple proportion."
        case .grade6: "multiplying and dividing fractions, ratios, using letters like x in formulas, area of circles, speed, proportion, symmetry, scale, counting arrangements, mean and median."
        case .juniorHighAndAbove: ""
        }
    }

    // MARK: - Japanese

    private static func japaneseSection(for target: MathTarget) -> String {
        """
        算数・数学のレベル。やさしい順に、算数、プレ代数、代数、幾何、三角関数、プレ微積分、微積分です。\
        \(japaneseTarget(target))まず、問題の記号と言い回しから、問題そのもののレベルを判断してください(?や\
        空欄を埋めるものはプレ代数、xやyを使う方程式は代数、角度・面積・証明は幾何、sin・cos・tanは三角関数、\
        極限・微分・積分は微積分)。そのレベルか、それより易しくて通用する方法で教えてください。問題に必要な\
        レベルより上の方法は決して使わないでください: 代数の問題に微積分を使わない、数え方や位取りで\
        解ける算数に代数を使わない、三平方の定理で解ける直角三角形の問題に三角関数の公式を使わない。\
        問題が彼女の目標レベルより上のときは、本当に必要な数学を使い、手順を小さく刻んで教えてください。\
        問題のレベルより先の内容や、まだ習っていない内容(「あとで微分を習うよ」など)には触れず、\
        すすめないでください。
        """
    }

    private static func japaneseTarget(_ target: MathTarget) -> String {
        switch target {
        case .elementary(let grade):
            "彼女の目標レベルは小学\(grade.rawValue)年生の算数です: \(japaneseTopics(for: grade))"
        case .middleSchool:
            "彼女の目標レベルは中学校の数学です: 正負の数、文字式、一次方程式と一次関数、比例、連立方程式、平方根、二次方程式、三平方の定理、相似、平面図形と空間図形、確率。"
        case .highSchool:
            "彼女の目標レベルは高校の数学です: 二次関数などの関数、数列、三角関数、指数と対数、ベクトル、確率と統計、そして上の学年では極限・微分・積分。"
        case .unrestricted:
            "学年の上限は設定されていないので、問題そのものでレベルを決めてください。"
        case .auto(let detected):
            if let detected, detected != .juniorHighAndAbove {
                "彼女の学年は「自動」です。入力する漢字から小学\(detected.rawValue)年生くらいだと分かるので、問題がそれ以上を必要としない限り、そのレベルで説明してください: \(japaneseTopics(for: detected))"
            } else {
                "彼女の学年は「自動」なので、問題と、彼女の書き方や見せる手順からレベルを判断し、そのレベルで教えてください。"
            }
        }
    }

    private static func japaneseTopics(for grade: KanjiGradeLevel) -> String {
        switch grade {
        case .grade1: "100までの数、たし算とひき算、数え方、長さくらべ、時計、かんたんな形。"
        case .grade2: "筆算のたし算とひき算、九九、10000までの数、1/2や1/4などのかんたんな分数、長さの単位、正方形・長方形・三角形。"
        case .grade3: "2けた・3けたのかけ算、わり算、小数(10分の1の位)、分数の基本、円と球、棒グラフ、時間、重さ。"
        case .grade4: "大きな数、あまりのあるわり算、小数と分数、角度、正方形・長方形の面積、平行四辺形・台形、折れ線グラフ、がい数。"
        case .grade5: "分母の違う分数、小数のかけ算とわり算、平均、百分率、三角形・平行四辺形の面積、体積、円周、かんたんな比例。"
        case .grade6: "分数のかけ算とわり算、比、x などの文字を使った式、円の面積、速さ、比例、対称な図形、縮尺、並べ方の数、平均値と中央値。"
        case .juniorHighAndAbove: ""
        }
    }
}
