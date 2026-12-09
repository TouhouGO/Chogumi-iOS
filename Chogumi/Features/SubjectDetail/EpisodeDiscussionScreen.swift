import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 单集讨论独立路由页（供 .episode(id:focusPostId:) 深链、通知与站内链接直达）

struct EpisodeDiscussionScreen: View {
    let episodeId: Int
    let focusPostId: Int?
    let container: AppContainer
    let navigation: SubjectNavigationActions

    @State private var model: EpisodeDiscussionModel
    @State private var titleTuck = ChogumiScrollTuckModel()
    @Environment(\.openURL) private var openURL

    init(
        episodeId: Int,
        focusPostId: Int? = nil,
        container: AppContainer,
        navigation: SubjectNavigationActions = .noop
    ) {
        self.episodeId = episodeId
        self.focusPostId = focusPostId
        self.container = container
        self.navigation = navigation
        self._model = State(
            initialValue: EpisodeDiscussionModel(
                episodeId: episodeId,
                container: container
            )
        )
    }

    var body: some View {
        ZStack {
            switch model.headerLoad {
            case .pending where model.episode == nil:
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.reloadAll() }
                ) {
                    ProgressView()
                }

            case .failed(let failure) where model.episode == nil:
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.reloadAll() }
                ) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.triggerReloadAll() }
                    )
                }

            default:
                EpisodeThreadContentView(
                    model: model,
                    focusPostId: focusPostId,
                    container: container,
                    navigation: navigation,
                    titleTuck: titleTuck,
                    onOpenParentSubject: { subjectId in
                        navigation.onOpenSubject(subjectId)
                    }
                )
            }
        }
        .navigationTitle(Text(verbatim: navigationBarTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let title = tuckedEpisodeTitle {
                    Text(verbatim: title)
                        .font(ChogumiTypography.navigationTitle)
                        .monospacedDigit()
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                        .chogumiScrollTuckTitle(model: titleTuck)
                } else {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityHidden(true)
                }
            }

            if model.isCommunityEnabled {
                ToolbarItem(placement: .topBarTrailing) {
                    EpisodeSortMenuButton(sort: $model.sort)
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                trailingMoreMenu
            }
        }
        .chogumiNoticeBottomInset(
            model.isCommunityEnabled
                ? ReaderLayoutMetrics.replyDockNoticeExtraInset
                : ChogumiControlMetrics.noticeDefaultBottomInset
        )
        .onChange(of: episodeId) { _, _ in
            titleTuck.update(progress: 0)
        }
        .onChange(of: container.sessionState) { _, _ in
            model.handleSessionChange()
        }
        .onChange(of: model.isCommunityEnabled) { _, isEnabled in
            model.syncCommunityVisibility(isEnabled: isEnabled)
        }
        .task(id: episodeId) {
            model.startIfNeeded()
        }
        .onDisappear {
            model.flushDraftsOnDisappear()
        }
    }

    private var tuckedEpisodeTitle: String? {
        guard let ep = model.episode else { return nil }
        let epNumber = ChogumiTextFormatting.episodeBadgeText(ep.sort)
        let display = ep.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return display.isEmpty ? "第 \(epNumber) 话" : "EP \(epNumber) \(display)"
    }

    private var navigationBarTitle: String {
        ChogumiNavigationTitlePolicy.resolve(
            tuckedEpisodeTitle,
            fallback: model.isCommunityEnabled ? "单集讨论" : "单集详情"
        )
    }

    private var trailingMoreMenu: some View {
        let webString = BgmWeb.episodeURL(id: episodeId)
        let webURL = URL(string: webString)

        return Menu {
            if let parent = model.parentSubject {
                Button {
                    navigation.onOpenSubject(parent.id)
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "查看所属作品")
                    } icon: {
                        Image(systemName: "play.tv")
                    }
                }
            }

            Button {
                container.makeLoginGate().run {
                    navigation.onOpenCollectIndex(IndexTarget(category: .episode, id: episodeId))
                }
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "收入目录")
                } icon: {
                    Image(systemName: "folder.badge.plus")
                }
            }

            if let webURL {
                ShareLink(item: webURL) {
                    SwiftUI.Label {
                        Text(verbatim: "分享链接")
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }

                Button {
                    if let customOpen = navigation.onOpenExternalURL {
                        customOpen(webURL)
                    } else {
                        openURL(webURL)
                    }
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "在浏览器打开")
                    } icon: {
                        Image(systemName: "safari")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel(Text(verbatim: "更多操作"))
    }
}
