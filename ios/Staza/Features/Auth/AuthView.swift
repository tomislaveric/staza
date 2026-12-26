import SwiftUI

struct AuthView: View {
    @Environment(AppContainer.self) private var container
    @State private var model: AuthFlowModel?

    var body: some View {
        NavigationStack {
            if let model {
                AuthForm(model: model)
            }
        }
        .task { if model == nil { model = AuthFlowModel(service: container.authService) } }
    }
}

private struct AuthForm: View {
    @Environment(\.locale) private var locale
    @Bindable var model: AuthFlowModel
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { screen in
            ScrollView {
                VStack(spacing: StazaSpacing.md) {
                    form.frame(minHeight: screen.size.height, alignment: .bottom)
                    // Below the first screen, so that a developer sees what a player sees.
                    if model.mode == .signIn && !model.devAccounts.isEmpty {
                        devSignIn.padding([.horizontal, .bottom], StazaSpacing.md)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(alignment: .top) {
            // Stays where it is when the keyboard comes: the text moves over it.
            AuthBackdrop()
                .containerRelativeFrame(.vertical, alignment: .top) { height, _ in height * 0.44 }
                // Below the camera, and to the right of the logo.
                .offset(x: 44, y: 28)
                .ignoresSafeArea()
        }
        .stazaScreen()
        .task { await model.loadDevAccounts() }
    }

    /// Text and fields stay readable wherever they lie on the city. Reaches below the content, for pulling it up.
    private var shade: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [StazaColor.canvas.opacity(0), StazaColor.canvas.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                .frame(height: 112)
            StazaColor.canvas.opacity(0.9)
        }
        .padding(.bottom, -400)
        .allowsHitTesting(false)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: StazaSpacing.lg) {
            header

            if model.mode == .signIn {
                Button { Task { await model.signInWithPasskey() } } label: {
                    Label("auth.passkey.signIn", systemImage: "person.badge.key.fill")
                }
                .buttonStyle(StazaButtonStyle(kind: .primary, fullWidth: true, glows: model.step == .enterEmail))
                .disabled(model.isBusy)
                .accessibilityIdentifier("passkeySignInButton")

                AuthDivider()
            }

            switch model.step {
            case .enterEmail: emailStep
            case .enterCode(let email): codeStep(email: email)
            }

            if let message = model.errorMessage {
                AuthErrorRow(message: message)
                    .accessibilityIdentifier("authError")
            }

            modeSwitch

            Link("privacy.policy", destination: PrivacyPolicy.url(for: locale))
                .font(StazaFont.footnote)
                .foregroundStyle(StazaColor.textMuted)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("privacyPolicyLink")

            Text(verbatim: LightRideBranding.credits)
                .font(.caption2)
                .foregroundStyle(StazaColor.textSubtle)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, StazaSpacing.md)
        .padding(.top, StazaSpacing.xl)
        .padding(.bottom, StazaSpacing.sm)
        .background { shade }
        .animation(.snappy, value: model.mode)
    }

    /// Dev sign-in, only on a developer's own computer (the simulator against localhost).
    private var devSignIn: some View {
        VStack(alignment: .leading, spacing: StazaSpacing.xs) {
            Text(verbatim: "DEV SIGN-IN · LOCALHOST ONLY")
                .font(.system(.caption2, design: .monospaced).weight(.medium))
                .foregroundStyle(StazaColor.accent)
            ForEach(model.devAccounts, id: \.email) { account in
                Button { Task { await model.signIn(as: account) } } label: {
                    HStack {
                        Text(verbatim: account.email).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: StazaSpacing.sm)
                        Text(verbatim: "\(account.activityCount)").foregroundStyle(StazaColor.textMuted)
                    }
                    .font(StazaFont.subheadline)
                    .foregroundStyle(StazaColor.textPrimary)
                    .padding(.horizontal, StazaSpacing.md)
                    .frame(minHeight: 44)
                    .background(StazaColor.surface, in: RoundedRectangle(cornerRadius: StazaRadius.card, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(model.isBusy)
                .accessibilityIdentifier("devSignInAccount")
            }
        }
        .padding(StazaSpacing.sm)
        .overlay(RoundedRectangle(cornerRadius: StazaRadius.card, style: .continuous)
            .strokeBorder(StazaColor.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: StazaSpacing.lg) {
            AuthLogoMark()
            VStack(alignment: .leading, spacing: StazaSpacing.sm) {
                Text(model.mode == .register ? "auth.register.title" : "auth.title")
                    .font(StazaFont.display)
                    .foregroundStyle(StazaColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(model.mode == .register ? "auth.register.subtitle" : "auth.subtitle")
                    .font(StazaFont.body)
                    .foregroundStyle(StazaColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// "New to Staza? Create an account" under the sign-in options, and the way back from registration.
    private var modeSwitch: some View {
        let isSignIn = model.mode == .signIn
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: StazaSpacing.xs) { modeSwitchContent(isSignIn: isSignIn) }
            VStack(spacing: StazaSpacing.xxs) { modeSwitchContent(isSignIn: isSignIn) }
        }
        .font(StazaFont.subheadline)
        .frame(maxWidth: .infinity)
        .padding(.top, StazaSpacing.sm)
    }

    @ViewBuilder
    private func modeSwitchContent(isSignIn: Bool) -> some View {
        Text(isSignIn ? "auth.newToStaza" : "auth.haveAccount")
            .foregroundStyle(StazaColor.textMuted)
        Button(isSignIn ? "auth.createAccountLink" : "auth.signIn") {
            model.mode = isSignIn ? .register : .signIn
        }
        .font(StazaFont.subheadline.weight(.semibold))
        .foregroundStyle(StazaColor.accent)
        .disabled(model.isBusy)
        .accessibilityIdentifier(isSignIn ? "showRegisterButton" : "showSignInButton")
    }

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            TextField("auth.email", text: $model.email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .stazaAuthField(isFocused: focused)
                .submitLabel(.send)
                .onSubmit { Task { await model.requestCode() } }
                .disabled(model.isBusy)
                .accessibilityIdentifier("emailField")
            Button { Task { await model.requestCode() } } label: {
                if model.isBusy { ProgressView().tint(StazaColor.textPrimary) } else { Text("auth.sendCode") }
            }
            .buttonStyle(StazaButtonStyle(kind: model.mode == .signIn ? .secondary : .primary, fullWidth: true))
            .disabled(!model.canRequestCode)
            .accessibilityIdentifier("sendCodeButton")
        }
    }

    private func codeStep(email: String) -> some View {
        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            Text("auth.codeSent \(email)").font(StazaFont.subheadline).foregroundStyle(StazaColor.textMuted)
            TextField("auth.code", text: $model.code)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .font(StazaFont.metricMedium)
                .focused($focused)
                .stazaAuthField(isFocused: focused)
                .disabled(model.isBusy)
                .accessibilityIdentifier("codeField")
            Button { Task { await model.verifyCode() } } label: {
                if model.isBusy { ProgressView().tint(StazaColor.onAccent) } else { Text(model.mode == .register ? "auth.createAccount" : "auth.verify") }
            }
            .buttonStyle(.stazaPrimaryWide)
            .disabled(!model.canVerify)
            .accessibilityIdentifier("verifyCodeButton")
            HStack {
                Button("auth.changeEmail") { model.changeEmail() }
                Spacer()
                Button("auth.resend") { Task { await model.requestCode() } }.disabled(model.isBusy)
            }
            .buttonStyle(.stazaPlain)
            .font(StazaFont.footnote)
        }
    }
}

/// The S as a neon tube and the name. Drawn by `ios/design/render-brand.py`.
private struct AuthLogoMark: View {
    @ScaledMetric(relativeTo: .largeTitle) private var height: CGFloat = 52

    var body: some View {
        HStack(spacing: height * 0.04) {
            // The picture has room for the shine around the S; the S itself starts at the edge of the text.
            Image("StazaMark").resizable().scaledToFit().frame(height: height * 1.3)
                .padding(.vertical, -height * 0.15)
                .padding(.leading, -height * 0.15)
            Text(verbatim: "Staza")
                .font(StazaFont.title.weight(.heavy))
                .tracking(0.5)
                .foregroundStyle(StazaColor.textPrimary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Staza"))
    }
}

private struct AuthDivider: View {
    var body: some View {
        HStack(spacing: StazaSpacing.sm) {
            line
            Text("auth.or")
                .font(StazaFont.caption)
                .foregroundStyle(StazaColor.textSubtle)
                .fixedSize()
            line
        }
    }

    private var line: some View {
        Rectangle().fill(StazaColor.border).frame(height: 1).accessibilityHidden(true)
    }
}

/// Inline error row with a danger tint, shared by the auth screen and its sheets.
private struct AuthErrorRow: View {
    let message: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
            Text(verbatim: message).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(StazaFont.subheadline)
        .foregroundStyle(StazaColor.danger)
        .padding(StazaSpacing.md)
        .background(StazaColor.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: StazaRadius.chip * 1.5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: StazaRadius.chip * 1.5, style: .continuous).strokeBorder(StazaColor.danger.opacity(0.4), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

private struct AuthFieldStyle: ViewModifier {
    let isFocused: Bool

    func body(content: Content) -> some View {
        content
            .foregroundStyle(StazaColor.textPrimary)
            .tint(StazaColor.accent)
            .padding(.horizontal, StazaSpacing.md)
            .frame(minHeight: 52)
            .background(StazaColor.surface, in: shape)
            .overlay(shape.strokeBorder(isFocused ? StazaColor.accent : StazaColor.border, lineWidth: isFocused ? 1.5 : 1))
            .animation(.snappy(duration: 0.15), value: isFocused)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: StazaRadius.chip * 1.5, style: .continuous) }
}

private extension View {
    func stazaAuthField(isFocused: Bool) -> some View { modifier(AuthFieldStyle(isFocused: isFocused)) }
}

/// Offered right after registration when the server asks for a passkey.
struct PasskeySetupSheet: View {
    @Environment(AppContainer.self) private var container
    @Environment(\.dismiss) private var dismiss
    @State private var isBusy = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: StazaSpacing.md) {
                    IconBadge(systemImage: "person.badge.key.fill", size: 64)
                    Text("passkey.setup.title").font(StazaFont.title).foregroundStyle(StazaColor.textPrimary)
                    Text("passkey.setup.body").font(StazaFont.body).foregroundStyle(StazaColor.textMuted)
                    if let errorMessage { AuthErrorRow(message: errorMessage) }
                    VStack(spacing: StazaSpacing.xs) {
                        Button {
                            Task { await register() }
                        } label: {
                            if isBusy { ProgressView().tint(StazaColor.onAccent) } else { Text("passkey.setup.create") }
                        }
                        .buttonStyle(.stazaPrimaryWide)
                        .disabled(isBusy)
                        Button("passkey.setup.skip") { skip() }
                            .buttonStyle(.stazaPlain)
                            .frame(maxWidth: .infinity)
                            .disabled(isBusy)
                    }
                    .padding(.top, StazaSpacing.sm)
                }
                .padding(StazaSpacing.md)
                .padding(.top, StazaSpacing.md)
            }
            .stazaScreen()
        }
        .presentationBackground(StazaColor.canvas)
        .interactiveDismissDisabled(isBusy)
    }

    private func register() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            try await container.authService.registerPasskey()
            dismiss()
        } catch PasskeyError.cancelled {
            // Stay on the sheet so the user can retry or skip.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func skip() {
        container.authService.passkeySetupPending = false
        dismiss()
    }
}

/// Reusable email step-up verification for sensitive actions. Calls `onVerified` once the server accepts the code.
struct StepUpSheet: View {
    @Environment(AppContainer.self) private var container
    @Environment(\.dismiss) private var dismiss
    let onVerified: () async -> Void

    @State private var code = ""
    @State private var codeRequested = false
    @State private var isBusy = false
    @State private var errorMessage: String?
    @FocusState private var codeFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: StazaSpacing.md) {
                    IconBadge(systemImage: "envelope.badge.shield.half.filled", size: 64)
                    Text("stepup.body").font(StazaFont.body).foregroundStyle(StazaColor.textPrimary)
                    if codeRequested {
                        Text("stepup.codeSent").font(StazaFont.subheadline).foregroundStyle(StazaColor.textMuted)
                        TextField("auth.code", text: $code)
                            .textContentType(.oneTimeCode)
                            .keyboardType(.numberPad)
                            .font(StazaFont.metricMedium)
                            .focused($codeFocused)
                            .stazaAuthField(isFocused: codeFocused)
                            .accessibilityIdentifier("stepUpCodeField")
                            .disabled(isBusy)
                    }
                    if let errorMessage { AuthErrorRow(message: errorMessage) }
                    VStack(spacing: StazaSpacing.xs) {
                        if codeRequested {
                            Button { Task { await verify() } } label: {
                                if isBusy { ProgressView().tint(StazaColor.onAccent) } else { Text("stepup.verify") }
                            }
                            .buttonStyle(.stazaPrimaryWide)
                            .disabled(code.count < 4 || isBusy)
                            Button("auth.resend") { Task { await requestCode() } }
                                .buttonStyle(.stazaPlain)
                                .frame(maxWidth: .infinity)
                                .disabled(isBusy)
                        } else {
                            Button { Task { await requestCode() } } label: {
                                if isBusy { ProgressView().tint(StazaColor.onAccent) } else { Text("stepup.sendCode") }
                            }
                            .buttonStyle(.stazaPrimaryWide)
                            .disabled(isBusy)
                        }
                    }
                    .padding(.top, StazaSpacing.sm)
                }
                .padding(StazaSpacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .stazaScreen()
            .navigationTitle("stepup.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } } }
        }
        .presentationBackground(StazaColor.canvas)
        .interactiveDismissDisabled(isBusy)
    }

    private func requestCode() async {
        await run {
            try await container.authService.requestStepUp()
            code = ""
            codeRequested = true
        }
    }

    private func verify() async {
        await run {
            try await container.authService.verifyStepUp(code: code)
            dismiss()
            await onVerified()
        }
    }

    private func run(_ work: () async throws -> Void) async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do { try await work() } catch { errorMessage = error.localizedDescription }
    }
}
