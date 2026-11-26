import Testing
@testable import SakuraAgent

struct InstallActivitySummaryTests {
    private func title(
        startup: Bool = false,
        model: String? = nil,
        sympy: Bool = false,
        mathSteps: Bool = false,
        upgrade: Bool = false,
        search: Bool = false
    ) -> String? {
        InstallActivitySummary.title(
            isStartupInstallRunning: startup,
            optionalModelPullName: model,
            isSympyInstalling: sympy,
            isMathStepsInstalling: mathSteps,
            isUpgrading: upgrade,
            isSearchSetupRunning: search
        )
    }

    @Test func nothingRunningGivesNoTitle() {
        #expect(title() == nil)
    }

    @Test func eachInstallProducesATitle() {
        #expect(title(startup: true) != nil)
        #expect(title(model: "llama3")?.contains("llama3") == true)
        #expect(title(sympy: true) != nil)
        #expect(title(mathSteps: true) != nil)
        #expect(title(upgrade: true) != nil)
        #expect(title(search: true) != nil)
    }

    @Test func startupInstallWinsOverOthers() {
        #expect(title(startup: true, sympy: true, search: true) == title(startup: true))
    }
}
