"""Static architecture, security, and iOS 26 UI contract guards for App Update (AU1 to AU7)."""

from __future__ import annotations

import plistlib
import re
import sys
from pathlib import Path
from typing import Iterable, Tuple

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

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

MODEL_DIR_REL = "Packages/ChogumiKit/Sources/ChogumiModel"
APP_UPDATE_MODELS_REL = "Packages/ChogumiKit/Sources/ChogumiModel/AppUpdateModels.swift"
RELEASE_ENDPOINTS_REL = "Packages/ChogumiKit/Sources/ChogumiNetwork/ReleaseEndpoints.swift"
RELEASE_API_REL = "Packages/ChogumiKit/Sources/ChogumiNetwork/ReleaseAPI.swift"
APP_UPDATES_REL = "Packages/ChogumiKit/Sources/ChogumiData/AppUpdates.swift"
SETTINGS_SCREEN_REL = "Chogumi/Features/Settings/SettingsScreen.swift"
SETTINGS_UPDATE_VIEW_REL = "Chogumi/Features/Settings/SettingsUpdateView.swift"
INFO_PLIST_REL = "Chogumi/Info.plist"
KIT_PACKAGE_REL = "Packages/ChogumiKit/Package.swift"
PBXPROJ_REL = "Chogumi.xcodeproj/project.pbxproj"

REQUIRED_FIXED_FILES: Tuple[Tuple[str, str], ...] = (
    (APP_UPDATE_MODELS_REL, "缺少待落地的更新模块文件 AppUpdateModels.swift (AU1)"),
    (RELEASE_ENDPOINTS_REL, "缺少待落地的更新模块文件 ReleaseEndpoints.swift (AU3)"),
    (RELEASE_API_REL, "缺少待落地的更新模块文件 ReleaseAPI.swift (AU3)"),
    (APP_UPDATES_REL, "缺少待落地的更新模块文件 AppUpdates.swift (AU6)"),
    (SETTINGS_SCREEN_REL, "缺少设置主屏文件 SettingsScreen.swift (AU4)"),
    (SETTINGS_UPDATE_VIEW_REL, "缺少待落地的更新模块文件 SettingsUpdateView.swift (AU4)"),
    (INFO_PLIST_REL, "缺少应用配置文件 Info.plist (AU5)"),
)

DOMAIN_TYPES: Tuple[Tuple[str, str], ...] = (
    ("struct", "AppRelease"),
    ("enum", "UpdateCheckInterval"),
    ("enum", "ManualUpdateCheck"),
    ("enum", "UpdateDownloadState"),
)

DOMAIN_FUNCTIONS: Tuple[str, ...] = (
    "updateOfferOf",
    "updateCheckDue",
    "releaseNotesTextOf",
)

PARALLEL_MODEL_NAMES_RE = re.compile(
    r"\b(?:struct|enum|class|actor|typealias)\s+"
    r"(AppRelease|UpdateCheckInterval|ManualUpdateCheck|UpdateDownloadState|"
    r"AppUpdateRelease|AppUpdateInterval|UpdateInterval|UpdateDownload)\b"
)
PARALLEL_FUNC_RE = re.compile(
    r"\bfunc\s+(updateOfferOf|updateCheckDue|releaseNotesTextOf|"
    r"stripReleaseMarkdown|cleanReleaseNotes|parseReleaseNotesMarkdown)\s*\("
)
PARALLEL_MD_STRIP_RE = re.compile(
    r'replacingOccurrences\s*\(\s*of\s*:\s*"(?:\*\*|__|#\{1,6\})"'
)
CRLF_TWO_STEP_TRIM_RE = re.compile(
    r"\.\s*(?:removeLast|dropLast|removeFirst|dropFirst)\s*\(\s*2\s*\)"
)

NETROUTE_OR_ECH_RE = re.compile(r"\b(ChogumiNetRoute|ChogumiECHCore)\b")
WIDGET_FORBIDDEN_UPDATE_RE = re.compile(
    r"\b(ChogumiNetRoute|ChogumiECHCore|AppUpdates|ReleaseAPI|ReleaseEndpoints|AppUpdateSheet|SettingsUpdateView)\b"
)

JSON_SERIALIZATION_RE = re.compile(r"\bJSONSerialization\b")
NSNUMBER_IS_BOOL_RE = re.compile(r"\bis\s+Bool\b")
JSON_DECODER_RE = re.compile(r"\bJSONDecoder\b")
AUTH_OR_COOKIE_HEADER_LITERAL_RE = re.compile(
    r"^(?:authorization|cookie|set-cookie|x-auth-token)$", re.IGNORECASE
)
AUTH_TOKEN_CODE_RE = re.compile(
    r"\b(?:TokenStore|BgmSession|authorizationHeader|cookieHeader)\b"
)
BEARER_LITERAL_RE = re.compile(r"\bBearer\b|\bchii_auth\b", re.IGNORECASE)
NON_NIL_HEADER_SET_RE = re.compile(
    r'\.\s*(?:setValue|addValue)\s*\(\s*(?!nil\b)[^,]+,\s*forHTTPHeaderField\s*:\s*"(Authorization|Cookie)"',
    re.IGNORECASE,
)
DEFENSIVE_NIL_HEADER_CLEAR_RE = re.compile(
    r'\.\s*setValue\s*\(\s*nil\s*,\s*forHTTPHeaderField\s*:\s*"(?:Authorization|Cookie)"\s*\)',
    re.IGNORECASE,
)

NAV_STACK_RE = re.compile(r"\bNavigationStack\b")
DUP_FAILURE_HOST_RE = re.compile(r"\.failureNoticeHost\s*\(")
SOFT_TOP_EDGE_RE = re.compile(
    r"\.scrollEdgeEffectStyle\s*\(\s*\.soft\s*,\s*for\s*:\s*\.top\s*\)"
)
NON_EMPTY_NAV_TITLE_RE = re.compile(r"\.navigationTitle\s*\(")
EMPTY_NAV_TITLE_RE = re.compile(
    r"\.navigationTitle\s*\(\s*(?:"
    r'(?:"""[ \t\r\n]*"""|#*"[ \t\r\n]*"#*)'
    r'|(?:SwiftUI\.)?Text\s*\(\s*(?:verbatim\s*:\s*)?(?:"""[ \t\r\n]*"""|#*"[ \t\r\n]*"#*)\s*\)'
    r'|LocalizedStringKey\s*\(\s*(?:"""[ \t\r\n]*"""|#*"[ \t\r\n]*"#*)\s*\)'
    r")\s*\)"
)
ASYNC_CONTAINER_UPDATE_RE = re.compile(
    r"\b(?:container|model|viewModel)\.update[A-Z]\w*\s*\("
)
DIRECT_PREFS_SET_RE = re.compile(
    r"\bpreferencesRepository\.set[A-Z]\w*\s*\("
)
SYNC_SELECT_CALL_RE = re.compile(
    r"\b(?:container|model|viewModel)\.select[A-Z]\w*\s*\("
)
CAPTURED_BINDING_PARAM_FUNC_RE = re.compile(
    r"\bfunc\s+\w*Binding\s*\(\s*(?:[A-Za-z_]\w*\s+)?(?:current|snapshot|isCurrentlyOn)\b"
)
DISTINCT_BINDING_CALL_RE = re.compile(
    r"\bUpdateSettingsControlBindings\.distinctBinding\s*\("
)
LIVE_GETTER_SOURCE_RE = re.compile(
    r"\b(?:preferences|container\.preferences|model|viewModel)\."
)
SETTINGS_UPDATE_ENTRY_MARKER_RE = re.compile(
    r'(?:\bsettingsUpdates?\b|\bopenUpdateSettings\b|"版本更新"|"检查更新"|"更新")'
)

ICON_MARKERS: Tuple[str, ...] = (
    "Image(systemName:",
    "systemImage:",
    "Image(",
    "Label(",
    "SwiftUI.Label",
)
PRIMARY_BUTTON_RE = re.compile(r"\bChogumiPrimaryButton\b")
SECONDARY_BUTTON_RE = re.compile(r"\bChogumiSecondaryButton\b")
INTERACTIVE_DISMISS_RE = re.compile(r"\.interactiveDismissDisabled\s*\(")
INTERACTIVE_DISMISS_FALSE_RE = re.compile(
    r"\.interactiveDismissDisabled\s*\(\s*false\s*\)"
)
NATIVE_SHARE_API_RE = re.compile(r"\b(?:UIActivityViewController|ShareLink)\b")

FORBIDDEN_SIDELOADER_SCHEMES: Tuple[str, ...] = (
    "altstore",
    "sidestore",
    "feather",
    "trollstore",
    "esign",
    "scarlet",
    "gbox",
    "sideloadly",
    "apple-magnifier",
)

IMPORT_CRYPTOKIT_RE = re.compile(r"^\s*import\s+CryptoKit\b", re.MULTILINE)
SHA256_TOKEN_RE = re.compile(r"\bSHA256\b")
PART_STAGING_RE = re.compile(
    r'(?:\.part"|appendingPathExtension\s*\(\s*"part"\s*\))'
)
ASYNC_SERIAL_LOCK_RE = re.compile(r"\bAsyncSerialLock\b")
ATTEMPT_ISOLATION_RE = re.compile(
    r"\b(?:UUID|NSLock|OSAllocatedUnfairLock|attemptID|activeAttempt|attemptLock)\b"
)

FORBIDDEN_MIDDLE_DOTS: Tuple[str, ...] = (
    "\u00B7",
    "\u2022",
    "\u30FB",
    "\u22C5",
    "\u2219",
    "\u2027",
    "\uFF65",
)
ESCAPED_MIDDLE_DOT_RE = re.compile(
    r"\\u\{\s*(?:0*B7|2022|30FB|22C5|2219|2027|FF65)\s*\}", re.IGNORECASE
)
ROUNDED_FONT_RE = re.compile(
    r"(?:\bdesign\s*:\s*\.rounded\b|\.fontDesign\s*\(\s*\.rounded\s*\)|\bFont\.Design\.rounded\b)"
)
RAW_RGB_RE = re.compile(r"\b(?:UI)?Color\s*\(\s*(?:[^)]*,\s*)?red\s*:")


def _extract_delimited_span(
    code: str, open_idx: int, open_ch: str, close_ch: str
) -> Tuple[int, int]:
    """Return `(open_idx, close_idx)` for balanced `open_ch ... close_ch` on masked `code`."""
    depth = 0
    n = len(code)
    for idx in range(open_idx, n):
        ch = code[idx]
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return (open_idx, idx)
    return (open_idx, n - 1)


def _find_app_update_sheet_files(repo_root: Path) -> list[Path]:
    candidates = swift_files(
        repo_root / "Chogumi",
        repo_root / "Packages" / "ChogumiKit" / "Sources" / "ChogumiUI",
    )
    return [p for p in candidates if p.name == "AppUpdateSheet.swift"]


def _find_update_settings_extra_files(repo_root: Path) -> list[Path]:
    candidates = swift_files(
        repo_root / "Chogumi",
        repo_root / "Packages" / "ChogumiKit" / "Sources",
    )
    return [p for p in candidates if p.name.startswith("UpdateSettings") and p.suffix == ".swift"]


def check_required_files(repo_root: Path) -> list[str]:
    """Ensure all mandatory App Update module files exist (never silently skip missing files)."""
    violations: list[str] = []
    for rel, reason in REQUIRED_FIXED_FILES:
        if not (repo_root / rel).is_file():
            violations.append(f"{rel}: {reason}")

    sheet_files = _find_app_update_sheet_files(repo_root)
    if not sheet_files:
        violations.append(
            "Chogumi/Shell/AppUpdateSheet.swift: 缺少待落地的更新模块文件 AppUpdateSheet.swift (AU5)"
        )
    elif len(sheet_files) > 1:
        joined = ", ".join(rel_path(p, repo_root) for p in sheet_files)
        violations.append(
            f"AppUpdateSheet.swift: duplicate definitions found ({joined}); keep a single source of truth (AU5)"
        )
    return violations


def check_au1_domain_ssot(repo_root: Path) -> list[str]:
    """AU1: Domain types & pure functions live solely in ChogumiModel/AppUpdateModels.swift; CRLF-safe releaseNotesTextOf."""
    violations: list[str] = []
    models_path = repo_root / APP_UPDATE_MODELS_REL
    if models_path.is_file():
        raw_text = models_path.read_text(encoding="utf-8")
        prod_text = strip_debug_blocks(raw_text)
        prod_code = mask_swift(prod_text, keep_strings=False)
        prod_with_strings = mask_swift(prod_text, keep_strings=True)

        for decl_kind, type_name in DOMAIN_TYPES:
            pattern = re.compile(rf"\b{decl_kind}\s+{type_name}\b")
            if not pattern.search(prod_code):
                violations.append(
                    f"{APP_UPDATE_MODELS_REL}: AU1 missing required `{decl_kind} {type_name}` in ChogumiModel"
                )

        for fn_name in DOMAIN_FUNCTIONS:
            fn_pattern = re.compile(rf"\bfunc\s+{fn_name}\s*\(")
            if not fn_pattern.search(prod_code):
                violations.append(
                    f"{APP_UPDATE_MODELS_REL}: AU1 missing required pure function `{fn_name}(...)` in ChogumiModel"
                )

        for crlf_match in CRLF_TWO_STEP_TRIM_RE.finditer(prod_code):
            line_no = prod_code.count("\n", 0, crlf_match.start()) + 1
            violations.append(
                f"{APP_UPDATE_MODELS_REL}:{line_no}: AU1 forbidden `{crlf_match.group(0).strip()}` (Swift `\"\\r\\n\"` is a single Character grapheme cluster)"
            )

        notes_fn_match = re.search(
            r"\bfunc\s+releaseNotesTextOf\s*\([^)]*\)[^{]*\{", prod_code
        )
        if notes_fn_match and r"\r\n" not in prod_with_strings:
            line_no = prod_code.count("\n", 0, notes_fn_match.start()) + 1
            violations.append(
                f'{APP_UPDATE_MODELS_REL}:{line_no}: AU1 `releaseNotesTextOf` must explicitly normalize `"\\r\\n"` to `"\\n"` before line processing'
            )

    all_prod_files = swift_files(
        repo_root / "Packages" / "ChogumiKit" / "Sources",
        repo_root / "Packages" / "ChogumiNetRoute" / "Sources",
        repo_root / "Chogumi",
        repo_root / "ChogumiWidgets",
    )
    for path in all_prod_files:
        rel = rel_path(path, repo_root)
        is_in_model_dir = rel.startswith(f"{MODEL_DIR_REL}/")
        prod_text = strip_debug_blocks(path.read_text(encoding="utf-8"))
        prod_code = mask_swift(prod_text, keep_strings=False)
        prod_with_strings = mask_swift(prod_text, keep_strings=True)

        if not is_in_model_dir:
            for m in PARALLEL_MODEL_NAMES_RE.finditer(prod_code):
                line_no = prod_code.count("\n", 0, m.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: AU1 forbidden parallel update type `{m.group(1)}` outside `{MODEL_DIR_REL}/`"
                )
            for m in PARALLEL_FUNC_RE.finditer(prod_code):
                line_no = prod_code.count("\n", 0, m.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: AU1 forbidden duplicate/parallel update function `{m.group(1)}` outside `{MODEL_DIR_REL}/`"
                )

        if rel != APP_UPDATE_MODELS_REL and (
            rel in (RELEASE_API_REL, APP_UPDATES_REL, SETTINGS_UPDATE_VIEW_REL)
            or path.name == "AppUpdateSheet.swift"
            or path.name.startswith("UpdateSettings")
        ):
            for m in PARALLEL_MD_STRIP_RE.finditer(prod_with_strings):
                line_no = prod_with_strings.count("\n", 0, m.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: AU1 forbidden second Markdown stripper outside `ChogumiModel.releaseNotesTextOf`"
                )

    return violations


def check_au2_package_and_widget_isolation(repo_root: Path) -> list[str]:
    """AU2: ChogumiKit and ChogumiWidgets never reference ChogumiNetRoute; ChogumiWidgets never references AppUpdates/ReleaseAPI/AppUpdateSheet."""
    violations: list[str] = []

    kit_pkg = repo_root / KIT_PACKAGE_REL
    if kit_pkg.is_file():
        pkg_text = kit_pkg.read_text(encoding="utf-8")
        for line_no, line in iter_code_lines(pkg_text):
            hit = NETROUTE_OR_ECH_RE.search(line)
            if hit:
                violations.append(
                    f"{KIT_PACKAGE_REL}:{line_no}: AU2 `ChogumiKit` must never depend on `{hit.group(1)}`"
                )
        for line_no, literal in extract_string_literals(pkg_text):
            hit = NETROUTE_OR_ECH_RE.search(literal)
            if hit:
                violations.append(
                    f"{KIT_PACKAGE_REL}:{line_no}: AU2 `ChogumiKit` Package.swift must never reference `{hit.group(1)}`"
                )

    for path in swift_files(
        repo_root / "Packages" / "ChogumiKit" / "Sources",
        repo_root / "Packages" / "ChogumiKit" / "Tests",
    ):
        rel = rel_path(path, repo_root)
        for line_no, line in iter_code_lines(path.read_text(encoding="utf-8")):
            hit = NETROUTE_OR_ECH_RE.search(line)
            if hit:
                violations.append(
                    f"{rel}:{line_no}: AU2 `Packages/ChogumiKit` must never reference `{hit.group(1)}`"
                )

    for path in swift_files(
        repo_root / "ChogumiWidgets",
        repo_root / "Chogumi" / "Widgets",
    ):
        rel = rel_path(path, repo_root)
        prod_text = strip_debug_blocks(path.read_text(encoding="utf-8"))
        for line_no, line in iter_code_lines(prod_text):
            hit = WIDGET_FORBIDDEN_UPDATE_RE.search(line)
            if hit:
                violations.append(
                    f"{rel}:{line_no}: AU2 widget target must never reference `{hit.group(1)}`"
                )

    pbx_path = repo_root / PBXPROJ_REL
    if pbx_path.is_file():
        pbx_text = pbx_path.read_text(encoding="utf-8")
        exception_blocks = re.findall(
            r"isa\s*=\s*PBXFileSystemSynchronizedBuildFileExceptionSet;[\s\S]*?\n[ \t]*\};",
            pbx_text,
        )
        for block in exception_blocks:
            if "ChogumiWidgetsExtension" in block and re.search(
                r"\b(?:AppUpdateSheet|SettingsUpdateView|UpdateSettings)\b", block
            ):
                violations.append(
                    f"{PBXPROJ_REL}: AU2 `ChogumiWidgetsExtension` must never include App Update views"
                )

    return violations


def _strip_defensive_nil_header_clears(masked_with_strings: str) -> str:
    return DEFENSIVE_NIL_HEADER_CLEAR_RE.sub(
        lambda m: "".join("\n" if ch == "\n" else " " for ch in m.group(0)),
        masked_with_strings,
    )


def check_au3_release_api_and_endpoints(repo_root: Path) -> list[str]:
    """AU3: ReleaseAPI uses JSONDecoder (zero JSONSerialization / is Bool) & unique .ipa contract; ReleaseEndpoints carries zero Authorization/Cookie."""
    violations: list[str] = []

    endpoints_path = repo_root / RELEASE_ENDPOINTS_REL
    if endpoints_path.is_file():
        raw_ep = endpoints_path.read_text(encoding="utf-8")
        prod_ep = strip_debug_blocks(raw_ep)
        prod_ep_with_strings = mask_swift(prod_ep, keep_strings=True)
        for line_no, line in iter_code_lines(prod_ep):
            if JSON_SERIALIZATION_RE.search(line):
                violations.append(
                    f"{RELEASE_ENDPOINTS_REL}:{line_no}: AU3 forbidden `JSONSerialization` in ReleaseEndpoints"
                )
            if AUTH_TOKEN_CODE_RE.search(line):
                violations.append(
                    f"{RELEASE_ENDPOINTS_REL}:{line_no}: AU3 forbidden Bangumi auth/cookie reference in ReleaseEndpoints"
                )
        for m in NON_NIL_HEADER_SET_RE.finditer(prod_ep_with_strings):
            line_no = prod_ep_with_strings.count("\n", 0, m.start()) + 1
            violations.append(
                f"{RELEASE_ENDPOINTS_REL}:{line_no}: AU3 forbidden attaching `{m.group(1)}` header in ReleaseEndpoints"
            )
        ep_without_nil_clears = _strip_defensive_nil_header_clears(prod_ep_with_strings)
        for line_no, literal in extract_string_literals(ep_without_nil_clears):
            stripped_lit = literal.strip()
            if AUTH_OR_COOKIE_HEADER_LITERAL_RE.match(stripped_lit) or BEARER_LITERAL_RE.search(literal):
                violations.append(
                    f"{RELEASE_ENDPOINTS_REL}:{line_no}: AU3 forbidden `Authorization` / `Cookie` header or credential literal `{literal}` in ReleaseEndpoints"
                )

    api_path = repo_root / RELEASE_API_REL
    if api_path.is_file():
        raw_api = api_path.read_text(encoding="utf-8")
        prod_api = strip_debug_blocks(raw_api)
        prod_api_code = mask_swift(prod_api, keep_strings=False)
        prod_api_with_strings = mask_swift(prod_api, keep_strings=True)

        for line_no, line in iter_code_lines(prod_api):
            if JSON_SERIALIZATION_RE.search(line):
                violations.append(
                    f"{RELEASE_API_REL}:{line_no}: AU3 forbidden `JSONSerialization` in ReleaseAPI (use strongly-typed `JSONDecoder`)"
                )
            if NSNUMBER_IS_BOOL_RE.search(line):
                violations.append(
                    f"{RELEASE_API_REL}:{line_no}: AU3 forbidden `is Bool` bridging check in ReleaseAPI (use `JSONDecoder`)"
                )
            if AUTH_TOKEN_CODE_RE.search(line):
                violations.append(
                    f"{RELEASE_API_REL}:{line_no}: AU3 ReleaseAPI must never reference `TokenStore` or Bangumi session credentials"
                )

        if not JSON_DECODER_RE.search(prod_api_code):
            violations.append(
                f"{RELEASE_API_REL}: AU3 ReleaseAPI must decode manifests/releases via `JSONDecoder`"
            )

        for m in NON_NIL_HEADER_SET_RE.finditer(prod_api_with_strings):
            line_no = prod_api_with_strings.count("\n", 0, m.start()) + 1
            violations.append(
                f"{RELEASE_API_REL}:{line_no}: AU3 forbidden attaching `{m.group(1)}` header in ReleaseAPI"
            )

        api_without_nil_clears = _strip_defensive_nil_header_clears(prod_api_with_strings)
        has_ipa_suffix = False
        for line_no, literal in extract_string_literals(api_without_nil_clears):
            stripped_lit = literal.strip()
            if ".ipa" in literal:
                has_ipa_suffix = True
            if ".apk" in literal:
                violations.append(
                    f"{RELEASE_API_REL}:{line_no}: AU3 forbidden Android `.apk` suffix in iOS ReleaseAPI (must validate `.ipa`)"
                )
            if AUTH_OR_COOKIE_HEADER_LITERAL_RE.match(stripped_lit) or BEARER_LITERAL_RE.search(literal):
                violations.append(
                    f"{RELEASE_API_REL}:{line_no}: AU3 forbidden `Authorization` / `Cookie` header or credential literal `{literal}` in ReleaseAPI"
                )

        if not has_ipa_suffix:
            violations.append(
                f'{RELEASE_API_REL}: AU3 ReleaseAPI must enforce unique `".ipa"` asset lookup in `release.json`'
            )

    return violations


def _collect_swift_helper_bodies(
    prod_code: str, prod_with_strings: str
) -> dict[str, str]:
    """Collect private/internal computed properties and methods in a Swift file for section helper expansion."""
    helpers: dict[str, str] = {}
    for m in re.finditer(
        r"\b(?:var|func)\s+([A-Za-z_][A-Za-z0-9_]*)\b[^{;]*\{", prod_code
    ):
        name = m.group(1)
        if name in ("body", "categoriesSection", "storageAndAboutSection"):
            continue
        b_start, b_end = _extract_delimited_span(prod_code, m.end() - 1, "{", "}")
        helpers[name] = prod_with_strings[b_start : b_end + 1]
    return helpers


def check_au4_settings_placement_and_sync_bindings(repo_root: Path) -> list[str]:
    """AU4: Update entry lives in SettingsScreen.storageAndAboutSection (never categoriesSection); SettingsUpdateView uses sync select* & soft top edge."""
    violations: list[str] = []

    settings_path = repo_root / SETTINGS_SCREEN_REL
    if settings_path.is_file():
        prod_settings = strip_debug_blocks(settings_path.read_text(encoding="utf-8"))
        prod_code = mask_swift(prod_settings, keep_strings=False)
        prod_with_strings = mask_swift(prod_settings, keep_strings=True)
        helpers = _collect_swift_helper_bodies(prod_code, prod_with_strings)

        cat_match = re.search(
            r"\bvar\s+categoriesSection\s*:\s*some\s+View\s*\{", prod_code
        )
        if not cat_match:
            violations.append(
                f"{SETTINGS_SCREEN_REL}: AU4 missing `categoriesSection` in SettingsScreen"
            )
        else:
            c_start, c_end = _extract_delimited_span(
                prod_code, cat_match.end() - 1, "{", "}"
            )
            cat_block = prod_with_strings[c_start : c_end + 1]
            if SETTINGS_UPDATE_ENTRY_MARKER_RE.search(cat_block):
                line_no = prod_code.count("\n", 0, cat_match.start()) + 1
                violations.append(
                    f"{SETTINGS_SCREEN_REL}:{line_no}: AU4 App Update entry must not be placed inside `categoriesSection` (keep middle categories clean)"
                )

        storage_match = re.search(
            r"\bvar\s+storageAndAboutSection\s*:\s*some\s+View\s*\{", prod_code
        )
        if not storage_match:
            violations.append(
                f"{SETTINGS_SCREEN_REL}: AU4 missing `storageAndAboutSection` in SettingsScreen"
            )
        else:
            s_start, s_end = _extract_delimited_span(
                prod_code, storage_match.end() - 1, "{", "}"
            )
            storage_code_slice = prod_code[s_start : s_end + 1]
            expanded_storage = [prod_with_strings[s_start : s_end + 1]]
            for helper_name, helper_body in helpers.items():
                if re.search(rf"\b{re.escape(helper_name)}\b", storage_code_slice):
                    expanded_storage.append(helper_body)
            combined_storage = "\n".join(expanded_storage)
            if not SETTINGS_UPDATE_ENTRY_MARKER_RE.search(combined_storage):
                line_no = prod_code.count("\n", 0, storage_match.start()) + 1
                violations.append(
                    f"{SETTINGS_SCREEN_REL}:{line_no}: AU4 `storageAndAboutSection` must include the「版本更新」entry row"
                )

    update_view_path = repo_root / SETTINGS_UPDATE_VIEW_REL
    if update_view_path.is_file():
        prod_uv = strip_debug_blocks(update_view_path.read_text(encoding="utf-8"))
        prod_uv_code = mask_swift(prod_uv, keep_strings=False)
        prod_uv_with_strings = mask_swift(prod_uv, keep_strings=True)

        nav_hit = NAV_STACK_RE.search(prod_uv_code)
        if nav_hit:
            line_no = prod_uv_code.count("\n", 0, nav_hit.start()) + 1
            violations.append(
                f"{SETTINGS_UPDATE_VIEW_REL}:{line_no}: AU4 forbidden nested `NavigationStack` in SettingsUpdateView (pushed inside tab NavigationStack)"
            )

        host_hit = DUP_FAILURE_HOST_RE.search(prod_uv_code)
        if host_hit:
            line_no = prod_uv_code.count("\n", 0, host_hit.start()) + 1
            violations.append(
                f"{SETTINGS_UPDATE_VIEW_REL}:{line_no}: AU4 SettingsUpdateView must rely on the root `FailureNoticeHost` rather than mounting `.failureNoticeHost(`"
            )

        if not SOFT_TOP_EDGE_RE.search(prod_uv_code):
            violations.append(
                f"{SETTINGS_UPDATE_VIEW_REL}: AU4 SettingsUpdateView must declare `.scrollEdgeEffectStyle(.soft, for: .top)`"
            )

        if not NON_EMPTY_NAV_TITLE_RE.search(prod_uv_code) or EMPTY_NAV_TITLE_RE.search(
            prod_uv_with_strings
        ):
            violations.append(
                f"{SETTINGS_UPDATE_VIEW_REL}: AU4 SettingsUpdateView must declare a non-empty `.navigationTitle(...)`"
            )

        for m in ASYNC_CONTAINER_UPDATE_RE.finditer(prod_uv_code):
            line_no = prod_uv_code.count("\n", 0, m.start()) + 1
            violations.append(
                f"{SETTINGS_UPDATE_VIEW_REL}:{line_no}: AU4 forbidden async `{m.group(0).strip()}` in SettingsUpdateView (use synchronous optimistic `select*`)"
            )

        for m in DIRECT_PREFS_SET_RE.finditer(prod_uv_code):
            line_no = prod_uv_code.count("\n", 0, m.start()) + 1
            violations.append(
                f"{SETTINGS_UPDATE_VIEW_REL}:{line_no}: AU4 forbidden direct async `preferencesRepository.set*` in SettingsUpdateView (use synchronous `container.select*`)"
            )

        for m in CAPTURED_BINDING_PARAM_FUNC_RE.finditer(prod_uv_code):
            line_no = prod_uv_code.count("\n", 0, m.start()) + 1
            violations.append(
                f"{SETTINGS_UPDATE_VIEW_REL}:{line_no}: AU4 forbidden value-captured `{m.group(0).strip()}...)` in SettingsUpdateView (read live `preferences.*` dynamically via `UpdateSettingsControlBindings.distinctBinding`)"
            )

        for b_match in re.finditer(r"\bBinding\s*\(", prod_uv_code):
            p_start, p_end = _extract_delimited_span(
                prod_uv_code, b_match.end() - 1, "(", ")"
            )
            binding_slice = prod_uv_code[p_start : p_end + 1]
            line_no = prod_uv_code.count("\n", 0, b_match.start()) + 1
            if re.search(
                r"\bTask\s*\{[\s\S]*?\bawait\b[\s\S]*?\b(?:update|set)[A-Z]\w*\s*\(",
                binding_slice,
            ):
                violations.append(
                    f"{SETTINGS_UPDATE_VIEW_REL}:{line_no}: AU4 forbidden `Task {{ await ... update/set... }}` inside Picker/Toggle `Binding` (must mutate synchronously via `container.select*`)"
                )
            get_m = re.search(r"\bget\s*:\s*\{", binding_slice)
            if get_m:
                g_start, g_end = _extract_delimited_span(
                    binding_slice, get_m.end() - 1, "{", "}"
                )
                get_body = binding_slice[g_start + 1 : g_end]
                if not LIVE_GETTER_SOURCE_RE.search(get_body):
                    violations.append(
                        f"{SETTINGS_UPDATE_VIEW_REL}:{line_no}: AU4 `Binding(get:)` in SettingsUpdateView must read live observable `preferences.*` / `container.preferences.*` (never capture an immutable `current` / `snapshot` value)"
                    )

        if not DISTINCT_BINDING_CALL_RE.search(prod_uv_code):
            violations.append(
                f"{SETTINGS_UPDATE_VIEW_REL}: AU4 SettingsUpdateView must construct preference bindings via `UpdateSettingsControlBindings.distinctBinding` so synchronous optimistic writes are immediately observable on the same `Binding` instance"
            )

        if not SYNC_SELECT_CALL_RE.search(prod_uv_code):
            violations.append(
                f"{SETTINGS_UPDATE_VIEW_REL}: AU4 SettingsUpdateView must write preferences synchronously via `container.select*` (or `model.select*`)"
            )

    return violations


def _has_icon_marker(snippet: str) -> bool:
    return any(marker in snippet for marker in ICON_MARKERS)


def _check_sheet_buttons(
    rel: str, prod_code: str, prod_with_strings: str
) -> list[str]:
    violations: list[str] = []

    for m in re.finditer(r"\bChogumi(?:Primary|Secondary)Button\b", prod_code):
        idx = m.end()
        while idx < len(prod_code) and prod_code[idx].isspace():
            idx += 1
        if idx < len(prod_code) and prod_code[idx] == "(":
            p_start, p_end = _extract_delimited_span(prod_code, idx, "(", ")")
            args_with_strings = prod_with_strings[p_start + 1 : p_end]
            starts_with_title = (
                re.match(
                    r'^\s*(?:#*"|LocalizedStringKey\s*\(|verbatim\s*:)',
                    args_with_strings,
                )
                is not None
            )
            if starts_with_title and not re.search(
                r"\bsystemImage\s*:", args_with_strings
            ):
                line_no = prod_code.count("\n", 0, m.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: AU5 text-only `{m.group(0)}` is forbidden (pass `systemImage:`)"
                )
                continue

            tail = p_end + 1
            while tail < len(prod_code) and prod_code[tail].isspace():
                tail += 1
            if not starts_with_title and tail < len(prod_code) and prod_code[tail] == "{":
                b_start, b_end = _extract_delimited_span(prod_code, tail, "{", "}")
                after_b = b_end + 1
                second_lbl = re.match(r"\s*label\s*:\s*\{", prod_code[after_b:])
                if second_lbl:
                    l_open = after_b + second_lbl.end() - 1
                    l_start, l_end = _extract_delimited_span(
                        prod_code, l_open, "{", "}"
                    )
                    label_slice = prod_with_strings[l_start : l_end + 1]
                else:
                    label_slice = prod_with_strings[b_start : b_end + 1]
                if "Text(" in label_slice and not _has_icon_marker(label_slice):
                    line_no = prod_code.count("\n", 0, m.start()) + 1
                    violations.append(
                        f"{rel}:{line_no}: AU5 `{m.group(0)}` trailing label closure must include a semantic icon alongside `Text`"
                    )

    for m in re.finditer(r"(?<![A-Za-z0-9_.])Button\b", prod_code):
        idx = m.end()
        while idx < len(prod_code) and prod_code[idx].isspace():
            idx += 1
        line_no = prod_code.count("\n", 0, m.start()) + 1

        if idx < len(prod_code) and prod_code[idx] == "(":
            p_start, p_end = _extract_delimited_span(prod_code, idx, "(", ")")
            args_code = prod_code[p_start + 1 : p_end]
            args_with_strings = prod_with_strings[p_start + 1 : p_end]

            starts_with_string = (
                re.match(
                    r'^\s*(?:#*"|LocalizedStringKey\s*\(|verbatim\s*:)',
                    args_with_strings,
                )
                is not None
            )
            if starts_with_string and not re.search(
                r"\bsystemImage\s*:", args_with_strings
            ):
                violations.append(
                    f'{rel}:{line_no}: AU5 bare text `Button("...")` is forbidden in AppUpdateSheet (reuse `ChogumiPrimaryButton` / `ChogumiSecondaryButton` or pass `systemImage:`)'
                )
                continue

            tail = p_end + 1
            while tail < len(prod_code) and prod_code[tail].isspace():
                tail += 1
            if tail < len(prod_code) and prod_code[tail] == "{":
                b1_start, b1_end = _extract_delimited_span(prod_code, tail, "{", "}")
                after_b1 = b1_end + 1
                label_match = re.match(
                    r"\s*label\s*:\s*\{", prod_code[after_b1:]
                )
                if label_match:
                    lbl_open = after_b1 + label_match.end() - 1
                    l_start, l_end = _extract_delimited_span(
                        prod_code, lbl_open, "{", "}"
                    )
                    lbl_slice = prod_with_strings[l_start : l_end + 1]
                    if "Text(" in lbl_slice and not _has_icon_marker(lbl_slice):
                        violations.append(
                            f"{rel}:{line_no}: AU5 bare text `Button` label is forbidden in AppUpdateSheet (reuse `ChogumiPrimaryButton` / `ChogumiSecondaryButton`)"
                        )
                elif re.search(r"\baction\s*:", args_code):
                    lbl_slice = prod_with_strings[b1_start : b1_end + 1]
                    if "Text(" in lbl_slice and not _has_icon_marker(lbl_slice):
                        violations.append(
                            f"{rel}:{line_no}: AU5 bare text `Button(action:)` label is forbidden in AppUpdateSheet (reuse `ChogumiPrimaryButton` / `ChogumiSecondaryButton`)"
                        )

        elif idx < len(prod_code) and prod_code[idx] == "{":
            _, b1_end = _extract_delimited_span(prod_code, idx, "{", "}")
            after_b1 = b1_end + 1
            label_match = re.match(r"\s*label\s*:\s*\{", prod_code[after_b1:])
            if label_match:
                lbl_open = after_b1 + label_match.end() - 1
                l_start, l_end = _extract_delimited_span(prod_code, lbl_open, "{", "}")
                lbl_slice = prod_with_strings[l_start : l_end + 1]
                if "Text(" in lbl_slice and not _has_icon_marker(lbl_slice):
                    violations.append(
                        f"{rel}:{line_no}: AU5 bare text `Button {{ ... }} label: {{ Text(...) }}` is forbidden in AppUpdateSheet"
                    )

    return violations


def check_au5_update_sheet_and_share_export(repo_root: Path) -> list[str]:
    """AU5: AppUpdateSheet reuses ChogumiPrimaryButton/ChogumiSecondaryButton (zero bare text Button), locks dismiss during download, exports via native share, and Info.plist has zero hardcoded sideloader LSApplicationQueriesSchemes."""
    violations: list[str] = []

    sheet_files = _find_app_update_sheet_files(repo_root)
    if len(sheet_files) == 1:
        sheet_path = sheet_files[0]
        rel = rel_path(sheet_path, repo_root)
        prod_sheet = strip_debug_blocks(sheet_path.read_text(encoding="utf-8"))
        prod_code = mask_swift(prod_sheet, keep_strings=False)
        prod_with_strings = mask_swift(prod_sheet, keep_strings=True)

        if not PRIMARY_BUTTON_RE.search(prod_code):
            violations.append(
                f"{rel}: AU5 AppUpdateSheet must reuse `ChogumiPrimaryButton` for primary actions"
            )
        if not SECONDARY_BUTTON_RE.search(prod_code):
            violations.append(
                f"{rel}: AU5 AppUpdateSheet must reuse `ChogumiSecondaryButton` for secondary actions"
            )

        violations.extend(_check_sheet_buttons(rel, prod_code, prod_with_strings))

        if not INTERACTIVE_DISMISS_RE.search(prod_code):
            violations.append(
                f"{rel}: AU5 AppUpdateSheet must declare `.interactiveDismissDisabled(...)` while downloading"
            )
        elif INTERACTIVE_DISMISS_FALSE_RE.search(prod_code):
            violations.append(
                f"{rel}: AU5 `.interactiveDismissDisabled(false)` must not be hardcoded; bind it to active download state"
            )

        has_native_share = NATIVE_SHARE_API_RE.search(prod_code) is not None
        if not has_native_share:
            # Allow a dedicated share-sheet wrapper in Chogumi/ or ChogumiUI/ if referenced by AppUpdateSheet.swift
            for helper_path in swift_files(
                repo_root / "Chogumi",
                repo_root / "Packages" / "ChogumiKit" / "Sources" / "ChogumiUI",
            ):
                if helper_path == sheet_path:
                    continue
                helper_code = mask_swift(
                    strip_debug_blocks(helper_path.read_text(encoding="utf-8")),
                    keep_strings=False,
                )
                if not NATIVE_SHARE_API_RE.search(helper_code):
                    continue
                for decl_m in re.finditer(
                    r"\b(?:struct|class|func)\s+([A-Za-z_][A-Za-z0-9_]*)\b",
                    helper_code,
                ):
                    sym = decl_m.group(1)
                    if re.search(rf"\b{re.escape(sym)}\b", prod_code):
                        has_native_share = True
                        break
                if has_native_share:
                    break

        if not has_native_share:
            violations.append(
                f"{rel}: AU5 verified `.ipa` export must use native system share (`UIActivityViewController` or `ShareLink`)"
            )

    plist_path = repo_root / INFO_PLIST_REL
    if plist_path.is_file():
        try:
            plist_data = plistlib.loads(plist_path.read_bytes())
        except Exception as exc:
            violations.append(f"{INFO_PLIST_REL}: AU5 invalid Info.plist ({exc})")
            plist_data = {}

        queried_schemes = plist_data.get("LSApplicationQueriesSchemes")
        if isinstance(queried_schemes, list):
            for entry in queried_schemes:
                if not isinstance(entry, str):
                    continue
                lowered = entry.strip().lower()
                if any(bad in lowered for bad in FORBIDDEN_SIDELOADER_SCHEMES):
                    violations.append(
                        f"{INFO_PLIST_REL}: AU5 forbidden hardcoded third-party signer scheme `{entry}` in `LSApplicationQueriesSchemes` (rely on UTType file handoff via UIActivityViewController)"
                    )

    return violations


def check_au6_sha256_and_part_staging(repo_root: Path) -> list[str]:
    """AU6: AppUpdates.swift must enforce CryptoKit SHA256 verification, .part staging, and cancel-safe attempt isolation."""
    violations: list[str] = []
    updates_path = repo_root / APP_UPDATES_REL
    if not updates_path.is_file():
        return violations

    prod_updates = strip_debug_blocks(updates_path.read_text(encoding="utf-8"))
    prod_code = mask_swift(prod_updates, keep_strings=False)
    prod_with_strings = mask_swift(prod_updates, keep_strings=True)

    if not IMPORT_CRYPTOKIT_RE.search(prod_code):
        violations.append(
            f"{APP_UPDATES_REL}: AU6 `AppUpdates.swift` must `import CryptoKit`"
        )
    if not SHA256_TOKEN_RE.search(prod_code):
        violations.append(
            f"{APP_UPDATES_REL}: AU6 `AppUpdates.swift` must verify downloaded `.ipa` digests with `CryptoKit.SHA256`"
        )
    if not PART_STAGING_RE.search(prod_with_strings):
        violations.append(
            f'{APP_UPDATES_REL}: AU6 `AppUpdates.swift` must stage in-flight downloads to a temporary `.part` file before atomic rename'
        )
    if not ASYNC_SERIAL_LOCK_RE.search(prod_code):
        violations.append(
            f"{APP_UPDATES_REL}: AU6 `AppUpdates.swift` must serialize checks via `AsyncSerialLock`"
        )
    if not ATTEMPT_ISOLATION_RE.search(prod_code):
        violations.append(
            f"{APP_UPDATES_REL}: AU6 `AppUpdates.swift` must guard download attempts with an attempt token/lock so cancelled rounds cannot overwrite `.idle`"
        )

    eff_match = re.search(
        r"\bfunc\s+readEffectivePreferences\s*\([^)]*\)[^{]*\{", prod_code
    )
    if eff_match:
        b_start, b_end = _extract_delimited_span(
            prod_code, eff_match.end() - 1, "{", "}"
        )
        eff_body = prod_code[b_start : b_end + 1]
        snap_m = re.search(r"\bpreferencesRepository\.snapshot\s*\(", eff_body)
        opt_m = re.search(r"\bcurrentPreferencesProvider\b", eff_body)
        if snap_m and opt_m and opt_m.start() < snap_m.start():
            line_no = prod_code.count("\n", 0, b_start + opt_m.start()) + 1
            violations.append(
                f"{APP_UPDATES_REL}:{line_no}: AU6 `readEffectivePreferences()` must read `currentPreferencesProvider` AFTER `await preferencesRepository.snapshot()` so main-actor changes during storage suspension are never overwritten"
            )

    if re.search(r"\.\s*moveItem\s*\(", prod_code) and not re.search(
        r"\bwithActiveAttempt\s*\([^)]*\)\s*\{[\s\S]*?\.\s*moveItem\s*\(", prod_code
    ):
        violations.append(
            f"{APP_UPDATES_REL}: AU6 final `.part` -> `targetURL` promotion (`moveItem`) must execute atomically inside `withActiveAttempt(...)` so invalidated download rounds cannot delete a replacement round's promoted package"
        )

    return violations


def _iter_au7_targets(repo_root: Path) -> Iterable[Path]:
    seen: set[Path] = set()
    fixed = (
        repo_root / APP_UPDATE_MODELS_REL,
        repo_root / RELEASE_ENDPOINTS_REL,
        repo_root / RELEASE_API_REL,
        repo_root / APP_UPDATES_REL,
        repo_root / SETTINGS_UPDATE_VIEW_REL,
    )
    for path in fixed:
        if path.is_file() and path not in seen:
            seen.add(path)
            yield path
    for path in _find_app_update_sheet_files(repo_root):
        if path not in seen:
            seen.add(path)
            yield path
    for path in _find_update_settings_extra_files(repo_root):
        if path not in seen:
            seen.add(path)
            yield path


def check_au7_visual_redlines(repo_root: Path) -> list[str]:
    """AU7: All update Swift files forbid middle dots in production string literals, `.rounded` font design, and hardcoded `Color(red:` / `UIColor(red:`."""
    violations: list[str] = []

    for path in _iter_au7_targets(repo_root):
        rel = rel_path(path, repo_root)
        raw_text = path.read_text(encoding="utf-8")
        prod_text = strip_debug_blocks(raw_text)

        for line_no, literal in extract_string_literals(prod_text):
            dot = next((ch for ch in FORBIDDEN_MIDDLE_DOTS if ch in literal), None)
            if dot is not None:
                violations.append(
                    f"{rel}:{line_no}: AU7 forbidden middle-dot character U+{ord(dot):04X} in string literal (use spacing or `MetaText`)"
                )
            elif ESCAPED_MIDDLE_DOT_RE.search(literal):
                violations.append(
                    f"{rel}:{line_no}: AU7 forbidden escaped middle-dot Unicode scalar in string literal"
                )

        prod_code = mask_swift(prod_text, keep_strings=False)
        for line_no, code_line in enumerate(prod_code.splitlines(), start=1):
            if ROUNDED_FONT_RE.search(code_line):
                violations.append(
                    f"{rel}:{line_no}: AU7 forbidden `.rounded` font design in App Update module"
                )
            if RAW_RGB_RE.search(code_line):
                violations.append(
                    f"{rel}:{line_no}: AU7 forbidden hardcoded RGB color `Color(red:)` / `UIColor(red:)` (use `ChogumiColors`)"
                )

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    violations.extend(check_required_files(repo_root))
    violations.extend(check_au1_domain_ssot(repo_root))
    violations.extend(check_au2_package_and_widget_isolation(repo_root))
    violations.extend(check_au3_release_api_and_endpoints(repo_root))
    violations.extend(check_au4_settings_placement_and_sync_bindings(repo_root))
    violations.extend(check_au5_update_sheet_and_share_export(repo_root))
    violations.extend(check_au6_sha256_and_part_staging(repo_root))
    violations.extend(check_au7_visual_redlines(repo_root))
    return violations


def main() -> int:
    return format_violations("app_update", run())


if __name__ == "__main__":
    sys.exit(main())
