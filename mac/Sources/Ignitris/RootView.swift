import SwiftUI
import IgnitrisCore
import IgnitrisStore

/// Opening → (welcome, or sign-in) → the workspace.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Namespace private var brand
    @State private var introDone = false

    var body: some View {
        @Bindable var model = model
        ZStack {
            if introDone {
                content
            } else {
                IntroView {
                    withAnimation(.spring(response: 0.95, dampingFraction: 0.88)) { introDone = true }
                }
                .transition(.opacity)
            }
        }
        .environment(\.brandSpace, brand)
        .alert(item: $model.problem) { p in
            Alert(title: Text(p.title), message: Text(p.message), dismissButton: .default(Text("OK")))
        }
    }

    @ViewBuilder private var content: some View {
        if model.setup != nil {
            SetupView()
                .transition(.opacity)
        } else {
            switch model.phase {
            case .loading:
                VStack(spacing: 18) {
                    EyesMark(size: 64, glow: 0.5)
                    ProgressView().controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ConsoleGround(kind: .glass, grid: 0))
            case .failed(let message):
                FailureView(message: message)
            case .welcome:
                // The page's own parts fade in; its eyes are solid from the start, so the opening's eyes land on them.
                WelcomeView()
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            case .ready:
                if !model.signedIn {
                    SignInView()
                        .transition(.asymmetric(insertion: .identity, removal: .opacity.combined(with: .scale(scale: 1.06))))
                } else if let ws = model.workspace {
                    Group {
                        if model.showsResults { MainView(ws: ws) } else { LiveMainView(ws: ws) }
                    }
                    .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97)), removal: .opacity))
                }
            }
        }
    }
}

/// Shown when the data can't be opened. Nothing is deleted; backups are one click away. It is laid out like the
/// sign-in pane: the eyes, one plain sentence about what happened, one about what to do, then the buttons.
struct FailureView: View {
    @Environment(AppModel.self) private var model
    let message: String
    var body: some View {
        ZStack {
            ConsoleGround(kind: .glass, grid: 88)
            ScrollView {
                VStack(spacing: 14) {
                    // The mark at rest, as approved.
                    EyesMark(size: 64, glow: 0.4)
                        .background { ScopeRing(size: 64) }
                        .padding(.top, 14).padding(.bottom, 26)
                    HStack(spacing: 8) {
                        StatusDot(color: Theme.caution)
                        Text("Data not opened").eyebrow(Theme.caution)
                    }
                    Text("Ignitris couldn’t open your data").textStyle(.pageTitle).foregroundStyle(Theme.text)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    Text("Nothing has been changed or deleted. Your data is kept in one file on this Mac, and Ignitris saves a backup copy of it every day.")
                        .textStyle(.body).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    Text("Try again first. If it still won’t open, open the backups folder and send the newest file to support.")
                        .textStyle(.bodyStrong).foregroundStyle(Theme.text)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    // The buttons sit side by side when there is room and stack when there isn't. Nothing is cut.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { buttons }
                        VStack(spacing: 10) { buttons }
                    }
                    .controlSize(.large)
                    .padding(.top, 8)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Details for support").eyebrow(Theme.muted)
                        Text(message).textStyle(.data).foregroundStyle(Theme.muted).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.well.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
                    .padding(.top, 10)
                }
                .padding(40).frame(maxWidth: 600)
                .panel(radius: 30)
                .padding(28)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    @ViewBuilder private var buttons: some View {
        Button("Try Again") { model.load() }.keyboardShortcut(.defaultAction).buttonStyle(.primaryAction)
        Button("Open Backups") {
            try? FileManager.default.createDirectory(at: AppModel.backupsDirectory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(AppModel.backupsDirectory)
        }
        .buttonStyle(.secondaryAction)
        Button("Open Data Folder") { NSWorkspace.shared.open(AppModel.dataDirectory) }
            .buttonStyle(.secondaryAction)
    }
}

// MARK: The frame around a workspace

/// One place in the rail.
struct NavItem: Identifiable {
    let id: String
    let title: String
    let icon: String
    /// Things waiting there, such as approvals. Shown as a badge.
    var count: Int = 0
    var shortcut: String? = nil
}

/// A gym that has just set up gets the same frame as every other workspace. `footer` is a short reading of how
/// far along it is, shown in the top bar.
struct ConsoleShell<Detail: View, Footer: View>: View {
    let workspace: String
    let items: [NavItem]
    let selected: String
    let select: (String) -> Void
    @ViewBuilder var footer: Footer
    @ViewBuilder var detail: Detail

    var body: some View {
        AppFrame(workspace: workspace, items: items, selected: selected, select: select) { footer } detail: { detail }
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        OverviewShell(ws: ws) {
            switch model.screen {
            case .overview: OverviewView(ws: ws)
            case .programs: ProgramsView(ws: ws)
            case .people: PeopleView(ws: ws)
            case .approvals: ApprovalsView(ws: ws)
            case .data: DataView(ws: ws)
            case .report: ReportView(ws: ws)
            }
        }
    }
}

/// A short word that something happened: a tick traces itself in, and a hairline along the foot runs down while the
/// word is up, so it is plain when it will go.
struct ToastView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String?
    var body: some View {
        ZStack {
            if let text {
                ToastPill(text: text).id(text)
                    .transition(reduceMotion ? .opacity
                                : .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.94, anchor: .bottom)),
                                              removal: .opacity.combined(with: .scale(scale: 0.97))))
            }
        }
        .padding(.bottom, 22)
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82), value: text)
    }
}

private struct ToastPill: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale
    let text: String
    /// How long a word stays up. The same as in `AppModel.say`.
    static let stay: Double = 4
    @State private var left: CGFloat = 1

    var body: some View {
        HStack(spacing: 11) {
            CheckRing(mark: .done, size: 20 * min(scale, 1.2), delay: 0.05)
            Text(text.keepAmountsTogether).textStyle(.body).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 14).padding(.trailing, 20).padding(.vertical, 12)
        .frame(maxWidth: 620)
        .fixedSize(horizontal: true, vertical: false)
        .overlay(alignment: .bottom) {
            if !reduceMotion && !AppModel.isSnapshot {
                Capsule().fill(.white.opacity(0.34)).frame(height: 1.5)
                    .scaleEffect(x: left, y: 1, anchor: .leading)
                    .padding(.horizontal, 24).padding(.bottom, 3)
                    .accessibilityHidden(true)
            }
        }
        .glass(radius: 24, tint: Theme.raised.opacity(0.6))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        .onAppear {
            guard !reduceMotion, !AppModel.isSnapshot else { return }
            withAnimation(.linear(duration: Self.stay)) { left = 0 }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}
