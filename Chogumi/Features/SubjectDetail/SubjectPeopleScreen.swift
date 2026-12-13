import ChogumiData
import ChogumiModel
import ChogumiUI
import Observation
import SwiftUI

// MARK: - 二级纵深页 ② 角色与制作人员（角色 N / 制作人员 N 切换 + 职位聚合 +N 内联展开 + otherStaffFacts）

@Observable
@MainActor
private final class SubjectPeopleScreenModel {
    let subjectId: Int
    let container: AppContainer

    private(set) var subjectLoad: Load<SubjectBo> = .pending
    private(set) var charactersLoad: Load<[RelatedCharacterBo]> = .pending
    private(set) var personsLoad: Load<[RelatedPersonBo]> = .pending
    var selectedGroup: SubjectPeopleGroup
    var expandedPositions: Set<String> = []

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    init(subjectId: Int, initialGroup: SubjectPeopleGroup, container: AppContainer) {
        self.subjectId = subjectId
        self.selectedGroup = initialGroup
        self.container = container
    }

    isolated deinit {
        for task in tasks {
            task.cancel()
        }
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        triggerReload(refresh: false)
    }

    func triggerReload(refresh: Bool) {
        Task { [weak self] in
            await self?.reloadAll(refresh: refresh)
        }
    }

    func reloadAll(refresh: Bool) async {
        for task in tasks {
            task.cancel()
        }
        tasks.removeAll()

        let repo = container.subjectRepository
        let id = subjectId

        let subjectTask = Task { [weak self] in
            for await next in repo.getSubject(id: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                if let hiddenFailure = self.subjectLoad.hiddenFailure(of: next),
                   hiddenFailure != .sessionChanged,
                   hiddenFailure != .notLoggedIn {
                    self.container.failureNotices.post(failure: hiddenFailure)
                }
                self.subjectLoad = self.subjectLoad.advance(to: next)
            }
        }

        let charactersTask = Task { [weak self] in
            for await next in repo.getCharacters(subjectId: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                if self.selectedGroup == .characters,
                   let hiddenFailure = self.charactersLoad.hiddenFailure(of: next),
                   hiddenFailure != .sessionChanged,
                   hiddenFailure != .notLoggedIn {
                    self.container.failureNotices.post(failure: hiddenFailure)
                }
                self.charactersLoad = self.charactersLoad.advance(to: next)
            }
        }

        let personsTask = Task { [weak self] in
            for await next in repo.getPersons(subjectId: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                if self.selectedGroup == .staff,
                   let hiddenFailure = self.personsLoad.hiddenFailure(of: next),
                   hiddenFailure != .sessionChanged,
                   hiddenFailure != .notLoggedIn {
                    self.container.failureNotices.post(failure: hiddenFailure)
                }
                self.personsLoad = self.personsLoad.advance(to: next)
            }
        }

        tasks = [subjectTask, charactersTask, personsTask]
        await subjectTask.value
        await charactersTask.value
        await personsTask.value
    }
}

struct SubjectPeopleScreen: View {
    let subjectId: Int
    let initialGroup: SubjectPeopleGroup
    let container: AppContainer
    let navigation: SubjectNavigationActions

    @State private var model: SubjectPeopleScreenModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        subjectId: Int,
        initialGroup: SubjectPeopleGroup = .characters,
        container: AppContainer,
        navigation: SubjectNavigationActions = .noop
    ) {
        self.subjectId = subjectId
        self.initialGroup = initialGroup
        self.container = container
        self.navigation = navigation
        self._model = State(
            initialValue: SubjectPeopleScreenModel(
                subjectId: subjectId,
                initialGroup: initialGroup,
                container: container
            )
        )
    }

    var body: some View {
        let characters = model.charactersLoad.valueOrNil ?? []
        let persons = model.personsLoad.valueOrNil ?? []
        let staffRows = staffPositionRows(persons: persons, type: model.subjectLoad.valueOrNil?.type)
        let otherFacts: [SubjectFactRow] = if let subject = model.subjectLoad.valueOrNil {
            subjectInfoPartition(
                subject: subject,
                displayedTitle: subject.displayName,
                linkedStaffPositions: Set(staffRows.map(\.position))
            ).otherStaffFacts
        } else {
            []
        }

        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
                groupSwitchCapsule(
                    characterCount: characters.count,
                    staffCount: Set(persons.map(\.id)).count
                )
                .padding(.horizontal, ChogumiSpacing.md)

                ZStack(alignment: .topLeading) {
                    Group {
                        switch model.selectedGroup {
                        case .characters:
                            charactersListBody(characters: characters)
                        case .staff:
                            staffListBody(rows: staffRows, otherFacts: otherFacts)
                        }
                    }
                    .id(model.selectedGroup)
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .animation(
                    ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
                    value: model.selectedGroup
                )
            }
            .padding(.top, ChogumiSpacing.sm)
            .padding(.bottom, ChogumiSpacing.xxl)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiCanvasBackground()
        .refreshable {
            await model.reloadAll(refresh: true)
        }
        .navigationTitle(Text(verbatim: "角色与制作人员"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: subjectId) {
            model.startIfNeeded()
        }
    }

    private func groupSwitchCapsule(characterCount: Int, staffCount: Int) -> some View {
        ChogumiBinarySlidingSwitch(
            leading: SubjectPeopleGroup.characters,
            trailing: SubjectPeopleGroup.staff,
            selection: $model.selectedGroup,
            title: { group in
                switch group {
                case .characters: "角色"
                case .staff: "制作人员"
                }
            },
            count: { group in
                switch group {
                case .characters: characterCount > 0 ? characterCount : nil
                case .staff: staffCount > 0 ? staffCount : nil
                }
            }
        )
        .frame(maxWidth: .infinity)
    }

    // MARK: 角色 + CV 列表

    @ViewBuilder
    private func charactersListBody(characters: [RelatedCharacterBo]) -> some View {
        switch model.charactersLoad {
        case .pending where characters.isEmpty:
            VStack(spacing: ChogumiSpacing.sm) {
                ForEach(0..<6, id: \.self) { _ in
                    ChogumiCornerShape(radius: ChogumiRadius.lg)
                        .fill(ChogumiColors.skeletonFill)
                        .frame(height: 76)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .accessibilityHidden(true)

        case .failed(let failure) where characters.isEmpty:
            SectionFailureView(failure: failure) {
                model.triggerReload(refresh: true)
            }

        default:
            if characters.isEmpty {
                EmptyWireframeView(
                    style: .list,
                    title: "暂无登场角色",
                    message: "该条目尚未关联角色资料。"
                )
                .padding(.horizontal, ChogumiSpacing.md)
            } else {
                LazyVStack(spacing: ChogumiSpacing.sm) {
                    ForEach(characters) { character in
                        characterRowCard(character)
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
        }
    }

    private func characterRowCard(_ character: RelatedCharacterBo) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let actors = MonoPresentation.uniqueSubjectVoiceActors(character.actors)
        let primaryActor = actors.first

        return HStack(spacing: ChogumiSpacing.sm) {
            Button {
                MonoPortraitHintCache.shared.record(
                    type: .character,
                    id: character.id,
                    portraitURL: character.images?.avatarURL,
                    name: character.displayName
                )
                navigation.openMono(type: .character, id: character.id, sourceSubjectId: subjectId)
            } label: {
                HStack(spacing: ChogumiSpacing.sm) {
                    MonoCircularAvatarView(
                        rawURL: character.images?.avatarURL,
                        name: character.displayName,
                        seed: character.id,
                        size: SubjectDetailMetrics.peopleRowAvatarSize
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: ChogumiSpacing.xs) {
                            Text(verbatim: character.displayName)
                                .font(ChogumiTypography.cardTitle)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .lineLimit(1)

                            if let role = character.role {
                                Text(verbatim: role.displayLabel)
                                    .font(ChogumiTypography.badge)
                                    .foregroundStyle(
                                        role == .main ? ChogumiColors.accent : ChogumiColors.inkSecondary
                                    )
                                    .padding(.horizontal, ChogumiSpacing.xs)
                                    .padding(.vertical, 2)
                                    .background(
                                        role == .main ? ChogumiColors.accentSoft : ChogumiColors.surface,
                                        in: .capsule
                                    )
                            }
                        }

                        if !character.name.isEmpty, character.name != character.displayName {
                            Text(verbatim: character.name)
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(ChogumiColors.inkTertiary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if let primaryActor {
                characterVoiceActorControl(
                    characterName: character.displayName,
                    primaryActor: primaryActor,
                    actors: actors
                )
            }
        }
        .padding(ChogumiSpacing.md)
        .background(shape.fill(ChogumiColors.elevated))
        .overlay {
            shape.strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
        }
    }

    @ViewBuilder
    private func characterVoiceActorControl(
        characterName: String,
        primaryActor: RelatedPersonBo,
        actors: [RelatedPersonBo]
    ) -> some View {
        let accessibilityLabel = MonoPresentation.subjectCharacterVoiceActorsAccessibilityLabel(
            characterName: characterName,
            primaryActorName: primaryActor.name,
            totalCount: actors.count
        )
        if actors.count > 1 {
            Menu {
                Section {
                    ForEach(actors) { actor in
                        Button {
                            openVoiceActor(actor)
                        } label: {
                            SwiftUI.Label {
                                Text(verbatim: actor.name)
                            } icon: {
                                Image(systemName: "person")
                            }
                        }
                    }
                } header: {
                    Text(
                        verbatim: MonoPresentation.subjectCharacterVoiceActorsMenuTitle(
                            characterName: characterName
                        )
                    )
                }
            } label: {
                characterVoiceActorLabel(primaryActor: primaryActor, totalCount: actors.count)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: accessibilityLabel))
        } else {
            Button {
                openVoiceActor(primaryActor)
            } label: {
                characterVoiceActorLabel(primaryActor: primaryActor, totalCount: 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: accessibilityLabel))
        }
    }

    private func characterVoiceActorLabel(
        primaryActor: RelatedPersonBo,
        totalCount: Int
    ) -> some View {
        let cvAvatarSize: CGFloat = 38
        let isMultiple = totalCount > 1

        return HStack(spacing: ChogumiSpacing.xs) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: primaryActor.name)
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)

                HStack(spacing: 2) {
                    Text(verbatim: MonoPresentation.subjectVoiceActorBadgeText(count: totalCount))
                        .font(ChogumiTypography.meta.monospacedDigit())

                    if isMultiple {
                        Image(systemName: "chevron.down")
                            .font(.system(.caption2, design: .default, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(isMultiple ? ChogumiColors.accent : ChogumiColors.inkSecondary)
            }

            MonoCircularAvatarView(
                rawURL: primaryActor.images?.avatarURL,
                name: primaryActor.name,
                seed: primaryActor.id,
                size: cvAvatarSize
            )
        }
        .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
        .contentShape(.rect)
    }

    private func openVoiceActor(_ actor: RelatedPersonBo) {
        MonoPortraitHintCache.shared.record(
            type: .person,
            id: actor.id,
            portraitURL: actor.images?.avatarURL,
            name: actor.name
        )
        navigation.openMono(type: .person, id: actor.id)
    }

    // MARK: 制作人员按职位聚合行（+N 内联展开 + 未关联人物卡的补充资料）

    @ViewBuilder
    private func staffListBody(
        rows: [StaffPositionRow],
        otherFacts: [SubjectFactRow]
    ) -> some View {
        switch model.personsLoad {
        case .pending where rows.isEmpty:
            VStack(spacing: ChogumiSpacing.sm) {
                ForEach(0..<5, id: \.self) { _ in
                    ChogumiCornerShape(radius: ChogumiRadius.lg)
                        .fill(ChogumiColors.skeletonFill)
                        .frame(height: 68)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .accessibilityHidden(true)

        case .failed(let failure) where rows.isEmpty && otherFacts.isEmpty:
            SectionFailureView(failure: failure) {
                model.triggerReload(refresh: true)
            }

        default:
            if rows.isEmpty && otherFacts.isEmpty {
                EmptyWireframeView(
                    style: .list,
                    title: "暂无制作人员",
                    message: "该条目尚未收录制作人员资料。"
                )
                .padding(.horizontal, ChogumiSpacing.md)
            } else {
                LazyVStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    ForEach(rows) { row in
                        staffPositionCard(row)
                    }

                    if !otherFacts.isEmpty {
                        otherStaffFactsCard(otherFacts)
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
        }
    }

    private func staffPositionCard(_ row: StaffPositionRow) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let isExpanded = model.expandedPositions.contains(row.position)
        let limit = SubjectDetailMetrics.staffCollapsedPersonLimit
        let hiddenCount = max(0, row.persons.count - limit)
        let visiblePersons = isExpanded ? row.persons : Array(row.persons.prefix(limit))

        return VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            HStack {
                Text(verbatim: row.position)
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.inkSecondary)

                Spacer(minLength: 0)

                if row.persons.count > limit {
                    Button {
                        withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                            if isExpanded {
                                model.expandedPositions.remove(row.position)
                            } else {
                                model.expandedPositions.insert(row.position)
                            }
                        }
                    } label: {
                        Text(verbatim: isExpanded ? "收起" : "+\(String(hiddenCount))")
                            .font(ChogumiTypography.numericBadge)
                            .foregroundStyle(ChogumiColors.accent)
                            .padding(.horizontal, ChogumiSpacing.xs)
                            .padding(.vertical, 4)
                            .background(ChogumiColors.accentSoft, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }

            ChogumiFlowLayout(horizontalSpacing: ChogumiSpacing.xs, verticalSpacing: ChogumiSpacing.xs) {
                ForEach(visiblePersons) { person in
                    Button {
                        MonoPortraitHintCache.shared.record(
                            type: .person,
                            id: person.id,
                            portraitURL: person.images?.avatarURL,
                            name: person.name
                        )
                        navigation.openMono(type: .person, id: person.id)
                    } label: {
                        HStack(spacing: ChogumiSpacing.xs) {
                            MonoCircularAvatarView(
                                rawURL: person.images?.avatarURL,
                                name: person.name,
                                seed: person.id,
                                size: SubjectDetailMetrics.staffChipAvatarSize
                            )

                            Text(verbatim: person.name)
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .lineLimit(1)
                        }
                        .padding(.leading, ChogumiSpacing.xxs)
                        .padding(.trailing, ChogumiSpacing.sm)
                        .padding(.vertical, ChogumiSpacing.xxs)
                        .background(ChogumiColors.surface, in: .capsule)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(ChogumiSpacing.md)
        .background(shape.fill(ChogumiColors.elevated))
        .overlay {
            shape.strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
        }
    }

    private func otherStaffFactsCard(_ facts: [SubjectFactRow]) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            Text(verbatim: "其他制作信息")
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .padding(.top, ChogumiSpacing.xs)

            VStack(spacing: 0) {
                ForEach(Array(facts.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Divider()
                            .overlay(ChogumiColors.strokeSubtle)
                            .padding(.leading, ChogumiSpacing.md)
                    }

                    HStack(alignment: .top, spacing: ChogumiSpacing.md) {
                        Text(verbatim: row.key)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .frame(width: 88, alignment: .leading)

                        Text(verbatim: row.value)
                            .font(ChogumiTypography.body)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.vertical, ChogumiSpacing.sm)
                }
            }
            .background(shape.fill(ChogumiColors.elevated))
            .overlay {
                shape.strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
            }
        }
    }
}
