import SwiftUI

struct EmptyStateView: View {
    let systemImage: String
    let title: String
    let detail: String
    var actionTitle: String?
    var actionAccessibilityIdentifier: String?
    var action: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(detail)
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier(actionAccessibilityIdentifier ?? "empty-state-action-button")
            }
        }
    }
}
