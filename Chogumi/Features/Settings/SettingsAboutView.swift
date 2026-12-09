import ChogumiModel
import ChogumiUI
import SwiftUI

/// 设置 › 关于 Chogumi：版本与版权、GPL-3.0 无担保声明、源码与隐私链接、许可原文以及随包/运行时第三方署名清单。
struct SettingsAboutView: View {
    let container: AppContainer

    @State private var selectedLicense: SettingsLicenseDocument?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            heroSection
            linksSection
            licensesSection
            thirdPartySection
        }
        .chogumiSettingsListChrome()
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(Text(verbatim: "关于 Chogumi"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedLicense) { license in
            SettingsLicenseDetailSheet(license: license, localText: documentText(for: license.id))
                .preferredColorScheme(container.preferredColorScheme)
                .tint(ChogumiColors.accent)
                .environment(\.chogumiThemePalette, container.themePalette)
        }
    }

    private var heroSection: some View {
        let iconSpec = AppIconCatalog.spec(for: container.currentAppIcon)
        return Section {
            VStack(spacing: ChogumiSpacing.sm) {
                Image(iconSpec.previewAssetName)
                    .resizable()
                    .scaledToFill()
                    .frame(
                        width: SettingsLayoutMetrics.aboutGlyphSize,
                        height: SettingsLayoutMetrics.aboutGlyphSize
                    )
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: SettingsLayoutMetrics.aboutGlyphCornerRadius,
                            style: .continuous
                        )
                    )
                    .overlay {
                        RoundedRectangle(
                            cornerRadius: SettingsLayoutMetrics.aboutGlyphCornerRadius,
                            style: .continuous
                        )
                        .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: 0.5)
                    }
                    .accessibilityLabel(Text(verbatim: "Chogumi \(iconSpec.displayName)"))

                Text(verbatim: "Chogumi")
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Text(verbatim: "版本 \(container.appVersion)  \(SettingsAboutCatalog.copyrightLine)")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .multilineTextAlignment(.center)

                Text(verbatim: SettingsAboutCatalog.warrantyNotice)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, ChogumiSpacing.xxs)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, ChogumiSpacing.md)
        }
        .listRowBackground(Color.clear)
    }

    private var linksSection: some View {
        Section {
            if let sourceURL = container.sourceRepositoryURL {
                externalLinkRow(title: "源码仓库", subtitle: "GitHub", url: sourceURL)
            }
            documentRow(SettingsLicenseDocument(id: "privacy", title: "隐私说明", summary: "", fullTextURL: nil))
            externalLinkRow(title: "作者主页", subtitle: "TouhouGO", url: SettingsAboutCatalog.ownerHomepageURL)
        }
        .chogumiSettingsCardSection()
    }

    private var licensesSection: some View {
        Section {
            ForEach(resolvedLicenses) { license in
                documentRow(license)
            }
        } header: {
            Text(verbatim: "许可声明")
        }
        .chogumiSettingsCardSection()
    }

    private func documentRow(_ license: SettingsLicenseDocument) -> some View {
        Button {
            selectedLicense = license
        } label: {
            HStack(spacing: ChogumiSpacing.sm) {
                Image(systemName: "doc.text")
                    .font(.system(size: SettingsLayoutMetrics.rowIconSymbolSize, weight: .medium))
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .frame(width: SettingsLayoutMetrics.subpageIconSlotWidth)

                Text(verbatim: license.title)
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .chogumiSettingsSeparatorLeading()

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ChogumiColors.inkTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var thirdPartySection: some View {
        Section {
            ForEach(resolvedThirdPartyNotices) { notice in
                Button {
                    openURL(notice.url)
                } label: {
                    HStack(spacing: ChogumiSpacing.sm) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: notice.name)
                                .font(ChogumiTypography.body)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                            Text(verbatim: notice.subtitle)
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ChogumiColors.inkTertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text(verbatim: "随包素材与运行时数据")
        }
        .chogumiSettingsCardSection()
    }

    private var resolvedLicenses: [SettingsLicenseDocument] {
        guard container.netRouteController.capabilities.allowsDirectECH else {
            return SettingsAboutCatalog.licenses
        }
        return SettingsAboutCatalog.licenses + [
            SettingsLicenseDocument(
                id: "bsd-3-clause-go",
                title: "BSD-3-Clause (Go Standard Library)",
                summary: "Copyright (c) 2009 The Go Authors. All rights reserved.",
                fullTextURL: URL(string: "https://go.dev/LICENSE")!
            ),
        ]
    }

    private func documentText(for id: String) -> String? {
        let resource: (String, String?)
        switch id {
        case "privacy": resource = ("PRIVACY", "md")
        case "gpl-3.0": resource = ("LICENSE", nil)
        case "bsd-3-clause-go": resource = ("Go-LICENSE", "txt")
        default: return nil
        }
        guard let url = Bundle.main.url(forResource: resource.0, withExtension: resource.1),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        guard id == "privacy" else { return text }
        if text.hasPrefix("# "), let titleEnd = text.firstIndex(of: "\n") {
            return releaseNotesTextOf(String(text[titleEnd...]))
        }
        return releaseNotesTextOf(text)
    }

    private var resolvedThirdPartyNotices: [SettingsThirdPartyNotice] {
        guard container.netRouteController.capabilities.allowsDirectECH else {
            return SettingsAboutCatalog.thirdPartyNotices
        }
        return SettingsAboutCatalog.thirdPartyNotices + [
            SettingsThirdPartyNotice(
                id: "go-stdlib",
                name: "Go Standard Library",
                subtitle: "直连 ECH 加密传输核心  BSD-3-Clause",
                url: URL(string: "https://go.dev/LICENSE")!
            ),
        ]
    }

    private func externalLinkRow(title: String, subtitle: String?, url: URL) -> some View {
        Button {
            openURL(url)
        } label: {
            HStack(spacing: ChogumiSpacing.sm) {
                Text(verbatim: title)
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                Spacer()
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ChogumiColors.inkTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SettingsLicenseDetailSheet: View {
    let license: SettingsLicenseDocument
    let localText: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
                    Text(verbatim: localText ?? license.summary)
                        .font(license.id == "privacy" ? ChogumiTypography.body : ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let url = license.fullTextURL {
                        ChogumiSecondaryButton("在浏览器中查看", systemImage: "safari") {
                            openURL(url)
                        }
                    }
                }
                .padding(ChogumiSpacing.lg)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .chogumiCanvasBackground()
            .navigationTitle(Text(verbatim: license.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel(Text(verbatim: "关闭"))
                }
            }
        }
    }
}
