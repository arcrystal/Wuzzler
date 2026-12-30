import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var gameCenter: GameCenterService
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var refreshToken = UUID()

    var body: some View {
        let _ = refreshToken

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Me")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .avoidingWindowControls()

                    identityCard
                    dailyCard
                    personalBestsCard
                    wuzzlerCard
                    feedbackCard
                }
                .frame(maxWidth: 700)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(Color.wuzzlerCanvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .onReceive(NotificationCenter.default.publisher(for: .gameProgressDidChange)) { _ in
                refreshToken = UUID()
            }
            .accessibilityIdentifier("me-screen")
        }
    }

    private var identityCard: some View {
        HStack(spacing: 16) {
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 58))
                    .foregroundStyle(Color.diagoneAccent)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(gameCenter.isAuthenticated ? gameCenter.localPlayer.displayName : "Guest Player")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                Text(gameCenter.isAuthenticated ? "@\(gameCenter.localPlayer.alias)" : "Local progress only")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .background(Color.wuzzlerSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var dailyCard: some View {
        MeCard(title: "Daily") {
            ProfileProgressSummary()

            MeDivider()

            NavigationLink {
                StatisticsView()
            } label: {
                MeNavigationLabel(title: "Statistics", systemImage: "chart.bar.xaxis")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("me-statistics")

            MeDivider()

            Button {
                if gameCenter.isAuthenticated {
                    gameCenter.showDashboard(state: .achievements)
                } else {
                    gameCenter.retryAuthentication()
                }
            } label: {
                MeNavigationLabel(
                    title: gameCenter.isAuthenticated ? "Achievements" : "Sign in to Game Center",
                    systemImage: "rosette"
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("me-game-center")
        }
    }

    private var personalBestsCard: some View {
        MeCard(title: "Personal Bests") {
            ForEach(Array(GameType.allCases.enumerated()), id: \.element.id) { index, game in
                ProfileBestRow(game: game)
                if index < GameType.allCases.count - 1 {
                    MeDivider()
                }
            }
        }
    }

    private var wuzzlerCard: some View {
        MeCard(title: "Wuzzler") {
            NavigationLink {
                HowToPlayView()
            } label: {
                MeNavigationLabel(title: "How to Play", systemImage: "questionmark.circle")
            }
            .buttonStyle(.plain)

            MeDivider()

            NavigationLink {
                SettingsView()
            } label: {
                MeNavigationLabel(title: "Settings", systemImage: "gearshape")
            }
            .buttonStyle(.plain)
        }
    }

    private var feedbackCard: some View {
        MeCard(title: "Support") {
            Link(destination: SecurityPolicy.supportURL) {
                MeNavigationLabel(title: "Help & Support", systemImage: "questionmark.bubble")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("me-support")

            MeDivider()

            Link(destination: SecurityPolicy.privacyURL) {
                MeNavigationLabel(title: "Privacy", systemImage: "hand.raised")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("me-privacy")
        }
    }
}

private struct MeCard<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(.headline, design: .rounded, weight: .bold))
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)

            content
                .padding(.horizontal, 18)
        }
        .padding(.bottom, 10)
        .background(Color.wuzzlerSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 9, y: 4)
    }
}

private struct MeDivider: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Divider().padding(.leading, dynamicTypeSize.isAccessibilitySize ? 0 : 38)
    }
}

private struct MeNavigationLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: systemImage)
                    .foregroundStyle(Color.diagoneAccent)
                    .frame(width: 26)
            }
            Text(title)
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 8 : 0)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
    }
}

private struct ProfileProgressSummary: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var progress: StreakManager.DailyProgress { StreakManager.todayProgress() }
    private var streak: StreakManager.StreakInfo { StreakManager.streakInfo() }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        VStack(alignment: .leading, spacing: 12) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(progress.completedCount) of 3 complete")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                    Text(progress.allComplete ? "Daily Sweep complete" : "Keep today’s run going")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Label("\(streak.combinedStreak)", systemImage: "flame.fill")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.orange)
                    .accessibilityLabel("\(streak.combinedStreak) day combined streak")
            }
            .fixedSize(horizontal: false, vertical: true)

            ProgressView(value: Double(progress.completedCount), total: 3)
                .tint(.diagoneAccent)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
    }
}

private struct ProfileBestRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let game: GameType

    private var streak: Int {
        let info = StreakManager.streakInfo()
        switch game {
        case .diagone: return info.diagoneStreak
        case .rhymeAGrams: return info.rhymeAGramsStreak
        case .tumblePuns: return info.tumblePunsStreak
        }
    }

    private var bestTime: TimeInterval? {
        StreakManager.personalBestTime(game: game)
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: game.iconSystemName)
                    .foregroundStyle(game.accentColor)
                    .frame(width: 26)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(game.displayName)
                    .font(.body.weight(.medium))
                Text(streak > 0 ? "\(streak) day streak" : "No active streak")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(bestTime.map(SolveTime.formatted) ?? "–")
                .font(.body.monospacedDigit().weight(.semibold))
                .foregroundStyle(bestTime == nil ? .secondary : .primary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 8 : 0)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }
}

struct FriendsView: View {
    @EnvironmentObject private var gameCenter: GameCenterService

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                switch gameCenter.friendsAuthorizationStatus {
                case .authorized:
                    if gameCenter.friends.isEmpty {
                        friendsMessage(
                            title: "No Wuzzler friends yet",
                            message: "Manage friends in Game Center to compare daily scores."
                        )
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(gameCenter.friends.enumerated()), id: \.element.gamePlayerID) { index, player in
                                HStack(spacing: 12) {
                                    Image(systemName: "person.crop.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(player.displayName).font(.body.weight(.medium))
                                        Text("@\(player.alias)").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .frame(minHeight: 58)
                                if index < gameCenter.friends.count - 1 { Divider() }
                            }
                        }
                        .padding(.horizontal, 18)
                        .background(Color.wuzzlerSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                case .denied, .restricted:
                    friendsMessage(
                        title: "Friends are unavailable",
                        message: "Manage friend permissions and your friend list in Game Center."
                    )
                case .notDetermined:
                    Button("Allow Friends") { gameCenter.requestFriendsAccess() }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity, minHeight: 180)
                case .none:
                    ProgressView("Loading friends…")
                        .frame(maxWidth: .infinity, minHeight: 180)
                @unknown default:
                    friendsMessage(
                        title: "Friends are unavailable",
                        message: "Manage friend permissions and your friend list in Game Center."
                    )
                }
            }
            .padding(20)
        }
        .background(Color.wuzzlerCanvas.ignoresSafeArea())
        .navigationTitle("Manage Friends")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Game Center") {
                    gameCenter.showDashboard(state: .localPlayerFriendsList)
                }
            }
        }
        .onAppear { gameCenter.refreshFriends() }
    }

    private func friendsMessage(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary)
            Button("Manage Friends in Game Center") {
                gameCenter.showDashboard(state: .localPlayerFriendsList)
            }
            .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color.wuzzlerSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
