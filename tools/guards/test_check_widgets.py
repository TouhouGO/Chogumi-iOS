"""Unit tests for tools.guards.check_widgets."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from tools.guards import check_widgets


class CheckWidgetsTests(unittest.TestCase):
    def test_rejects_forbidden_imports_fixed_font_task_sleep_and_unaccented_uiimage(self) -> None:
        bad_swift = """
        import ChogumiData
        import ChogumiNetwork
        import SwiftUI

        struct BadWidgetView: View {
            let img: UIImage
            var body: some View {
                VStack {
                    Text("Hi").font(.system(size: 16))
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                }
                .task {
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            let url = "https://bgm.tv/subject/1"
        }
        """
        violations = check_widgets.check_widget_source_file("ChogumiWidgets/Bad.swift", bad_swift)
        joined = "\n".join(violations)
        self.assertIn("import ChogumiData", joined)
        self.assertIn("import ChogumiNetwork", joined)
        self.assertIn(".system(size:)", joined)
        self.assertIn("Task.sleep", joined)
        self.assertIn("widgetAccentedRenderingMode", joined)
        self.assertIn("Bangumi host literal", joined)

    def test_accepts_compliant_widget_source_and_ignores_debug_only_blocks(self) -> None:
        good_swift = """
        import ChogumiModel
        import ChogumiUI
        import SwiftUI
        import WidgetKit

        struct GoodWidgetView: View {
            let img: UIImage
            var body: some View {
                Image(uiImage: img)
                    .resizable()
                    .widgetAccentedRenderingMode(.desaturated)
                    .scaledToFill()
                    .containerBackground(for: .widget) {
                        Color(.systemBackground)
                    }
            }
        }
        """
        violations = check_widgets.check_widget_source_file("ChogumiWidgets/Good.swift", good_swift)
        self.assertEqual(violations, [])

    def test_enforces_identifier_ssot_only_in_widget_shared(self) -> None:
        offending = """
        let g = "group.io.github.touhougo.chogumi"
        let k = "io.github.touhougo.chogumi.widget.towatch"
        """
        self.assertEqual(
            check_widgets.check_identifier_ssot(check_widgets.WIDGET_SHARED_REL, offending),
            [],
        )
        violations = check_widgets.check_identifier_ssot("ChogumiWidgets/Foo.swift", offending)
        self.assertEqual(len(violations), 2)

    def test_checks_container_background_on_widget_entry_view(self) -> None:
        widget_file = """
        import SwiftUI
        import WidgetKit

        struct SampleWidget: Widget {
            var body: some WidgetConfiguration {
                StaticConfiguration(kind: "k", provider: P()) { entry in
                    SampleEntryView(entry: entry)
                }
            }
        }
        """
        entry_without_bg = """
        import SwiftUI
        struct SampleEntryView: View {
            var body: some View { Text("Hello") }
        }
        """
        entry_with_bg = """
        import SwiftUI
        struct SampleEntryView: View {
            var body: some View {
                Text("Hello")
                    .containerBackground(for: .widget) { Color(.systemBackground) }
            }
        }
        """
        self.assertEqual(
            len(
                check_widgets.check_widget_container_backgrounds(
                    {"ChogumiWidgets/W.swift": widget_file, "ChogumiWidgets/V.swift": entry_without_bg}
                )
            ),
            1,
        )
        self.assertEqual(
            check_widgets.check_widget_container_backgrounds(
                {"ChogumiWidgets/W.swift": widget_file, "ChogumiWidgets/V.swift": entry_with_bg}
            ),
            [],
        )

    def test_checks_sorted_keys_intent_contract_and_pbxproj_membership(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "Packages/ChogumiKit/Sources/ChogumiModel").mkdir(parents=True)
            (root / "Packages/ChogumiKit/Sources/ChogumiUI").mkdir(parents=True)
            (root / "Chogumi/Widgets/Shared").mkdir(parents=True)
            (root / "Chogumi.xcodeproj").mkdir(parents=True)

            (root / check_widgets.SNAPSHOT_MODELS_REL).write_text(
                "struct WidgetSnapshotCodec { func enc() { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys] } }\n",
                encoding="utf-8",
            )
            (root / check_widgets.SNAPSHOT_BUILDER_REL).write_text("enum WidgetSnapshotBuilder {}\n", encoding="utf-8")
            (root / check_widgets.AIRING_TIMELINE_REL).write_text("enum WidgetAiringTimelinePlanner {}\n", encoding="utf-8")
            (root / check_widgets.WIDGET_PRESENTATION_REL).write_text("enum WidgetCopy {}\n", encoding="utf-8")
            (root / check_widgets.AIRING_PRESENTATION_REL).write_text("enum WidgetAiringPresentation {}\n", encoding="utf-8")
            (root / check_widgets.CONTINUE_PRESENTATION_REL).write_text("enum WidgetContinueResolver {}\n", encoding="utf-8")
            (root / check_widgets.SHARED_INTENT_REL).write_text(
                """
                @available(iOS 27.0, *)
                struct MarkEpisodeWatchedIntent: AppIntent {
                    static var supportedModes: IntentModes { .background }
                    static var allowedExecutionTargets: IntentExecutionTargets { .main }
                }
                struct MarkEpisodeWatchedLegacyIntent: AppIntent, LiveActivityIntent {
                    static var supportedModes: IntentModes { .background }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.PBXPROJ_REL).write_text(
                """
                \t\tAAA /* ChogumiWidgetsExtension */ = {
                \t\t\tisa = PBXNativeTarget;
                \t\t\tpackageProductDependencies = (
                \t\t\t\tBBB /* ChogumiModel */,
                \t\t\t\tCCC /* ChogumiUI */,
                \t\t\t);
                \t\t};
                \t\tDDD = {
                \t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;
                \t\t\tmembershipExceptions = (
                \t\t\t\tWidgets/Shared/ContinueWatchingIntents.swift,
                \t\t\t\tWidgets/Shared/MarkEpisodeWatchedIntent.swift,
                \t\t\t);
                \t\t\ttarget = AAA /* ChogumiWidgetsExtension */;
                \t\t};
                """,
                encoding="utf-8",
            )

            self.assertEqual(check_widgets.check_snapshot_codec_and_models(root), [])
            self.assertEqual(check_widgets.check_shared_intent_and_pbxproj(root), [])

            # Re-attaching LiveActivityIntent onto iOS 27+ MarkEpisodeWatchedIntent must fail.
            bad_intent = (root / check_widgets.SHARED_INTENT_REL).read_text(encoding="utf-8").replace(
                "struct MarkEpisodeWatchedIntent: AppIntent {",
                "struct MarkEpisodeWatchedIntent: AppIntent, LiveActivityIntent {",
            )
            (root / check_widgets.SHARED_INTENT_REL).write_text(bad_intent, encoding="utf-8")
            intent_violations = check_widgets.check_shared_intent_and_pbxproj(root)
            self.assertTrue(any("LiveActivityIntent" in v and "SessionKit" in v for v in intent_violations))

            # Restore valid intent before testing pbxproj linkage failure.
            (root / check_widgets.SHARED_INTENT_REL).write_text(
                bad_intent.replace(
                    "struct MarkEpisodeWatchedIntent: AppIntent, LiveActivityIntent {",
                    "struct MarkEpisodeWatchedIntent: AppIntent {",
                ),
                encoding="utf-8",
            )

            # Injecting ChogumiData linkage into ChogumiWidgetsExtension must fail.
            bad_pbx = (root / check_widgets.PBXPROJ_REL).read_text(encoding="utf-8").replace(
                "ChogumiUI", "ChogumiData"
            )
            (root / check_widgets.PBXPROJ_REL).write_text(bad_pbx, encoding="utf-8")
            pbx_violations = check_widgets.check_shared_intent_and_pbxproj(root)
            self.assertTrue(any("ChogumiData" in v for v in pbx_violations))

    def test_checks_independent_widget_background_refresh_registration(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "Chogumi/App").mkdir(parents=True)
            (root / check_widgets.INFO_PLIST_REL).write_text("<plist></plist>", encoding="utf-8")
            (root / check_widgets.APP_ENTRY_REL).write_text("struct ChogumiApp {}\n", encoding="utf-8")
            (root / check_widgets.COORDINATOR_REL).write_text("final class WidgetSnapshotCoordinator {}\n", encoding="utf-8")

            violations = check_widgets.check_independent_background_refresh(root)
            self.assertEqual(len(violations), 3)

            (root / check_widgets.INFO_PLIST_REL).write_text(
                f"<string>{check_widgets.WIDGET_REFRESH_TASK_ID}</string>", encoding="utf-8"
            )
            (root / check_widgets.APP_ENTRY_REL).write_text(
                "WindowGroup {}.backgroundTask(.appRefresh(WidgetShared.backgroundRefreshTaskId)) {}\n",
                encoding="utf-8",
            )
            (root / check_widgets.COORDINATOR_REL).write_text(
                "let req = BGAppRefreshTaskRequest(identifier: WidgetShared.backgroundRefreshTaskId)\n",
                encoding="utf-8",
            )
            self.assertEqual(check_widgets.check_independent_background_refresh(root), [])

            (root / check_widgets.COORDINATOR_REL).write_text(
                "let req = BGAppRefreshTaskRequest(identifier: WidgetShared.backgroundRefreshTaskId)\n"
                "let _ = epTapCoordinator.observePending()\n",
                encoding="utf-8",
            )
            self.assertTrue(
                any("episodeId" in v for v in check_widgets.check_independent_background_refresh(root))
            )

    def test_rejects_text_timer_style_in_widget_views(self) -> None:
        bad_timer = """
        import SwiftUI
        struct BadTimerView: View {
            let target: Date
            var body: some View {
                VStack {
                    Text(target, style: .timer)
                    Text(
                        target,
                        style: .timer
                    )
                }
            }
        }
        """
        violations = check_widgets.check_widget_source_file("ChogumiWidgets/AiringWidgetViews.swift", bad_timer)
        self.assertEqual(len(violations), 2)
        self.assertTrue(all("style: .timer" in v for v in violations))

        good_timer = """
        import SwiftUI
        struct GoodTimerView: View {
            let range: ClosedRange<Date>
            var body: some View {
                Text(timerInterval: range, countsDown: true)
            }
        }
        """
        self.assertEqual(
            check_widgets.check_widget_source_file("ChogumiWidgets/AiringWidgetViews.swift", good_timer),
            [],
        )

    def test_rejects_hierarchical_foreground_style_inside_widget_link(self) -> None:
        bad_link = """
        import SwiftUI
        struct BadLinkRow: View {
            let url: URL
            var body: some View {
                Link(destination: url) {
                    VStack {
                        Text("Title").foregroundStyle(.primary)
                        Text("Sub").foregroundStyle(.secondary)
                    }
                }
            }
        }
        """
        violations = check_widgets.check_widget_source_file("ChogumiWidgets/AiringWidgetViews.swift", bad_link)
        self.assertEqual(len(violations), 2)
        self.assertTrue(all("Color(.label)" in v for v in violations))

        good_link = """
        import SwiftUI
        struct GoodLinkRow: View {
            let url: URL
            var body: some View {
                Link(destination: url) {
                    VStack {
                        Text("Title").foregroundStyle(Color(.label))
                        Text("Sub").foregroundStyle(Color(.secondaryLabel))
                    }
                }
            }
        }
        """
        self.assertEqual(
            check_widgets.check_widget_source_file("ChogumiWidgets/AiringWidgetViews.swift", good_link),
            [],
        )

    def test_checks_airing_widget_bundle_kind_and_six_families(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "ChogumiWidgets").mkdir(parents=True)
            (root / check_widgets.WIDGET_BUNDLE_REL).write_text(
                "struct ChogumiWidgetsBundle: WidgetBundle { var body: some Widget { ToWatchWidget() } }\n",
                encoding="utf-8",
            )
            (root / check_widgets.AIRING_WIDGET_REL).write_text(
                """
                struct AiringWidget: Widget {
                    var body: some WidgetConfiguration {
                        StaticConfiguration(kind: "wrong", provider: P()) { _ in EmptyView() }
                            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
                    }
                }
                """,
                encoding="utf-8",
            )
            violations = check_widgets.check_airing_widget_contract(root)
            joined = "\n".join(violations)
            self.assertIn("AiringWidget()", joined)
            self.assertIn("WidgetShared.airingKind", joined)
            self.assertIn(".accessoryInline", joined)

            (root / check_widgets.WIDGET_BUNDLE_REL).write_text(
                "struct ChogumiWidgetsBundle: WidgetBundle { var body: some Widget { ToWatchWidget(); AiringWidget() } }\n",
                encoding="utf-8",
            )
            (root / check_widgets.AIRING_WIDGET_REL).write_text(
                """
                struct AiringWidget: Widget {
                    let kind = WidgetShared.airingKind
                    var body: some WidgetConfiguration {
                        StaticConfiguration(kind: kind, provider: P()) { _ in EmptyView() }
                            .supportedFamilies([
                                .systemSmall,
                                .systemMedium,
                                .systemLarge,
                                .accessoryCircular,
                                .accessoryRectangular,
                                .accessoryInline,
                            ])
                    }
                }
                """,
                encoding="utf-8",
            )
            self.assertEqual(check_widgets.check_airing_widget_contract(root), [])

    def test_checks_airing_pure_clock_timer_interval_and_bangumi_hosts(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "Packages/ChogumiKit/Sources/ChogumiModel").mkdir(parents=True)
            (root / "Packages/ChogumiKit/Sources/ChogumiUI").mkdir(parents=True)
            (root / "ChogumiWidgets").mkdir(parents=True)

            (root / check_widgets.SNAPSHOT_MODELS_REL).write_text(
                "struct WidgetSnapshotCodec { func enc() { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys] } }\n",
                encoding="utf-8",
            )
            (root / check_widgets.SNAPSHOT_BUILDER_REL).write_text("enum WidgetSnapshotBuilder {}\n", encoding="utf-8")
            (root / check_widgets.WIDGET_PRESENTATION_REL).write_text("enum WidgetCopy {}\n", encoding="utf-8")
            (root / check_widgets.CONTINUE_PRESENTATION_REL).write_text(
                'enum WidgetContinueResolver { static let bad = "https://bangumi.tv/subject/1" }\n',
                encoding="utf-8",
            )
            (root / check_widgets.AIRING_TIMELINE_REL).write_text(
                """
                enum WidgetAiringTimelinePlanner {
                    static let badURL = "https://bgm.tv/calendar"
                    static func bad() -> Date { Date() }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.AIRING_PRESENTATION_REL).write_text(
                """
                enum WidgetAiringPresentation {
                    static let badHost = "https://chii.in/calendar"
                    static func badNow() -> Date { .now }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.AIRING_VIEWS_REL).write_text(
                """
                struct AiringView: View {
                    var body: some View { Text("no countdown") }
                }
                """,
                encoding="utf-8",
            )

            model_violations = check_widgets.check_snapshot_codec_and_models(root)
            self.assertTrue(any(check_widgets.AIRING_TIMELINE_REL in v for v in model_violations))
            self.assertTrue(any(check_widgets.AIRING_PRESENTATION_REL in v for v in model_violations))
            self.assertTrue(any(check_widgets.CONTINUE_PRESENTATION_REL in v for v in model_violations))

            clock_violations = check_widgets.check_airing_pure_clock_and_timer(root)
            joined = "\n".join(clock_violations)
            self.assertIn(check_widgets.AIRING_TIMELINE_REL, joined)
            self.assertIn(check_widgets.AIRING_PRESENTATION_REL, joined)
            self.assertIn("timerInterval", joined)

            # Compliant versions (including Date(timeIntervalSince1970:) and comment mentioning Date() / .now).
            (root / check_widgets.AIRING_TIMELINE_REL).write_text(
                "// Never call Date() or .now here.\nenum WidgetAiringTimelinePlanner { static func d(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000.0) } }\n",
                encoding="utf-8",
            )
            (root / check_widgets.AIRING_PRESENTATION_REL).write_text(
                "enum WidgetAiringPresentation { static func range(_ a: Int64, _ b: Int64) -> ClosedRange<Date> { Date(timeIntervalSince1970: Double(a))...Date(timeIntervalSince1970: Double(b)) } }\n",
                encoding="utf-8",
            )
            (root / check_widgets.CONTINUE_PRESENTATION_REL).write_text(
                "enum WidgetContinueResolver {}\n",
                encoding="utf-8",
            )
            (root / check_widgets.AIRING_VIEWS_REL).write_text(
                "struct AiringView: View { let r: ClosedRange<Date>; var body: some View { Text(timerInterval: r, countsDown: true) } }\n",
                encoding="utf-8",
            )
            self.assertEqual(check_widgets.check_snapshot_codec_and_models(root), [])
            self.assertEqual(check_widgets.check_airing_pure_clock_and_timer(root), [])

    def test_checks_continue_widget_contract_intents_and_optimistic_reload(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "ChogumiWidgets").mkdir(parents=True)
            (root / "Chogumi/App").mkdir(parents=True)
            (root / "Chogumi/Widgets/Shared").mkdir(parents=True)
            (root / "Packages/ChogumiKit/Sources/ChogumiData").mkdir(parents=True)

            (root / check_widgets.WIDGET_BUNDLE_REL).write_text(
                "struct ChogumiWidgetsBundle: WidgetBundle { var body: some Widget { ToWatchWidget(); AiringWidget() } }\n",
                encoding="utf-8",
            )
            (root / check_widgets.CONTINUE_WIDGET_REL).write_text(
                """
                struct ContinueWatchingWidget: Widget {
                    var body: some WidgetConfiguration {
                        StaticConfiguration(kind: "wrong", provider: P()) { _ in EmptyView() }
                            .supportedFamilies([.systemSmall, .systemMedium])
                    }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.CONTINUE_INTENTS_REL).write_text(
                "import ChogumiData\nstruct SubjectEntityQuery: EntityQuery {}\n",
                encoding="utf-8",
            )
            (root / check_widgets.COORDINATOR_REL).write_text(
                """
                final class WidgetSnapshotCoordinator {
                    func handleMarkWatchedIntent() async {
                        _ = await WatchedActionRunner.runWithTimeout()
                    }
                    private func performSingleRebuildPass() async {
                        _ = WidgetSnapshotBuilder.build(input: a, formatters: f)
                        _ = WidgetSnapshotBuilder.build(input: b, formatters: f)
                    }
                    private func exportCoverThumbnails() async {
                        _ = await fetchImageWithTimeout(url: u)
                    }
                    private func exportPosterCovers() async {
                        _ = await fetchImageWithTimeout(url: u)
                    }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.EXECUTOR_REL).write_text(
                "final class WidgetMarkWatchedExecutor {}\n",
                encoding="utf-8",
            )

            w13 = "\n".join(check_widgets.check_continue_widget_contract(root))
            self.assertIn("ContinueWatchingWidget()", w13)
            self.assertIn("WidgetShared.continueKind", w13)
            self.assertIn("AppIntentConfiguration", w13)
            self.assertIn(".contentMarginsDisabled()", w13)
            self.assertIn("[.systemSmall]", w13)

            w14_15 = "\n".join(check_widgets.check_continue_intents_and_optimistic_reload(root))
            self.assertIn("import ChogumiData", w14_15)
            self.assertIn("WidgetSnapshotCodec.read", w14_15)
            self.assertIn("WidgetContinueResolver.resolveEntities", w14_15)
            self.assertIn("WidgetContinueResolver.selectableCandidates", w14_15)
            self.assertIn("WatchedActionRunner.runWithTimeout", w14_15)
            self.assertIn("beginBackgroundTask", w14_15)
            self.assertIn("applyingCoverFiles", w14_15)
            self.assertIn("twice in one pass", w14_15)
            self.assertIn("advanceResolvedOptimistically", w14_15)
            self.assertIn("WidgetContinueResolver.posterExportSubjectIds", w14_15)
            self.assertIn("ContinueWatchingConfigurationIntent.self", w14_15)
            self.assertIn("exportCoverThumbnails", w14_15)
            self.assertIn("exportPosterCovers", w14_15)

            # Compliant versions must pass cleanly.
            (root / check_widgets.WIDGET_BUNDLE_REL).write_text(
                "struct ChogumiWidgetsBundle: WidgetBundle { var body: some Widget { ToWatchWidget(); AiringWidget(); ContinueWatchingWidget() } }\n",
                encoding="utf-8",
            )
            (root / check_widgets.CONTINUE_WIDGET_REL).write_text(
                """
                struct ContinueWatchingWidget: Widget {
                    let kind = WidgetShared.continueKind
                    var body: some WidgetConfiguration {
                        AppIntentConfiguration(kind: kind, intent: I.self, provider: P()) { _ in EmptyView() }
                            .supportedFamilies([.systemSmall])
                            .contentMarginsDisabled()
                    }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.CONTINUE_INTENTS_REL).write_text(
                """
                import ChogumiModel
                import ChogumiUI
                struct SubjectEntityQuery: EntityQuery {
                    func entities(for ids: [Int]) async throws -> [SubjectEntity] {
                        let r = WidgetSnapshotCodec.read(from: nil)
                        return WidgetContinueResolver.resolveEntities(for: ids, loadResult: r, atMillis: 0).map(SubjectEntity.init)
                    }
                    func suggestedEntities() async throws -> [SubjectEntity] {
                        return WidgetContinueResolver.selectableCandidates(from: snap).map { _ in fatalError() }
                    }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.COORDINATOR_REL).write_text(
                """
                final class WidgetSnapshotCoordinator {
                    func handleMarkWatchedIntent() async {
                        await makeOrGetMarkWatchedExecutor().execute()
                    }
                    private static func beginSystemBackgroundTask() {
                        let id = UIApplication.shared.beginBackgroundTask(withName: "t") {}
                        UIApplication.shared.endBackgroundTask(id)
                    }
                    private func performSingleRebuildPass() async {
                        let draft = await buildDraftSnapshot()
                        _ = draft.applyingCoverFiles(thumbnails: [:], posters: [:])
                    }
                    private func fetchPinned() {
                        _ = info.widgetConfigurationIntent(of: ContinueWatchingConfigurationIntent.self)
                        _ = WidgetContinueResolver.posterExportSubjectIds(pinnedSubjectIds: [], toWatchFrames: [], continueCandidates: [], toWatchLimit: 10, candidateLimit: 24)
                    }
                    private func exportCoverThumbnails() async {
                        _ = await imageCacheRepository.firstCachedData(in: [])
                    }
                    private func exportPosterCovers() async {
                        _ = await imageCacheRepository.firstCachedData(in: [])
                    }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.EXECUTOR_REL).write_text(
                """
                final class WidgetMarkWatchedExecutor {
                    func execute() async {
                        _ = beginBackgroundTask("t") {}
                        _ = try? await epTapCoordinator.advanceResolvedOptimistically(origin: .widget, expectedSession: s) { nil }
                    }
                }
                """,
                encoding="utf-8",
            )
            self.assertEqual(check_widgets.check_continue_widget_contract(root), [])
            self.assertEqual(check_widgets.check_continue_intents_and_optimistic_reload(root), [])

    def test_checks_interactive_check_control_contract_and_immediate_commit_policy(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "ChogumiWidgets").mkdir(parents=True)
            (root / "Chogumi/App").mkdir(parents=True)
            (root / "Packages/ChogumiKit/Sources/ChogumiData").mkdir(parents=True)

            # Regressed Toggle(isOn:intent:) + custom ToggleStyle + inner .frame hit target (triggers WidgetRenderer_Default pixel freeze and top-aligned hit rect).
            (root / check_widgets.TO_WATCH_VIEWS_REL).write_text(
                """
                struct ToWatchCheckControl: View {
                    var body: some View {
                        if let failure {
                            Button(intent: MarkEpisodeWatchedIntent(subjectId: 1, episodeId: 2, userId: 3)) {
                                Text("Retry").frame(width: hitWidth, height: hitHeight, alignment: .leading)
                            }
                        } else {
                            Toggle(isOn: isPending, intent: MarkEpisodeWatchedIntent(subjectId: 1, episodeId: 2, userId: 3)) {
                                Circle()
                            }
                            .toggleStyle(ToWatchCheckToggleStyle())
                        }
                    }
                }
                struct ToWatchCheckToggleStyle: ToggleStyle {
                    func makeBody(configuration: Configuration) -> some View { EmptyView() }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.CONTINUE_VIEWS_REL).write_text(
                """
                struct ContinueWatchingCheckControl: View {
                    var body: some View {
                        switch state {
                        case .idle:
                            Toggle(isOn: isPending, intent: MarkEpisodeWatchedIntent(subjectId: 1, episodeId: 2, userId: 3)) {
                                Circle()
                            }
                            .toggleStyle(ContinueWatchingCheckToggleStyle())
                        case .failed:
                            Link(destination: loginURL) {
                                Text("Auth").frame(width: hitSide, height: hitSide)
                            }
                        }
                    }
                }
                struct ContinueWatchingCheckToggleStyle: ToggleStyle {
                    func makeBody(configuration: Configuration) -> some View { EmptyView() }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.EP_TAP_COORDINATOR_REL).write_text(
                """
                public enum ProgressOrigin { case home, progress, details, widget, notification }
                final class EpTapCoordinator {
                    func performHandleTapUnlocked() {
                        let commitAt = clock() + CommitClock.epCommitDelayNanos
                        _ = commitAt
                    }
                    private func send(window: W) async {
                        _ = progressOrchestrator.markWatchedUpTo()
                    }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.NOTIFICATION_COORDINATOR_REL).write_text(
                """
                final class SystemNotificationCoordinator {
                    func reconcileAiringReminders() async {}
                }
                """,
                encoding="utf-8",
            )

            w16 = "\n".join(check_widgets.check_interactive_check_control_contract(root))
            self.assertIn("ToWatchCheckControl", w16)
            self.assertIn("ContinueWatchingCheckControl", w16)
            self.assertIn("forbidden custom `ToggleStyle`", w16)
            self.assertIn("forbidden `Toggle(isOn:intent:)`", w16)
            self.assertIn("MarkEpisodeWatchedLegacyIntent", w16)
            self.assertIn(".buttonStyle(.plain)", w16)
            self.assertIn(".allowsHitTesting(!isPending)", w16)
            self.assertIn(".invalidatableContent()", w16)
            self.assertIn("WidgetLayoutMetrics.checkVerticalPadding(", w16)
            self.assertIn("WidgetContinueLayoutMetrics.checkHitInset", w16)
            self.assertIn("must not place `.frame(width: hitWidth/hitSide, ...)`", w16)

            w17 = "\n".join(check_widgets.check_immediate_widget_commit_policy(root))
            self.assertIn("commitsImmediately", w17)
            self.assertIn("performHandleTapUnlocked", w17)
            self.assertIn("advanceResolvedOptimistically", w17)
            self.assertIn("markForwardEpisodesWatched", w17)
            self.assertIn("airingWatchChangeAffectsFollowed", w17)
            self.assertIn("diffAiringScheduledNotifications", w17)

            # Compliant Button(intent:) + .buttonStyle(.plain) + .allowsHitTesting(!isPending) + .invalidatableContent() + symmetric padded hit target + iOS 26 fallback + zero-GET immediate commit + notification diffing.
            (root / check_widgets.TO_WATCH_VIEWS_REL).write_text(
                """
                struct ToWatchCheckControl: View {
                    var body: some View {
                        Group {
                            if let failure, !isPending {
                                retryButton.buttonStyle(.plain)
                            } else {
                                checkButton
                                    .buttonStyle(.plain)
                                    .allowsHitTesting(!isPending)
                            }
                        }
                        .frame(width: hitWidth, height: hitHeight, alignment: .leading)
                    }
                    private var checkButton: some View {
                        if #available(iOS 27.0, *) {
                            Button(intent: MarkEpisodeWatchedIntent(subjectId: 1, episodeId: 2, userId: 3)) {
                                paddedHitTarget { Circle().invalidatableContent() }
                            }
                        } else {
                            Button(intent: MarkEpisodeWatchedLegacyIntent(subjectId: 1, episodeId: 2, userId: 3)) {
                                paddedHitTarget { Circle().invalidatableContent() }
                            }
                        }
                    }
                    private func paddedHitTarget<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
                        content()
                            .padding(.vertical, WidgetLayoutMetrics.checkVerticalPadding(compact: compact))
                            .padding(.trailing, WidgetLayoutMetrics.checkTrailingPadding)
                            .contentShape(Rectangle())
                    }
                    private var retryButton: some View {
                        if #available(iOS 27.0, *) {
                            Button(intent: MarkEpisodeWatchedIntent(subjectId: 1, episodeId: 2, userId: 3)) {
                                paddedHitTarget { Text("Retry") }
                            }
                        } else {
                            Button(intent: MarkEpisodeWatchedLegacyIntent(subjectId: 1, episodeId: 2, userId: 3)) {
                                paddedHitTarget { Text("Retry") }
                            }
                        }
                    }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.CONTINUE_VIEWS_REL).write_text(
                """
                struct ContinueWatchingCheckControl: View {
                    var body: some View {
                        Group {
                            switch state {
                            case .idle, .pending:
                                checkButton(episodeId: 2, isPending: isPending)
                                    .buttonStyle(.plain)
                                    .allowsHitTesting(!isPending)
                            case .failed:
                                retryButton(episodeId: 2)
                                    .buttonStyle(.plain)
                            case .completed:
                                EmptyView()
                            }
                        }
                        .frame(width: hitSide, height: hitSide)
                    }
                    private func checkButton(episodeId: Int, isPending: Bool) -> some View {
                        if #available(iOS 27.0, *) {
                            Button(intent: MarkEpisodeWatchedIntent(subjectId: 1, episodeId: episodeId, userId: 3)) {
                                paddedHitTarget { Circle().invalidatableContent() }
                            }
                        } else {
                            Button(intent: MarkEpisodeWatchedLegacyIntent(subjectId: 1, episodeId: episodeId, userId: 3)) {
                                paddedHitTarget { Circle().invalidatableContent() }
                            }
                        }
                    }
                    private func paddedHitTarget<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
                        content()
                            .padding(WidgetContinueLayoutMetrics.checkHitInset)
                            .contentShape(Rectangle())
                    }
                    private func retryButton(episodeId: Int) -> some View {
                        if #available(iOS 27.0, *) {
                            Button(intent: MarkEpisodeWatchedIntent(subjectId: 1, episodeId: episodeId, userId: 3)) {
                                paddedHitTarget { Text("Retry") }
                            }
                        } else {
                            Button(intent: MarkEpisodeWatchedLegacyIntent(subjectId: 1, episodeId: episodeId, userId: 3)) {
                                paddedHitTarget { Text("Retry") }
                            }
                        }
                    }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.EP_TAP_COORDINATOR_REL).write_text(
                """
                public enum ProgressOrigin {
                    case home, progress, details, widget, notification
                    public var commitsImmediately: Bool {
                        switch self {
                        case .widget, .notification: true
                        case .home, .progress, .details: false
                        }
                    }
                }
                final class EpTapCoordinator {
                    public func advanceResolvedOptimistically() async {}
                    func performHandleTapUnlocked() {
                        if origin.commitsImmediately {
                            enqueue(.commitDue(subjectId: 1, expectedIntent: 1))
                        } else {
                            let commitAt = clock() + CommitClock.epCommitDelayNanos
                            _ = awaitCommit(commitAt)
                        }
                    }
                    private func send(window: W) async {
                        _ = try? await progressOrchestrator.markForwardEpisodesWatched()
                    }
                }
                """,
                encoding="utf-8",
            )
            (root / check_widgets.NOTIFICATION_COORDINATOR_REL).write_text(
                """
                final class SystemNotificationCoordinator {
                    func reconcileAiringReminders() async {
                        guard airingWatchChangeAffectsFollowed(changedSubjectIds: [], followed: []) else { return }
                        _ = diffAiringScheduledNotifications(existing: [:], desired: [])
                    }
                }
                """,
                encoding="utf-8",
            )

            self.assertEqual(check_widgets.check_interactive_check_control_contract(root), [])
            self.assertEqual(check_widgets.check_immediate_widget_commit_policy(root), [])

    def test_real_repo_passes_widget_guard(self) -> None:
        self.assertEqual(check_widgets.run(), [])


if __name__ == "__main__":
    unittest.main()
