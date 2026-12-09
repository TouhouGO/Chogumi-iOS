import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 编辑目录信息半屏面板

struct IndexEditorSheet: View {
    @Binding var draft: IndexEditorDraft
    let remainingQuota: Int
    var navigationTitle: String = "编辑目录"
    let onSave: @MainActor () -> Void
    let onCancel: @MainActor () -> Void

    var body: some View {
        let validation = IndexTitleValidation(
            rawTitle: draft.title,
            maxLength: IndexRepository.titleMaxLength,
            isBusy: draft.isSaving
        )

        NavigationStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: "目录名称")
                                .font(ChogumiTypography.badge.weight(.semibold))
                                .foregroundStyle(ChogumiColors.inkSecondary)

                            Spacer(minLength: 0)

                            Text(verbatim: "\(String(validation.count))/\(String(validation.maxLength))")
                                .font(ChogumiTypography.numericBadge)
                                .foregroundStyle(
                                    validation.isOverLimit ? ChogumiColors.danger : ChogumiColors.inkTertiary
                                )
                        }

                        TextField(
                            "",
                            text: $draft.title,
                            prompt: Text(verbatim: "输入目录名称（必填）")
                                .foregroundStyle(ChogumiColors.inkTertiary)
                        )
                        .font(ChogumiTypography.bodyReading)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .disabled(draft.isSaving)
                        .padding(.horizontal, ChogumiSpacing.sm)
                        .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
                        .background(
                            ChogumiCornerShape(radius: ChogumiRadius.md)
                                .fill(ChogumiColors.elevated)
                                .strokeBorder(
                                    validation.isOverLimit ? ChogumiColors.danger : ChogumiColors.strokeSubtle,
                                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                )
                        )
                    }

                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        Text(verbatim: "目录简介")
                            .font(ChogumiTypography.badge.weight(.semibold))
                            .foregroundStyle(ChogumiColors.inkSecondary)

                        TextField(
                            "",
                            text: $draft.description,
                            prompt: Text(verbatim: "写一段策展说明或收录标准（可选）")
                                .foregroundStyle(ChogumiColors.inkTertiary),
                            axis: .vertical
                        )
                        .lineLimit(ReaderLayoutMetrics.indexEditorDescriptionLines)
                        .font(ChogumiTypography.bodyReading)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .disabled(draft.isSaving)
                        .padding(ChogumiSpacing.sm)
                        .background(
                            ChogumiCornerShape(radius: ChogumiRadius.md)
                                .fill(ChogumiColors.elevated)
                                .strokeBorder(
                                    ChogumiColors.strokeSubtle,
                                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                )
                        )
                    }

                    Toggle(isOn: $draft.isPrivate) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "仅自己可见")
                                .font(ChogumiTypography.body)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                            Text(verbatim: "开启后不在公开目录列表中展示")
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                        }
                    }
                    .tint(ChogumiColors.accent)
                    .disabled(draft.isSaving)
                    .padding(ChogumiSpacing.md)
                    .background(ChogumiColors.elevated, in: ChogumiCornerShape(radius: ChogumiRadius.lg))
                    .overlay {
                        ChogumiCornerShape(radius: ChogumiRadius.lg)
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                    }

                    if remainingQuota <= 5 {
                        Text(verbatim: "5 分钟内剩余目录编辑额度 \(String(remainingQuota)) 次")
                            .font(ChogumiTypography.meta.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                }
                .padding(ChogumiSpacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .chogumiCanvasBackground()
            .navigationTitle(Text(verbatim: navigationTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onCancel) {
                        Image(systemName: "xmark")
                    }
                    .disabled(draft.isSaving)
                    .accessibilityLabel(Text(verbatim: "取消"))
                }
                ToolbarItem(placement: .confirmationAction) {
                    if draft.isSaving {
                        ProgressView()
                    } else {
                        Button(action: onSave) {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                        }
                        .disabled(!validation.canSubmit)
                        .accessibilityLabel(Text(verbatim: "保存"))
                    }
                }
            }
        }
    }
}

// MARK: - 编辑收录条目评语半屏面板

struct IndexEntryCommentSheet: View {
    @Binding var draft: IndexEntryCommentDraft
    let onSave: @MainActor () -> Void
    let onCancel: @MainActor () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                Text(verbatim: draft.entryTitle)
                    .font(ChogumiTypography.cardTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(2)

                TextField(
                    "",
                    text: $draft.text,
                    prompt: Text(verbatim: "写一句推荐理由或策展评语（留空可清除评语）")
                        .foregroundStyle(ChogumiColors.inkTertiary),
                    axis: .vertical
                )
                .lineLimit(ReaderLayoutMetrics.indexCommentEditorLines)
                .font(ChogumiTypography.bodyReading)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .disabled(draft.isSaving)
                .padding(ChogumiSpacing.sm)
                .background(
                    ChogumiCornerShape(radius: ChogumiRadius.md)
                        .fill(ChogumiColors.elevated)
                        .strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                )

                Spacer(minLength: 0)
            }
            .padding(ChogumiSpacing.md)
            .chogumiCanvasBackground()
            .navigationTitle(Text(verbatim: "编辑评语"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onCancel) {
                        Image(systemName: "xmark")
                    }
                    .disabled(draft.isSaving)
                    .accessibilityLabel(Text(verbatim: "取消"))
                }
                ToolbarItem(placement: .confirmationAction) {
                    if draft.isSaving {
                        ProgressView()
                    } else {
                        Button(action: onSave) {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                        }
                        .disabled(!draft.canSave)
                        .accessibilityLabel(Text(verbatim: "保存"))
                    }
                }
            }
        }
    }
}

// MARK: - 通过链接收录任意 7 类站内对象半屏面板

struct IndexLinkSheet: View {
    @Binding var draft: IndexLinkDraft
    let remainingQuota: Int
    let onSubmit: @MainActor () -> Void
    let onCancel: @MainActor () -> Void

    var body: some View {
        let parsed = draft.parsedLink
        let canSubmit = parsed != nil && !draft.isAdding

        NavigationStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        Text(verbatim: "Bangumi 站内链接")
                            .font(ChogumiTypography.badge.weight(.semibold))
                            .foregroundStyle(ChogumiColors.inkSecondary)

                        TextField(
                            "",
                            text: $draft.text,
                            prompt: Text(verbatim: "粘贴作品、角色、人物、章节、日志或话题链接")
                                .foregroundStyle(ChogumiColors.inkTertiary),
                            axis: .vertical
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .lineLimit(2...4)
                        .font(ChogumiTypography.bodyReading)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .disabled(draft.isAdding)
                        .padding(ChogumiSpacing.sm)
                        .background(
                            ChogumiCornerShape(radius: ChogumiRadius.md)
                                .fill(ChogumiColors.elevated)
                                .strokeBorder(
                                    ChogumiColors.strokeSubtle,
                                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                )
                        )

                        if let parsed {
                            HStack(spacing: ChogumiSpacing.xs) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(ChogumiTypography.badge)
                                    .foregroundStyle(ChogumiColors.accent)
                                    .accessibilityHidden(true)

                                Text(
                                    verbatim: "已识别：\(CommunityDisplayText.label(for: parsed.target.category)) #\(String(parsed.target.id))"
                                )
                                .font(ChogumiTypography.badge.monospacedDigit())
                                .foregroundStyle(ChogumiColors.accent)
                            }
                            .padding(.top, ChogumiSpacing.xxs)
                        } else if !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(verbatim: "暂未识别到可收录的 bgm.tv 链接")
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                                .padding(.top, ChogumiSpacing.xxs)
                        }
                    }

                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        Text(verbatim: "收录评语（可选）")
                            .font(ChogumiTypography.badge.weight(.semibold))
                            .foregroundStyle(ChogumiColors.inkSecondary)

                        TextField(
                            "",
                            text: $draft.comment,
                            prompt: Text(verbatim: "写一句推荐理由或分组备注…")
                                .foregroundStyle(ChogumiColors.inkTertiary),
                            axis: .vertical
                        )
                        .lineLimit(2...4)
                        .font(ChogumiTypography.bodyReading)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .disabled(draft.isAdding)
                        .padding(ChogumiSpacing.sm)
                        .background(
                            ChogumiCornerShape(radius: ChogumiRadius.md)
                                .fill(ChogumiColors.elevated)
                                .strokeBorder(
                                    ChogumiColors.strokeSubtle,
                                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                )
                        )
                    }

                    if remainingQuota <= 5 {
                        Text(verbatim: "5 分钟内剩余目录编辑额度 \(String(remainingQuota)) 次")
                            .font(ChogumiTypography.meta.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                }
                .padding(ChogumiSpacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .chogumiCanvasBackground()
            .navigationTitle(Text(verbatim: "收录链接"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onCancel) {
                        Image(systemName: "xmark")
                    }
                    .disabled(draft.isAdding)
                    .accessibilityLabel(Text(verbatim: "取消"))
                }
                ToolbarItem(placement: .confirmationAction) {
                    if draft.isAdding {
                        ProgressView()
                    } else {
                        Button(action: onSubmit) {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                        }
                        .disabled(!canSubmit)
                        .accessibilityLabel(Text(verbatim: "收录"))
                    }
                }
            }
        }
    }
}
