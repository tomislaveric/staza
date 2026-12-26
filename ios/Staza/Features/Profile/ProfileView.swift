import SwiftUI

struct ProfileView: View {
    @Environment(AppContainer.self) private var container
    @Environment(AuthState.self) private var authState
    @Environment(\.locale) private var locale
    @State private var model: ProfileModel?
    @State private var stepUpAction: ProfileModel.SensitiveAction?
    @State private var confirmingDelete = false
    @State private var confirmingLogoutAll = false
    @State private var confirmingReset = false
    @State private var showingExport = false
    var onAddActivity: () -> Void = {}

    var body: some View {
        Group {
            if let model { content(model) } else { Color.clear }
        }
        .stazaScreen()
        .task(id: container.dataRevision) {
            if model == nil { model = ProfileModel(api: container.apiClient, auth: container.authService) }
            await model?.load()
            if container.trails.tracks == nil { await container.trails.load() }
        }
        .accessibilityIdentifier("profileScreen")
    }

    @ViewBuilder
    private func content(_ model: ProfileModel) -> some View {
        List {
            summarySection(model)
            if model.offersNotifications { notificationSection }
            passkeySection(model)
            dataSection(model)
            sessionSection(model)
            if model.devTools { developmentSection }
            if let error = model.actionError {
                Section {
                    Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                        .font(StazaFont.subheadline)
                        .foregroundStyle(StazaColor.danger)
                }
                .listRowBackground(StazaColor.danger.opacity(0.12))
            }
        }
        .listRowSeparatorTint(StazaColor.border)
        .scrollContentBackground(.hidden)
        .disabled(model.isBusy)
        .sheet(item: $stepUpAction) { action in
            StepUpSheet {
                switch action {
                case .export:
                    await model.exportData()
                    showingExport = model.exportURL != nil
                case .delete:
                    // Let the step-up sheet finish dismissing before presenting the dialog.
                    try? await Task.sleep(for: .milliseconds(500))
                    confirmingDelete = true
                }
            }
        }
        .sheet(isPresented: $showingExport, onDismiss: { model.clearExport() }) {
            if let url = model.exportURL { ExportShareSheet(url: url) }
        }
        .confirmationDialog("profile.delete.confirmTitle", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("profile.delete.confirm", role: .destructive) { Task { await model.deleteAccount() } }
        } message: { Text("profile.delete.confirmBody") }
        .confirmationDialog("profile.logoutAll.confirmTitle", isPresented: $confirmingLogoutAll, titleVisibility: .visible) {
            Button("profile.logoutAll", role: .destructive) { Task { await model.logout(everywhere: true) } }
        }
        .confirmationDialog("profile.dev.confirmTitle", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("profile.dev.confirm", role: .destructive) {
                Task { if await model.resetGameData() { container.playerDataChanged() } }
            }
        } message: { Text("profile.dev.confirmBody") }
    }

    @ViewBuilder
    private func summarySection(_ model: ProfileModel) -> some View {
        Section {
            Group {
                if let profile = model.profile {
                    ProfileHeader(profile: profile, email: authState.user?.email, onAddActivity: onAddActivity)
                } else if model.isLoading {
                    StazaLoadingView(title: "more.profile.loading")
                } else if model.failed {
                    StazaStateView(systemImage: "exclamationmark.triangle.fill", tint: StazaColor.danger, title: Text("profile.error")) {
                        Button("action.retry") { Task { await model.load() } }.buttonStyle(.stazaSecondary)
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: StazaSpacing.sm, leading: 0, bottom: StazaSpacing.sm, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    private var notificationSection: some View {
        Section {
            Button { Task { await container.push.turnOn() } } label: {
                switch container.push.permission {
                case .notAsked: ProfileRow(title: "profile.notifications.turnOn", systemImage: "bell", titleColor: StazaColor.accent)
                case .granted: ProfileRow(title: "profile.notifications.on", systemImage: "bell.fill")
                case .denied: ProfileRow(title: "profile.notifications.allowInSettings", systemImage: "bell.slash", titleColor: StazaColor.accent)
                }
            }
            .accessibilityIdentifier("notificationsButton")
        } header: { OverlineText("profile.notifications.header") } footer: {
            Text("profile.notifications.footer").font(StazaFont.footnote).foregroundStyle(StazaColor.textSubtle)
        }
        .listRowBackground(StazaColor.surface)
    }

    private func passkeySection(_ model: ProfileModel) -> some View {
        Section {
            ForEach(model.passkeys) { passkey in
                HStack(spacing: StazaSpacing.md) {
                    ProfileIcon(systemImage: "person.badge.key.fill")
                    VStack(alignment: .leading, spacing: StazaSpacing.xxs) {
                        Text(passkey.name).font(StazaFont.body).foregroundStyle(StazaColor.textPrimary)
                        if let date = Self.parse(passkey.lastUsedAt ?? passkey.createdAt) {
                            Text(StazaFormat.date(date, locale: locale)).font(StazaFont.caption).foregroundStyle(StazaColor.textMuted)
                        }
                    }
                }
                .swipeActions {
                    Button("profile.passkeys.delete", role: .destructive) { Task { await model.deletePasskey(passkey) } }
                }
            }
            if model.passkeys.isEmpty {
                Text("profile.passkeys.empty").font(StazaFont.subheadline).foregroundStyle(StazaColor.textMuted)
            }
            Button { Task { await model.addPasskey() } } label: {
                ProfileRow(title: "profile.passkeys.add", systemImage: "plus", titleColor: StazaColor.accent)
            }
        } header: { OverlineText("profile.passkeys.header") }
        .listRowBackground(StazaColor.surface)
    }

    private func dataSection(_ model: ProfileModel) -> some View {
        Section {
            Button { stepUpAction = .export } label: {
                ProfileRow(title: "profile.export", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("exportDataButton")
            Link(destination: PrivacyPolicy.url(for: locale)) {
                ProfileRow(title: "privacy.policy", systemImage: "hand.raised")
            }
            .accessibilityIdentifier("privacyPolicyLink")
            Button(role: .destructive) { stepUpAction = .delete } label: {
                ProfileRow(title: "profile.delete", systemImage: "trash", tint: StazaColor.danger, titleColor: StazaColor.danger)
            }
            .accessibilityIdentifier("deleteAccountButton")
        } header: { OverlineText("profile.data.header") } footer: {
            Text("profile.data.footer").font(StazaFont.footnote).foregroundStyle(StazaColor.textSubtle)
        }
        .listRowBackground(StazaColor.surface)
    }

    private func sessionSection(_ model: ProfileModel) -> some View {
        Section {
            Button { Task { await model.logout(everywhere: false) } } label: {
                ProfileRow(title: "profile.logout", systemImage: "rectangle.portrait.and.arrow.right")
            }
            .accessibilityIdentifier("logoutButton")
            Button(role: .destructive) { confirmingLogoutAll = true } label: {
                ProfileRow(title: "profile.logoutAll", systemImage: "iphone.slash", tint: StazaColor.danger, titleColor: StazaColor.danger)
            }
        }
        .listRowBackground(StazaColor.surface)
    }

    private var developmentSection: some View {
        Section {
            Button(role: .destructive) { confirmingReset = true } label: {
                ProfileRow(title: "profile.dev.reset", systemImage: "arrow.counterclockwise", tint: StazaColor.danger, titleColor: StazaColor.danger)
            }
            .accessibilityIdentifier("resetGameDataButton")
        } header: { OverlineText("profile.dev.header") } footer: {
            Text("profile.dev.footer").font(StazaFont.footnote).foregroundStyle(StazaColor.textSubtle)
        }
        .listRowBackground(StazaColor.surface)
    }

    private static func parse(_ string: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }
}

private struct ExportShareSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: StazaSpacing.md) {
                IconBadge(systemImage: "doc.zipper", tint: StazaColor.success, size: 64)
                Text("profile.export.ready")
                    .font(StazaFont.title3)
                    .foregroundStyle(StazaColor.textPrimary)
                    .multilineTextAlignment(.center)
                ShareLink(item: url) { Label("profile.export.share", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.stazaPrimaryWide)
                    .padding(.top, StazaSpacing.sm)
            }
            .padding(StazaSpacing.lg)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .stazaScreen()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("action.close") { dismiss() } } }
        }
        .presentationDetents([.medium])
        .presentationBackground(StazaColor.canvas)
    }
}
