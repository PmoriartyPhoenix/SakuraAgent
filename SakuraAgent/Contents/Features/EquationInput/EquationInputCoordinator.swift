import CoreGraphics
import Foundation
import Observation

/// Drives the Equation Pad end to end: owns the flat, position-tagged glyph
/// list a session accumulates (`RecognizedGlyph`, shared by drawing and the
/// keypad — see `EquationNode`'s header for why that unification matters),
/// recognizes a just-drawn symbol after a short pause the way system
/// Trackpad Handwriting does, and keeps the live LaTeX/Unicode/LLM-text
/// previews in sync with `EquationLayoutParser`/`EquationTextSerializer`.
///
/// `TrackpadDrawingView` feeds raw strokes in through `beginStroke`/
/// `extendCurrentStroke`/`endStroke`. `EquationKeypadView` feeds literal and
/// structural keys in through `insertLiteral`/`insertFractionTemplate`/etc.
/// Both paths end up appending to the same `glyphs` array, which is the only
/// thing `EquationLayoutParser` ever reads.
@MainActor
@Observable
final class EquationInputCoordinator {
    var isPadOpen = false

    /// What the pad's solve/graph buttons produce, and the problem put up at its top.
    let tools = EquationPadToolsModel()
    /// Bumped by `show(_:)`; `MainChatWindowView` watches it and opens the pad window
    /// (a coordinator can't open a window itself — that takes the view's environment).
    private(set) var openRequest = 0

    /// Puts a problem up in the pad (typeset, with its graph or picture) and
    /// asks for the pad window to open.
    func show(_ problem: ShownProblem) {
        tools.show(problem)
        openRequest += 1
    }

    /// What the tool buttons work on: what was written in the pad, or else the
    /// problem put up at the top.
    var workingText: String {
        liveLLMText.isEmpty ? (tools.shownProblem?.plainText ?? "") : liveLLMText
    }

    private(set) var glyphs: [RecognizedGlyph] = []
    /// In-progress, not-yet-recognized strokes — drawn live by
    /// `TrackpadDrawingView` but not yet part of `glyphs`.
    private(set) var currentStrokes: [[CGPoint]] = []
    /// Top candidates for the most recently committed glyph, for the
    /// candidate bar. Empty once that glyph has been edited some other way
    /// (undo, clear).
    private(set) var candidates: [PointCloudRecognizer.Candidate] = []
    /// Raw ink, one entry per entry in `glyphs` (empty for a glyph the
    /// keypad inserted rather than drew), kept in lockstep with `glyphs` so
    /// `TrackpadDrawingView` can render exactly the strokes behind the
    /// current equation and `undoLastSymbol`/`clear` erase both together.
    private(set) var inkStrokeGroups: [[[CGPoint]]] = []
    /// Everything `TrackpadDrawingView` should paint right now: every
    /// committed glyph's ink, plus whatever's still being drawn.
    var allInkStrokes: [[CGPoint]] { inkStrokeGroups.flatMap { $0 } + currentStrokes }

    private(set) var liveLatex = "\\square"
    private(set) var liveDisplayText = ""
    private(set) var liveLLMText = ""
    /// Non-`nil` while the equation contains a long-division node — SwiftMath
    /// can't render `⟌`, so `EquationPadWindowView` draws this case with the
    /// existing `LongDivisionView` instead of the LaTeX preview.
    private(set) var longDivisionParts: (divisor: String, dividend: String)?
    private(set) var canInsert = false
    /// The last string this coordinator wrote into the chat draft via
    /// `insert(into:)` — `MainChatWindowView` uses this to suppress the
    /// "This looks like a math problem" banner for text it just inserted
    /// itself, so Insert doesn't immediately get offered right back as a
    /// "Convert" suggestion that would undo its own Unicode-safe plain form.
    private(set) var lastInsertedText: String?

    private var pendingCommitTask: Task<Void, Never>?
    private var penCursor = CGPoint(x: 24, y: 70)
    private var penScale: CGFloat = 1
    /// Pen positions queued by a structural keypad key (fraction, definite
    /// integral, …), popped by Tab/→ as each slot is filled. The *last*
    /// entry is visited *last* — i.e. this is a stack, push in reverse of
    /// visiting order.
    private var regionStack: [PenRegion] = []
    /// `true` while a structural key (fraction, definite integral, exponent
    /// shortcut, …) has told the pad exactly what region to fill next. A
    /// drawn stroke's *real* canvas position is what lets freeform
    /// handwriting (writing a small raised `2` right after `x`) read as an
    /// exponent on its own — but there's no on-screen guide telling someone
    /// where "the numerator" physically is once they've tapped the fraction
    /// key, so while this is `true`, a drawn glyph is placed at `penCursor`
    /// instead of where it was actually drawn, exactly like a tapped key
    /// would be. This is what makes "tap fraction, draw `1`, Tab, draw `2`"
    /// produce a real fraction instead of three unrelated baseline glyphs.
    private var isPlacementDirected = false

    private struct PenRegion {
        var position: CGPoint
        var scale: CGFloat
        /// `true` for a "continue the main equation from here" region (the
        /// baseline position after a fraction or a finished exponent) —
        /// never required content, unlike a bound/numerator/denominator/
        /// integrand slot, so `canInsert` doesn't wait for it to be visited.
        var isExit: Bool = false
    }

    private static let defaultGlyphSize = CGSize(width: 32, height: 42)
    private static let commitDelay = Duration.milliseconds(600)

    // MARK: - Drawing

    func beginStroke(at point: CGPoint) {
        pendingCommitTask?.cancel()
        currentStrokes.append([point])
    }

    func extendCurrentStroke(to point: CGPoint) {
        guard !currentStrokes.isEmpty else { return }
        currentStrokes[currentStrokes.count - 1].append(point)
    }

    /// Ends the current stroke and starts the pause-commit countdown. A new
    /// stroke beginning before it fires cancels it — multiple strokes drawn
    /// in quick succession (`=`, `÷`, `≠`, `+`) belong to one symbol.
    func endStroke() {
        guard !currentStrokes.isEmpty else { return }
        pendingCommitTask?.cancel()
        pendingCommitTask = Task { [weak self] in
            try? await Task.sleep(for: Self.commitDelay)
            guard !Task.isCancelled else { return }
            self?.commitPendingStrokes()
        }
    }

    /// Commits immediately — Space/→ while strokes are pending.
    func commitNow() {
        pendingCommitTask?.cancel()
        commitPendingStrokes()
    }

    private func commitPendingStrokes() {
        guard !currentStrokes.isEmpty else { return }
        let strokes = currentStrokes
        currentStrokes = []
        candidates = Array(PointCloudRecognizer.recognize(strokes: strokes, templates: MathSymbolTemplates.all).prefix(5))
        guard let top = candidates.first else { return }
        let rawBounds = boundingBox(of: strokes)
        let bounds = isPlacementDirected
            ? CGRect(origin: penCursor, size: CGSize(width: rawBounds.width * penScale, height: rawBounds.height * penScale))
            : rawBounds
        appendGlyph(symbol: top.symbol, bounds: bounds, ink: strokes)
    }

    private func boundingBox(of strokes: [[CGPoint]]) -> CGRect {
        let points = strokes.flatMap { $0 }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max()
        else {
            return CGRect(origin: penCursor, size: Self.defaultGlyphSize)
        }
        return CGRect(x: minX, y: minY, width: max(maxX - minX, 4), height: max(maxY - minY, 4))
    }

    // MARK: - Keypad: literal tokens

    /// A single-glyph key (∫, π, ≤, ⟌, …): drops straight into the glyph
    /// list at the current pen position, exactly like a drawn symbol would,
    /// then advances the pen the same way.
    func insertLiteral(_ symbol: String) {
        cancelInProgressStroke()
        let size = CGSize(width: Self.defaultGlyphSize.width * penScale, height: Self.defaultGlyphSize.height * penScale)
        appendGlyph(symbol: symbol, bounds: CGRect(origin: penCursor, size: size), ink: [])
    }

    // MARK: - Keypad: structural templates

    /// Inserts a long-division bracket and queues the dividend region above
    /// it (visited now — the divisor is whatever was already drawn or
    /// tapped to its left) — matching `EquationLayoutParser`'s rule that the
    /// dividend sits above the bracket's vertical midline. Drawing the
    /// bracket by hand already produces this layout naturally; this key
    /// exists so tapping `⟌` positions the pen correctly too, since a bare
    /// literal tap would otherwise land the dividend on the same baseline
    /// as the bracket, where it reads as a divisor-side digit instead.
    func insertLongDivisionTemplate() {
        cancelInProgressStroke()
        let bracketSize = CGSize(width: Self.defaultGlyphSize.width * 0.9, height: Self.defaultGlyphSize.height * 1.4)
        let bracket = RecognizedGlyph(symbol: "⟌", bounds: CGRect(origin: penCursor, size: bracketSize))
        glyphs.append(bracket)
        inkStrokeGroups.append([])
        regionStack.append(PenRegion(position: CGPoint(x: bracket.bounds.maxX + 10, y: bracket.bounds.maxY + 10), scale: 1, isExit: true)) // after (visited last)
        penCursor = CGPoint(x: bracket.bounds.maxX + 2, y: bracket.bounds.minY) // dividend (visited now)
        penScale = 1
        isPlacementDirected = true
        refreshPreview()
    }

    /// Inserts a fraction bar and queues the numerator (visited first) and
    /// denominator (visited second) regions above and below it — matching
    /// `EquationLayoutParser`'s own rule for recognizing a wide bar with
    /// content stacked on both sides as a fraction.
    func insertFractionTemplate() {
        cancelInProgressStroke()
        let barWidth = Self.defaultGlyphSize.width * 2.6
        let bar = RecognizedGlyph(symbol: "−", bounds: CGRect(x: penCursor.x, y: penCursor.y, width: barWidth, height: 5))
        glyphs.append(bar)
        inkStrokeGroups.append([])
        let gap: CGFloat = 10
        regionStack.append(PenRegion(position: CGPoint(x: bar.bounds.maxX + 14, y: penCursor.y), scale: 1, isExit: true)) // after the fraction (visited last)
        regionStack.append(PenRegion(position: CGPoint(x: bar.bounds.minX + 4, y: bar.bounds.maxY + gap), scale: 0.8)) // denominator (visited 2nd)
        penCursor = CGPoint(x: bar.bounds.minX + 4, y: bar.bounds.minY - Self.defaultGlyphSize.height * 0.8 - gap) // numerator (visited now)
        penScale = 0.8
        isPlacementDirected = true
        refreshPreview()
    }

    /// Shrinks and raises the pen so the next symbol(s) land where
    /// `EquationLayoutParser`'s superscript rule expects them, relative to
    /// the glyph just drawn or tapped — a shortcut for writing an exponent
    /// without needing to physically draw it small and high.
    func insertExponentShortcut() {
        cancelInProgressStroke()
        guard let base = glyphs.last else { return }
        regionStack.append(PenRegion(position: CGPoint(x: base.bounds.maxX + 8, y: penCursor.y), scale: 1, isExit: true)) // back to baseline after
        penCursor = CGPoint(x: base.bounds.maxX + 2, y: base.bounds.minY - 4)
        penScale = 0.55
        isPlacementDirected = true
        refreshPreview()
    }

    /// The subscript counterpart of `insertExponentShortcut`.
    func insertSubscriptShortcut() {
        cancelInProgressStroke()
        guard let base = glyphs.last else { return }
        regionStack.append(PenRegion(position: CGPoint(x: base.bounds.maxX + 8, y: penCursor.y), scale: 1, isExit: true))
        penCursor = CGPoint(x: base.bounds.maxX + 2, y: base.bounds.maxY - Self.defaultGlyphSize.height * 0.3)
        penScale = 0.55
        isPlacementDirected = true
        refreshPreview()
    }

    /// Inserts `∫` and queues its upper bound (visited first), lower bound
    /// (visited second), then the integrand baseline (visited last) —
    /// matching `EquationLayoutParser`'s bound-detection geometry.
    func insertDefiniteIntegral() {
        cancelInProgressStroke()
        let bounds = CGRect(origin: penCursor, size: CGSize(width: Self.defaultGlyphSize.width * 0.75, height: Self.defaultGlyphSize.height))
        glyphs.append(RecognizedGlyph(symbol: "∫", bounds: bounds))
        inkStrokeGroups.append([])
        regionStack.append(PenRegion(position: CGPoint(x: bounds.maxX + 6, y: penCursor.y), scale: 1)) // integrand (visited last)
        regionStack.append(PenRegion(position: CGPoint(x: bounds.maxX, y: bounds.maxY - 8), scale: 0.5)) // lower bound (visited 2nd)
        penCursor = CGPoint(x: bounds.maxX, y: bounds.minY - 4) // upper bound (visited now)
        penScale = 0.5
        isPlacementDirected = true
        refreshPreview()
    }

    /// Advances to the next queued region, or — with nothing queued — just
    /// resets scale back to normal at the current position, so this also
    /// doubles as "I'm done with this exponent/subscript."
    func advanceToNextSlot() {
        cancelInProgressStroke()
        guard let next = regionStack.popLast() else {
            isPlacementDirected = false
            penScale = 1
            return
        }
        penCursor = next.position
        penScale = next.scale
        // The region just popped is the last-queued one (the baseline
        // "exit" point every structural key pushes first) exactly when
        // nothing remains behind it — that's the one case placement goes
        // back to freeform.
        isPlacementDirected = !regionStack.isEmpty
    }

    /// Space/→'s dual meaning per the plan: commit whatever's mid-stroke
    /// right now rather than waiting out the pause, or — with nothing
    /// pending — behave like Tab and move on to the next queued slot.
    func advanceOrCommit() {
        if currentStrokes.isEmpty {
            advanceToNextSlot()
        } else {
            commitNow()
        }
    }

    // MARK: - Editing

    func undoLastSymbol() {
        cancelInProgressStroke()
        guard !glyphs.isEmpty else { return }
        glyphs.removeLast()
        inkStrokeGroups.removeLast()
        candidates = []
        refreshPreview()
    }

    func selectCandidate(_ symbol: String) {
        guard let last = glyphs.last else { return }
        glyphs[glyphs.count - 1] = RecognizedGlyph(symbol: symbol, bounds: last.bounds)
        refreshPreview()
    }

    func clear() {
        cancelInProgressStroke()
        glyphs = []
        inkStrokeGroups = []
        candidates = []
        regionStack = []
        penCursor = CGPoint(x: 24, y: 70)
        penScale = 1
        isPlacementDirected = false
        refreshPreview()
    }

    private func cancelInProgressStroke() {
        pendingCommitTask?.cancel()
        currentStrokes = []
    }

    // MARK: - Insert

    /// Set by `MainChatWindowView` (the only thing that actually holds the
    /// chat draft) before the pad window is opened — "Equation Pad" is its
    /// own `Window` scene, the same arm's-length relationship
    /// `VoiceInputCoordinator`'s dictation window has to the chat draft, so
    /// this coordinator can't reach `ChatRuntimeCoordinator.viewModel`
    /// directly and instead calls back into whoever wired it up.
    var onInsertText: ((String) -> Void)?

    /// Hands the current equation's LLM-readable plain text to
    /// `onInsertText` and resets the pad for the next equation.
    func insert() {
        guard canInsert, !liveLLMText.isEmpty else { return }
        onInsertText?(liveLLMText)
        lastInsertedText = liveLLMText
        clear()
        isPadOpen = false
    }

    // MARK: - Preview

    private func appendGlyph(symbol: String, bounds: CGRect, ink: [[CGPoint]]) {
        glyphs.append(RecognizedGlyph(symbol: symbol, bounds: bounds))
        inkStrokeGroups.append(ink)
        penCursor = CGPoint(x: bounds.maxX + 6, y: penCursor.y)
        refreshPreview()
    }

    private func refreshPreview() {
        let tree = glyphs.isEmpty ? EquationNode.empty : EquationLayoutParser.parse(glyphs)
        liveLatex = EquationTextSerializer.latex(tree)
        liveDisplayText = EquationTextSerializer.displayText(tree)
        liveLLMText = EquationTextSerializer.llmText(tree)
        longDivisionParts = Self.extractLongDivision(tree)
        // The non-exit check catches what `tree.containsEmptySlot` can't: a
        // structural key's slot that's still completely unfilled (e.g. a
        // bare fraction bar with nothing above or below it yet) doesn't
        // parse as a fraction at all — `EquationLayoutParser` falls back to
        // reading it as a plain `−` literal, which isn't `.empty` — so this
        // equation isn't done while a *mandatory* queued region (a
        // numerator/denominator/bound/integrand) hasn't been visited yet,
        // regardless of what the tree itself looks like. An `isExit` region
        // doesn't count: it's just "where to continue after," never
        // required content (see `PenRegion.isExit`'s doc comment).
        canInsert = !glyphs.isEmpty && !tree.containsEmptySlot && !regionStack.contains { !$0.isExit }
    }

    /// SwiftMath has no long-division macro, so `EquationPadWindowView`
    /// draws this case with the existing `LongDivisionView` instead of the
    /// LaTeX preview — this is what it reads to do so.
    private static func extractLongDivision(_ node: EquationNode) -> (divisor: String, dividend: String)? {
        switch node {
        case .longDivision(let divisor, let dividend):
            return (EquationTextSerializer.displayText(divisor), EquationTextSerializer.displayText(dividend))
        case .row(let items):
            for item in items {
                if let found = extractLongDivision(item) { return found }
            }
            return nil
        default:
            return nil
        }
    }
}
