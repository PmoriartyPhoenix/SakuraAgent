import SpriteKit
import AppKit
import ForceGraph

/// One keyword node: a circle sized by `relevance`, with a labeled pill
/// anchored below it so the label stays readable regardless of circle size.
final class KeywordNodeSprite: SKNode {
    let keywordID: String
    private let circle: SKShapeNode
    private let labelBackground: SKShapeNode

    init(node: KeywordNode, radius: CGFloat) {
        self.keywordID = node.id

        circle = SKShapeNode(circleOfRadius: radius)
        circle.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.35 + 0.5 * CGFloat(node.sizeScore))
        circle.strokeColor = NSColor.labelColor.withAlphaComponent(0.3)
        circle.lineWidth = 1
        circle.zPosition = 2

        let fontSize = 12 + (15 - 12) * CGFloat(node.sizeScore)
        let label = SKLabelNode(text: node.label)
        label.fontSize = fontSize
        label.fontName = NSFont.systemFont(ofSize: fontSize, weight: .semibold).fontName
        label.fontColor = .labelColor
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.zPosition = 4

        let backgroundSize = CGSize(width: label.frame.width + 14, height: label.frame.height + 8)
        labelBackground = SKShapeNode(rectOf: backgroundSize, cornerRadius: backgroundSize.height / 2)
        labelBackground.fillColor = NSColor.windowBackgroundColor.withAlphaComponent(0.9)
        labelBackground.strokeColor = .clear
        labelBackground.zPosition = 3
        labelBackground.position = CGPoint(x: 0, y: -(radius + backgroundSize.height / 2 + 4))

        super.init()
        addChild(circle)
        labelBackground.addChild(label)
        addChild(labelBackground)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used for programmatically built nodes")
    }

    func setFocused(_ isFocused: Bool) {
        if isFocused {
            circle.strokeColor = .controlAccentColor
            circle.lineWidth = 3
            setScale(1.15)
        } else {
            circle.strokeColor = NSColor.labelColor.withAlphaComponent(0.3)
            circle.lineWidth = 1
            setScale(1.0)
        }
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
        configuration.link = .init(distance: 120, strength: .constant(0.25))
        configuration.manyBody = .init(strength: -140)
        configuration.position = .init(strength: 0.05)
        var newSimulation = ForceSimulation(nodes: nodeIDs, edges: simulationEdges, configuration: configuration)

        for node in graph.nodes {
            let radius = 18 + (46 - 18) * CGFloat(node.sizeScore)
            newSimulation.setRadius(Double(radius), for: node.id)
            let sprite = KeywordNodeSprite(node: node, radius: radius)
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
