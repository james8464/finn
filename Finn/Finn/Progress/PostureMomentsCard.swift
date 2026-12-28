import SwiftUI

/// Explain why the comparison shows measurements instead of camera images.
struct PostureMomentsCard: View {
    var body: some View {
        Label("No video is saved", systemImage: "lock.shield")
            .font(.subheadline)
            .foregroundStyle(DashboardStyle.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .modifier(DashboardGlass())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("posture.moments")
    }
}
