import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation

nonisolated struct PendingEpisodeJump: Identifiable, Equatable, Sendable {
    var id: Int { episode.id }
    let episode: EpisodeBo
    let tap: EpisodeTap
    let session: AccountSession
    let title: String
    let message: String
}

/// 横轨与全部章节页共用点击判定和提交。两处视图各自保有当前确认框和反馈事件。
struct MainEpisodeTapState {
    var pending: PendingEpisodeJump?
    private(set) var committed: CommittedEpisodeTapEvent?
    private var sequence: UInt64 = 0

    mutating func record(_ tap: EpisodeTap, for subject: ProgressSubject, previous: [Int: EpisodeStatus]) {
        sequence &+= 1
        committed = CommittedEpisodeTapEvent(id: sequence, tap: tap, previousWatchStates: previous,
                                             mainEpisodes: EpisodeTracking.mainEpisodes(subject.episodes))
    }
}

@MainActor
protocol MainEpisodeTapHandling: AnyObject {
    var mainEpisodeTap: MainEpisodeTapState { get set }
    var container: AppContainer { get }
    var watchStates: [Int: EpisodeStatus] { get }
    func makeProgressSubject() -> ProgressSubject?
}

extension MainEpisodeTapHandling {
    func handleMainEpisodeTap(_ episode: EpisodeBo) {
        container.makeLoginGate().run {
            guard let session = container.accountSession, let subject = makeProgressSubject() else { return }
            let tap = EpisodeTracking.tap(episodes: subject.episodes, watchStates: watchStates, episode: episode)
            if tap.needsConfirm {
                let copy = episodeJumpConfirmationCopy(tap: tap, episode: episode)
                mainEpisodeTap.pending = PendingEpisodeJump(episode: episode, tap: tap, session: session,
                                                           title: copy.title, message: copy.message)
            } else {
                commit(tap, subject: subject, session: session)
            }
        }
    }

    func confirmPendingEpisodeJump() {
        guard let pending = mainEpisodeTap.pending else { return }
        mainEpisodeTap.pending = nil
        guard container.accountSession == pending.session, let subject = makeProgressSubject() else { return }
        commit(pending.tap, subject: subject, session: pending.session)
    }

    private func commit(_ tap: EpisodeTap, subject: ProgressSubject, session: AccountSession) {
        mainEpisodeTap.record(tap, for: subject, previous: watchStates)
        container.epTapCoordinator.watchUpTo(origin: .details, subject: subject, target: tap.target, expectedSession: session)
    }
}
