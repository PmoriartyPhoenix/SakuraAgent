import SwiftUI
import SpriteKit

/// Hosts `KeywordGraphScene` and keeps it in sync with `VisualSearchStore`.
/// SpriteKit content isn't visible to VoiceOver, so a row of keyword chip
/// buttons underneath mirrors every node and drives the same
/// `activateKeyword(_:)` call a tap on the node itself would.
struct KeywordGraphView: View {
    let store: VisualSearchStore

    @State private var scene = KeywordGraphScene(size: CGSize(width: 320, height: 320))

    var body: some View {
        VStack(spacing: 8) {
            SpriteView(scene: scene, options: [.allowsTransparency])
                .frame(minHeight: 220)
                .accessibilityHidden(true)
                .onAppear {
                    scene.onKeywordTapped = { keywordID in
                        store.activateKeyword(keywordID)
                    }
                    scene.load(store.graph)
                    scene.applyHighlight(focused: store.focusedKeywordID, highlighted: store.highlightedKeywordIDs)
                }
                .onChange(of: store.graphRevision) { _, _ in
                    scene.load(store.graph)
                    scene.applyHighlight(focused: store.focusedKeywordID, highlighted: store.highlightedKeywordIDs)
                }
                .onChange(of: store.focusedKeywordID) { _, newValue in
                    scene.applyHighlight(focused: newValue, highlighted: store.highlightedKeywordIDs)
                }
                .onChange(of: store.highlightedKeywordIDs) { _, newValue in
                    scene.applyHighlight(focused: store.focusedKeywordID, highlighted: newValue)
                }

            keywordChipRow
        }
    }

    private var keywordChipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(store.graph.nodes) { node in
                    Button(node.label) {
                        store.activateKeyword(node.id)
                    }
                    .buttonStyle(.bordered)
                    .tint(node.id == store.focusedKeywordID ? .accentColor : .secondary)
                    .controlSize(.small)
                    .accessibilityHint(Text("Searches again, focused on this keyword", comment: "Hint for a keyword chip button in the visual search graph"))
                }
            }
            .padding(.horizontal, 4)
        }
    }
}
