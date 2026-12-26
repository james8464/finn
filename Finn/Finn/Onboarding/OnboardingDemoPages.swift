import SwiftUI

/// Both illustrations show the same example, independent of the camera and saved history.
private struct ExampleSet: View {
    var body: some View {
        VStack(spacing: 6) {
            Text("Example")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HomeStyle.supportingText)
            Text("6")
                .font(.largeTitle.bold())
                .monospacedDigit()
            Text("Squat")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 4) {
                ForEach(0 ..< 8, id: \.self) { index in
                    Capsule()
                        .fill(index < 6 ? DashboardStyle.accent : Color.white.opacity(0.25))
                        .frame(width: 6, height: 4)
                }
            }
            .padding(.top, 4)
        }
        .foregroundStyle(.white)
        .fixedSize()
    }
}

struct LiveCoachingDemo: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Color.clear
            .frame(height: typeSize.isAccessibilitySize ? 300 : 360)
            .overlay {
                Image("DemoAthlete")
                    .resizable()
                    .scaledToFill()
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                ExampleSet()
                    .padding(14)
                    .background(.black.opacity(0.94), in: RoundedRectangle(cornerRadius: 22))
                    .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.3)) }
                    .padding(16)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Example of Finn counting six squats on iPhone.")
            .accessibilityAddTraits(.isImage)
    }
}

struct WearablesDemo: View {
    var body: some View {
        VStack(spacing: 12) {
            ExampleSet()
                .padding(.vertical, 22)
                .frame(minWidth: 154)
                .background(.black, in: RoundedRectangle(cornerRadius: 42))
                .overlay {
                    RoundedRectangle(cornerRadius: 42)
                        .strokeBorder(LinearGradient(colors: [.gray, .white, .gray, .white.opacity(0.5)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing),
                                      lineWidth: 3)
                }
                .background(alignment: .trailing) {
                    Capsule().fill(.gray).frame(width: 9, height: 30).offset(x: 5, y: -23)
                }
                .padding(.vertical, 38)
                .background {
                    RoundedRectangle(cornerRadius: 18)
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 108)
                }
            Text("Apple Watch")
                .font(.subheadline)
                .foregroundStyle(HomeStyle.supportingText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example of six squats on Apple Watch.")
        .accessibilityAddTraits(.isImage)
    }
}

#Preview("Demos") {
    VStack(spacing: 24) {
        LiveCoachingDemo()
        WearablesDemo()
    }
    .padding(20)
    .preferredColorScheme(.dark)
}
