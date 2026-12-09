#!/usr/bin/env python3
"""构建 Chogumi iOS 未签名正式归档，自检产物契约后产出确定性 IPA、release.json 与 SHA-256 校验清单。"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
from typing import Any, Callable, Mapping, Optional, Sequence
import zipfile


EXPECTED_APP_BUNDLE_ID = "io.github.touhougo.chogumi"
EXPECTED_WIDGET_BUNDLE_ID = "io.github.touhougo.chogumi.widgets"
EXPECTED_WIDGET_EXTENSION_POINT = "com.apple.widgetkit-extension"
EXPECTED_PLATFORM_NAME = "iphoneos"
EXPECTED_OAUTH_REDIRECT_URI = "chogumi://oauth/callback"

OAUTH_CLIENT_ID_ENV = "CHOGUMI_OAUTH_CLIENT_ID"
OAUTH_CLIENT_SECRET_ENV = "CHOGUMI_OAUTH_CLIENT_SECRET"
OAUTH_VALUE_RE = re.compile(r"[\x21-\x7e]+")
OAUTH_FORBIDDEN_SUBSTRINGS: tuple[str, ...] = ("//", "/*", "$", '"', "'", "\\", ";")

DEFAULT_DERIVED_DATA_PATH = Path("/tmp/chogumi-release-pkg-dd")
CONFLICTING_DERIVED_DATA_PATHS: tuple[Path, ...] = (
    Path("/tmp/chogumi-pr-verify-dd"),
    Path("/tmp/chogumi-verifier-dd"),
)

MANIFEST_FILENAME = "release.json"
DETERMINISTIC_ZIP_TIMESTAMP: tuple[int, int, int, int, int, int] = (2020, 1, 1, 0, 0, 0)

VERSION_NAME_RE = re.compile(r"[0-9][0-9A-Za-z._-]*")
VERSION_CODE_STR_RE = re.compile(r"[1-9][0-9]*")
SHA256_LOWER_HEX_RE = re.compile(r"[0-9a-f]{64}")
GIT_COMMIT_HEX_RE = re.compile(r"[0-9a-f]{40}(?:-dirty)?")
REPOSITORY_RE = re.compile(r"[A-Za-z0-9._-]+/[A-Za-z0-9._-]+")
NETWORK_CHANNELS = ("full", "proxy", "system")
INCORRECT_IOS_REPOSITORIES = {"touhougo/chogumi-ios-dev", "touhougo/chogumi"}

FORBIDDEN_ZIP_NAMES = {".DS_Store", "__MACOSX"}

MACHO_MAGIC_PREFIXES: tuple[bytes, ...] = (
    b"\xfe\xed\xfa\xce",
    b"\xce\xfa\xed\xfe",
    b"\xfe\xed\xfa\xcf",
    b"\xcf\xfa\xed\xfe",
    b"\xca\xfe\xba\xbe",
    b"\xbe\xba\xfe\xca",
    b"\xca\xfe\xba\xbf",
    b"\xbf\xba\xfe\xca",
    b"!<arch>\n",
)

FORBIDDEN_WIDGET_BYTES: tuple[bytes, ...] = (
    b"chogumi_ech_",
    b"\xff Go buildinf:",
    b"__go_buildinfo",
    b"__gopclntab",
    b"ChogumiECHCore",
    b"ChogumiNetRoute",
)

FORBIDDEN_WIDGET_SYMBOL_RE = re.compile(
    r"(?:chogumi_ech_|__cgoexp_|__cgo_|_x_cgo_|ChogumiECHCore|ChogumiNetRoute|go:buildid)"
)
FORBIDDEN_WIDGET_SECTION_RE = re.compile(
    r"\bsectname\s+(?:__gopclntab|__go_buildinfo|__go_type|__go_func|__go_fipsinfo|__go_module)\b"
)
UNSTRIPPED_MAIN_SYMBOL_RE = re.compile(
    r"(?:\s-\s+[0-9a-fA-F]{2}\s+[0-9a-fA-F]{4}\s+(?:OSO|SO|FUN)\s|^[0-9a-fA-F]+\s+[ts]\s+_\$s)",
    re.MULTILINE,
)


class ReleaseError(RuntimeError):
    """正式打包或产物契约核验未通过；错误只描述具体违例项，不回显任何本机凭据内容。"""


@dataclass(frozen=True)
class BundleVersion:
    version_name: str
    version_code: int


@dataclass(frozen=True)
class OAuthCredentials:
    client_id: str
    client_secret: str

    def __repr__(self) -> str:
        return "OAuthCredentials(configured=True)"


@dataclass(frozen=True)
class ReleaseArtifacts:
    output_dir: Path
    ipa_path: Path
    sha256_path: Path
    manifest_path: Path
    version_name: str
    version_code: int
    ipa_size_bytes: int
    ipa_sha256: str
    source_commit: str


def _redact_text(text: str, redact_values: Sequence[str]) -> str:
    redacted = text
    for secret in redact_values:
        if secret:
            redacted = redacted.replace(secret, "<redacted>")
    return redacted


def run_tool(
    args: Sequence[Any],
    label: str,
    env: Optional[Mapping[str, str]] = None,
    redact_values: Sequence[str] = (),
) -> str:
    try:
        result = subprocess.run(
            [str(arg) for arg in args],
            capture_output=True,
            text=True,
            env=dict(os.environ if env is None else env, LC_ALL="C"),
        )
    except OSError:
        raise ReleaseError(f"{label}无法启动") from None
    if result.returncode != 0:
        detail = (result.stderr or result.stdout or "").strip().splitlines()
        tail = f"（{_redact_text(detail[-1], redact_values)[:200]}）" if detail else ""
        raise ReleaseError(f"{label}失败，退出码 {result.returncode}{tail}")
    return result.stdout


def _has_dot_segment(path: Path) -> bool:
    for part in path.parts:
        if part in ("", "/", "\\"):
            continue
        if part.startswith("."):
            return True
    return False


def validate_derived_data_path(derived_data_path: Path) -> Path:
    expanded = derived_data_path.expanduser()
    if not expanded.is_absolute():
        raise ReleaseError("DerivedData 路径必须为绝对路径，避免相对路径落入隐藏目录")
    if _has_dot_segment(expanded):
        raise ReleaseError(
            f"DerivedData 路径不得包含点号前缀目录（当前：{expanded}），"
            "否则 Xcode 会跳过 Metadata.appintents/extract.actionsdata 提取"
        )
    resolved = expanded.resolve()
    if _has_dot_segment(resolved):
        raise ReleaseError(
            f"DerivedData 解析后路径不得包含点号前缀目录（当前：{resolved}），"
            "否则 Xcode 会跳过 Metadata.appintents/extract.actionsdata 提取"
        )
    for reserved in CONFLICTING_DERIVED_DATA_PATHS:
        if expanded == reserved or resolved == reserved.resolve():
            raise ReleaseError(
                f"DerivedData 路径不得复用验证专用目录 {reserved}，避免并发构建锁冲突"
            )
    return expanded


def validate_oauth_value(raw: str, name: str) -> str:
    if not isinstance(raw, str):
        raise ReleaseError(f"{name} 必须是字符串")
    value = raw.strip()
    if not value or not OAUTH_VALUE_RE.fullmatch(value):
        raise ReleaseError(f"{name} 必须是非空且不含空白的可打印 ASCII 字符串")
    if any(token in value for token in OAUTH_FORBIDDEN_SUBSTRINGS):
        raise ReleaseError(f"{name} 包含 .xcconfig 保留字符，禁止写入构建配置")
    return value


def validate_oauth_credentials(credentials: OAuthCredentials) -> OAuthCredentials:
    return OAuthCredentials(
        client_id=validate_oauth_value(credentials.client_id, OAUTH_CLIENT_ID_ENV),
        client_secret=validate_oauth_value(credentials.client_secret, OAUTH_CLIENT_SECRET_ENV),
    )


def resolve_oauth_credentials(
    environ: Mapping[str, str],
    *,
    allow_empty: bool = False,
) -> Optional[OAuthCredentials]:
    raw_id = environ.get(OAUTH_CLIENT_ID_ENV, "")
    raw_secret = environ.get(OAUTH_CLIENT_SECRET_ENV, "")
    has_id = bool(isinstance(raw_id, str) and raw_id.strip())
    has_secret = bool(isinstance(raw_secret, str) and raw_secret.strip())
    if not has_id and not has_secret:
        if allow_empty:
            return None
        raise ReleaseError(
            f"缺少 bgm.tv OAuth 凭据（{OAUTH_CLIENT_ID_ENV} / {OAUTH_CLIENT_SECRET_ENV}）："
            "正式发布须提供 OAuth 凭据以启用账号密码与浏览器授权登录；"
            "仅限无凭据测试归档时显式传入 --allow-empty-oauth"
        )
    if has_id != has_secret:
        raise ReleaseError(
            f"{OAUTH_CLIENT_ID_ENV} 与 {OAUTH_CLIENT_SECRET_ENV} 必须同时提供或同时留空"
        )
    return validate_oauth_credentials(
        OAuthCredentials(client_id=raw_id, client_secret=raw_secret)
    )


def write_oauth_xcconfig(path: Path, credentials: OAuthCredentials) -> Path:
    validated = validate_oauth_credentials(credentials)
    expanded = path.expanduser()
    if not expanded.is_absolute() or _has_dot_segment(expanded) or _has_dot_segment(expanded.parent.resolve()):
        raise ReleaseError("OAuth 临时 xcconfig 路径必须为不含点号前缀目录的绝对路径")
    fd = os.open(expanded, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            stream.write(
                f"OAUTH_CLIENT_ID = {validated.client_id}\n"
                f"OAUTH_CLIENT_SECRET = {validated.client_secret}\n"
            )
    except Exception:
        if expanded.exists():
            expanded.unlink()
        raise
    return expanded


def build_archive_command(
    project_path: Path,
    archive_path: Path,
    derived_data_path: Path = DEFAULT_DERIVED_DATA_PATH,
    *,
    source_repository: str = "",
    release_repository: str = "",
    oauth_xcconfig_path: Optional[Path] = None,
) -> list[str]:
    validated_dd = validate_derived_data_path(derived_data_path)
    expanded_archive = archive_path.expanduser()
    if not expanded_archive.is_absolute() or _has_dot_segment(expanded_archive) or _has_dot_segment(expanded_archive.resolve()):
        raise ReleaseError("xcarchive 暂存路径必须为不含点号前缀目录的绝对路径")
    cmd = [
        "xcodebuild",
        "-project",
        str(project_path),
        "-scheme",
        "Chogumi",
        "-configuration",
        "Release",
        "-destination",
        "generic/platform=iOS",
        "-derivedDataPath",
        str(validated_dd),
        "-archivePath",
        str(expanded_archive),
    ]
    if oauth_xcconfig_path is not None:
        expanded_xcconfig = oauth_xcconfig_path.expanduser()
        if (
            not expanded_xcconfig.is_absolute()
            or _has_dot_segment(expanded_xcconfig)
            or _has_dot_segment(expanded_xcconfig.resolve())
        ):
            raise ReleaseError("OAuth xcconfig 路径必须为不含点号前缀目录的绝对路径")
        cmd.extend(["-xcconfig", str(expanded_xcconfig)])
    cmd.extend(
        [
            "CODE_SIGNING_ALLOWED=NO",
            "CODE_SIGNING_REQUIRED=NO",
            "CODE_SIGN_IDENTITY=",
        ]
    )
    if oauth_xcconfig_path is None:
        cmd.extend(
            [
                "OAUTH_CLIENT_ID=",
                "OAUTH_CLIENT_SECRET=",
            ]
        )
    cmd.extend(
        [
            f"CHOGUMI_SOURCE_REPOSITORY={source_repository}",
            f"CHOGUMI_RELEASE_REPOSITORY={release_repository}",
            "-quiet",
            "archive",
        ]
    )
    return cmd


def validate_version_name(value: Any, label: str = "CFBundleShortVersionString") -> str:
    if not isinstance(value, str) or not value or value.strip() != value:
        raise ReleaseError(f"{label} 必须是非空字符串")
    if ".." in value or not VERSION_NAME_RE.fullmatch(value):
        raise ReleaseError(f"{label} 格式非法：{value!r}（须以数字开头且仅含字母、数字、点、下划线或连字符）")
    return value


def parse_bundle_version(info_plist: Mapping[str, Any]) -> BundleVersion:
    if not isinstance(info_plist, Mapping):
        raise ReleaseError("Info.plist 顶层结构必须是字典")
    version_name = validate_version_name(
        info_plist.get("CFBundleShortVersionString"),
        "CFBundleShortVersionString",
    )
    raw_code = info_plist.get("CFBundleVersion")
    if isinstance(raw_code, bool) or not isinstance(raw_code, str) or not VERSION_CODE_STR_RE.fullmatch(raw_code):
        raise ReleaseError(
            f"CFBundleVersion 必须是不含前导零的正整数字符串（当前：{raw_code!r}）"
        )
    version_code = int(raw_code)
    return BundleVersion(version_name=version_name, version_code=version_code)


def ipa_filename_for(version_name: str) -> str:
    validated = validate_version_name(version_name, "versionName")
    return f"Chogumi-{validated}-Release-unsigned.ipa"


def read_plist_dict(plist_path: Path, label: str) -> dict[str, Any]:
    if not plist_path.is_file() or plist_path.is_symlink():
        raise ReleaseError(f"缺少 {label}：{plist_path.name}")
    try:
        loaded = plistlib.loads(plist_path.read_bytes())
    except Exception:
        raise ReleaseError(f"{label} 不是有效的 Property List") from None
    if not isinstance(loaded, dict):
        raise ReleaseError(f"{label} 顶层必须是字典")
    return loaded


def default_inspect_macho(binary_path: Path) -> tuple[str, str]:
    nm_out = run_tool(["xcrun", "nm", "-ap", binary_path], f"符号表读取 ({binary_path.name})")
    otool_out = run_tool(["xcrun", "otool", "-l", binary_path], f"Mach-O 段表读取 ({binary_path.name})")
    return nm_out, otool_out


def verify_main_binary_stripped(nm_output: str) -> None:
    hit = UNSTRIPPED_MAIN_SYMBOL_RE.search(nm_output)
    if hit is not None:
        raise ReleaseError(
            "主程序二进制仍含未剥离的本地/调试符号，严禁用未 strip 的 xcodebuild build 替代 xcodebuild archive"
        )


def _is_macho_or_archive(path: Path) -> bool:
    try:
        with path.open("rb") as handle:
            head = handle.read(8)
    except OSError:
        return False
    return any(head.startswith(prefix) for prefix in MACHO_MAGIC_PREFIXES)


def verify_widget_binary_clean(binary_path: Path, nm_output: str, otool_output: str) -> None:
    raw = binary_path.read_bytes()
    for token in FORBIDDEN_WIDGET_BYTES:
        if token in raw:
            marker = token.decode("latin1", errors="replace")
            raise ReleaseError(
                f"小组件二进制 {binary_path.name} 检测到禁止嵌入的 Go ECH / 网络路由特征字节：{marker!r}"
            )
    sym_match = FORBIDDEN_WIDGET_SYMBOL_RE.search(nm_output)
    if sym_match is not None:
        raise ReleaseError(
            f"小组件二进制 {binary_path.name} 链接了禁止的 Go ECH / 网络路由符号：{sym_match.group(0)}"
        )
    sec_match = FORBIDDEN_WIDGET_SECTION_RE.search(otool_output)
    if sec_match is not None:
        raise ReleaseError(
            f"小组件二进制 {binary_path.name} 含有禁止的 Go 运行时段：{sec_match.group(0).strip()}"
        )


def verify_archived_app(
    app_bundle: Path,
    inspect_macho: Optional[Callable[[Path], tuple[str, str]]] = None,
) -> BundleVersion:
    inspector = inspect_macho or default_inspect_macho

    if not app_bundle.exists() or not app_bundle.is_dir() or app_bundle.is_symlink():
        raise ReleaseError(f"归档产物缺少有效的 Chogumi.app 目录：{app_bundle}")
    if app_bundle.name != "Chogumi.app":
        raise ReleaseError(f"主应用包名必须为 Chogumi.app（当前：{app_bundle.name}）")

    app_plist = read_plist_dict(app_bundle / "Info.plist", "Chogumi.app/Info.plist")
    bundle_id = app_plist.get("CFBundleIdentifier")
    if bundle_id != EXPECTED_APP_BUNDLE_ID:
        raise ReleaseError(
            f"Chogumi.app Bundle ID 不匹配：期望 {EXPECTED_APP_BUNDLE_ID!r}，实际 {bundle_id!r}"
        )
    platform_name = app_plist.get("DTPlatformName")
    if platform_name != EXPECTED_PLATFORM_NAME:
        raise ReleaseError(
            f"归档平台必须为真机 {EXPECTED_PLATFORM_NAME!r}（实际 {platform_name!r}），模拟器产物不可用于发布"
        )

    version = parse_bundle_version(app_plist)

    exec_name = app_plist.get("CFBundleExecutable", "Chogumi")
    if exec_name != "Chogumi":
        raise ReleaseError(f"Chogumi.app CFBundleExecutable 必须为 'Chogumi'（实际 {exec_name!r}）")
    main_binary = app_bundle / "Chogumi"
    if not main_binary.is_file() or main_binary.is_symlink() or main_binary.stat().st_size == 0:
        raise ReleaseError("Chogumi.app 缺少有效的主可执行文件 Chogumi")
    if not (main_binary.stat().st_mode & stat.S_IXUSR):
        raise ReleaseError("Chogumi.app/Chogumi 缺少可执行权限位")

    main_nm, _ = inspector(main_binary)
    verify_main_binary_stripped(main_nm)

    actionsdata = app_bundle / "Metadata.appintents" / "extract.actionsdata"
    if not actionsdata.is_file() or actionsdata.is_symlink() or actionsdata.stat().st_size == 0:
        raise ReleaseError(
            "Chogumi.app 缺少非空的 Metadata.appintents/extract.actionsdata（请检查 DerivedData 是否误用点号目录）"
        )

    widget_bundle = app_bundle / "PlugIns" / "ChogumiWidgetsExtension.appex"
    if not widget_bundle.exists() or not widget_bundle.is_dir() or widget_bundle.is_symlink():
        raise ReleaseError("Chogumi.app 缺少内嵌小组件 PlugIns/ChogumiWidgetsExtension.appex")

    widget_plist = read_plist_dict(
        widget_bundle / "Info.plist",
        "ChogumiWidgetsExtension.appex/Info.plist",
    )
    if widget_plist.get("CFBundleIdentifier") != EXPECTED_WIDGET_BUNDLE_ID:
        raise ReleaseError(
            f"小组件 Bundle ID 不匹配：期望 {EXPECTED_WIDGET_BUNDLE_ID!r}，"
            f"实际 {widget_plist.get('CFBundleIdentifier')!r}"
        )
    if widget_plist.get("DTPlatformName") != EXPECTED_PLATFORM_NAME:
        raise ReleaseError(
            f"小组件平台必须为 {EXPECTED_PLATFORM_NAME!r}（实际 {widget_plist.get('DTPlatformName')!r}）"
        )
    widget_version = parse_bundle_version(widget_plist)
    if widget_version != version:
        raise ReleaseError(
            f"小组件版本 ({widget_version.version_name} / {widget_version.version_code}) "
            f"与主应用 ({version.version_name} / {version.version_code}) 不一致"
        )
    ext_dict = widget_plist.get("NSExtension")
    ext_point = ext_dict.get("NSExtensionPointIdentifier") if isinstance(ext_dict, Mapping) else None
    if ext_point != EXPECTED_WIDGET_EXTENSION_POINT:
        raise ReleaseError(
            f"小组件扩展点标识不匹配：期望 {EXPECTED_WIDGET_EXTENSION_POINT!r}，实际 {ext_point!r}"
        )

    widget_exec_name = widget_plist.get("CFBundleExecutable", "ChogumiWidgetsExtension")
    if widget_exec_name != "ChogumiWidgetsExtension":
        raise ReleaseError(
            f"小组件 CFBundleExecutable 必须为 'ChogumiWidgetsExtension'（实际 {widget_exec_name!r}）"
        )
    widget_binary = widget_bundle / "ChogumiWidgetsExtension"
    if not widget_binary.is_file() or widget_binary.is_symlink() or widget_binary.stat().st_size == 0:
        raise ReleaseError("ChogumiWidgetsExtension.appex 缺少有效可执行文件 ChogumiWidgetsExtension")
    if not (widget_binary.stat().st_mode & stat.S_IXUSR):
        raise ReleaseError("ChogumiWidgetsExtension 可执行文件缺少可执行权限位")

    widget_nm, widget_otool = inspector(widget_binary)
    verify_widget_binary_clean(widget_binary, widget_nm, widget_otool)

    widget_frameworks = widget_bundle / "Frameworks"
    if widget_frameworks.exists():
        for candidate in sorted(widget_frameworks.rglob("*")):
            if candidate.is_file() and not candidate.is_symlink():
                if _is_macho_or_archive(candidate):
                    cand_nm, cand_otool = inspector(candidate)
                else:
                    cand_nm, cand_otool = "", ""
                verify_widget_binary_clean(candidate, cand_nm, cand_otool)

    return version


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        while True:
            chunk = handle.read(64 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def _should_skip_bundle_entry(rel_parts: Sequence[str]) -> bool:
    return any(part in FORBIDDEN_ZIP_NAMES for part in rel_parts)


def package_unsigned_ipa(app_bundle: Path, ipa_path: Path) -> str:
    if not app_bundle.is_dir() or app_bundle.is_symlink() or app_bundle.name != "Chogumi.app":
        raise ReleaseError("打包 IPA 源目录必须是真实的 Chogumi.app 目录")

    dir_entries: list[str] = ["Payload/", "Payload/Chogumi.app/"]
    file_entries: list[tuple[str, Path]] = []

    for current_root, dirs, files in os.walk(app_bundle, followlinks=False):
        current_path = Path(current_root)
        rel_root = current_path.relative_to(app_bundle)
        rel_root_parts = rel_root.parts

        dirs[:] = sorted(
            d for d in dirs if not _should_skip_bundle_entry(rel_root_parts + (d,))
        )
        sorted_files = sorted(
            f for f in files if not _should_skip_bundle_entry(rel_root_parts + (f,))
        )

        for dirname in dirs:
            sub_path = current_path / dirname
            arc_rel = (Path("Payload") / "Chogumi.app" / rel_root / dirname).as_posix()
            if sub_path.is_symlink():
                file_entries.append((arc_rel, sub_path))
            else:
                dir_entries.append(arc_rel + "/")

        for filename in sorted_files:
            src_file = current_path / filename
            arc_rel = (Path("Payload") / "Chogumi.app" / rel_root / filename).as_posix()
            file_entries.append((arc_rel, src_file))

    dir_entries = sorted(set(dir_entries))
    file_entries.sort(key=lambda item: item[0])

    ipa_path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(ipa_path, mode="w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for arc_dir in dir_entries:
            zinfo = zipfile.ZipInfo(filename=arc_dir, date_time=DETERMINISTIC_ZIP_TIMESTAMP)
            zinfo.create_system = 3
            zinfo.compress_type = zipfile.ZIP_STORED
            zinfo.external_attr = ((stat.S_IFDIR | 0o755) << 16) | 0x10
            zinfo.extra = b""
            archive.writestr(zinfo, b"")

        for arc_name, src_path in file_entries:
            lstat_info = src_path.lstat()
            zinfo = zipfile.ZipInfo(filename=arc_name, date_time=DETERMINISTIC_ZIP_TIMESTAMP)
            zinfo.create_system = 3
            zinfo.extra = b""
            if stat.S_ISLNK(lstat_info.st_mode):
                zinfo.compress_type = zipfile.ZIP_STORED
                zinfo.external_attr = (stat.S_IFLNK | 0o777) << 16
                target = os.readlink(src_path).encode("utf-8")
                archive.writestr(zinfo, target)
            elif stat.S_ISREG(lstat_info.st_mode):
                mode = 0o755 if (lstat_info.st_mode & stat.S_IXUSR) else 0o644
                zinfo.compress_type = zipfile.ZIP_DEFLATED
                zinfo.external_attr = (stat.S_IFREG | mode) << 16
                archive.writestr(zinfo, src_path.read_bytes(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)
            else:
                raise ReleaseError(f"Chogumi.app 内包含不支持的特殊文件类型：{arc_name}")

    verify_ipa_archive(ipa_path)
    return sha256_file(ipa_path)


def verify_ipa_archive(ipa_path: Path) -> None:
    if not ipa_path.is_file():
        raise ReleaseError(f"IPA 文件不存在：{ipa_path}")
    try:
        with zipfile.ZipFile(ipa_path, mode="r") as archive:
            corrupt_entry = archive.testzip()
            if corrupt_entry is not None:
                raise ReleaseError(f"IPA 压缩包 CRC 损坏：{corrupt_entry}")

            infos = archive.infolist()
            if not infos:
                raise ReleaseError("IPA 压缩包为空")

            info_by_name: dict[str, zipfile.ZipInfo] = {}
            for info in infos:
                name = info.filename
                if name in info_by_name:
                    raise ReleaseError(f"IPA 包含重复条目：{name}")
                if name.startswith("/") or "\\" in name or ".." in name.split("/"):
                    raise ReleaseError(f"IPA 包含非法路径条目：{name}")
                if any(part in FORBIDDEN_ZIP_NAMES for part in name.split("/") if part):
                    raise ReleaseError(f"IPA 包含禁止的元数据杂质条目：{name}")
                if name != "Payload/" and not name.startswith("Payload/Chogumi.app/"):
                    raise ReleaseError(f"IPA 条目必须严格位于 Payload/Chogumi.app/ 下（发现：{name}）")
                info_by_name[name] = info

            required_files = (
                "Payload/Chogumi.app/Info.plist",
                "Payload/Chogumi.app/Chogumi",
                "Payload/Chogumi.app/Metadata.appintents/extract.actionsdata",
                "Payload/Chogumi.app/PlugIns/ChogumiWidgetsExtension.appex/Info.plist",
                "Payload/Chogumi.app/PlugIns/ChogumiWidgetsExtension.appex/ChogumiWidgetsExtension",
            )
            for req in required_files:
                if req not in info_by_name:
                    raise ReleaseError(f"IPA 缺少必需产物条目：{req}")

            for exec_entry in (
                "Payload/Chogumi.app/Chogumi",
                "Payload/Chogumi.app/PlugIns/ChogumiWidgetsExtension.appex/ChogumiWidgetsExtension",
            ):
                unix_mode = (info_by_name[exec_entry].external_attr >> 16) & 0o777
                if (unix_mode & 0o111) == 0:
                    raise ReleaseError(f"IPA 可执行文件条目缺少 Unix 可执行权限位：{exec_entry}")
    except zipfile.BadZipFile:
        raise ReleaseError(f"IPA 不是有效的 ZIP 归档：{ipa_path}") from None


def _is_safe_asset_filename(name: str) -> bool:
    return (
        bool(name)
        and "/" not in name
        and "\\" not in name
        and ".." not in name
        and Path(name).name == name
        and name.strip() == name
    )


def validate_release_manifest(manifest: Mapping[str, Any]) -> tuple[str, str]:
    """校验 release.json 与安卓端 formal_release.py / AppUpdates.releaseOf 的客户端契约对齐。

    返回唯一 `.ipa` 条目的 `(ipa_filename, ipa_sha256)`。
    """
    if not isinstance(manifest, Mapping):
        raise ReleaseError("release.json 顶层必须是 JSON 对象")

    version_name = validate_version_name(manifest.get("versionName"), "release.json versionName")

    version_code = manifest.get("versionCode")
    if isinstance(version_code, bool) or not isinstance(version_code, int) or version_code < 1:
        raise ReleaseError(
            f"release.json versionCode 必须是正整数（当前：{version_code!r}）"
        )

    bundle_id = manifest.get("bundleId")
    if bundle_id is not None and bundle_id != EXPECTED_APP_BUNDLE_ID:
        raise ReleaseError(
            f"release.json bundleId 不匹配：期望 {EXPECTED_APP_BUNDLE_ID!r}，实际 {bundle_id!r}"
        )

    source_commit = manifest.get("sourceCommit")
    if source_commit is not None and (
        not isinstance(source_commit, str) or not GIT_COMMIT_HEX_RE.fullmatch(source_commit)
    ):
        raise ReleaseError(f"release.json sourceCommit 格式非法：{source_commit!r}")

    sha_map = manifest.get("sha256")
    if not isinstance(sha_map, Mapping) or not sha_map:
        raise ReleaseError("release.json sha256 必须是非空对象映射")

    ipa_entries: list[tuple[str, str]] = []
    for file_key, digest in sha_map.items():
        if not isinstance(file_key, str) or not _is_safe_asset_filename(file_key):
            raise ReleaseError(f"release.json sha256 含非法文件名键：{file_key!r}")
        if not isinstance(digest, str) or not SHA256_LOWER_HEX_RE.fullmatch(digest):
            raise ReleaseError(
                f"release.json sha256[{file_key!r}] 必须是 64 位小写十六进制摘要（当前：{digest!r}）"
            )
        if file_key.endswith(".ipa"):
            ipa_entries.append((file_key, digest))

    if len(ipa_entries) != 1:
        raise ReleaseError(
            f"release.json sha256 必须包含且仅包含一个 .ipa 安装包条目（当前数量：{len(ipa_entries)}）"
        )

    expected_ipa = ipa_filename_for(version_name)
    ipa_name, ipa_digest = ipa_entries[0]
    if ipa_name != expected_ipa:
        raise ReleaseError(
            f"release.json 中的 IPA 文件名 {ipa_name!r} 与版本期望文件名 {expected_ipa!r} 不一致"
        )
    return ipa_name, ipa_digest


def build_release_manifest(
    version: BundleVersion,
    ipa_filename: str,
    ipa_sha256: str,
    source_commit: Optional[str] = None,
) -> dict[str, Any]:
    manifest: dict[str, Any] = {
        "bundleId": EXPECTED_APP_BUNDLE_ID,
        "versionName": version.version_name,
        "versionCode": version.version_code,
    }
    if source_commit is not None:
        manifest["sourceCommit"] = source_commit
    manifest["sha256"] = {ipa_filename: ipa_sha256}
    validate_release_manifest(manifest)
    return manifest


def parse_release_manifest(raw_json: str) -> dict[str, Any]:
    try:
        parsed = json.loads(raw_json)
    except ValueError:
        raise ReleaseError("release.json 不是合法的 JSON 文本") from None
    if not isinstance(parsed, dict):
        raise ReleaseError("release.json 顶层必须是 JSON 对象")
    validate_release_manifest(parsed)
    return parsed


def serialize_release_manifest(manifest: Mapping[str, Any]) -> str:
    validate_release_manifest(manifest)
    text = json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
    parse_release_manifest(text)
    return text


def format_sha256_checksum_line(filename: str, sha256_hex: str) -> str:
    if not _is_safe_asset_filename(filename):
        raise ReleaseError(f"校验清单文件名非法：{filename!r}")
    if not isinstance(sha256_hex, str) or not SHA256_LOWER_HEX_RE.fullmatch(sha256_hex):
        raise ReleaseError(f"校验清单 SHA-256 必须是 64 位小写十六进制：{sha256_hex!r}")
    return f"{sha256_hex}  {filename}\n"


def source_revision(repo_root: Path, allow_dirty: bool = False) -> str:
    dirty = bool(run_tool(["git", "-C", repo_root, "status", "--porcelain"], "源码工作区状态核验").strip())
    if dirty and not allow_dirty:
        raise ReleaseError("正式发布须从干净、已提交的源码构建（本地临时验证可显式传入 --allow-dirty）")
    head = run_tool(["git", "-C", repo_root, "rev-parse", "HEAD"], "源码提交版本核验").strip().lower()
    if not re.fullmatch(r"[0-9a-f]{40}", head):
        raise ReleaseError(f"无法读取有效的 40 位 Git 提交哈希：{head!r}")
    return f"{head}-dirty" if dirty else head


def prepare_archive_source(repo_root: Path, revision: str, temp_root: Path) -> Path:
    if revision.endswith("-dirty"):
        return repo_root
    sources = temp_root / "source"
    sources.mkdir()
    archive = temp_root / "source.tar"
    run_tool(
        ["git", "-C", repo_root, "archive", "--format=tar", f"--output={archive}", revision],
        "导出归档提交源码",
    )
    run_tool(["tar", "-xf", archive, "-C", sources], "展开归档提交源码")
    archive.unlink()
    return sources


def release_repository_name(raw: str, option: str) -> str:
    name = raw.strip()
    if (
        not REPOSITORY_RE.fullmatch(name)
        or "." in name.split("/")
        or ".." in name
        or name.lower() in INCORRECT_IOS_REPOSITORIES
    ):
        raise ReleaseError(f"{option} 需要指定 iOS 公开仓库的 owner/repo")
    return name


def verify_delivery_configuration(
    app_bundle: Path,
    source_repository: str,
    release_repository: str,
    network_channel: str,
    *,
    oauth_credentials: Optional[OAuthCredentials] = None,
) -> None:
    info = read_plist_dict(app_bundle / "Info.plist", "Chogumi.app/Info.plist")
    if oauth_credentials is None:
        for key in ("ChogumiOAuthClientID", "ChogumiOAuthClientSecret"):
            if info.get(key) != "":
                raise ReleaseError(f"正式归档的 {key} 必须为空")
    else:
        validated_oauth = validate_oauth_credentials(oauth_credentials)
        for key, expected in (
            ("ChogumiOAuthClientID", validated_oauth.client_id),
            ("ChogumiOAuthClientSecret", validated_oauth.client_secret),
        ):
            if info.get(key) != expected:
                raise ReleaseError(f"正式归档的 {key} 与发布的 OAuth 凭据不一致")
        if info.get("ChogumiOAuthRedirectURI") != EXPECTED_OAUTH_REDIRECT_URI:
            raise ReleaseError(
                f"正式归档的 ChogumiOAuthRedirectURI 必须为 {EXPECTED_OAUTH_REDIRECT_URI}"
            )
        url_types = info.get("CFBundleURLTypes")
        registered_schemes = {
            scheme
            for entry in (url_types if isinstance(url_types, list) else [])
            if isinstance(entry, Mapping)
            for scheme in (
                entry.get("CFBundleURLSchemes")
                if isinstance(entry.get("CFBundleURLSchemes"), list)
                else []
            )
            if isinstance(scheme, str)
        }
        if "chogumi" not in registered_schemes:
            raise ReleaseError("正式归档的 CFBundleURLTypes 缺少 chogumi OAuth 回调 scheme")
    widget_plist_path = app_bundle / "PlugIns" / "ChogumiWidgetsExtension.appex" / "Info.plist"
    if widget_plist_path.exists() or widget_plist_path.is_symlink():
        widget_info = read_plist_dict(
            widget_plist_path, "ChogumiWidgetsExtension.appex/Info.plist"
        )
        for key in ("ChogumiOAuthClientID", "ChogumiOAuthClientSecret"):
            if key in widget_info:
                raise ReleaseError(f"小组件扩展 Info.plist 不得包含 {key}")
    for key, expected in (
        ("ChogumiSourceRepository", source_repository),
        ("ChogumiReleaseRepository", release_repository),
    ):
        if info.get(key) != expected:
            raise ReleaseError(f"正式归档的 {key} 与发布参数不一致")

    executable = (app_bundle / "Chogumi").read_bytes()
    contains_ech = any(marker in executable for marker in (b"chogumiech/ech.", b"chogumi_ech_"))
    if contains_ech != (network_channel == "full"):
        raise ReleaseError(f"主程序中的 Go ECH 核心与 {network_channel} 渠道不一致")
    required_documents = ["LICENSE", "PRIVACY.md"]
    if contains_ech:
        required_documents.append("Go-LICENSE.txt")
    for name in required_documents:
        path = app_bundle / name
        if not path.is_file() or path.stat().st_size == 0:
            raise ReleaseError(f"正式归档缺少分发文档 {name}")


def run_release(
    repo_root: Path,
    output_dir: Optional[Path] = None,
    derived_data_path: Path = DEFAULT_DERIVED_DATA_PATH,
    overwrite: bool = False,
    allow_dirty: bool = False,
    *,
    source_repository: str = "",
    release_repository: Optional[str] = None,
    network_channel: str = "full",
    oauth_credentials: Optional[OAuthCredentials] = None,
    allow_empty_oauth: bool = False,
    environ: Optional[Mapping[str, str]] = None,
) -> ReleaseArtifacts:
    validated_dd = validate_derived_data_path(derived_data_path)
    source_repository = release_repository_name(source_repository, "--source-repository")
    release_repository = (
        source_repository if release_repository is None
        else release_repository_name(release_repository, "--release-repository")
    )
    if network_channel not in NETWORK_CHANNELS:
        raise ReleaseError("--network-channel 必须为 full、proxy 或 system")
    effective_env = os.environ if environ is None else environ
    resolved_oauth = (
        validate_oauth_credentials(oauth_credentials)
        if oauth_credentials is not None
        else resolve_oauth_credentials(effective_env, allow_empty=allow_empty_oauth)
    )
    revision = source_revision(repo_root, allow_dirty=allow_dirty)

    with tempfile.TemporaryDirectory(prefix="chogumi-xcarchive-", dir="/tmp") as temp_root_str:
        temp_root = Path(temp_root_str)
        archive_path = temp_root / "Chogumi.xcarchive"
        project_path = prepare_archive_source(repo_root, revision, temp_root) / "Chogumi.xcodeproj"
        if not project_path.is_dir():
            raise ReleaseError(f"未找到 Xcode 工程：{project_path}")
        oauth_xcconfig_path: Optional[Path] = None
        redact_values: tuple[str, ...] = ()
        if resolved_oauth is not None:
            oauth_xcconfig_path = write_oauth_xcconfig(
                temp_root / "oauth.xcconfig", resolved_oauth
            )
            redact_values = (resolved_oauth.client_id, resolved_oauth.client_secret)
        cmd = build_archive_command(
            project_path=project_path,
            archive_path=archive_path,
            derived_data_path=validated_dd,
            source_repository=source_repository,
            release_repository=release_repository,
            oauth_xcconfig_path=oauth_xcconfig_path,
        )
        archive_env = dict(effective_env, CHOGUMI_NETWORK_CHANNEL=network_channel)
        archive_env.pop("XCODE_XCCONFIG_FILE", None)
        archive_env.pop(OAUTH_CLIENT_ID_ENV, None)
        archive_env.pop(OAUTH_CLIENT_SECRET_ENV, None)
        try:
            run_tool(
                cmd,
                "xcodebuild archive 正式归档构建",
                env=archive_env,
                redact_values=redact_values,
            )
        finally:
            if oauth_xcconfig_path is not None and oauth_xcconfig_path.exists():
                oauth_xcconfig_path.unlink()

        dsym_bundle = archive_path / "dSYMs" / "Chogumi.app.dSYM"
        if not dsym_bundle.is_dir():
            raise ReleaseError("归档产物缺少 dSYMs/Chogumi.app.dSYM，Release 符号剥离归档不完整")

        app_bundle = archive_path / "Products" / "Applications" / "Chogumi.app"
        version = verify_archived_app(app_bundle)
        verify_delivery_configuration(
            app_bundle,
            source_repository,
            release_repository,
            network_channel,
            oauth_credentials=resolved_oauth,
        )

        ipa_name = ipa_filename_for(version.version_name)
        sha256_name = f"{ipa_name}.sha256"

        stage_dir = temp_root / "stage"
        stage_dir.mkdir(parents=True, exist_ok=True)
        staged_ipa = stage_dir / ipa_name
        ipa_sha256 = package_unsigned_ipa(app_bundle, staged_ipa)
        ipa_size_bytes = staged_ipa.stat().st_size

        manifest = build_release_manifest(
            version=version,
            ipa_filename=ipa_name,
            ipa_sha256=ipa_sha256,
            source_commit=revision,
        )
        staged_manifest = stage_dir / MANIFEST_FILENAME
        staged_manifest.write_text(serialize_release_manifest(manifest), encoding="utf-8")

        staged_sha256 = stage_dir / sha256_name
        staged_sha256.write_text(
            format_sha256_checksum_line(ipa_name, ipa_sha256),
            encoding="utf-8",
        )

        if source_revision(repo_root, allow_dirty=allow_dirty) != revision:
            raise ReleaseError("归档构建期间源码状态发生变化，拒绝落盘产物")

        if output_dir is None:
            target_dir = (
                repo_root
                / "build"
                / "release"
                / f"chogumi-{version.version_name}-{version.version_code}"
            )
            if target_dir.exists() and not overwrite:
                raise ReleaseError(
                    f"该版本归档目录已存在：{target_dir}（不默认覆盖既有产物，如需重建请传入 --overwrite）"
                )
        else:
            target_dir = output_dir.expanduser().resolve()

        target_ipa = target_dir / ipa_name
        target_sha256 = target_dir / sha256_name
        target_manifest = target_dir / MANIFEST_FILENAME
        if not overwrite:
            for existing in (target_ipa, target_sha256, target_manifest):
                if existing.exists():
                    raise ReleaseError(
                        f"输出目录已存在同名产物：{existing}（不默认覆盖既有产物，如需重建请传入 --overwrite）"
                    )

        target_dir.mkdir(parents=True, exist_ok=True)
        for src, dst in (
            (staged_ipa, target_ipa),
            (staged_sha256, target_sha256),
            (staged_manifest, target_manifest),
        ):
            tmp_dst = target_dir / f".tmp-{os.getpid()}-{dst.name}"
            try:
                shutil.copy2(src, tmp_dst)
                tmp_dst.replace(dst)
            finally:
                if tmp_dst.exists():
                    tmp_dst.unlink()

        if sha256_file(target_ipa) != ipa_sha256:
            raise ReleaseError("落盘后 IPA SHA-256 复验不一致")
        parse_release_manifest(target_manifest.read_text(encoding="utf-8"))

        return ReleaseArtifacts(
            output_dir=target_dir,
            ipa_path=target_ipa,
            sha256_path=target_sha256,
            manifest_path=target_manifest,
            version_name=version.version_name,
            version_code=version.version_code,
            ipa_size_bytes=ipa_size_bytes,
            ipa_sha256=ipa_sha256,
            source_commit=revision,
        )


def parse_args(argv: Optional[Sequence[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="构建 Chogumi iOS 未签名正式 IPA、release.json 与 SHA-256 校验清单。"
    )
    parser.add_argument("--source-repository", default="", help="iOS 公开源码仓库（owner/repo）")
    parser.add_argument("--release-repository", help="iOS 公开更新仓库（默认采用源码仓库）")
    parser.add_argument("--network-channel", choices=NETWORK_CHANNELS, default="full", help="网络编译渠道（默认 full）")
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=None,
        help="产物输出目录（默认：build/release/chogumi-<versionName>-<versionCode>/）。",
    )
    parser.add_argument(
        "--derived-data-path",
        type=Path,
        default=DEFAULT_DERIVED_DATA_PATH,
        help=f"Xcode DerivedData 非点号绝对路径（默认：{DEFAULT_DERIVED_DATA_PATH}）。",
    )
    parser.add_argument(
        "--overwrite",
        action="store_true",
        help="允许覆盖目标目录中已有的同名产物。",
    )
    parser.add_argument(
        "--allow-dirty",
        action="store_true",
        help="允许在未提交的工作区上运行本地试打验证（sourceCommit 标记 -dirty）。",
    )
    parser.add_argument(
        "--allow-empty-oauth",
        action="store_true",
        help="允许在未提供 CHOGUMI_OAUTH_CLIENT_ID / CHOGUMI_OAUTH_CLIENT_SECRET 时构建仅 Access Token 归档（正式发布勿用）。",
    )
    return parser.parse_args(argv)


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = parse_args(argv)
    repo_root = Path(__file__).resolve().parents[2]
    try:
        artifacts = run_release(
            repo_root=repo_root,
            output_dir=args.output_dir,
            derived_data_path=args.derived_data_path,
            overwrite=args.overwrite,
            allow_dirty=args.allow_dirty,
            source_repository=args.source_repository,
            release_repository=args.release_repository,
            network_channel=args.network_channel,
            allow_empty_oauth=args.allow_empty_oauth,
        )
        print(
            f"正式未签名归档已就绪：{artifacts.output_dir}\n"
            f"  IPA: {artifacts.ipa_path.name} ({artifacts.ipa_size_bytes} bytes)\n"
            f"  SHA-256: {artifacts.ipa_sha256}\n"
            f"  清单: {artifacts.manifest_path.name}, {artifacts.sha256_path.name}"
        )
        return 0
    except (ReleaseError, OSError, ValueError, KeyError, zipfile.BadZipFile) as error:
        message = (
            str(error)
            if isinstance(error, ReleaseError)
            else "发布文件不可读取或格式无效，未生成可发布归档"
        )
        print(message, file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
