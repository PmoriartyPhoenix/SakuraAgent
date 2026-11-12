import Testing
import Foundation
import CoreGraphics
import ForceGraph
@testable import SakuraAgent

/// Exercises the `ForceGraph` physics `KeywordGraphScene.load(_:)` builds on
/// top of, using the exact same construction (node IDs, `GraphEdge`,
/// configuration) that method uses — `SKScene` itself needs a graphics
/// context to run, so these tests target the simulation layer directly
/// rather than instantiating the scene.
struct KeywordGraphSceneLayoutTests {
    private func makeConfiguration() -> ForceSimulationConfiguration {
        var configuration = ForceSimulationConfiguration()
        configuration.link = .init(distance: 70, strength: .constant(0.25))
        configuration.manyBody = .init(strength: -45)
        configuration.position = .init(strength: 0.2)
        return configuration
    }

    @Test func simulationSettlesWithinABoundedNumberOfSteps() {
        let nodes = ["n1", "n2", "n3"]
        let edges = [GraphEdge("n1", "n2"), GraphEdge("n2", "n3")]
        var simulation = ForceSimulation(nodes: nodes, edges: edges, configuration: makeConfiguration())

        var settledWithin: Int?
        for step in 1...500 {
            let stillActive = simulation.step()
            if !stillActive || simulation.isSettled {
                settledWithin = step
                break
            }
        }

        #expect(settledWithin != nil)
    }

    /// Isolates the link force from centering: with `position.strength`
    /// at the production value (0.2), both a linked and an unlinked pair
    /// get pulled toward the *same* absolute origin regardless of any
    /// link, which lets an unlinked pair end up huddled together too —
    /// that's a real property of this configuration, just not the one
    /// this test is after. Zeroing centering here isolates what a link
    /// actually does: nothing opposes two unlinked nodes drifting apart
    /// under mutual repulsion, while a linked pair's spring pulls it in
    /// toward its rest length (70) against that same repulsion.
    @Test func connectedNodesEndUpCloserThanUnconnectedOnes() {
        var configuration = makeConfiguration()
        configuration.position = .init(strength: 0)

        var linkedSimulation = ForceSimulation(
            nodes: ["n1", "n2"],
            edges: [GraphEdge("n1", "n2")],
            configuration: configuration,
            initialPositions: ["n1": .zero, "n2": CGPoint(x: 300, y: 0)]
        )
        var unlinkedSimulation = ForceSimulation(
            nodes: ["n1", "n2"],
            edges: [],
            configuration: configuration,
            initialPositions: ["n1": .zero, "n2": CGPoint(x: 300, y: 0)]
        )

        for _ in 1...300 where linkedSimulation.step() {}
        for _ in 1...300 where unlinkedSimulation.step() {}

        guard
            let linkedP1 = linkedSimulation.position(of: "n1"), let linkedP2 = linkedSimulation.position(of: "n2"),
            let unlinkedP1 = unlinkedSimulation.position(of: "n1"), let unlinkedP2 = unlinkedSimulation.position(of: "n2")
        else {
            Issue.record("expected positions for every node")
            return
        }
        let linkedDistance = hypot(linkedP1.x - linkedP2.x, linkedP1.y - linkedP2.y)
        let unlinkedDistance = hypot(unlinkedP1.x - unlinkedP2.x, unlinkedP1.y - unlinkedP2.y)
        #expect(linkedDistance < unlinkedDistance)
    }

    @Test func setRadiusWidensHitTestingAroundTheNode() {
        let nodes = ["n1"]
        var simulation = ForceSimulation(nodes: nodes, edges: [], configuration: makeConfiguration(), initialPositions: ["n1": .zero])

        let nearbyPoint = CGPoint(x: 20, y: 0)
        #expect(simulation.node(at: nearbyPoint) == nil)

        simulation.setRadius(30, for: "n1")
        #expect(simulation.node(at: nearbyPoint) == "n1")
    }

    @Test func fixPinsADraggedNodeInPlaceAcrossFurtherSteps() {
        let nodes = ["n1", "n2"]
        let edges = [GraphEdge("n1", "n2")]
        var simulation = ForceSimulation(nodes: nodes, edges: edges, configuration: makeConfiguration())

        let pinnedPoint = CGPoint(x: 123, y: 45)
        simulation.fix("n1", at: pinnedPoint)

        for _ in 1...50 where simulation.step() {}

        #expect(simulation.position(of: "n1") == pinnedPoint)
    }
}
