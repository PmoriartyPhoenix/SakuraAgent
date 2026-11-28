import SpriteKit
import AppKit
import ForceGraph

/// One keyword node: just its label. Relevance shows in the label's size and weight —
/// the most relevant keywords are the biggest and boldest.
final class KeywordNodeSprite: SKNode {
    let keywordID: String
    private let label: SKLabelNode
    /// How much room the label takes up, so the layout keeps neighbors from overlapping it.
    let collisionRadius: CGFloat

    private static let minimumFontSize: CGFloat = 11
    private static let maximumFontSize: CGFloat = 30

    init(node: KeywordNode) {
        self.keywordID = node.id

        let relevance = CGFloat(min(max(node.sizeScore, 0), 1))
        let fontSize = Self.minimumFontSize + (Self.maximumFontSize - Self.minimumFontSize) * relevance
        // Lightest for the least relevant keyword, heaviest for the most.
        let weights: [NSFont.Weight] = [.light, .regular, .medium, .semibold, .bold, .heavy, .black]
        let weight = weights[min(Int(relevance * CGFloat(weights.count)), weights.count - 1)]

        label = SKLabelNode(text: node.label)
        label.fontSize = fontSize
        label.fontName = NSFont.systemFont(ofSize: fontSize, weight: weight).fontName
        label.fontColor = .labelColor
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.zPosition = 2

        collisionRadius = max(label.frame.width / 2, label.frame.height) + 6

        super.init()
        addChild(label)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used for programmatically built nodes")
    }

    func setFocused(_ isFocused: Bool) {
        label.fontColor = isFocused ? .controlAccentColor : .labelColor
        setScale(isFocused ? 1.15 : 1.0)
    }
}

/// Hardware-accelerated keyword graph canvas. Node layout comes from the
/// ForceGraph package's `ForceSimulation` (plain repulsion/collision/
/// centering, stepped once per frame); drawing, labeling, and click/drag
/// dispatch are all this scene's own job — see the plan for why per-edge
/// `prevalence` only drives the drawn `lineWidth` and not the simulation's
/// spring strength (the package has no per-edge weight).
final class KeywordGraphScene: SKScene {
    var onKeywordTapped: ((String) -> Void)?

    private var simulation: ForceSimulation<String>?
    private var nodeSprites: [String: KeywordNodeSprite] = [:]
    private var edgeSprites: [SKShapeNode] = []
    private var edges: [KeywordEdge] = []
    private var focusedID: String?
    private var highlightedIDs: Set<String> = []

    private var draggedNodeID: String?
    private var dragStartLocation: CGPoint = .zero
    private static let dragThreshold: CGFloat = 4

    /// Where the graph's center sits within the canvas, measured from its top-left corner.
    /// The canvas is bigger than the visible area and starts scrolled to the top-left, so
    /// keeping the center near that corner leaves the room to the right and below for the
    /// nodes that spread out from it.
    var centerFromTopLeft: CGPoint? {
        didSet { updateAnchorPoint() }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        updateAnchorPoint()
    }

    private func updateAnchorPoint() {
        guard let centerFromTopLeft, size.width > 0, size.height > 0 else { return }
        // `anchorPoint` is measured from the bottom-left, so the vertical fraction is flipped.
        anchorPoint = CGPoint(x: centerFromTopLeft.x / size.width, y: 1 - centerFromTopLeft.y / size.height)
    }

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        anchorPoint = CGPoint(x: 0.5, y: 0.5)
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used for programmatically built scenes")
    }

    func load(_ graph: KeywordGraph) {
        removeAllChildren()
        nodeSprites = [:]
        edgeSprites = []
        edges = graph.edges

        let nodeIDs = graph.nodes.map(\.id)
        let simulationEdges = graph.edges.map { GraphEdge($0.sourceID, $0.targetID) }
        var configuration = ForceSimulationConfiguration()
        configuration.link = .init(distance: 70, strength: .constant(0.25))
        configuration.manyBody = .init(strength: -45)
        configuration.position = .init(strength: 0.2)
        var newSimulation = ForceSimulation(nodes: nodeIDs, edges: simulationEdges, configuration: configuration)

        for node in graph.nodes {
            let sprite = KeywordNodeSprite(node: node)
            newSimulation.setRadius(Double(sprite.collisionRadius), for: node.id)
            if let position = newSimulation.position(of: node.id) {
                sprite.position = position
            }
            addChild(sprite)
            nodeSprites[node.id] = sprite
        }
        for edge in graph.edges {
            let line = SKShapeNode()
            line.strokeColor = NSColor.secondaryLabelColor.withAlphaComponent(0.6)
            line.lineWidth = 1 + CGFloat(edge.prevalence) * 7
            line.zPosition = 1
            addChild(line)
            edgeSprites.append(line)
        }
        simulation = newSimulation
        applyHighlight(focused: focusedID, highlighted: highlightedIDs)
        updateEdgePaths()
    }

    override func update(_ currentTime: TimeInterval) {
        guard var currentSimulation = simulation, draggedNodeID != nil || !currentSimulation.isSettled else { return }
        _ = currentSimulation.step()
        simulation = currentSimulation
        for (id, sprite) in nodeSprites {
            guard let position = currentSimulation.position(of: id) else { continue }
            sprite.position = position
        }
        updateEdgePaths()
    }

    private func updateEdgePaths() {
        guard let simulation else { return }
        for (index, edge) in edges.enumerated() where index < edgeSprites.count {
            guard let sourcePosition = simulation.position(of: edge.sourceID),
                  let targetPosition = simulation.position(of: edge.targetID)
            else { continue }
            let path = CGMutablePath()
            path.move(to: sourcePosition)
            path.addLine(to: targetPosition)
            edgeSprites[index].path = path
        }
    }

    func applyHighlight(focused: String?, highlighted: Set<String>) {
        focusedID = focused
        highlightedIDs = highlighted
        for (id, sprite) in nodeSprites {
            sprite.alpha = highlighted.contains(id) ? 1.0 : 0.25
            sprite.setFocused(id == focused)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let location = event.location(in: self)
        dragStartLocation = location
        draggedNodeID = simulation?.node(at: location, slop: 6)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let draggedNodeID else { return }
        let location = event.location(in: self)
        simulation?.fix(draggedNodeID, at: location)
    }

    override func mouseUp(with event: NSEvent) {
        defer { draggedNodeID = nil }
        guard let draggedNodeID else { return }
        let location = event.location(in: self)
        let distance = hypot(location.x - dragStartLocation.x, location.y - dragStartLocation.y)
        guard distance < Self.dragThreshold else { return }
        onKeywordTapped?(draggedNodeID)
    }
}
