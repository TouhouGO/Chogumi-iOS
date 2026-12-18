"""Unit tests for tools/guards/check_profile_suite.py."""

from __future__ import annotations

import unittest

from tools.guards.check_profile_suite import check_file_content, run


class CheckProfileSuiteTests(unittest.TestCase):
    def test_profile_screen_forbids_inline_tabs_wheel_and_requires_backplate_primitives(self) -> None:
        bad = """
        struct UserProfileScreen {
            var body: some View {
                ChogumiUnderlineTabStrip()
                WheelCapsulePicker()
                    .safeAreaBar(edge: .bottom) { EmptyView() }
                otherSocialActionsStrip
                    .buttonStyle(.glassProminent)
            }
            private func shortcutTile(_ kind: ProfileShortcutKind) -> some View {
                let count = model.shortcutCount(for: kind) ?? kind.count(in: user)
                let _ = count.flatMap(ChogumiPersonGridLayout.compactCountText)
                Text(verbatim: "12").font(ChogumiTypography.numericBadge)
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Profile/UserProfileScreen.swift", bad)
        self.assertTrue(any("ChogumiUnderlineTabStrip" in h for h in hits), hits)
        self.assertTrue(any("WheelCapsulePicker" in h for h in hits), hits)
        self.assertTrue(any("safeAreaBar" in h for h in hits), hits)
        self.assertTrue(any("otherSocialActionsStrip" in h for h in hits), hits)
        self.assertTrue(any("glassProminent" in h for h in hits), hits)
        self.assertTrue(any("shortcutCount" in h for h in hits), hits)
        self.assertTrue(any("compactCountText" in h for h in hits), hits)
        self.assertTrue(any("numericBadge" in h for h in hits), hits)
        self.assertTrue(any("shortcutTile(_:)` must render icon" in h for h in hits), hits)
        self.assertTrue(any("shortcutTile(_:)` must not render numeric counts" in h for h in hits), hits)
        self.assertTrue(any("ChogumiProfileAmbientBackdrop(" in h for h in hits), hits)
        self.assertTrue(any("ConcentricRectangle(" in h for h in hits), hits)
        self.assertTrue(any("GlassEffectContainer(" in h for h in hits), hits)
        self.assertTrue(any("requestRemoveFriend()" in h for h in hits), hits)
        self.assertTrue(any("requestBlockUser()" in h for h in hits), hits)
        self.assertTrue(any("makeLoginGate()" in h for h in hits), hits)
        self.assertTrue(any("ToolbarItemGroup(placement: .topBarTrailing)" in h for h in hits), hits)
        self.assertTrue(any("ToolbarSpacer(.fixed, placement: .topBarTrailing)" in h for h in hits), hits)
        self.assertTrue(any("person.badge.plus" in h for h in hits), hits)
        self.assertTrue(any("person.fill.checkmark" in h for h in hits), hits)

    def test_archives_forbid_floating_binary_switch_and_toolbar_removing_title(self) -> None:
        bad = """
        struct UserIndexesScreen {
            var body: some View {
                ChogumiBinarySlidingSwitch()
                    .toolbar(removing: .title)
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Profile/UserArchivesScreens.swift", bad)
        self.assertTrue(any("ChogumiBinarySlidingSwitch" in h for h in hits), hits)
        self.assertTrue(any("removing" in h for h in hits), hits)
        self.assertTrue(any("placement: .principal" in h for h in hits), hits)
        self.assertTrue(any(".pickerStyle(.segmented)" in h for h in hits), hits)
        self.assertTrue(any("Pager<" in h for h in hits), hits)
        self.assertTrue(any("handleSessionChange(userKey" in h for h in hits), hits)
        self.assertTrue(any(".onChange(of: container.accountSession)" in h for h in hits), hits)
        self.assertTrue(any("ChogumiPagedListPage(" in h for h in hits), hits)
        self.assertTrue(any("staleSegments" in h for h in hits), hits)
        self.assertTrue(any("friendsChanges()" in h for h in hits), hits)
        self.assertTrue(any("ProfileMonoCollectionsGrid(" in h for h in hits), hits)

    def test_archives_require_stable_zstack_hidden_shared_bg_and_animated_segmented_picker(self) -> None:
        snapping = """
        struct UserIndexesScreen: View {
            var body: some View {
                contentBody(list: list)
                    .navigationTitle("目录")
                    .toolbar {
                        ToolbarItem(placement: .principal) {
                            Picker("目录分类", selection: $model.segment) { EmptyView() }
                                .pickerStyle(.segmented)
                        }
                    }
            }
        }
        struct UserMonoCollectionsScreen: View {
            var body: some View {
                bodyContent
                    .navigationTitle("角色")
                    .toolbar {
                        ToolbarItem(placement: .principal) {
                            Picker("收藏分类", selection: $model.segment) { EmptyView() }
                                .pickerStyle(.segmented)
                        }
                    }
            }
        }
        struct UserFriendsScreen: View {
            var body: some View {
                contentBody(list: list)
                    .navigationTitle("好友")
                    .toolbar {
                        ToolbarItem(placement: .principal) {
                            Picker("好友关系", selection: $model.segment) { EmptyView() }
                                .pickerStyle(.segmented)
                        }
                    }
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Profile/UserArchivesScreens.swift", snapping)
        for screen in ("UserIndexesScreen", "UserMonoCollectionsScreen", "UserFriendsScreen"):
            self.assertTrue(any(screen in h and "ZStack" in h for h in hits), hits)
            self.assertTrue(any(screen in h and "sharedBackgroundVisibility(.hidden)" in h for h in hits), hits)
            self.assertTrue(any(screen in h and "accessibilityReduceMotion" in h for h in hits), hits)
            self.assertTrue(any(screen in h and "ChogumiMotion.indicator" in h for h in hits), hits)
            self.assertTrue(any(screen in h and "chogumiNavigationSegmentedPicker(width:" in h for h in hits), hits)

    def test_collections_timeline_and_profile_vm_require_shared_primitives_and_generations(self) -> None:
        empty = "struct Dummy {}"
        col_hits = check_file_content("Chogumi/Features/Profile/UserCollectionsScreen.swift", empty)
        self.assertTrue(any("ownPartitionMemo" in h for h in col_hits), col_hits)
        self.assertTrue(any("observeLocalChanges()" in h for h in col_hits), col_hits)
        self.assertTrue(any("loadOwnerCounts(refresh: true)" in h for h in col_hits), col_hits)
        self.assertTrue(any("observeCollectionChanges()" in h for h in col_hits), col_hits)
        self.assertTrue(any(".advance(to:" in h for h in col_hits), col_hits)
        self.assertTrue(any(".hiddenFailure(of:" in h for h in col_hits), col_hits)
        self.assertTrue(any("Pager<" in h for h in col_hits), col_hits)
        self.assertTrue(any("ChogumiCoverScoreBadge(" in h for h in col_hits), col_hits)
        self.assertTrue(any(".chogumiCardZoomPosterAnchor(" in h for h in col_hits), col_hits)
        self.assertTrue(any(".chogumiCardZoomTouchScope(" in h for h in col_hits), col_hits)
        self.assertTrue(any(".subjectCollectionContextMenu(" in h for h in col_hits), col_hits)
        self.assertTrue(any("ProfileMonoCollectionsGrid(" in h for h in col_hits), col_hits)
        self.assertTrue(any("PageStateScrollStage(" in h for h in col_hits), col_hits)
        self.assertTrue(any("PartitionStageKey(" in h for h in col_hits), col_hits)
        self.assertTrue(any("ChogumiTransitionPolicy.inPlaceFadeTransition" in h for h in col_hits), col_hits)
        self.assertTrue(any("ChogumiMotion.stageCrossfade" in h for h in col_hits), col_hits)
        self.assertTrue(any("ChogumiMotion.tapPlace" in h for h in col_hits), col_hits)
        self.assertTrue(any(".symbolEffect(.replace)" in h for h in col_hits), col_hits)

        vm_bad = """
        struct Dummy {
            func shortcutCount(for kind: ProfileShortcutKind) -> Int? { nil }
        }
        """
        vm_hits = check_file_content("Chogumi/Features/Profile/UserProfileViewModel.swift", vm_bad)
        self.assertTrue(any("editOpeningGeneration" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("editInitiatingSession" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("expectedSession:" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("handleEditSheetDismissed" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("requestRemoveFriend()" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("requestBlockUser()" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("syncAllUserCollections(" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("hasCompletedFullSync()" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("careerRecomputeTask" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("refresh: forceRefreshCovers" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("forbidden pattern" in h and "shortcutCount" in h for h in vm_hits), vm_hits)

        sheet_hits = check_file_content("Chogumi/Features/Profile/UserProfileSheetsView.swift", empty)
        self.assertTrue(any(".task(id: selectedPhotoItem)" in h for h in sheet_hits), sheet_hits)
        self.assertTrue(any("photoLoadGeneration" in h for h in sheet_hits), sheet_hits)
        self.assertTrue(any("isLoadingSelectedPhoto" in h for h in sheet_hits), sheet_hits)

        tl_hits = check_file_content("Chogumi/Features/Profile/UserTimelineScreen.swift", empty)
        self.assertTrue(any("TimelineViewModel(" in h for h in tl_hits), tl_hits)
        self.assertTrue(any("TimelineEntryBodyView(" in h for h in tl_hits), tl_hits)
        self.assertTrue(any("TimelineDetailSheetView(" in h for h in tl_hits), tl_hits)
        self.assertTrue(any("groupUserTimelineByDay(" in h for h in tl_hits), tl_hits)
        self.assertTrue(any("PageStateScrollStage(" in h for h in tl_hits), tl_hits)

    def test_destination_registry_requires_profile_and_archive_wirings(self) -> None:
        empty = "struct AppDestinationRegistry {}"
        hits = check_file_content("Chogumi/Navigation/AppDestinationRegistry.swift", empty)
        self.assertTrue(any("UserProfileScreen(" in h for h in hits), hits)
        self.assertTrue(any("UserCollectionsScreen(" in h for h in hits), hits)
        self.assertTrue(any("UserIndexesScreen(" in h for h in hits), hits)
        self.assertTrue(any("UserMonoCollectionsScreen(" in h for h in hits), hits)
        self.assertTrue(any("UserBlogsScreen(" in h for h in hits), hits)
        self.assertTrue(any(".id(archiveViewId)" in h for h in hits), hits)

    def test_report_reason_domain_enum_lives_in_chogumi_model_only(self) -> None:
        ui_bad = """
        public enum UserReportReason: Int { case other = 99 }
        public enum CareerPersonaTrait { case newcomer }
        public enum TasteLean { case same }
        public struct CareerPortrait {}
        public enum ProfileShortcutKind {
            func count(in user: UserBo?) -> Int? { nil }
        }
        public extension ProfileShortcutKind {
            func resolvedCount() -> Int? { nil }
        }
        """
        ui_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/ProfilePresentation.swift", ui_bad)
        self.assertTrue(any("UserReportReason" in h for h in ui_hits), ui_hits)
        self.assertTrue(any("CareerPersonaTrait" in h for h in ui_hits), ui_hits)
        self.assertTrue(any("TasteLean" in h for h in ui_hits), ui_hits)
        self.assertTrue(any("CareerPortrait" in h for h in ui_hits), ui_hits)
        self.assertTrue(any("resolvedCount" in h for h in ui_hits), ui_hits)
        self.assertTrue(any("count(in:)" in h for h in ui_hits), ui_hits)

        model_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiModel/UserModels.swift", "struct Empty {}")
        self.assertTrue(any("public enum UserReportReason:" in h for h in model_hits), model_hits)
        self.assertTrue(any("reason: UserReportReason" in h for h in model_hits), model_hits)

        career_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiModel/CareerStatisticsModels.swift",
            "struct Empty {}",
        )
        self.assertTrue(any("public enum CareerPersonaTrait:" in h for h in career_hits), career_hits)
        self.assertTrue(any("public struct CareerPortrait:" in h for h in career_hits), career_hits)
        self.assertTrue(any("public static func classifyPersona(" in h for h in career_hits), career_hits)

    def test_collections_screen_rejects_unkeyed_or_unanimated_domain_content(self) -> None:
        unwired = """
        struct UserCollectionsScreen: View {
            var body: some View {
                VStack(spacing: 0) {
                    inlineControlRow
                    domainContent
                }
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Profile/UserCollectionsScreen.swift", unwired)
        self.assertTrue(any("struct PartitionStageKey: Hashable" in h for h in hits), hits)
        self.assertTrue(any("accessibilityReduceMotion" in h for h in hits), hits)
        self.assertTrue(any("wrap `domainContent` inside a `ZStack`" in h for h in hits), hits)
        self.assertTrue(any("stageCrossfade" in h for h in hits), hits)

        missing_id_and_transition = """
        private struct PartitionStageKey: Hashable {
            let domain: Int
        }
        struct UserCollectionsScreen: View {
            @Environment(\\.accessibilityReduceMotion) private var reduceMotion
            var body: some View {
                ZStack {
                    domainContent
                }
            }
        }
        """
        hits2 = check_file_content(
            "Chogumi/Features/Profile/UserCollectionsScreen.swift",
            missing_id_and_transition,
        )
        self.assertTrue(any(".id(stageKey)" in h for h in hits2), hits2)
        self.assertTrue(any("inPlaceFadeTransition" in h for h in hits2), hits2)
        self.assertTrue(any("stageCrossfade" in h for h in hits2), hits2)

    def test_archives_zstack_without_segment_id_or_crossfade_is_rejected(self) -> None:
        missing_crossfade = """
        struct UserIndexesScreen: View {
            @Environment(\\.accessibilityReduceMotion) private var reduceMotion
            var body: some View {
                ZStack {
                    contentBody(list: list)
                }
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Picker("目录分类", selection: $model.segment.animation(ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion))) { EmptyView() }
                            .pickerStyle(.segmented)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
        }
        struct UserMonoCollectionsScreen: View {
            @Environment(\\.accessibilityReduceMotion) private var reduceMotion
            var body: some View {
                ZStack {
                    bodyContent
                }
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Picker("收藏分类", selection: $model.segment.animation(ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion))) { EmptyView() }
                            .pickerStyle(.segmented)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
        }
        struct UserFriendsScreen: View {
            @Environment(\\.accessibilityReduceMotion) private var reduceMotion
            var body: some View {
                ZStack {
                    contentBody(list: list)
                }
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Picker("好友关系", selection: $model.segment.animation(ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion))) { EmptyView() }
                            .pickerStyle(.segmented)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Profile/UserArchivesScreens.swift", missing_crossfade)
        for screen in ("UserIndexesScreen", "UserMonoCollectionsScreen", "UserFriendsScreen"):
            key = "model.selectedDomain" if screen == "UserMonoCollectionsScreen" else "model.segment"
            self.assertTrue(any(screen in h and f".id({key})" in h for h in hits), hits)
            self.assertTrue(any(screen in h and "inPlaceFadeTransition" in h for h in hits), hits)
            self.assertTrue(any(screen in h and "stageCrossfade" in h for h in hits), hits)

    def test_parallel_mono_archives_cannot_restore_a_private_model(self) -> None:
        hits = check_file_content("Chogumi/Features/Profile/UserArchivesScreens.swift", "class UserMonoCollectionsViewModel {}")
        self.assertTrue(any("forbidden pattern" in h and "UserMonoCollectionsViewModel" in h for h in hits))
        for rel in ("UserArchivesScreens.swift", "UserCollectionsScreen.swift"):
            with self.subTest(file=rel):
                hits = check_file_content(f"Chogumi/Features/Profile/{rel}", "struct Empty {}")
                self.assertTrue(any("ProfileMonoCollectionsGrid(" in h for h in hits))

    def test_collections_screen_forbids_outer_zoom_source_and_tactile_button_style(self) -> None:
        bad = """
        struct UserCollectionsScreen: View {
            var body: some View {
                Button(action: openSubject) {
                    VStack {
                        SubjectPoster(rawURL: nil)
                        Text(verbatim: "日常")
                    }
                }
                .buttonStyle(ChogumiTactileKeyButtonStyle())
                .chogumiCardZoomSource(target: .subject(id: 1), surface: "userCollections.own.anime", cornerRadius: ChogumiRadius.md)
                .subjectCollectionContextMenu(subjectId: 1)
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Profile/UserCollectionsScreen.swift", bad)
        self.assertTrue(any("forbidden pattern" in h and "chogumiCardZoomSource" in h for h in hits), hits)
        self.assertTrue(any("forbidden pattern" in h and "ChogumiTactileKeyButtonStyle" in h for h in hits), hits)
        self.assertTrue(any(".chogumiCardZoomPosterAnchor(" in h for h in hits), hits)
        self.assertTrue(any(".chogumiCardZoomTouchScope(" in h for h in hits), hits)

    def test_collections_option3_guards_require_list_mode_preview_and_pure_grid(self) -> None:
        bad_grid = """
        struct UserCollectionsScreen: View {
            func subjectPosterCell() -> some View {
                Image(systemName: "text.quote")
                Text(verbatim: "查看短评")
            }
        }
        """
        col_hits = check_file_content("Chogumi/Features/Profile/UserCollectionsScreen.swift", bad_grid)
        self.assertTrue(any("UserCollectionsViewMode" in h for h in col_hits), col_hits)
        self.assertTrue(any("UserCollectionListRowPresentation" in h for h in col_hits), col_hits)
        self.assertTrue(any("UserCollectionCommentMeasurement(" in h for h in col_hits), col_hits)
        self.assertTrue(any("commentExpansion.reconcile(with: items)" in h for h in col_hits), col_hits)
        self.assertTrue(any("commentExpansion.reconcile(with: otherCollections.items)" in h for h in col_hits), col_hits)
        self.assertTrue(any("showsCommentFoldToggle(" in h for h in col_hits), col_hits)
        self.assertTrue(any(".onGeometryChange(" in h for h in col_hits), col_hits)
        self.assertTrue(any("collectionListPosterSize" in h for h in col_hits), col_hits)
        self.assertTrue(any("ToolbarItemGroup(placement: .topBarTrailing)" in h for h in col_hits), col_hits)
        self.assertTrue(any("列表显示短评" in h for h in col_hits), col_hits)
        self.assertTrue(any("container.selectShowListComments(" in h for h in col_hits), col_hits)
        self.assertTrue(any("commentPreview:" in h for h in col_hits), col_hits)
        self.assertTrue(any("subjectPosterCell` grid must remain 100% pure" in h for h in col_hits), col_hits)
        self.assertTrue(any("查看短评" in h for h in col_hits), col_hits)

        pres_bad = """
        enum ProfileLayoutMetrics {
            static let collectionListCommentUnitsPerLine: Double = 24.0
        }
        struct UserCollectionListRowPresentation {
            static func needsCommentFold(_ comment: String) -> Bool { false }
        }
        """
        pres_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/ProfilePresentation.swift",
            pres_bad,
        )
        self.assertTrue(any("needsCommentFold" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("collectionListCommentUnitsPerLine" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("CollapsibleTextBlock.isTruncatable(" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("showsCommentFoldToggle(" in h for h in pres_hits), pres_hits)

        poster_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/SubjectPoster.swift", "struct Empty {}")
        self.assertTrue(any("UserCollectionListRowPresentation.project(" in h for h in poster_hits), poster_hits)
        self.assertTrue(any("SubjectCollectionCommentPreview:" in h for h in poster_hits), poster_hits)
        self.assertTrue(any("SubjectCollectionCommentPreviewCard: View" in h for h in poster_hits), poster_hits)
        self.assertTrue(any("ChogumiColors.elevated" in h for h in poster_hits), poster_hits)

        sheet_hits = check_file_content(
            "Chogumi/Features/Shared/CollectionEditSheet.swift",
            'Button("查看短评") {}',
        )
        self.assertTrue(any("commentPreview:" in h for h in sheet_hits), sheet_hits)
        self.assertTrue(any("查看短评" in h for h in sheet_hits), sheet_hits)

    def test_real_profile_suite_passes_zero_violations(self) -> None:
        self.assertEqual(run(), [])


if __name__ == "__main__":
    unittest.main()
