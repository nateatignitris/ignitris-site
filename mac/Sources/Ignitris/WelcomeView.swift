import SwiftUI
import IgnitrisCore

/// The first thing a new person sees after the opening: what Ignitris does, in three lines, and two ways in.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.brandSpace) private var ns
    @State private var shown = false
    @State private var pointer: CGPoint?

    var body: some View {
        ZStack {
            ConsoleGround()
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 36) {
                        VStack(spacing: 20) {
                            LivingEyes(size: 96, pointer: pointer, match: ns)
                            VStack(spacing: 20) {
                            HStack(spacing: 8) {
                                StatusDot(color: Theme.positive, size: 6)
                                Text("Ignitris for gyms").eyebrow(Theme.muted)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(.white.opacity(0.045), in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.line))
                            Text("Welcome to Ignitris")
                                .textStyle(.display).foregroundStyle(Theme.text).multilineTextAlignment(.center)
                            Text("Ignitris finds the people who are ready to join or about to leave, offers each one the right thing within limits you set, and proves what that earned you.")
                                .textStyle(.body).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                                .frame(maxWidth: 560).fixedSize(horizontal: false, vertical: true)
                            }
                            .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 8)
                        }
                        HStack(alignment: .top, spacing: 14) {
                            Idea(index: "01", icon: "scope", title: "Spot", tone: Theme.brandLight,
                                 text: "Who is on a free pass, who has stopped coming in, and who has asked to cancel.")
                            Idea(index: "02", icon: "gift", title: "Offer", tone: Theme.violet,
                                 text: "The best offer for each person, never past your limits. Bigger ones wait for your yes.")
                            Idea(index: "03", icon: "checkmark.seal", title: "Prove", tone: Theme.positive,
                                 text: "A random few keep today’s offers, so every gain is measured, not guessed.")
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 840)
                        .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 12)
                        VStack(spacing: 12) {
                            Button { model.startSetup() } label: {
                                HStack(spacing: 10) {
                                    Text(model.draftExists ? (model.draftName.map { "Continue Setting Up \($0)" } ?? "Continue Setting Up Your Gym") : "Set Up Your Gym")
                                    Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold))
                                }
                                .frame(minWidth: 260)
                            }
                            .buttonStyle(.primaryAction).controlSize(.extraLarge)
                            .keyboardShortcut(.defaultAction)
                            Button { model.openSample() } label: { Text("Look Around a Sample Gym First").frame(minWidth: 260) }
                                .controlSize(.extraLarge)
                        }
                        .opacity(shown ? 1 : 0)
                        HStack(spacing: 18) {
                            Spec(text: "4 short steps")
                            Spec(text: "Saved as you go")
                            Spec(text: "Stays on this Mac")
                        }
                        .opacity(shown ? 1 : 0)
                    }
                    .padding(.horizontal, 48).padding(.vertical, 48)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .coordinateSpace(name: "entrance")
        .onContinuousHover(coordinateSpace: .named("entrance")) { phase in
            switch phase {
            case .active(let p): pointer = p
            case .ended: pointer = nil
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onAppear { withAnimation(.easeOut(duration: 0.6).delay(0.3)) { shown = true } }
    }
}

private struct Idea: View {
    let index: String
    let icon: String
    let title: String
    let tone: Color
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(index).eyebrow(Theme.faint)
                Spacer()
                Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(tone)
                    .frame(width: 32, height: 32)
                    .background(tone.opacity(0.12), in: Circle())
                    .overlay(Circle().strokeBorder(tone.opacity(0.25)))
            }
            .frame(height: 32)
            Text(title).textStyle(.title).foregroundStyle(Theme.text).padding(.top, 16)
            Text(text).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .topTrailing) {
            Circle().fill(tone.opacity(0.16)).frame(width: 160, height: 160).blur(radius: 50).offset(x: 40, y: -50)
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .panel(radius: 16)
    }
}

private struct Spec: View {
    let text: String
    var body: some View {
        HStack(spacing: 7) {
            Rectangle().fill(Theme.lineStrong).frame(width: 10, height: 1)
            Text(text).eyebrow(Theme.faint)
        }
    }
}
