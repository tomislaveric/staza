import SwiftUI

struct MoreView: View {
    /// The list opens its activities by value. Pushed by a link that holds its view, it would be pushed
    /// a second time on top of them.
    private enum Destination: Hashable { case activities }

    @Environment(AuthState.self) private var authState

    var body: some View {
        List {
            Section {
                if authState.isSignedIn {
                    NavigationLink {
                        ProfileView()
                    } label: {
                        HStack(spacing: StazaSpacing.md) {
                            MoreAvatar(name: authState.user?.email, size: 48)
                            VStack(alignment: .leading, spacing: StazaSpacing.xxs) {
                                OverlineText("profile.title")
                                if let email = authState.user?.email {
                                    Text(verbatim: email)
                                        .font(StazaFont.headline)
                                        .foregroundStyle(StazaColor.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                } else {
                                    Text("more.profile.loading").font(StazaFont.headline).foregroundStyle(StazaColor.textMuted)
                                }
                            }
                        }
                        .padding(.vertical, StazaSpacing.xs)
                    }
                    .accessibilityIdentifier("profileLink")
                } else {
                    HStack(spacing: StazaSpacing.md) {
                        MoreAvatar(name: nil, size: 48)
                        Text("more.profile.signedOut").foregroundStyle(StazaColor.textMuted)
                    }
                    .padding(.vertical, StazaSpacing.xs)
                }
            } header: { OverlineText("more.profile.header") }
            .listRowBackground(StazaColor.surface)

            Section {
                NavigationLink(value: Destination.activities) {
                    MoreIconRow(title: "progress.allActivities", systemImage: "list.bullet.rectangle.fill")
                }
                .accessibilityIdentifier("allActivitiesLink")
                NavigationLink { QuestListView() } label: {
                    MoreIconRow(title: "more.quests", systemImage: "flag.checkered")
                }
                NavigationLink { PlaceholderScreen(title: "more.settings", systemImage: "gearshape") } label: {
                    MoreIconRow(title: "more.settings", systemImage: "gearshape", tint: StazaColor.textMuted)
                }
            }
            .listRowBackground(StazaColor.surface)
        }
        .listRowSeparatorTint(StazaColor.border)
        .scrollContentBackground(.hidden)
        .stazaScreen()
        .navigationDestination(for: Destination.self) { _ in ActivitiesView().navigationTitle("progress.allActivities") }
    }
}
