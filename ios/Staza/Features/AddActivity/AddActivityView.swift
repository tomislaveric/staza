import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let fitFile = UTType("world.staza.app.fit") ?? UTType(filenameExtension: "fit") ?? .data
}

/// The choice between a file and Strava. Either way goes on in the overlay, for which the shell closes this sheet.
struct AddActivityView: View {
    /// Where the sheet begins: at the choice, or already one step further.
    enum Start: Hashable, Identifiable {
        case choice, file, strava
        var id: Self { self }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container
    @State private var isPicking = false
    @State private var failure: String?
    @State private var path: [Start]
    /// Only the first appearance opens the picker; after cancelling it the choice stays.
    @State private var opensPicker: Bool

    init(start: Start = .choice) {
        _path = State(initialValue: start == .strava ? [.strava] : [])
        _opensPicker = State(initialValue: start == .file)
    }

    var body: some View {
        NavigationStack(path: $path) {
            choices
                .navigationDestination(for: Start.self) { _ in StravaImportView() }
                .onAppear {
                    guard opensPicker else { return }
                    opensPicker = false
                    isPicking = true
                }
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

                NavigationLink(value: Start.strava) {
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
