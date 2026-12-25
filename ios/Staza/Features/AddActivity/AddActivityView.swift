import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let fitFile = UTType("world.staza.app.fit") ?? UTType(filenameExtension: "fit") ?? .data
}

/// The choice between a file and Strava. Either way goes on in the overlay, for which the shell closes this sheet.
struct AddActivityView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container
    @State private var isPicking = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            choices
                .navigationTitle("action.addActivity")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.close") { dismiss() }
                    }
                }
        }
        .presentationBackground(StazaColor.canvas)
    }

    private var choices: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StazaSpacing.md) {
                Button { isPicking = true } label: {
                    AddActivityOptionCard(systemImage: "doc.badge.plus", title: "addActivity.fit.title", caption: "addActivity.hint")
                }
                .buttonStyle(AddActivityCardButtonStyle())
                .accessibilityHint(Text("addActivity.choose"))
                .accessibilityIdentifier("chooseFitButton")

                NavigationLink { StravaImportView() } label: {
                    AddActivityOptionCard(systemImage: "arrow.down.circle", title: "addActivity.strava", caption: "strava.connect.hint")
                }
                .buttonStyle(AddActivityCardButtonStyle())
                .accessibilityIdentifier("stravaImportLink")

                if let failure {
                    StazaCard(tint: StazaColor.danger) {
                        HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.sm) {
                            Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                            Text(verbatim: failure).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(StazaFont.subheadline)
                        .foregroundStyle(StazaColor.danger)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(StazaSpacing.md)
        }
        .stazaScreen()
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.fitFile], onCompletion: open)
    }

    private func open(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let staged = try FitFileStaging.stage(url)
            container.overlay.open(.file(PendingFitImport(fileName: url.lastPathComponent, fileURL: staged)))
        } catch {
            failure = error.localizedDescription
        }
    }
}
