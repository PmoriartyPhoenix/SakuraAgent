import Testing
import Foundation
@testable import SakuraAgent

struct MathStepsToolchainTests {
    private let node = URL(fileURLWithPath: "/opt/homebrew/bin/node")
    private let brew = URL(fileURLWithPath: "/opt/homebrew/bin/brew")
    private let paths = MathStepsPaths(root: URL(fileURLWithPath: "/tmp/sakura-mathsteps-tests"))

    private func makeRunner(
        lines: [ProcessOutputLine] = [],
        node: URL? = URL(fileURLWithPath: "/opt/homebrew/bin/node"),
        brew: URL? = URL(fileURLWithPath: "/opt/homebrew/bin/brew"),
        scriptPath: String = "/bundle/math_steps.js"
    ) -> (NodeCommandRunner, StreamTaggedFakeProcessRunner) {
        let processRunner = StreamTaggedFakeProcessRunner(linesToYield: lines)
        let runner = NodeCommandRunner(
            processRunner: processRunner,
            paths: paths,
            locateNode: { node },
            locateBrew: { brew },
            stepsScriptPath: scriptPath
        )
        return (runner, processRunner)
    }

    private func drain(_ stream: AsyncStream<ProcessOutputLine>) async {
        for await _ in stream {}
    }

    // MARK: - Command arguments

    @Test func homebrewInstallRunsBrewInstallNode() async throws {
        let (runner, process) = makeRunner()
        await drain(try runner.run(.installHomebrewNode))
        #expect(process.invocations == [["install", "node"]])
    }

    @Test func homebrewInstallWithoutHomebrewThrows() {
        let (runner, _) = makeRunner(brew: nil)
        #expect(throws: NodeCommandError.homebrewNotFound) { try runner.run(.installHomebrewNode) }
        #expect(!runner.isHomebrewAvailable)
    }

    @Test func everyNodeCommandNeedsNode() {
        let (runner, _) = makeRunner(node: nil)
        for command in [NodeCommand.checkNodeVersion, .installMathsteps, .checkMathstepsImportable, .solveSteps(kind: "equation", expression: "x+1=2")] {
            #expect(throws: NodeCommandError.nodeNotFound) { try runner.run(command) }
        }
        #expect(!runner.isNodeFound)
    }

    @Test func versionCheckUsesTheMinimumMajorVersion() async throws {
        let (runner, process) = makeRunner()
        await drain(try runner.run(.checkNodeVersion))
        #expect(process.invocations.first?.last?.contains("\(NodeCommandRunner.minimumMajorVersion)") == true)
    }

    @Test func importCheckPointsAtTheAppsOwnPackageDirectory() async throws {
        let (runner, process) = makeRunner()
        await drain(try runner.run(.checkMathstepsImportable))
        #expect(process.invocations.first?.last == paths.mathstepsPackageDirectory.path)
    }

    @Test func solveStepsPassesTheExpressionAsPlainArguments() async throws {
        let (runner, process) = makeRunner()
        await drain(try runner.run(.solveSteps(kind: "equation", expression: "2x + 3 = 7")))
        #expect(process.invocations == [["/bundle/math_steps.js", paths.nodeModulesDirectory.path, "equation", "2x + 3 = 7"]])
    }

    @Test func solveStepsWithoutTheBundledScriptThrows() {
        let (runner, _) = makeRunner(scriptPath: "")
        #expect(throws: NodeCommandError.stepsScriptNotFound) { try runner.run(.solveSteps(kind: "equation", expression: "x=1")) }
    }

    @Test func npmInstallWithoutNpmThrows() {
        // /opt/homebrew/bin/node in tests has no npm-cli.js next to a fake path.
        let fakeNode = URL(fileURLWithPath: "/nonexistent/bin/node")
        let (runner, _) = makeRunner(node: fakeNode)
        #expect(throws: NodeCommandError.npmNotFound) { try runner.run(.installMathsteps) }
    }

    @Test func npmInstallRunsNpmCLIThroughNodeIntoTheAppDirectory() async throws {
        let prefix = FileManager.default.temporaryDirectory.appendingPathComponent("node-prefix-\(UUID().uuidString)")
        let npmCLI = prefix.appendingPathComponent("lib/node_modules/npm/bin/npm-cli.js")
        try FileManager.default.createDirectory(at: npmCLI.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: npmCLI.path, contents: Data())
        defer { try? FileManager.default.removeItem(at: prefix) }

        let (runner, process) = makeRunner(node: prefix.appendingPathComponent("bin/node"))
        await drain(try runner.run(.installMathsteps))

        let arguments = try #require(process.invocations.first)
        #expect(arguments.first == npmCLI.path)
        #expect(arguments.contains("--prefix"))
        #expect(arguments.contains(paths.root.path))
        #expect(arguments.last == NodeCommandRunner.mathstepsPackageSpecifier)
    }

    // MARK: - Availability

    private func availability(_ lines: [ProcessOutputLine], node: URL? = URL(fileURLWithPath: "/opt/homebrew/bin/node")) async -> MathStepsAvailability {
        let (runner, _) = makeRunner(lines: lines, node: node)
        return await MathStepsAvailabilityChecker(commandRunner: runner).availability()
    }

    @Test func missingNodeIsReported() async {
        #expect(await availability([], node: nil) == .nodeMissing)
    }

    @Test func tooOldNodeIsReported() async {
        #expect(await availability([ProcessOutputLine(stream: .standardOutput, text: "too_old")]) == .nodeTooOld)
    }

    @Test func everythingPresentIsReady() async {
        #expect(await availability([ProcessOutputLine(stream: .standardOutput, text: "ok")]) == .ready)
    }

    // MARK: - Step formatting

    @Test func formatsStepsAndSubstepsAsNumberedLines() {
        let json = #"{"ok":true,"steps":[{"rule":"Distribute","from":"(x+2)(x+3)","to":"x^2 + 5x + 6","substeps":[{"rule":"Foil","from":"a","to":"b","substeps":[]}]}]}"#
        #expect(NodeMathStepsSolver.format(json) == ["1. Distribute: (x+2)(x+3)  →  x^2 + 5x + 6", "    • Foil: a  →  b"])
    }

    @Test func failureOrEmptyStepsFormatToNil() {
        #expect(NodeMathStepsSolver.format(#"{"ok":false,"error":"x"}"#) == nil)
        #expect(NodeMathStepsSolver.format(#"{"ok":true,"steps":[]}"#) == nil)
        #expect(NodeMathStepsSolver.format("garbage") == nil)
    }

    @Test func solverReturnsNilWhenNodeIsMissing() async {
        let (runner, _) = makeRunner(node: nil)
        #expect(await NodeMathStepsSolver(commandRunner: runner).steps(kind: "equation", expression: "x=1") == nil)
    }

    @Test func solverReturnsFormattedStepsFromTheScriptOutput() async {
        let json = #"{"ok":true,"steps":[{"rule":"Collect like terms","from":"x + x","to":"2x"}]}"#
        let (runner, _) = makeRunner(lines: [ProcessOutputLine(stream: .standardOutput, text: json)])
        #expect(await NodeMathStepsSolver(commandRunner: runner).steps(kind: "expression", expression: "x + x") == ["1. Collect like terms: x + x  →  2x"])
    }

    @Test func pathsPointInsideTheAppsOwnDirectory() {
        #expect(paths.mathstepsPackageDirectory.path == "/tmp/sakura-mathsteps-tests/node_modules/mathsteps")
        #expect(MathStepsPaths.defaultRoot.path.hasSuffix("SakuraAgent/MathSteps"))
    }
}
