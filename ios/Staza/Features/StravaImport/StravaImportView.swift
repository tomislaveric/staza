import SwiftUI

struct StravaImportView: View {
    @Environment(\.locale) private var locale
    @Environment(AppContainer.self) private var container
    @State private var model: StravaImportModel?

    var body: some View {
        content
        .navigationTitle("strava.title")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model?.isOnScreen = true }
        .onDisappear { model?.isOnScreen = false }
        .task {
            if model == nil {
                let model = StravaImportModel(api: container.apiClient, authenticator: SystemStravaWebAuthenticator())
                self.model = model
                await model.load()
            }
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StazaSpacing.md) {
                switch model?.state ?? .loading {
                case .loading:
                    StazaLoadingView(title: "strava.loading")
                case .disabled:
                    StazaStateView(systemImage: "bolt.horizontal.circle", title: Text("strava.disabled"))
                case .disconnected(let message):
                    connectCard(message)
                case .connecting:
                    StazaLoadingView(title: "strava.connecting")
                case .connected(let activities):
                    activityList(activities)
                case .failed(let message):
                    StazaErrorView(title: "strava.title", message: message, retryTitle: "action.retry") {
                        Task { await model?.load() }
                    }
                }
            }
            .padding(StazaSpacing.md)
        }
        .stazaScreen()
        .refreshable { await model?.loadActivities() }
    }

    private func connectCard(_ message: StravaImportModel.StravaMessage?) -> some View {
        StazaCard(padding: StazaSpacing.lg) {
            VStack(alignment: .leading, spacing: StazaSpacing.md) {
                IconBadge(systemImage: "figure.outdoor.cycle", size: 56)
                VStack(alignment: .leading, spacing: StazaSpacing.xs) {
                    Text("strava.title").font(StazaFont.title).foregroundStyle(StazaColor.textPrimary)
                    Text("strava.connect.hint").font(StazaFont.body).foregroundStyle(StazaColor.textMuted)
                }
                if let message {
                    Label(messageKey(message), systemImage: "exclamationmark.triangle.fill")
                        .font(StazaFont.subheadline)
                        .foregroundStyle(StazaColor.danger)
                }
                Button { Task { await model?.connect() } } label: {
                    Label("strava.connect", systemImage: "link")
                }
                .buttonStyle(.stazaPrimaryWide)
                .accessibilityIdentifier("connectStravaButton")
            }
        }
    }

    private func messageKey(_ message: StravaImportModel.StravaMessage) -> LocalizedStringKey {
        switch message {
        case .denied: "strava.message.denied"
        case .missingScope: "strava.message.missingScope"
        case .error: "strava.message.error"
        }
    }

    @ViewBuilder
    private func activityList(_ activities: [StravaRecentActivity]) -> some View {
        if let error = model?.importError {
            StazaCard(tint: StazaColor.danger) {
                Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                    .font(StazaFont.subheadline)
                    .foregroundStyle(StazaColor.danger)
            }
        }
        if activities.isEmpty {
            StazaStateView(systemImage: "figure.outdoor.cycle", title: Text("strava.empty"))
        } else {
            SectionHeader("strava.title")
            ForEach(activities) { activity in row(activity) }
        }
        Button("strava.disconnect", role: .destructive) { Task { await model?.disconnect() } }
            .buttonStyle(.stazaDestructive)
            .disabled(model?.isBusy ?? false)
            .accessibilityIdentifier("disconnectStravaButton")
            .padding(.top, StazaSpacing.md)
    }

    private func row(_ activity: StravaRecentActivity) -> some View {
        StazaCard(tint: activity.isImported ? StazaColor.success : nil) {
            HStack(alignment: .center, spacing: StazaSpacing.md) {
                VStack(alignment: .leading, spacing: StazaSpacing.xs) {
                    if let date = date(activity) {
                        OverlineText(verbatim: date)
                    }
                    Text(activity.name)
                        .font(StazaFont.headline)
                        .foregroundStyle(StazaColor.textPrimary)
                        .lineLimit(2)
                    let metrics = metrics(activity)
                    if !metrics.isEmpty { MetricLine(items: metrics) }
                    if model?.importingID == activity.id {
                        // One request does the whole import, so there is no real progress to show; say what is happening.
                        Text("strava.importing.hint")
                            .font(StazaFont.footnote)
                            .foregroundStyle(StazaColor.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: StazaSpacing.sm)
                if model?.importingID == activity.id {
                    HStack(spacing: StazaSpacing.xs) {
                        ProgressView().tint(StazaColor.accent)
                        Text("strava.importing").font(StazaFont.subheadline).foregroundStyle(StazaColor.accent)
                    }
                    .accessibilityElement(children: .combine)
                } else if activity.isImported {
                    StazaChip("strava.imported", systemImage: "checkmark", tint: StazaColor.success)
                } else {
                    Button("strava.import") { startImport(activity) }
                        .buttonStyle(.stazaSecondary)
                        .disabled(activity.beforeJourneyStart || (model?.isBusy ?? false))
                }
            }
        }
        .opacity(activity.beforeJourneyStart && !activity.isImported ? 0.6 : 1)
    }

    private func startImport(_ activity: StravaRecentActivity) {
        guard let model else { return }
        // Held here, because the import goes on when this screen is closed.
        let container = container
        Task {
            await model.importActivity(activity) { id, isOnScreen in
                if isOnScreen {
                    // The shell closes this sheet before the video appears. Closing the video reloads the data.
                    container.overlay.open(.activity(id))
                } else {
                    container.playerDataChanged()
                }
            }
        }
    }

    private func date(_ activity: StravaRecentActivity) -> String? {
        guard let start = activity.startDate, let date = ISO8601DateFormatter().date(from: start) else { return nil }
        return StazaFormat.date(date, locale: locale)
    }

    private func metrics(_ activity: StravaRecentActivity) -> [String] {
        var parts: [String] = []
        if let meters = activity.distanceMeters {
            parts.append(StazaFormat.distance(meters: meters, locale: locale))
        }
        // Elapsed time, formatted like activity rows, so the list matches the imported activity.
        if let seconds = activity.elapsedTimeSeconds ?? activity.movingTimeSeconds, seconds > 0 {
            parts.append(ActivityStyle.duration(seconds: seconds, locale: locale))
        }
        return parts
    }
}
