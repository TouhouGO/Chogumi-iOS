import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

/// 设置 › 评分与社区：公共评分与封面评分角标联动、专注模式与好友标记联动（严格读取 `AppFeatures` 派生权限）。
struct SettingsRatingsCommunityView: View {
    let container: AppContainer

    private var preferences: AppPreferencesSnapshot {
        container.preferences ?? AppPreferencesSnapshot()
    }

    var body: some View {
        let snapshot = preferences
        let features = snapshot.features

        Form {
            Section {
                Toggle(isOn: showPublicRatingsBinding(snapshot: snapshot)) {
                    Text(verbatim: "显示公共评分")
                        .foregroundStyle(ChogumiColors.inkPrimary)
                }

                Toggle(isOn: showCoverScoresBinding(snapshot: snapshot, enabled: features.publicRatings)) {
                    Text(verbatim: "封面评分角标")
                        .foregroundStyle(
                            features.publicRatings ? ChogumiColors.inkPrimary : ChogumiColors.inkTertiary
                        )
                }
                .disabled(!features.publicRatings)
            } header: {
                Text(verbatim: "评分")
            } footer: {
                Text(verbatim: "关闭公共评分后将隐藏全站均分、排名与数据透视，不影响你自己的个人评分。")
            }
            .chogumiSettingsCardSection()

            Section {
                Toggle(isOn: focusModeBinding(snapshot: snapshot)) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "专注模式")
                            .foregroundStyle(ChogumiColors.inkPrimary)
                        Text(verbatim: "隐藏圈子、动态、社区通知与好友标记，仅保留条目记录与追番进度。")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                }

                Toggle(isOn: showFriendMarksBinding(snapshot: snapshot, enabled: features.community)) {
                    Text(verbatim: "好友标记")
                        .foregroundStyle(
                            features.community ? ChogumiColors.inkPrimary : ChogumiColors.inkTertiary
                        )
                }
                .disabled(!features.community)

                Toggle(isOn: showDollarsBinding(snapshot: snapshot, enabled: features.community)) {
                    Text(verbatim: "显示 Dollars")
                        .foregroundStyle(
                            features.community ? ChogumiColors.inkPrimary : ChogumiColors.inkTertiary
                        )
                }
                .disabled(!features.community)
            } header: {
                Text(verbatim: "社区")
            }
            .chogumiSettingsCardSection()
        }
        .chogumiSettingsListChrome()
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(Text(verbatim: SettingsSection.ratingsAndCommunity.title))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func showPublicRatingsBinding(snapshot: AppPreferencesSnapshot) -> Binding<Bool> {
        Binding(
            get: { snapshot.showPublicRatings },
            set: { nextValue in
                guard nextValue != snapshot.showPublicRatings else { return }
                container.selectShowPublicRatings(nextValue)
            }
        )
    }

    private func showCoverScoresBinding(
        snapshot: AppPreferencesSnapshot,
        enabled: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { enabled && snapshot.showCoverScores },
            set: { nextValue in
                guard enabled, nextValue != snapshot.showCoverScores else { return }
                container.selectShowCoverScores(nextValue)
            }
        )
    }

    private func focusModeBinding(snapshot: AppPreferencesSnapshot) -> Binding<Bool> {
        Binding(
            get: { snapshot.experienceMode == .focus },
            set: { isFocus in
                let nextMode: ExperienceMode = isFocus ? .focus : .full
                guard nextMode != snapshot.experienceMode else { return }
                container.selectExperienceMode(nextMode)
            }
        )
    }

    private func showFriendMarksBinding(
        snapshot: AppPreferencesSnapshot,
        enabled: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { enabled && snapshot.showFriendMarks },
            set: { nextValue in
                guard enabled, nextValue != snapshot.showFriendMarks else { return }
                container.selectShowFriendMarks(nextValue)
            }
        )
    }

    private func showDollarsBinding(
        snapshot: AppPreferencesSnapshot,
        enabled: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { snapshot.features.dollars },
            set: { nextValue in
                guard enabled, nextValue != snapshot.showDollars else { return }
                container.selectShowDollars(nextValue)
            }
        )
    }
}
