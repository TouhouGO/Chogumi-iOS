import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 资料与标签半屏面板（集中承载全部公共/用户标签与完整 Infobox 键值）

struct SubjectInfoAndTagsSheet: View {
    let subject: SubjectBo
    let onSelectTag: @MainActor (SearchCriteria) -> Void

    @Environment(\.dismiss) private var dismiss

    private var tagChips: [SubjectTagChip] {
        subjectTagChips(for: subject)
    }

    private var infoboxRows: [SubjectFactRow] {
        allSubjectInfoboxRows(subject: subject)
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
                    titleSummaryBlock

                    if !tagChips.isEmpty {
                        tagsSection
                    }

                    if !infoboxRows.isEmpty {
                        infoboxSection
                    } else if tagChips.isEmpty {
                        EmptyWireframeView(
                            style: .list,
                            title: "暂无详细资料",
                            message: "该条目尚未录入标签或制作规格信息。"
                        )
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.top, ChogumiSpacing.sm)
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .chogumiCanvasBackground()
            .navigationTitle(Text(verbatim: "资料与标签"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel(Text(verbatim: "完成"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var titleSummaryBlock: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            Text(verbatim: subject.displayName)
                .font(ChogumiTypography.cardTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .textSelection(.enabled)

            if let original = originalTitleNote(for: subject) {
                Text(verbatim: original)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tagsSection: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                Text(verbatim: "标签")
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Text(verbatim: String(tagChips.count))
                    .font(ChogumiTypography.numericBadge)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }

            ChogumiFlowLayout(horizontalSpacing: ChogumiSpacing.xs, verticalSpacing: ChogumiSpacing.xs) {
                ForEach(tagChips) { chip in
                    tagChipButton(chip)
                }
            }
        }
    }

    private func tagChipButton(_ chip: SubjectTagChip) -> some View {
        Button {
            guard let criteria = tagSearchCriteria(
                type: subject.type,
                value: chip.name,
                source: chip.source
            ) else {
                return
            }
            dismiss()
            onSelectTag(criteria)
        } label: {
            HStack(spacing: ChogumiSpacing.xxs) {
                Text(verbatim: chip.name)
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(chip.isMeta ? ChogumiColors.accent : ChogumiColors.inkPrimary)
                    .lineLimit(1)

                if chip.count > 0 {
                    Text(verbatim: String(chip.count))
                        .font(ChogumiTypography.numericBadge)
                        .foregroundStyle(ChogumiColors.inkTertiary)
                }
            }
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.xs)
            .background(
                chip.isMeta ? ChogumiColors.accentSoft : ChogumiColors.elevated,
                in: .capsule
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        chip.isMeta ? ChogumiColors.accent.opacity(0.32) : ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private var infoboxSection: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            Text(verbatim: "条目资料")
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)

            VStack(spacing: 0) {
                ForEach(Array(infoboxRows.enumerated()), id: \.element.id) { index, row in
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
