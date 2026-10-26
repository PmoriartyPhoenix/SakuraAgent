import SwiftUI

/// While the language is `.undetermined`, cross-fades "SakuraAgent" between
/// every language `viewModel` has a title for (for example さくらエージェント
/// and "SakuraAgent") on a loop; once `resolvedLanguage` is non-`nil`, it
/// shows that language's form and stops animating. Respects Reduce Motion
/// by showing every form stacked, statically, instead of looping.
struct BilingualTitleFadeView: View {
    var viewModel: BilingualTitleFadeViewModel
    let resolvedLanguage: SupportedLanguage?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .font(.title)
            .bold()
            .task(id: viewModel.isCycling) {
                guard viewModel.isCycling else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled else { return }
                    viewModel.advanceCycle()
                }
            }
            .onChange(of: resolvedLanguage) { _, newValue in
                viewModel.apply(resolvedLanguage: newValue, reduceMotion: reduceMotion)
            }
            .onChange(of: reduceMotion) { _, newValue in
                viewModel.apply(resolvedLanguage: resolvedLanguage, reduceMotion: newValue)
            }
            .task {
                viewModel.apply(resolvedLanguage: resolvedLanguage, reduceMotion: reduceMotion)
            }
    }

    @ViewBuilder
    private var content: some View {
        if resolvedLanguage == nil, reduceMotion {
            // Still undetermined, but Reduce Motion is on: show every form
            // at once instead of looping.
            VStack(spacing: 2) {
                ForEach(viewModel.orderedLanguages, id: \.self) { language in
                    Text(viewModel.titles[language] ?? "")
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(viewModel.visibleTitle)
                .id(viewModel.visibleTitle)
                .transition(.opacity)
                .animation(viewModel.isCycling ? .easeInOut(duration: 0.6) : nil, value: viewModel.visibleTitle)
        }
    }
}
