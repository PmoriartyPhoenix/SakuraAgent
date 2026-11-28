import Foundation

/// Turns the plain math the app passes around ("x**2 - 4 = 0", "(1)/(2)",
/// "sqrt(x) + pi*r^2") into LaTeX that `MathLabelView` can typeset, so a
/// problem shown in the Equation Pad looks written out properly. Display
/// only: nothing here evaluates anything.
nonisolated enum PlainMathLatex {
    /// Folds Unicode math signs and spacing into the plain ASCII forms the
    /// solver understands: "x² − 4" becomes "x^2 - 4".
    static func normalize(_ text: String) -> String {
        var result = text
        let replacements: [(String, String)] = [
            ("**", "^"), ("−", "-"), ("–", "-"), ("×", "*"), ("·", "*"), ("÷", "/"),
            ("²", "^2"), ("³", "^3"), ("π", "pi"), ("≤", "<="), ("≥", ">="), ("√", "sqrt"),
        ]
        for (from, to) in replacements {
            result = result.replacingOccurrences(of: from, with: to)
        }
        return result
    }

    static func latex(from plain: String) -> String {
        var parser = Parser(Array(normalize(plain)))
        return parser.parseSequence(until: nil).items.map(\.latex).joined(separator: " ")
    }

    // MARK: - Parsing

    /// One printed piece. `inner` is set for a parenthesized group, so a
    /// fraction or exponent can use the contents without the brackets.
    private struct Item {
        var latex: String
        var inner: String?
        var isAtom: Bool
    }

    private struct ParsedSequence {
        var items: [Item]
    }

    private static let functionNames: Set<String> = ["sin", "cos", "tan", "cot", "sec", "csc", "asin", "acos", "atan", "log", "ln", "exp", "abs"]

    private struct Parser {
        let chars: [Character]
        var index = 0

        init(_ chars: [Character]) { self.chars = chars }

        mutating func parseSequence(until close: Character?) -> ParsedSequence {
            var items: [Item] = []
            while index < chars.count {
                let char = chars[index]
                if let close, char == close { break }
                if char.isWhitespace { index += 1; continue }

                if char.isNumber || char == "." {
                    items.append(Item(latex: readNumber(), inner: nil, isAtom: true))
                } else if char.isLetter {
                    items.append(contentsOf: readWord())
                } else if char == "(" {
                    index += 1
                    let inner = parseSequence(until: ")").items.map(\.latex).joined(separator: " ")
                    if index < chars.count { index += 1 } // the ")"
                    items.append(Item(latex: "\\left(\(inner)\\right)", inner: inner, isAtom: true))
                } else if char == "^" {
                    index += 1
                    let exponent = readAtom()
                    if var base = items.popLast() {
                        base.latex += "^{\(exponent.inner ?? exponent.latex)}"
                        base.inner = nil
                        items.append(base)
                    }
                } else if char == "/" {
                    index += 1
                    let denominator = readAtom()
                    if let numerator = items.popLast(), numerator.isAtom {
                        items.append(Item(latex: "\\frac{\(numerator.inner ?? numerator.latex)}{\(denominator.inner ?? denominator.latex)}", inner: nil, isAtom: true))
                    } else {
                        items.append(Item(latex: "/ \(denominator.latex)", inner: nil, isAtom: false))
                    }
                } else if char == "*" {
                    index += 1
                    items.append(Item(latex: "\\cdot", inner: nil, isAtom: false))
                } else if char == "<" || char == ">" {
                    index += 1
                    if index < chars.count, chars[index] == "=" {
                        index += 1
                        items.append(Item(latex: char == "<" ? "\\le" : "\\ge", inner: nil, isAtom: false))
                    } else {
                        items.append(Item(latex: String(char), inner: nil, isAtom: false))
                    }
                } else {
                    index += 1
                    items.append(Item(latex: String(char), inner: nil, isAtom: false))
                }
            }
            return ParsedSequence(items: items)
        }

        private mutating func readNumber() -> String {
            var text = ""
            while index < chars.count, chars[index].isNumber || chars[index] == "." {
                text.append(chars[index])
                index += 1
            }
            return text
        }

        /// A name, a function call, or a run of letters read as a product (xy → x y).
        private mutating func readWord() -> [Item] {
            var word = ""
            while index < chars.count, chars[index].isLetter {
                word.append(chars[index])
                index += 1
            }
            let followedByParen = index < chars.count && chars[index] == "("
            if word == "sqrt", followedByParen {
                index += 1
                let inner = parseSequence(until: ")").items.map(\.latex).joined(separator: " ")
                if index < chars.count { index += 1 }
                return [Item(latex: "\\sqrt{\(inner)}", inner: nil, isAtom: true)]
            }
            if PlainMathLatex.functionNames.contains(word), followedByParen {
                index += 1
                let inner = parseSequence(until: ")").items.map(\.latex).joined(separator: " ")
                if index < chars.count { index += 1 }
                let name = word == "abs" ? "" : "\\\(word)"
                let call = word == "abs" ? "\\left|\(inner)\\right|" : "\(name)\\left(\(inner)\\right)"
                return [Item(latex: call, inner: nil, isAtom: true)]
            }
            if word == "pi" {
                return [Item(latex: "\\pi", inner: nil, isAtom: true)]
            }
            if word.hasSuffix("pi"), word.count > 2 {
                // "2pi" arrives as digits then "pi"; "rpi" style runs are letters then pi.
                let letters = word.dropLast(2).map { Item(latex: String($0), inner: nil, isAtom: true) }
                return letters + [Item(latex: "\\pi", inner: nil, isAtom: true)]
            }
            return word.map { Item(latex: String($0), inner: nil, isAtom: true) }
        }

        /// The atom after `^` or `/`: a number, one letter, a group, or a call.
        private mutating func readAtom() -> Item {
            while index < chars.count, chars[index].isWhitespace { index += 1 }
            guard index < chars.count else { return Item(latex: "", inner: nil, isAtom: true) }
            var negative = ""
            if chars[index] == "-" {
                negative = "-"
                index += 1
            }
            let char = chars[index]
            if char.isNumber || char == "." {
                return Item(latex: negative + readNumber(), inner: nil, isAtom: true)
            }
            if char == "(" {
                index += 1
                let inner = parseSequence(until: ")").items.map(\.latex).joined(separator: " ")
                if index < chars.count { index += 1 }
                return Item(latex: "\\left(\(inner)\\right)", inner: negative + inner, isAtom: true)
            }
            if char.isLetter {
                // "pi" is one symbol; any other letter is taken alone, so x^2y reads as x² · y.
                let isPi = char == "p" && index + 1 < chars.count && chars[index + 1] == "i"
                    && !(index + 2 < chars.count && chars[index + 2].isLetter)
                index += isPi ? 2 : 1
                return Item(latex: negative + (isPi ? "\\pi" : String(char)), inner: nil, isAtom: true)
            }
            index += 1
            return Item(latex: negative + String(char), inner: nil, isAtom: true)
        }
    }
}
