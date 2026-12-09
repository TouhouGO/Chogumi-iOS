"""Static architecture, security, and boundary guards for ChogumiNetRoute (NR1 to NR10)."""

from __future__ import annotations

import plistlib
import re
import sys
from pathlib import Path
from typing import Iterator

from tools.guards.sources import (
    REPO_ROOT,
    extract_string_literals,
    format_violations,
    iter_code_lines,
    mask_swift,
    rel_path,
    strip_debug_blocks,
    swift_files,
)

PBXPROJ_REL = "Chogumi.xcodeproj/project.pbxproj"
INFO_PLIST_REL = "Chogumi/Info.plist"
BASE_XCCONFIG_REL = "Config/Base.xcconfig"
NETROUTE_PACKAGE_REL = "Packages/ChogumiNetRoute/Package.swift"
KIT_PACKAGE_REL = "Packages/ChogumiKit/Package.swift"
SETTINGS_NETWORK_VIEW_REL = "Chogumi/Features/Settings/SettingsNetworkView.swift"
SETTINGS_ABOUT_VIEW_REL = "Chogumi/Features/Settings/SettingsAboutView.swift"

NETROUTE_CAPABILITIES_REL = "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/NetworkRouteCapabilities.swift"
NETROUTE_STORAGE_REL = "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/NetRouteStorage.swift"
NETROUTE_MODELS_REL = "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/NetRouteModels.swift"
NETROUTE_DIAGNOSTICS_REL = "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/NetworkDiagnostics.swift"
NETROUTE_PROBER_REL = "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/ConnectivityProber.swift"
WEB_SESSION_REPO_REL = "Packages/ChogumiKit/Sources/ChogumiData/WebSessionRepository.swift"
PROXY_BUILDER_REL = "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/ProxyConfigurationBuilder.swift"
DIRECT_ECH_ENGINE_REL = "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/DirectECHEngine.swift"
GO_ECH_ENGINE_REL = "Packages/ChogumiNetRoute/go/ech/engine.go"
GO_ECH_EDGES_REL = "Packages/ChogumiNetRoute/go/ech/edges.go"

ALLOWED_APP_NETROUTE_PREFIXES: tuple[str, ...] = (
    "Chogumi/App/",
    "Chogumi/Navigation/",
    "Chogumi/Features/Settings/",
    "Chogumi/Features/Auth/",
)

FORBIDDEN_MIDDLE_DOTS: tuple[str, ...] = (
    "\u00B7",
    "\u2022",
    "\u30FB",
    "\u22C5",
    "\u2219",
    "\u2027",
    "\uFF65",
)

_SKIP_GO_DIR_NAMES = {".git", ".build", "DerivedData", "vendor"}

NETROUTE_OR_ECH_RE = re.compile(r"\b(ChogumiNetRoute|ChogumiECHCore)\b")
NETROUTE_TOKEN_RE = re.compile(r"\bChogumiNetRoute\b")
ECH_CORE_TOKEN_RE = re.compile(r"\bChogumiECHCore\b")
WIDGET_EXCEPTION_NETROUTE_RE = re.compile(
    r"\b(ChogumiNetRoute|ChogumiECHCore|SettingsNetworkView)\b|NetRoute"
)

ALLOW_FAILOVER_ASSIGN_RE = re.compile(r"\ballowFailover\s*=(?!=)\s*([^\n;]+)")
ALLOW_FAILOVER_FALSE_RE = re.compile(r"\.allowFailover\s*=\s*false\b")
URLSESSION_SHARED_RE = re.compile(r"\bURLSession\.shared\b")
USER_DEFAULTS_RE = re.compile(r"\bUserDefaults\b|@AppStorage\b")
SECRET_FIELD_RE = re.compile(r"(?:username|password|passwd)|\bcredentials?\b", re.IGNORECASE)
PROXY_CREDENTIALS_TYPE_RE = re.compile(r"\bProxyCredentials\b")
SEC_ACCESSIBLE_VALUE_RE = re.compile(r"\bkSecAttrAccessible([A-Za-z0-9_]+)\b")
KEYCHAIN_FALLBACK_PATTERNS: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"\bFileManager\b"), "FileManager"),
    (re.compile(r"\bfallbackKeyURL\b|\bfallbackURL\b"), "fallback URL"),
    (re.compile(r"\.write\s*\(\s*to\s*:"), "Data.write(to:)"),
    (re.compile(r"\bData\s*\(\s*contentsOf\s*:"), "Data(contentsOf:)"),
    (re.compile(r"\berrSecMissingEntitlement\b|-34018\b"), "errSecMissingEntitlement fallback"),
    (re.compile(r"\bUserDefaults\b"), "UserDefaults"),
)

MIRROR_FORBIDDEN_PATTERNS: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile("镜像"), "镜像"),
    (re.compile(r"\bmirrorRootDomain\b"), "mirrorRootDomain"),
    (re.compile(r"\bcase\s+mirror\b"), "case mirror"),
    (re.compile(r"\bmirror(?:Host|URL|Domain|Config|Mode|Route)\b", re.IGNORECASE), "mirror config token"),
)

GO_INSECURE_SKIP_VERIFY_RE = re.compile(r"\bInsecureSkipVerify\s*:\s*([^\n,}]+)")
TASK_SLEEP_RE = re.compile(r"\bTask\.sleep\b")
OBSOLETE_APP_CHANNEL_FLAG = "CHOGUMI_NETROUTE_SWIFT_FLAGS"
IF_DISABLE_DIRECT_ECH_RE = re.compile(
    r"^\s*#(?:else)?if\b[^\n]*\bCHOGUMI_DISABLE_DIRECT_ECH\b", re.MULTILINE
)
IF_DISABLE_NETROUTE_RE = re.compile(
    r"^\s*#(?:else)?if\b[^\n]*\bCHOGUMI_DISABLE_NETWORK_ROUTING\b", re.MULTILINE
)
IMPORT_ECH_CORE_RE = re.compile(r"^\s*import\s+ChogumiECHCore\b")


def _blank_preserving_newlines(segment: str) -> str:
    return "".join("\n" if ch == "\n" else " " for ch in segment)


def _extract_brace_block(text: str, open_brace_idx: int) -> str:
    depth = 0
    end = open_brace_idx
    n = len(text)
    while end < n:
        ch = text[end]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return text[open_brace_idx : end + 1]
        end += 1
    return text[open_brace_idx:]


def go_files(*roots: Path, include_tests: bool = False) -> list[Path]:
    """Return sorted .go files under roots, optionally excluding *_test.go."""
    found: list[Path] = []
    for root in roots:
        if not root.exists():
            continue
        if root.is_file() and root.suffix == ".go":
            if include_tests or not root.name.endswith("_test.go"):
                found.append(root)
            continue
        for path in root.rglob("*.go"):
            if any(part in _SKIP_GO_DIR_NAMES for part in path.parts):
                continue
            if not include_tests and path.name.endswith("_test.go"):
                continue
            found.append(path)
    return sorted(set(found))


def mask_go(text: str, *, keep_strings: bool = False) -> str:
    """Replace Go comments (and optionally string/rune literals) with spaces,
    preserving exact line numbers and character offsets."""
    out: list[str] = []
    n = len(text)
    i = 0

    while i < n:
        ch = text[i]

        # Line comment
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            j = i + 2
            while j < n and text[j] != "\n":
                j += 1
            out.append(" " * (j - i))
            i = j
            continue

        # Block comment (Go block comments do not nest)
        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            j = i + 2
            while j < n:
                if text[j] == "*" and j + 1 < n and text[j + 1] == "/":
                    j += 2
                    break
                j += 1
            out.append(_blank_preserving_newlines(text[i:j]))
            i = j
            continue

        # Raw string literal
        if ch == "`":
            j = i + 1
            while j < n and text[j] != "`":
                j += 1
            if j < n:
                j += 1
            segment = text[i:j]
            out.append(segment if keep_strings else _blank_preserving_newlines(segment))
            i = j
            continue

        # Interpreted string or rune literal
        if ch in ('"', "'"):
            quote = ch
            j = i + 1
            while j < n:
                if text[j] == "\\" and j + 1 < n:
                    j += 2
                    continue
                if text[j] == quote:
                    j += 1
                    break
                if text[j] == "\n":
                    break
                j += 1
            segment = text[i:j]
            out.append(segment if keep_strings else _blank_preserving_newlines(segment))
            i = j
            continue

        out.append(ch)
        i += 1

    return "".join(out)


def _classify_flag_negated_condition(raw_condition: str, flag_name: str) -> str:
    """Classify a Swift `#if` / `#elseif` condition with respect to `!<flag_name>`."""
    cond = raw_condition.split("//", 1)[0].strip()
    if re.fullmatch(rf"{re.escape(flag_name)}", cond):
        return "disabled_only"
    if "||" not in cond and re.search(rf"!\s*{re.escape(flag_name)}\b", cond):
        return "enabled"
    return "other"


def _iter_lines_with_flag_enabled(
    text: str, required_disabled_flags: tuple[str, ...]
) -> Iterator[tuple[int, str, bool]]:
    """Yield `(1-based line_no, raw_line, is_guarded_by_all_negated_flags)`."""
    stacks: dict[str, list[tuple[str, bool]]] = {flag: [] for flag in required_disabled_flags}
    for line_no, line in enumerate(text.splitlines(keepends=True), start=1):
        stripped = line.strip()
        if stripped.startswith("#if "):
            raw_cond = stripped[4:]
            for flag in required_disabled_flags:
                kind = _classify_flag_negated_condition(raw_cond, flag)
                stacks[flag].append((kind, kind == "enabled"))
            yield (line_no, line, False)
            continue
        if stripped.startswith("#elseif "):
            raw_cond = stripped[8:]
            for flag in required_disabled_flags:
                kind = _classify_flag_negated_condition(raw_cond, flag)
                if stacks[flag]:
                    stacks[flag][-1] = (kind, kind == "enabled")
            yield (line_no, line, False)
            continue
        if stripped.startswith("#else"):
            for flag in required_disabled_flags:
                if stacks[flag]:
                    prev_kind, _ = stacks[flag][-1]
                    stacks[flag][-1] = ("else", prev_kind == "disabled_only")
            yield (line_no, line, False)
            continue
        if stripped.startswith("#endif"):
            for flag in required_disabled_flags:
                if stacks[flag]:
                    stacks[flag].pop()
            yield (line_no, line, False)
            continue

        all_guarded = all(
            any(enabled for _, enabled in stacks[flag]) for flag in required_disabled_flags
        )
        yield (line_no, line, all_guarded)


def check_widgetkit_isolation(repo_root: Path) -> list[str]:
    """NR1: ChogumiWidgetsExtension target and ChogumiWidgets/ must never link/import/reference ChogumiNetRoute or ChogumiECHCore."""
    violations: list[str] = []

    pbx_path = repo_root / PBXPROJ_REL
    if not pbx_path.exists():
        violations.append(f"{PBXPROJ_REL}: missing Xcode project file")
    else:
        pbx_text = pbx_path.read_text(encoding="utf-8")
        # Collect UUIDs of any PBXBuildFile or XCSwiftPackageProductDependency referencing ChogumiNetRoute / ChogumiECHCore
        # so even comment-stripped references in ChogumiWidgetsExtension are caught.
        forbidden_pbx_uuids: dict[str, str] = {}
        for entry_match in re.finditer(
            r"^\s*([A-Za-z0-9]+)\b[^\n]*=\s*\{(?P<entry>[^}\n]*isa\s*=\s*(?:PBXBuildFile|XCSwiftPackageProductDependency);[^}\n]*)\};",
            pbx_text,
            re.MULTILINE,
        ):
            hit = NETROUTE_OR_ECH_RE.search(entry_match.group(0))
            if hit:
                forbidden_pbx_uuids[entry_match.group(1)] = hit.group(1)
        for entry_match in re.finditer(
            r"^\s*([A-Za-z0-9]+)\b[^\n]*=\s*\{\s*isa\s*=\s*XCSwiftPackageProductDependency;(?P<entry>[\s\S]*?)\n[ \t]*\};",
            pbx_text,
            re.MULTILINE,
        ):
            hit = NETROUTE_OR_ECH_RE.search(entry_match.group(0))
            if hit:
                forbidden_pbx_uuids[entry_match.group(1)] = hit.group(1)

        target_match = re.search(
            r"/\*\s*ChogumiWidgetsExtension\s*\*/\s*=\s*\{\s*isa\s*=\s*PBXNativeTarget;(?P<body>[\s\S]*?)\n[ \t]*\};",
            pbx_text,
        )
        if not target_match:
            violations.append(f"{PBXPROJ_REL}: missing PBXNativeTarget `ChogumiWidgetsExtension`")
        else:
            target_body = target_match.group("body")
            for match in NETROUTE_OR_ECH_RE.finditer(target_body):
                violations.append(
                    f"{PBXPROJ_REL}: `ChogumiWidgetsExtension` PBXNativeTarget must never reference or link `{match.group(1)}`"
                )
            for uuid, dep_name in forbidden_pbx_uuids.items():
                if re.search(rf"\b{re.escape(uuid)}\b", target_body) and not NETROUTE_OR_ECH_RE.search(target_body):
                    violations.append(
                        f"{PBXPROJ_REL}: `ChogumiWidgetsExtension` PBXNativeTarget references `{dep_name}` UUID `{uuid}`"
                    )

            phases_match = re.search(r"buildPhases\s*=\s*\((?P<phases>[\s\S]*?)\);", target_body)
            if phases_match:
                for phase_uuid in re.findall(r"^\s*([A-Za-z0-9]+)\b", phases_match.group("phases"), re.MULTILINE):
                    fw_phase = re.search(
                        rf"\b{re.escape(phase_uuid)}\b[^{{]*=\s*\{{\s*isa\s*=\s*PBXFrameworksBuildPhase;(?P<body>[\s\S]*?)\n[ \t]*\}};",
                        pbx_text,
                    )
                    if fw_phase:
                        fw_body = fw_phase.group("body")
                        for match in NETROUTE_OR_ECH_RE.finditer(fw_body):
                            violations.append(
                                f"{PBXPROJ_REL}: `ChogumiWidgetsExtension` Frameworks build phase must never link `{match.group(1)}`"
                            )
                        for uuid, dep_name in forbidden_pbx_uuids.items():
                            if re.search(rf"\b{re.escape(uuid)}\b", fw_body) and not NETROUTE_OR_ECH_RE.search(fw_body):
                                violations.append(
                                    f"{PBXPROJ_REL}: `ChogumiWidgetsExtension` Frameworks build phase references `{dep_name}` UUID `{uuid}`"
                                )

            cfg_list_match = re.search(r"buildConfigurationList\s*=\s*([A-Za-z0-9]+)\b", target_body)
            if cfg_list_match:
                cfg_list_uuid = cfg_list_match.group(1)
                cfg_list_block = re.search(
                    rf"\b{re.escape(cfg_list_uuid)}\b[^{{]*=\s*\{{\s*isa\s*=\s*XCConfigurationList;(?P<body>[\s\S]*?)\n[ \t]*\}};",
                    pbx_text,
                )
                if cfg_list_block:
                    cfgs_match = re.search(
                        r"buildConfigurations\s*=\s*\((?P<cfgs>[\s\S]*?)\);",
                        cfg_list_block.group("body"),
                    )
                    if cfgs_match:
                        for cfg_uuid in re.findall(r"^\s*([A-Za-z0-9]+)\b", cfgs_match.group("cfgs"), re.MULTILINE):
                            cfg_block = re.search(
                                rf"\b{re.escape(cfg_uuid)}\b[^{{]*=\s*\{{\s*isa\s*=\s*XCBuildConfiguration;(?P<body>[\s\S]*?)\n[ \t]*\}};",
                                pbx_text,
                            )
                            if cfg_block:
                                for match in NETROUTE_OR_ECH_RE.finditer(cfg_block.group("body")):
                                    violations.append(
                                        f"{PBXPROJ_REL}: `ChogumiWidgetsExtension` build configuration must never reference `{match.group(1)}`"
                                    )

        exception_blocks = re.findall(
            r"isa\s*=\s*PBXFileSystemSynchronizedBuildFileExceptionSet;[\s\S]*?\n[ \t]*\};",
            pbx_text,
        )
        for block in exception_blocks:
            if "ChogumiWidgetsExtension" in block and WIDGET_EXCEPTION_NETROUTE_RE.search(block):
                violations.append(
                    f"{PBXPROJ_REL}: `ChogumiWidgetsExtension` synchronized exception set must never include NetRoute or ChogumiECHCore files"
                )

    for path in swift_files(repo_root / "ChogumiWidgets"):
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        for line_no, line in iter_code_lines(text):
            match = NETROUTE_OR_ECH_RE.search(line)
            if match:
                violations.append(
                    f"{rel}:{line_no}: forbidden reference to `{match.group(1)}` in ChogumiWidgets (WidgetKit extension must remain isolated from network routing)"
                )

    return violations


def check_one_way_decoupling(repo_root: Path) -> list[str]:
    """NR2: Packages/ChogumiKit must never reference ChogumiNetRoute/ChogumiECHCore; inside Chogumi/, only allowed boundary directories may import ChogumiNetRoute."""
    violations: list[str] = []

    kit_pkg_path = repo_root / KIT_PACKAGE_REL
    if kit_pkg_path.exists():
        pkg_text = kit_pkg_path.read_text(encoding="utf-8")
        for line_no, line in iter_code_lines(pkg_text):
            match = NETROUTE_OR_ECH_RE.search(line)
            if match:
                violations.append(
                    f"{KIT_PACKAGE_REL}:{line_no}: `ChogumiKit` must never depend on or reference `{match.group(1)}`"
                )
        for line_no, literal in extract_string_literals(pkg_text):
            match = NETROUTE_OR_ECH_RE.search(literal)
            if match:
                violations.append(
                    f"{KIT_PACKAGE_REL}:{line_no}: `ChogumiKit` manifest must never reference `{match.group(1)}`"
                )

    for path in swift_files(
        repo_root / "Packages" / "ChogumiKit" / "Sources",
        repo_root / "Packages" / "ChogumiKit" / "Tests",
    ):
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        for line_no, line in iter_code_lines(text):
            match = NETROUTE_OR_ECH_RE.search(line)
            if match:
                violations.append(
                    f"{rel}:{line_no}: `ChogumiKit` must never import or reference `{match.group(1)}` (one-way decoupling)"
                )

    for path in swift_files(repo_root / "Chogumi"):
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        is_allowed_boundary = rel.startswith(ALLOWED_APP_NETROUTE_PREFIXES)
        for line_no, line in iter_code_lines(text):
            if ECH_CORE_TOKEN_RE.search(line):
                violations.append(
                    f"{rel}:{line_no}: app layer must never import or reference `ChogumiECHCore` directly (keep C-ABI encapsulated inside Packages/ChogumiNetRoute)"
                )
            if not is_allowed_boundary and NETROUTE_TOKEN_RE.search(line):
                violations.append(
                    f"{rel}:{line_no}: forbidden `ChogumiNetRoute` reference outside allowed boundary directories ({', '.join(ALLOWED_APP_NETROUTE_PREFIXES)})"
                )

    return violations


def check_fail_closed_native_proxy(repo_root: Path) -> list[str]:
    """NR3: Packages/ChogumiNetRoute/Sources must never set allowFailover = true (or non-false) and never use URLSession.shared."""
    violations: list[str] = []
    sources_root = repo_root / "Packages" / "ChogumiNetRoute" / "Sources"
    files = swift_files(sources_root)
    if not files:
        violations.append("Packages/ChogumiNetRoute/Sources: missing Swift source files")
        return violations

    for path in files:
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        masked = mask_swift(text, keep_strings=False)

        for match in ALLOW_FAILOVER_ASSIGN_RE.finditer(masked):
            rhs = match.group(1).strip()
            if rhs != "false":
                line_no = masked.count("\n", 0, match.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: ProxyConfiguration `allowFailover` must remain fail-closed (`false`), never `true` or dynamic (got `{rhs}`)"
                )

        for line_no, line in iter_code_lines(text):
            if URLSESSION_SHARED_RE.search(line):
                violations.append(
                    f"{rel}:{line_no}: forbidden `URLSession.shared` in ChogumiNetRoute (always use explicit configured sessions)"
                )

    builder_path = repo_root / PROXY_BUILDER_REL
    if not builder_path.exists():
        violations.append(f"{PROXY_BUILDER_REL}: missing ProxyConfigurationBuilder file")
    else:
        builder_code = mask_swift(strip_debug_blocks(builder_path.read_text(encoding="utf-8")), keep_strings=False)
        if not ALLOW_FAILOVER_FALSE_RE.search(builder_code):
            violations.append(
                f"{PROXY_BUILDER_REL}: ProxyConfigurationBuilder must explicitly lock `.allowFailover = false`"
            )

    return violations


def check_keychain_only_proxy_secrets(repo_root: Path) -> list[str]:
    """NR4: Zero UserDefaults/JSON secret persistence; KeychainProxyCredentialStore must use ThisDeviceOnly with zero plaintext file fallback."""
    violations: list[str] = []

    for path in swift_files(repo_root / "Packages" / "ChogumiNetRoute" / "Sources"):
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        for line_no, line in iter_code_lines(text):
            if USER_DEFAULTS_RE.search(line):
                violations.append(
                    f"{rel}:{line_no}: forbidden `UserDefaults` / `@AppStorage` in ChogumiNetRoute (use FileNetRouteConfigStore for non-secrets and KeychainProxyCredentialStore for secrets)"
                )

    storage_path = repo_root / NETROUTE_STORAGE_REL
    if not storage_path.exists():
        violations.append(f"{NETROUTE_STORAGE_REL}: missing NetRouteStorage file")
    else:
        storage_text = storage_path.read_text(encoding="utf-8")
        prod_with_strings = mask_swift(strip_debug_blocks(storage_text), keep_strings=True)
        prod_no_strings = mask_swift(strip_debug_blocks(storage_text), keep_strings=False)

        persisted_matches = list(
            re.finditer(
                r"\bstruct\s+(NetRoutePersistedConfig|PersistedNetRouteConfig)\b[^{]*\{",
                prod_with_strings,
            )
        )
        if not persisted_matches:
            violations.append(
                f"{NETROUTE_STORAGE_REL}: missing `NetRoutePersistedConfig` struct for non-secret JSON persistence"
            )
        for match in persisted_matches:
            struct_name = match.group(1)
            block = _extract_brace_block(prod_with_strings, match.end() - 1)
            secret_hit = SECRET_FIELD_RE.search(block)
            if secret_hit:
                violations.append(
                    f"{NETROUTE_STORAGE_REL}: `{struct_name}` must never store proxy secrets (found `{secret_hit.group(0)}`)"
                )

        file_store_match = re.search(
            r"\b(?:class|struct|actor)\s+FileNetRouteConfigStore\b[^{]*\{",
            prod_with_strings,
        )
        if not file_store_match:
            violations.append(f"{NETROUTE_STORAGE_REL}: missing `FileNetRouteConfigStore` declaration")
        else:
            file_store_block = _extract_brace_block(prod_with_strings, file_store_match.end() - 1)
            secret_hit = SECRET_FIELD_RE.search(file_store_block) or PROXY_CREDENTIALS_TYPE_RE.search(
                file_store_block
            )
            if secret_hit:
                violations.append(
                    f"{NETROUTE_STORAGE_REL}: `FileNetRouteConfigStore` must never touch proxy credentials (found `{secret_hit.group(0)}`)"
                )

        keychain_match = re.search(
            r"\b(?:class|struct|actor)\s+KeychainProxyCredentialStore\b[^{]*\{",
            prod_no_strings,
        )
        if not keychain_match:
            violations.append(f"{NETROUTE_STORAGE_REL}: missing `KeychainProxyCredentialStore` declaration")
        else:
            kc_block = _extract_brace_block(prod_no_strings, keychain_match.end() - 1)
            accessible_values = SEC_ACCESSIBLE_VALUE_RE.findall(kc_block)
            if not accessible_values or not any(val.endswith("ThisDeviceOnly") for val in accessible_values):
                violations.append(
                    f"{NETROUTE_STORAGE_REL}: `KeychainProxyCredentialStore` must specify a `ThisDeviceOnly` kSecAttrAccessible policy"
                )
            for val in accessible_values:
                if not val.endswith("ThisDeviceOnly"):
                    violations.append(
                        f"{NETROUTE_STORAGE_REL}: `KeychainProxyCredentialStore` uses non-`ThisDeviceOnly` Keychain accessibility `kSecAttrAccessible{val}`"
                    )
            for pattern, label in KEYCHAIN_FALLBACK_PATTERNS:
                if pattern.search(kc_block):
                    violations.append(
                        f"{NETROUTE_STORAGE_REL}: `KeychainProxyCredentialStore` must have zero plaintext file fallback (found `{label}`)"
                    )

    models_path = repo_root / NETROUTE_MODELS_REL
    if not models_path.exists():
        violations.append(f"{NETROUTE_MODELS_REL}: missing NetRouteModels file")
    else:
        models_with_strings = mask_swift(
            strip_debug_blocks(models_path.read_text(encoding="utf-8")), keep_strings=True
        )
        for struct_name in ("ProxyConfig", "ProxyDraftNonSecret"):
            match = re.search(rf"\bstruct\s+{struct_name}\b[^{{]*\{{", models_with_strings)
            if not match:
                violations.append(f"{NETROUTE_MODELS_REL}: missing `{struct_name}` non-secret struct")
                continue
            block = _extract_brace_block(models_with_strings, match.end() - 1)
            secret_hit = SECRET_FIELD_RE.search(block)
            if secret_hit:
                violations.append(
                    f"{NETROUTE_MODELS_REL}: `{struct_name}` is persisted to JSON and must never include secret field `{secret_hit.group(0)}`"
                )

    return violations


def check_zero_mirror_v1(repo_root: Path) -> list[str]:
    """NR5: SettingsNetworkView.swift and Packages/ChogumiNetRoute/Sources/ must contain zero mirror UI or dead mirror code in v1."""
    violations: list[str] = []
    targets: list[Path] = []

    network_view_path = repo_root / SETTINGS_NETWORK_VIEW_REL
    if not network_view_path.exists():
        violations.append(f"{SETTINGS_NETWORK_VIEW_REL}: missing SettingsNetworkView file")
    else:
        targets.append(network_view_path)

    targets.extend(swift_files(repo_root / "Packages" / "ChogumiNetRoute" / "Sources"))

    for path in targets:
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        for line_no, line in enumerate(text.splitlines(), start=1):
            for pattern, label in MIRROR_FORBIDDEN_PATTERNS:
                if pattern.search(line):
                    violations.append(
                        f"{rel}:{line_no}: forbidden mirror token `{label}` in v1 (mirror UI and dead mirror code are out of scope for v1)"
                    )

    return violations


def check_go_ech_core(repo_root: Path) -> list[str]:
    """NR6: Go ECH core must enforce bgm.tv / *.bgm.tv host allowlist, fail-closed TLS ECH, and zero InsecureSkipVerify: true in production .go files."""
    violations: list[str] = []

    engine_path = repo_root / GO_ECH_ENGINE_REL
    if not engine_path.exists():
        violations.append(f"{GO_ECH_ENGINE_REL}: missing Go ECH engine source file")
    else:
        engine_code = mask_go(engine_path.read_text(encoding="utf-8"), keep_strings=True)

        allowed_match = re.search(r"\bfunc\s+AllowedHost\s*\([^)]*\)[^{]*\{", engine_code)
        if not allowed_match:
            violations.append(f"{GO_ECH_ENGINE_REL}: missing `AllowedHost` host allowlist function")
        else:
            allowed_block = _extract_brace_block(engine_code, allowed_match.end() - 1)
            if '"bgm.tv"' not in allowed_block or '".bgm.tv"' not in allowed_block:
                violations.append(
                    f'{GO_ECH_ENGINE_REL}: `AllowedHost` must restrict hosts strictly to `"bgm.tv"` and `".bgm.tv"`'
                )

        validate_match = re.search(r"\bfunc\s+ValidateURL\s*\([^)]*\)[^{]*\{", engine_code)
        if not validate_match:
            violations.append(f"{GO_ECH_ENGINE_REL}: missing `ValidateURL` URL scope validator")
        else:
            validate_block = _extract_brace_block(engine_code, validate_match.end() - 1)
            if '"https"' not in validate_block:
                violations.append(f'{GO_ECH_ENGINE_REL}: `ValidateURL` must enforce `"https"` scheme')
            if "AllowedHost(" not in validate_block:
                violations.append(f"{GO_ECH_ENGINE_REL}: `ValidateURL` must invoke `AllowedHost(...)`")

        rt_match = re.search(r"\bfunc\s*\([^)]*\)\s*RoundTrip\s*\([^)]*\)[^{]*\{", engine_code)
        if not rt_match:
            violations.append(f"{GO_ECH_ENGINE_REL}: missing `Engine.RoundTrip` method")
        else:
            rt_block = _extract_brace_block(engine_code, rt_match.end() - 1)
            if "ValidateURL(" not in rt_block:
                violations.append(
                    f"{GO_ECH_ENGINE_REL}: `Engine.RoundTrip` must enforce `ValidateURL(...)` before dialing"
                )

    edges_path = repo_root / GO_ECH_EDGES_REL
    if not edges_path.exists():
        violations.append(f"{GO_ECH_EDGES_REL}: missing Go ECH edges source file")
    else:
        edges_code = mask_go(edges_path.read_text(encoding="utf-8"), keep_strings=False)
        handshake_match = re.search(r"\bfunc\s*\([^)]*\)\s*handshake\s*\([^)]*\)[^{]*\{", edges_code)
        if not handshake_match:
            violations.append(f"{GO_ECH_EDGES_REL}: missing `upstream.handshake` method")
        else:
            handshake_block = _extract_brace_block(edges_code, handshake_match.end() - 1)
            tls_cfg_matches = list(re.finditer(r"&tls\.Config\s*\{", handshake_block))
            if not tls_cfg_matches:
                violations.append(f"{GO_ECH_EDGES_REL}: `handshake` must construct `&tls.Config{{...}}`")
            else:
                for tls_cfg_match in tls_cfg_matches:
                    tls_cfg_block = _extract_brace_block(handshake_block, tls_cfg_match.end() - 1)
                    if not re.search(r"\bEncryptedClientHelloConfigList\s*:", tls_cfg_block):
                        violations.append(
                            f"{GO_ECH_EDGES_REL}: `&tls.Config` in `handshake` must enforce fail-closed `EncryptedClientHelloConfigList`"
                        )
                    if not re.search(r"\bMinVersion\s*:\s*tls\.VersionTLS13\b", tls_cfg_block):
                        violations.append(
                            f"{GO_ECH_EDGES_REL}: `&tls.Config` in `handshake` must lock `MinVersion: tls.VersionTLS13`"
                        )

    prod_go_files = go_files(repo_root / "Packages" / "ChogumiNetRoute" / "go", include_tests=False)
    for path in prod_go_files:
        rel = rel_path(path, repo_root)
        masked = mask_go(path.read_text(encoding="utf-8"), keep_strings=False)
        for match in GO_INSECURE_SKIP_VERIFY_RE.finditer(masked):
            rhs = match.group(1).strip()
            if rhs != "false":
                line_no = masked.count("\n", 0, match.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: forbidden `InsecureSkipVerify: true` (or non-false override `{rhs}`) in production Go code"
                )

    return violations


def check_permissions_and_build_gating(repo_root: Path) -> list[str]:
    """NR7: Bind proxy permissions and compile-time routing to the package channel."""
    violations: list[str] = []

    plist_path = repo_root / INFO_PLIST_REL
    if not plist_path.exists():
        violations.append(f"{INFO_PLIST_REL}: missing Info.plist")
    else:
        try:
            plist_data = plistlib.loads(plist_path.read_bytes())
        except Exception as exc:
            violations.append(f"{INFO_PLIST_REL}: invalid plist ({exc})")
            plist_data = {}
        usage = plist_data.get("NSLocalNetworkUsageDescription")
        if not isinstance(usage, str) or not usage.strip():
            violations.append(
                f"{INFO_PLIST_REL}: missing non-empty `NSLocalNetworkUsageDescription` for LAN proxy support"
            )

    for rel in (BASE_XCCONFIG_REL, PBXPROJ_REL):
        path = repo_root / rel
        if path.exists() and OBSOLETE_APP_CHANNEL_FLAG in path.read_text(encoding="utf-8"):
            violations.append(f"{rel}: remove the parallel App-only {OBSOLETE_APP_CHANNEL_FLAG} channel")

    package_path = repo_root / NETROUTE_PACKAGE_REL
    if not package_path.exists():
        violations.append(f"{NETROUTE_PACKAGE_REL}: missing Package.swift")
    else:
        package_code = mask_swift(package_path.read_text(encoding="utf-8"), keep_strings=True)
        for token in (
            'environment["CHOGUMI_NETWORK_CHANNEL"]',
            'includeECHCoreBinary',
            '.define("CHOGUMI_DISABLE_DIRECT_ECH")',
            '.define("CHOGUMI_DISABLE_NETWORK_ROUTING")',
            'swiftSettings: strict + channelSettings',
        ):
            if token not in package_code:
                violations.append(f"{NETROUTE_PACKAGE_REL}: missing package channel binding `{token}`")

    cap_path = repo_root / NETROUTE_CAPABILITIES_REL
    if not cap_path.exists():
        violations.append(f"{NETROUTE_CAPABILITIES_REL}: missing NetworkRouteCapabilities.swift")
    else:
        cap_code = mask_swift(cap_path.read_text(encoding="utf-8"), keep_strings=False)
        if not IF_DISABLE_DIRECT_ECH_RE.search(cap_code):
            violations.append(
                f"{NETROUTE_CAPABILITIES_REL}: must gate `CHOGUMI_DISABLE_DIRECT_ECH` with `#if` / `#elseif`"
            )
        if not IF_DISABLE_NETROUTE_RE.search(cap_code):
            violations.append(
                f"{NETROUTE_CAPABILITIES_REL}: must gate `CHOGUMI_DISABLE_NETWORK_ROUTING` with `#if` / `#elseif`"
            )

    ech_engine_path = repo_root / DIRECT_ECH_ENGINE_REL
    if not ech_engine_path.exists():
        violations.append(f"{DIRECT_ECH_ENGINE_REL}: missing DirectECHEngine.swift")
    else:
        ech_code = mask_swift(ech_engine_path.read_text(encoding="utf-8"), keep_strings=False)
        for line_no, line, is_gated in _iter_lines_with_flag_enabled(
            ech_code,
            ("CHOGUMI_DISABLE_DIRECT_ECH", "CHOGUMI_DISABLE_NETWORK_ROUTING"),
        ):
            if IMPORT_ECH_CORE_RE.match(line) and not is_gated:
                violations.append(
                    f"{DIRECT_ECH_ENGINE_REL}:{line_no}: `import ChogumiECHCore` must be gated by `#if !CHOGUMI_DISABLE_DIRECT_ECH && !CHOGUMI_DISABLE_NETWORK_ROUTING`"
                )

    return violations


def check_middle_dots_and_test_determinism(repo_root: Path) -> list[str]:
    """NR8: Zero banned middle dots in ChogumiNetRoute Sources/Tests & SettingsNetworkView.swift, and zero Task.sleep in ChogumiNetRoute Tests."""
    violations: list[str] = []

    dot_targets = (
        swift_files(
            repo_root / "Packages" / "ChogumiNetRoute" / "Sources",
            repo_root / "Packages" / "ChogumiNetRoute" / "Tests",
        )
    )
    network_view_path = repo_root / SETTINGS_NETWORK_VIEW_REL
    if network_view_path.exists():
        dot_targets.append(network_view_path)

    for path in dot_targets:
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        for line_no, line in enumerate(text.splitlines(), start=1):
            hit = next((ch for ch in FORBIDDEN_MIDDLE_DOTS if ch in line), None)
            if hit is not None:
                violations.append(
                    f"{rel}:{line_no}: forbidden middle dot U+{ord(hit):04X} (use spacing or explicit punctuation instead)"
                )

    for path in swift_files(repo_root / "Packages" / "ChogumiNetRoute" / "Tests"):
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        for line_no, line in iter_code_lines(text):
            if TASK_SLEEP_RE.search(line):
                violations.append(
                    f"{rel}:{line_no}: forbidden `Task.sleep` in ChogumiNetRoute tests (use deterministic clocks or continuations)"
                )

    return violations


def check_about_go_attribution(repo_root: Path) -> list[str]:
    """NR9: Go attribution follows the capability exported by the compiled package."""
    about_path = repo_root / SETTINGS_ABOUT_VIEW_REL
    if not about_path.exists():
        return [f"{SETTINGS_ABOUT_VIEW_REL}: missing SettingsAboutView.swift"]

    prod_code = mask_swift(
        strip_debug_blocks(about_path.read_text(encoding="utf-8")), keep_strings=True
    )
    violations: list[str] = []
    for name, fallback in (("resolvedLicenses", "licenses"), ("resolvedThirdPartyNotices", "thirdPartyNotices")):
        match = re.search(rf"\bvar\s+{name}\b[^{{]*\{{", prod_code)
        block = _extract_brace_block(prod_code, match.end() - 1) if match else ""
        gate = re.search(
            r"guard\s+container\.netRouteController\.capabilities\.allowsDirectECH\s+else\s*\{"
            rf"\s*return\s+SettingsAboutCatalog\.{fallback}\s*\}}",
            block,
        )
        markers = ("Go Standard Library", "BSD-3-Clause")
        if gate is None or any(marker not in block[gate.end():] for marker in markers):
            violations.append(f"{SETTINGS_ABOUT_VIEW_REL}: `{name}` must gate Go attribution by package `allowsDirectECH`")
    return violations


REQUIRED_PROBE_PATHS: tuple[str, ...] = (
    '"/v0/episodes?subject_id=1&limit=1"',
    '"/p1/channels/2/tags?limit=1"',
    '"/pic/user/l/icon.jpg"',
)
FORBIDDEN_REPORT_PARAM_RE = re.compile(
    r"\b(?:AccountSession|SignedInAccount|ProxyConfig|ProxyDraft|ProxyCredentials|"
    r"DiagnosticLocalSessionSnapshot|username|password|accessToken|refreshToken|cookie|uid|userID)\b",
    re.IGNORECASE,
)
FORBIDDEN_PROBER_AUTH_MUTATION_RE = re.compile(
    r"\b(?:refreshSession|clearSession|saveSession|deleteSession|TokenRefresher)\b"
)
FORBIDDEN_READONLY_AUTH_MUTATION_RE = re.compile(
    r"\b(?:refreshSession|clearSession|saveSession|clearWebCookie)\b|sealedWebCookie\s*="
)
FAILURE_NOTICES_POST_RE = re.compile(r"\bfailureNotices\.post\b")


def check_diagnostic_contract_and_redaction(repo_root: Path) -> list[str]:
    """NR10: Lock verified 4-site probe endpoints, read-only auth check & token-rotation guard, signature-isolated report redaction, and in-place copy UX."""
    violations: list[str] = []

    models_path = repo_root / NETROUTE_MODELS_REL
    if not models_path.exists():
        violations.append(f"{NETROUTE_MODELS_REL}: missing NetRouteModels.swift")
    else:
        models_code = mask_swift(
            strip_debug_blocks(models_path.read_text(encoding="utf-8")), keep_strings=True
        )
        target_match = re.search(r"\benum\s+HostProbeTarget\b[^{]*\{", models_code)
        if not target_match:
            violations.append(f"{NETROUTE_MODELS_REL}: missing `HostProbeTarget` enum")
        else:
            target_block = _extract_brace_block(models_code, target_match.end() - 1)
            for required_path in REQUIRED_PROBE_PATHS:
                if required_path not in target_block:
                    violations.append(
                        f"{NETROUTE_MODELS_REL}: `HostProbeTarget` must probe verified real endpoint {required_path}"
                    )

    diag_path = repo_root / NETROUTE_DIAGNOSTICS_REL
    if not diag_path.exists():
        violations.append(f"{NETROUTE_DIAGNOSTICS_REL}: missing NetworkDiagnostics.swift")
    else:
        diag_no_strings = mask_swift(
            strip_debug_blocks(diag_path.read_text(encoding="utf-8")), keep_strings=False
        )
        if not re.search(r"\bfunc\s+diagnoseNetwork\s*\(", diag_no_strings):
            violations.append(f"{NETROUTE_DIAGNOSTICS_REL}: missing pure `diagnoseNetwork(...)` verdict function")
        report_sig = re.search(r"\bfunc\s+formatDiagnosticReport\s*\((?P<params>[^)]*)\)", diag_no_strings)
        if not report_sig:
            violations.append(
                f"{NETROUTE_DIAGNOSTICS_REL}: missing signature-isolated `formatDiagnosticReport(...)` function"
            )
        else:
            bad_param = FORBIDDEN_REPORT_PARAM_RE.search(report_sig.group("params"))
            if bad_param:
                violations.append(
                    f"{NETROUTE_DIAGNOSTICS_REL}: `formatDiagnosticReport` signature must never accept identity/secret/proxy parameter `{bad_param.group(0)}`"
                )

    prober_path = repo_root / NETROUTE_PROBER_REL
    if not prober_path.exists():
        violations.append(f"{NETROUTE_PROBER_REL}: missing ConnectivityProber.swift")
    else:
        prober_with_strings = mask_swift(
            strip_debug_blocks(prober_path.read_text(encoding="utf-8")), keep_strings=True
        )
        prober_no_strings = mask_swift(
            strip_debug_blocks(prober_path.read_text(encoding="utf-8")), keep_strings=False
        )
        if '"https://api.bgm.tv/v0/me"' not in prober_with_strings:
            violations.append(
                f'{NETROUTE_PROBER_REL}: `DefaultNetRouteProber` must verify OAuth token against `"https://api.bgm.tv/v0/me"`'
            )
        if not re.search(
            r"latestSession\s*==\s*currentSession\s*&&\s*latestToken\s*==\s*currentToken",
            prober_no_strings,
        ):
            violations.append(
                f"{NETROUTE_PROBER_REL}: `checkAuth` must guard against in-flight same-session token rotation via `latestSession == currentSession && latestToken == currentToken`"
            )
        mut_hit = FORBIDDEN_PROBER_AUTH_MUTATION_RE.search(prober_no_strings)
        if mut_hit:
            violations.append(
                f"{NETROUTE_PROBER_REL}: diagnostic auth probe must remain strictly read-only (forbidden `{mut_hit.group(0)}`)"
            )

    web_repo_path = repo_root / WEB_SESSION_REPO_REL
    if not web_repo_path.exists():
        violations.append(f"{WEB_SESSION_REPO_REL}: missing WebSessionRepository.swift")
    else:
        repo_no_strings = mask_swift(
            strip_debug_blocks(web_repo_path.read_text(encoding="utf-8")), keep_strings=False
        )
        for fn_name in ("localStatus", "readLocalAuthDiagnosticSnapshot"):
            fn_match = re.search(rf"\bfunc\s+{fn_name}\s*\([^{{]*\{{", repo_no_strings)
            if not fn_match:
                violations.append(
                    f"{WEB_SESSION_REPO_REL}: missing read-only `{fn_name}(...)` diagnostic method"
                )
                continue
            fn_block = _extract_brace_block(repo_no_strings, fn_match.end() - 1)
            mut_hit = FORBIDDEN_READONLY_AUTH_MUTATION_RE.search(fn_block)
            if mut_hit:
                violations.append(
                    f"{WEB_SESSION_REPO_REL}: `{fn_name}` must remain strictly read-only and never mutate or clear stored credentials (`{mut_hit.group(0)}`)"
                )

    view_path = repo_root / SETTINGS_NETWORK_VIEW_REL
    if not view_path.exists():
        violations.append(f"{SETTINGS_NETWORK_VIEW_REL}: missing SettingsNetworkView.swift")
    else:
        view_no_strings = mask_swift(
            strip_debug_blocks(view_path.read_text(encoding="utf-8")), keep_strings=False
        )
        for required_token in (
            "DiagnosticVerdictCardView",
            "formatDiagnosticReport(",
            "UIPasteboard.general.string",
        ):
            if required_token not in view_no_strings:
                violations.append(
                    f"{SETTINGS_NETWORK_VIEW_REL}: missing `{required_token}` for diagnostic verdict & in-place report copy"
                )
        if FAILURE_NOTICES_POST_RE.search(view_no_strings):
            violations.append(
                f"{SETTINGS_NETWORK_VIEW_REL}: forbidden `failureNotices.post` in network settings (diagnostic copy must flip button label in-place without toast)"
            )

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    violations.extend(check_widgetkit_isolation(repo_root))
    violations.extend(check_one_way_decoupling(repo_root))
    violations.extend(check_fail_closed_native_proxy(repo_root))
    violations.extend(check_keychain_only_proxy_secrets(repo_root))
    violations.extend(check_zero_mirror_v1(repo_root))
    violations.extend(check_go_ech_core(repo_root))
    violations.extend(check_permissions_and_build_gating(repo_root))
    violations.extend(check_middle_dots_and_test_determinism(repo_root))
    violations.extend(check_about_go_attribution(repo_root))
    violations.extend(check_diagnostic_contract_and_redaction(repo_root))
    return violations


def main() -> int:
    return format_violations("netroute", run())


if __name__ == "__main__":
    sys.exit(main())
