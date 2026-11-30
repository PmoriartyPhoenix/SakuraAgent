import SwiftUI

/// Shown at startup when no installed model fills one of code / vision /
/// general / thinking: lists what's missing with the suggested model for
/// each, and installs them with `ollama pull` on request.
struct MissingModelsPromptView: View {
    let coordinator: StartupCoordinator

    @State private var otherModelName = ""
    @State private var otherModelCategory: ModelCategory = .general

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Some model types are missing"))
                .font(.headline)
            Text(String(localized: "SakuraAgent works best with a model for each of code, vision, general questions, and step-by-step thinking."))
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(coordinator.missingModelCategories, id: \.self) { category in
                    Label(String(localized: "No \(category.displayName) model installed"), systemImage: "exclamationmark.triangle")
                        .font(.callout)
                }
            }

            if coordinator.recommendedCoverageModelNames.isEmpty {
                Text(String(localized: "No suggested model is available for these. Install one with `ollama pull`, then use Run checks again in Settings."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Suggested"))
                        .font(.caption.bold())
                    ForEach(coordinator.recommendedCoverageModelNames, id: \.self) { name in
                        Text(name).font(.system(.callout, design: .monospaced))
                    }
                }
            }

            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Other"))
                    .font(.caption.bold())
                HStack {
                    // The greyed placeholder is the suggestion for the chosen category;
                    // leaving the field empty installs exactly that.
                    TextField(coordinator.suggestedModelName(for: otherModelCategory) ?? String(localized: "Model name, e.g. llama3.2-vision:11b"), text: $otherModelName)
                        .textFieldStyle(.roundedBorder)
                    Picker(String(localized: "Fills"), selection: $otherModelCategory) {
                        ForEach(coordinator.missingModelCategories, id: \.self) { category in
                            Text(category.displayName).tag(category)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 90)
                    Button(otherModelName.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "Install suggested") : String(localized: "Install other")) {
                        coordinator.installCustomCoverageModel(named: otherModelName, filling: otherModelCategory)
                    }
                    .help(otherModelName.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "Install the suggested model for this category") : String(localized: "Install the model whose name you typed"))
                    .disabled(coordinator.modelNameToInstall(typed: otherModelName, filling: otherModelCategory).isEmpty || coordinator.isInstallingCoverageModels)
                }
                if let error = coordinator.lastCustomInstallError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
            .onAppear {
                if let first = coordinator.missingModelCategories.first { otherModelCategory = first }
            }

            if coordinator.isInstallingCoverageModels {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(coordinator.consoleLines.last ?? String(localized: "Installing…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            HStack {
                Spacer()
                Button(String(localized: "Not now")) { coordinator.declineCoveragePrompt() }
                .help(String(localized: "Skip this for now and continue without it"))
                    .disabled(coordinator.isInstallingCoverageModels)
                Button(String(localized: "Install")) { coordinator.installRecommendedCoverageModels() }
                .help(String(localized: "Install the selected models"))
                    .keyboardShortcut(.defaultAction)
                    .disabled(coordinator.isInstallingCoverageModels || coordinator.recommendedCoverageModelNames.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
