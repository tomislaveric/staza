import SwiftUI

/// One full screen from a file to its video.
struct ActivityOverlayView: View {
    /// Handed in, so the content stays while the overlay closes.
    let route: ActivityOverlay.Route
    let onShowWorld: (String) -> Void

    var body: some View {
        Group {
            switch route {
            case .file(let file): ActivityImportView(file: file)
            case .activity(let id): ActivityRideView(activityId: id) { onShowWorld(id) }
            }
        }
        // Another route starts afresh, also when the overlay stays open.
        .id(route)
    }
}

/// The upload; it starts by itself and hands over to the video.
private struct ActivityImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container
    @State private var upload: ActivityUpload?
    let file: PendingFitImport

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: StazaSpacing.md) {
                Text(verbatim: file.fileName)
                    .font(StazaFont.footnote)
                    .foregroundStyle(StazaColor.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                phase(upload?.state ?? .inspecting)
            }
            .padding(StazaSpacing.lg)
        }
        .overlay(alignment: .topTrailing) { OverlayCloseButton { dismiss() } }
        .onAppear {
            guard upload == nil else { return }
            // Signing in again brings a new screen for an upload that already exists.
            if let running = container.overlay.upload {
                upload = running
            } else {
                let created = ActivityUpload(file: file, container: container)
                upload = created
                created.run { await $0.start() }
            }
        }
    }

    @ViewBuilder
    private func phase(_ state: ActivityImportModel.State) -> some View {
        switch state {
        case .inspecting:
            uploadCard(progress: nil)
        case .uploading(let progress):
            uploadCard(progress: progress)
        case .needsSport:
            VStack(spacing: StazaSpacing.md) {
                Text("addActivity.sport")
                    .font(StazaFont.title3)
                    .foregroundStyle(StazaColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(ImportSport.allCases) { sport in
                    Button { upload?.run { await $0.choose(sport) } } label: { Text(sport.titleKey).frame(maxWidth: .infinity) }
                        .buttonStyle(.stazaSecondary)
                        .accessibilityIdentifier("importSport-\(sport.rawValue)")
                }
            }
        case .processing, .imported:
            StazaCard {
                HStack(spacing: StazaSpacing.sm) {
                    ProgressView().tint(StazaColor.accent)
                    Text("addActivity.processing").font(StazaFont.subheadline).foregroundStyle(StazaColor.textPrimary)
                }
            }
            .accessibilityElement(children: .combine)
        case .failed(let message):
            StazaCard(tint: StazaColor.danger) {
                HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.sm) {
                    Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                    Text(verbatim: message).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(StazaFont.subheadline)
                .foregroundStyle(StazaColor.danger)
            }
            .accessibilityElement(children: .combine)
            Button("action.retry") { upload?.run { await $0.retry() } }
                .buttonStyle(.stazaPrimaryWide)
                .accessibilityIdentifier("retryImportButton")
        }
    }

    /// Without `progress` the file is still being inspected.
    private func uploadCard(progress: Double?) -> some View {
        StazaCard {
            VStack(alignment: .leading, spacing: StazaSpacing.sm) {
                HStack {
                    Text("addActivity.uploading").font(StazaFont.subheadline).foregroundStyle(StazaColor.textPrimary)
                    Spacer()
                    if let progress {
                        Text(progress, format: .percent.precision(.fractionLength(0)))
                            .font(StazaFont.metric)
                            .foregroundStyle(StazaColor.accent)
                    } else {
                        ProgressView().tint(StazaColor.accent)
                    }
                }
                StazaProgressBar(value: progress ?? 0)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// ✕ in the look of the one on the video.
struct OverlayCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.headline)
                .foregroundStyle(StazaColor.textPrimary)
                .frame(width: 44, height: 44)
                .background(StazaColor.surfaceRaised, in: Circle())
        }
        .accessibilityLabel(Text("action.close"))
        .accessibilityIdentifier("overlayClose")
        .padding(StazaSpacing.md)
    }
}
