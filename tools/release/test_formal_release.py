"""Chogumi iOS 正式打包与产物契约门禁单元测试。"""

from __future__ import annotations

import ast
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import stat
import subprocess
import sys
import tempfile
from typing import Any, Optional
import unittest
import zipfile


SCRIPT_PATH = Path(__file__).resolve().parent / "formal_release.py"
SPEC = importlib.util.spec_from_file_location("formal_release", SCRIPT_PATH)
assert SPEC is not None and SPEC.loader is not None
release = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = release
SPEC.loader.exec_module(release)


def _write_plist(path: Path, payload: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(plistlib.dumps(payload, fmt=plistlib.FMT_BINARY))


def _write_executable(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    path.chmod(0o755)


def _create_compliant_app_bundle(
    root: Path,
    version_name: str = "0.1.0",
    version_code: str = "1",
    platform_name: str = "iphoneos",
) -> Path:
    app_bundle = root / "Chogumi.app"
    _write_plist(
        app_bundle / "Info.plist",
        {
            "CFBundleIdentifier": "io.github.touhougo.chogumi",
            "CFBundleExecutable": "Chogumi",
            "CFBundleName": "Chogumi",
            "CFBundleShortVersionString": version_name,
            "CFBundleVersion": version_code,
            "DTPlatformName": platform_name,
        },
    )
    _write_executable(app_bundle / "Chogumi", b"\xcf\xfa\xed\xfe-main-arm64-stripped")

    actionsdata = app_bundle / "Metadata.appintents" / "extract.actionsdata"
    actionsdata.parent.mkdir(parents=True, exist_ok=True)
    actionsdata.write_text('{"version":"3.0","actions":[]}\n', encoding="utf-8")

    widget_bundle = app_bundle / "PlugIns" / "ChogumiWidgetsExtension.appex"
    _write_plist(
        widget_bundle / "Info.plist",
        {
            "CFBundleIdentifier": "io.github.touhougo.chogumi.widgets",
            "CFBundleExecutable": "ChogumiWidgetsExtension",
            "CFBundleName": "ChogumiWidgetsExtension",
            "CFBundleShortVersionString": version_name,
            "CFBundleVersion": version_code,
            "DTPlatformName": platform_name,
            "NSExtension": {
                "NSExtensionPointIdentifier": "com.apple.widgetkit-extension",
            },
        },
    )
    _write_executable(
        widget_bundle / "ChogumiWidgetsExtension",
        b"\xcf\xfa\xed\xfe-widget-arm64-clean",
    )
    return app_bundle


def _clean_macho_inspector(
    main_nm: Optional[str] = None,
    widget_nm: Optional[str] = None,
    widget_otool: Optional[str] = None,
):
    default_main_nm = (
        "0000000100000000 T __mh_execute_header\n"
        "0000000101a7c9a8 D _x_cgo_inittls\n"
        "                 U _objc_msgSend\n"
    )
    default_widget_nm = (
        "0000000100000000 T __mh_execute_header\n"
        "00000001000226f4 T _main\n"
    )
    default_widget_otool = "  sectname __text\n  sectname __got\n"

    def _inspect(binary_path: Path) -> tuple[str, str]:
        if binary_path.name == "Chogumi":
            return (main_nm if main_nm is not None else default_main_nm, "  sectname __text\n")
        return (
            widget_nm if widget_nm is not None else default_widget_nm,
            widget_otool if widget_otool is not None else default_widget_otool,
        )

    return _inspect


class FormalReleaseUnitTests(unittest.TestCase):
    def test_python39_syntax_compatibility(self) -> None:
        for target in (SCRIPT_PATH, Path(__file__).resolve()):
            source = target.read_text(encoding="utf-8")
            ast.parse(source, filename=str(target), feature_version=(3, 9))

    def test_parse_bundle_version_accepts_valid_plist_fields(self) -> None:
        parsed = release.parse_bundle_version(
            {
                "CFBundleShortVersionString": "0.1.0",
                "CFBundleVersion": "1",
            }
        )
        self.assertEqual(parsed.version_name, "0.1.0")
        self.assertEqual(parsed.version_code, 1)
        self.assertIs(type(parsed.version_code), int)

        rc_parsed = release.parse_bundle_version(
            {
                "CFBundleShortVersionString": "1.2.0-rc.1",
                "CFBundleVersion": "42",
            }
        )
        self.assertEqual(rc_parsed.version_name, "1.2.0-rc.1")
        self.assertEqual(rc_parsed.version_code, 42)

    def test_parse_bundle_version_rejects_invalid_version_name_and_build_code(self) -> None:
        bad_names: tuple[Any, ...] = (
            None,
            "",
            " 0.1.0",
            "v0.1.0",
            "$(MARKETING_VERSION)",
            "0.1..0",
            "0.1.0/beta",
            100,
            True,
        )
        for bad_name in bad_names:
            with self.subTest(version_name=bad_name), self.assertRaises(release.ReleaseError):
                release.parse_bundle_version(
                    {"CFBundleShortVersionString": bad_name, "CFBundleVersion": "1"}
                )

        bad_codes: tuple[Any, ...] = (
            None,
            "",
            "0",
            "-1",
            "01",
            "1.0",
            "1a",
            "$(CURRENT_PROJECT_VERSION)",
            True,
            False,
            1,
        )
        for bad_code in bad_codes:
            with self.subTest(version_code=bad_code), self.assertRaises(release.ReleaseError):
                release.parse_bundle_version(
                    {"CFBundleShortVersionString": "0.1.0", "CFBundleVersion": bad_code}
                )

    def test_derived_data_guard_and_archive_command_construction(self) -> None:
        cmd = release.build_archive_command(
            project_path=Path("/tmp/Chogumi.xcodeproj"),
            archive_path=Path("/tmp/chogumi-stage/Chogumi.xcarchive"),
            source_repository="Fixture/Chogumi-iOS",
            release_repository="Fixture/Chogumi-iOS-Releases",
        )
        self.assertEqual(cmd[0], "xcodebuild")
        self.assertIn("archive", cmd)
        self.assertNotIn("build", cmd)
        self.assertIn("-configuration", cmd)
        self.assertEqual(cmd[cmd.index("-configuration") + 1], "Release")
        self.assertEqual(cmd[cmd.index("-destination") + 1], "generic/platform=iOS")
        self.assertEqual(
            cmd[cmd.index("-derivedDataPath") + 1],
            "/tmp/chogumi-release-pkg-dd",
        )
        self.assertIn("CODE_SIGNING_ALLOWED=NO", cmd)
        self.assertIn("CODE_SIGNING_REQUIRED=NO", cmd)
        self.assertIn("CODE_SIGN_IDENTITY=", cmd)
        self.assertIn("OAUTH_CLIENT_ID=", cmd)
        self.assertIn("OAUTH_CLIENT_SECRET=", cmd)
        self.assertNotIn("-xcconfig", cmd)
        self.assertIn("CHOGUMI_SOURCE_REPOSITORY=Fixture/Chogumi-iOS", cmd)
        self.assertIn("CHOGUMI_RELEASE_REPOSITORY=Fixture/Chogumi-iOS-Releases", cmd)

        oauth_cmd = release.build_archive_command(
            project_path=Path("/tmp/Chogumi.xcodeproj"),
            archive_path=Path("/tmp/chogumi-stage/Chogumi.xcarchive"),
            source_repository="Fixture/Chogumi-iOS",
            release_repository="Fixture/Chogumi-iOS-Releases",
            oauth_xcconfig_path=Path("/tmp/chogumi-stage/oauth.xcconfig"),
        )
        self.assertIn("-xcconfig", oauth_cmd)
        self.assertEqual(
            oauth_cmd[oauth_cmd.index("-xcconfig") + 1],
            "/tmp/chogumi-stage/oauth.xcconfig",
        )
        self.assertNotIn("OAUTH_CLIENT_ID=", oauth_cmd)
        self.assertNotIn("OAUTH_CLIENT_SECRET=", oauth_cmd)

        invalid_dd_paths = (
            Path("DerivedData"),
            Path("/tmp/.hidden-dd"),
            Path("/Users/tester/.cache/chogumi-dd"),
            Path("/tmp/chogumi-pr-verify-dd"),
            Path("/tmp/chogumi-verifier-dd"),
        )
        for bad_dd in invalid_dd_paths:
            with self.subTest(derived_data_path=bad_dd), self.assertRaises(release.ReleaseError):
                release.validate_derived_data_path(bad_dd)

        with self.assertRaises(release.ReleaseError):
            release.build_archive_command(
                project_path=Path("/tmp/Chogumi.xcodeproj"),
                archive_path=Path("/tmp/.dot-stage/Chogumi.xcarchive"),
            )

        for bad_cfg in (Path("oauth.xcconfig"), Path("/tmp/.dot-stage/oauth.xcconfig")):
            with self.subTest(oauth_xcconfig_path=bad_cfg), self.assertRaises(release.ReleaseError):
                release.build_archive_command(
                    project_path=Path("/tmp/Chogumi.xcodeproj"),
                    archive_path=Path("/tmp/chogumi-stage/Chogumi.xcarchive"),
                    oauth_xcconfig_path=bad_cfg,
                )

    def test_oauth_credentials_resolution_private_xcconfig_and_redaction(self) -> None:
        with self.assertRaisesRegex(release.ReleaseError, "CHOGUMI_OAUTH_CLIENT_ID"):
            release.resolve_oauth_credentials({}, allow_empty=False)
        self.assertIsNone(release.resolve_oauth_credentials({}, allow_empty=True))

        for half_env in (
            {"CHOGUMI_OAUTH_CLIENT_ID": "bgmfixtureid"},
            {"CHOGUMI_OAUTH_CLIENT_SECRET": "fixturesecret"},
            {"CHOGUMI_OAUTH_CLIENT_ID": "bgmfixtureid", "CHOGUMI_OAUTH_CLIENT_SECRET": "   "},
        ):
            for allow_empty in (False, True):
                with self.subTest(env=half_env, allow_empty=allow_empty):
                    with self.assertRaisesRegex(release.ReleaseError, "同时提供或同时留空"):
                        release.resolve_oauth_credentials(half_env, allow_empty=allow_empty)

        resolved = release.resolve_oauth_credentials(
            {
                "CHOGUMI_OAUTH_CLIENT_ID": " bgmFixture123 ",
                "CHOGUMI_OAUTH_CLIENT_SECRET": " secretFixture456\n",
            }
        )
        self.assertIsNotNone(resolved)
        assert resolved is not None
        self.assertEqual(resolved.client_id, "bgmFixture123")
        self.assertEqual(resolved.client_secret, "secretFixture456")
        self.assertNotIn("bgmFixture123", repr(resolved))
        self.assertNotIn("secretFixture456", repr(resolved))

        for bad_secret in (
            "bad secret",
            "bad//comment",
            "bad/*comment*/",
            "$(INJECTED)",
            'bad"quote',
            "bad;semi",
            "bad\\slash",
            "非ASCII",
        ):
            with self.subTest(bad_secret=bad_secret):
                with self.assertRaises(release.ReleaseError) as ctx:
                    release.resolve_oauth_credentials(
                        {
                            "CHOGUMI_OAUTH_CLIENT_ID": "bgmFixture123",
                            "CHOGUMI_OAUTH_CLIENT_SECRET": bad_secret,
                        }
                    )
                self.assertNotIn(bad_secret, str(ctx.exception))

        with tempfile.TemporaryDirectory(prefix="chogumi-oauth-test-", dir="/tmp") as tmp:
            cfg = release.write_oauth_xcconfig(Path(tmp) / "oauth.xcconfig", resolved)
            mode = stat.S_IMODE(cfg.stat().st_mode)
            self.assertEqual(mode, 0o600)
            self.assertEqual(
                cfg.read_text(encoding="utf-8"),
                "OAUTH_CLIENT_ID = bgmFixture123\nOAUTH_CLIENT_SECRET = secretFixture456\n",
            )
            with self.assertRaises(FileExistsError):
                release.write_oauth_xcconfig(cfg, resolved)

        leaked_secret = "super-sensitive-token-value-1234567890"
        with self.assertRaises(release.ReleaseError) as ctx:
            release.run_tool(
                [
                    sys.executable,
                    "-c",
                    f"import sys; sys.stderr.write('prefix ' + 'x' * 180 + '{leaked_secret}\\n'); sys.exit(2)",
                ],
                "模拟失败工具",
                redact_values=(leaked_secret,),
            )
        self.assertNotIn(leaked_secret[:10], str(ctx.exception))
        self.assertIn("<redacted>", str(ctx.exception))

    def test_archived_delivery_configuration_blocks_local_auth_and_wrong_channel(self) -> None:
        sources = "Fixture/Chogumi-iOS"
        releases = "Fixture/Chogumi-iOS-Releases"
        oauth = release.OAuthCredentials(
            client_id="bgmFixtureId001",
            client_secret="fixtureSecretValue001",
        )
        with tempfile.TemporaryDirectory() as tmp:
            app = _create_compliant_app_bundle(Path(tmp))
            plist = app / "Info.plist"
            values = plistlib.loads(plist.read_bytes()) | {
                "ChogumiOAuthClientID": "",
                "ChogumiOAuthClientSecret": "",
                "ChogumiOAuthRedirectURI": "chogumi://oauth/callback",
                "CFBundleURLTypes": [
                    {
                        "CFBundleURLSchemes": ["chogumi"],
                    }
                ],
                "ChogumiSourceRepository": sources,
                "ChogumiReleaseRepository": releases,
            }
            _write_plist(plist, values)
            for name in ("LICENSE", "PRIVACY.md"):
                (app / name).write_text("fixture", encoding="utf-8")

            release.verify_delivery_configuration(app, sources, releases, "proxy")
            release.verify_delivery_configuration(app, sources, releases, "system")
            for key, bad_value in (
                ("ChogumiOAuthClientID", "synthetic-local-value"),
                ("ChogumiOAuthClientSecret", "synthetic-local-value"),
                ("ChogumiReleaseRepository", sources),
                ("ChogumiSourceRepository", releases),
            ):
                with self.subTest(key=key), self.assertRaisesRegex(release.ReleaseError, key):
                    _write_plist(plist, values | {key: bad_value})
                    release.verify_delivery_configuration(app, sources, releases, "proxy")
            _write_plist(plist, values)

            # 注入正式 OAuth 凭据时，必须核对 ID、Secret、回调 URI 与 URL scheme，且绝不泄露凭据值或混入小组件。
            with self.assertRaisesRegex(release.ReleaseError, "ChogumiOAuthClientID") as ctx:
                release.verify_delivery_configuration(
                    app, sources, releases, "proxy", oauth_credentials=oauth
                )
            self.assertNotIn(oauth.client_id, str(ctx.exception))
            self.assertNotIn(oauth.client_secret, str(ctx.exception))

            oauth_values = values | {
                "ChogumiOAuthClientID": oauth.client_id,
                "ChogumiOAuthClientSecret": oauth.client_secret,
            }
            _write_plist(plist, oauth_values)
            release.verify_delivery_configuration(
                app, sources, releases, "proxy", oauth_credentials=oauth
            )

            with self.assertRaisesRegex(release.ReleaseError, "ChogumiOAuthClientSecret") as ctx:
                _write_plist(plist, oauth_values | {"ChogumiOAuthClientSecret": "wrong-secret"})
                release.verify_delivery_configuration(
                    app, sources, releases, "proxy", oauth_credentials=oauth
                )
            self.assertNotIn(oauth.client_secret, str(ctx.exception))
            self.assertNotIn("wrong-secret", str(ctx.exception))

            with self.assertRaisesRegex(release.ReleaseError, "ChogumiOAuthRedirectURI"):
                _write_plist(plist, oauth_values | {"ChogumiOAuthRedirectURI": ""})
                release.verify_delivery_configuration(
                    app, sources, releases, "proxy", oauth_credentials=oauth
                )

            with self.assertRaisesRegex(release.ReleaseError, "CFBundleURLTypes"):
                _write_plist(plist, oauth_values | {"CFBundleURLTypes": []})
                release.verify_delivery_configuration(
                    app, sources, releases, "proxy", oauth_credentials=oauth
                )

            _write_plist(plist, oauth_values)
            widget_plist = app / "PlugIns" / "ChogumiWidgetsExtension.appex" / "Info.plist"
            original_widget_info = plistlib.loads(widget_plist.read_bytes())
            _write_plist(widget_plist, original_widget_info | {"ChogumiOAuthClientSecret": ""})
            with self.assertRaisesRegex(release.ReleaseError, "ChogumiOAuthClientSecret"):
                release.verify_delivery_configuration(
                    app, sources, releases, "proxy", oauth_credentials=oauth
                )
            _write_plist(widget_plist, original_widget_info)
            _write_plist(plist, values)

            with self.assertRaisesRegex(release.ReleaseError, "ECH"):
                release.verify_delivery_configuration(app, sources, releases, "full")
            _write_executable(app / "Chogumi", b"stripped chogumiech/ech.fixture")
            with self.assertRaisesRegex(release.ReleaseError, "ECH"):
                release.verify_delivery_configuration(app, sources, releases, "proxy")
            with self.assertRaisesRegex(release.ReleaseError, "Go-LICENSE.txt"):
                release.verify_delivery_configuration(app, sources, releases, "full")
            (app / "Go-LICENSE.txt").write_text("fixture", encoding="utf-8")
            release.verify_delivery_configuration(app, sources, releases, "full")

    def test_release_requires_explicit_ios_source_and_rejects_existing_incorrect_defaults(self) -> None:
        for name in ("", "single", "../repo", "Fixture/repo..part", "TouhouGO/Chogumi-iOS-Dev", "TouhouGO/Chogumi"):
            with self.subTest(repository=name), self.assertRaisesRegex(release.ReleaseError, "owner/repo"):
                release.release_repository_name(name, "--source-repository")
        self.assertEqual(release.release_repository_name(" Fixture/chogumi-ios ", "--source-repository"), "Fixture/chogumi-ios")

    def test_verify_archived_app_passes_valid_bundle_and_blocks_contract_violations(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app_bundle = _create_compliant_app_bundle(root, version_name="0.2.0", version_code="7")
            ver = release.verify_archived_app(app_bundle, inspect_macho=_clean_macho_inspector())
            self.assertEqual(ver, release.BundleVersion("0.2.0", 7))

        # 1. Simulator build disguised as Release must fail.
        with tempfile.TemporaryDirectory() as tmp:
            app_bundle = _create_compliant_app_bundle(Path(tmp), platform_name="iphonesimulator")
            with self.assertRaises(release.ReleaseError):
                release.verify_archived_app(app_bundle, inspect_macho=_clean_macho_inspector())

        # 2. Unstripped main binary (e.g. from `xcodebuild build`) must fail.
        with tempfile.TemporaryDirectory() as tmp:
            app_bundle = _create_compliant_app_bundle(Path(tmp))
            unstripped_nm = (
                "0000000000000000 - 00 0000    SO /tmp/App.swift\n"
                "0000000100004000 t _$s7Chogumi11AppDelegateCACycfc\n"
            )
            with self.assertRaises(release.ReleaseError):
                release.verify_archived_app(
                    app_bundle,
                    inspect_macho=_clean_macho_inspector(main_nm=unstripped_nm),
                )

        # 3. Missing or empty Metadata.appintents/extract.actionsdata must fail.
        with tempfile.TemporaryDirectory() as tmp:
            app_bundle = _create_compliant_app_bundle(Path(tmp))
            actions_file = app_bundle / "Metadata.appintents" / "extract.actionsdata"
            actions_file.write_bytes(b"")
            with self.assertRaises(release.ReleaseError):
                release.verify_archived_app(app_bundle, inspect_macho=_clean_macho_inspector())
            actions_file.unlink()
            with self.assertRaises(release.ReleaseError):
                release.verify_archived_app(app_bundle, inspect_macho=_clean_macho_inspector())

        # 4. Missing PlugIns/ChogumiWidgetsExtension.appex must fail.
        with tempfile.TemporaryDirectory() as tmp:
            app_bundle = _create_compliant_app_bundle(Path(tmp))
            widget_exec = app_bundle / "PlugIns" / "ChogumiWidgetsExtension.appex" / "ChogumiWidgetsExtension"
            widget_exec.unlink()
            with self.assertRaises(release.ReleaseError):
                release.verify_archived_app(app_bundle, inspect_macho=_clean_macho_inspector())

        # 5. Widget version mismatch must fail.
        with tempfile.TemporaryDirectory() as tmp:
            app_bundle = _create_compliant_app_bundle(Path(tmp), version_name="0.1.0", version_code="1")
            widget_plist_path = app_bundle / "PlugIns" / "ChogumiWidgetsExtension.appex" / "Info.plist"
            widget_plist = plistlib.loads(widget_plist_path.read_bytes())
            widget_plist["CFBundleVersion"] = "2"
            _write_plist(widget_plist_path, widget_plist)
            with self.assertRaises(release.ReleaseError):
                release.verify_archived_app(app_bundle, inspect_macho=_clean_macho_inspector())

        # 6. Widget linking Go ECH symbols / Go runtime sections / raw markers must fail.
        with tempfile.TemporaryDirectory() as tmp:
            app_bundle = _create_compliant_app_bundle(Path(tmp))
            with self.assertRaises(release.ReleaseError):
                release.verify_archived_app(
                    app_bundle,
                    inspect_macho=_clean_macho_inspector(
                        widget_nm="0000000100003000 T _chogumi_ech_roundtrip\n"
                    ),
                )
            with self.assertRaises(release.ReleaseError):
                release.verify_archived_app(
                    app_bundle,
                    inspect_macho=_clean_macho_inspector(
                        widget_otool="  sectname __text\n  sectname __gopclntab\n"
                    ),
                )
            widget_bin = app_bundle / "PlugIns" / "ChogumiWidgetsExtension.appex" / "ChogumiWidgetsExtension"
            _write_executable(widget_bin, b"\xcf\xfa\xed\xfe\xff Go buildinf:go1.24")
            with self.assertRaises(release.ReleaseError):
                release.verify_archived_app(app_bundle, inspect_macho=_clean_macho_inspector())

    def test_deterministic_ipa_packaging_and_ipa_contract_failures(self) -> None:
        with tempfile.TemporaryDirectory() as tmp_a, tempfile.TemporaryDirectory() as tmp_b:
            app_a = _create_compliant_app_bundle(Path(tmp_a))
            (app_a / ".DS_Store").write_bytes(b"junk")

            app_b = _create_compliant_app_bundle(Path(tmp_b))
            for item in app_b.rglob("*"):
                if item.exists() and not item.is_symlink():
                    os.utime(item, (1_700_000_000, 1_700_000_000))

            ipa_a = Path(tmp_a) / "Chogumi-0.1.0-Release-unsigned.ipa"
            ipa_b = Path(tmp_b) / "Chogumi-0.1.0-Release-unsigned.ipa"

            digest_a = release.package_unsigned_ipa(app_a, ipa_a)
            digest_b = release.package_unsigned_ipa(app_b, ipa_b)

            self.assertEqual(digest_a, digest_b)
            self.assertEqual(ipa_a.read_bytes(), ipa_b.read_bytes())
            self.assertEqual(digest_a, hashlib.sha256(ipa_a.read_bytes()).hexdigest())

            with zipfile.ZipFile(ipa_a, "r") as zf:
                names = zf.namelist()
                self.assertTrue(all(n == "Payload/" or n.startswith("Payload/Chogumi.app/") for n in names))
                self.assertFalse(any(".DS_Store" in n for n in names))
                main_mode = (zf.getinfo("Payload/Chogumi.app/Chogumi").external_attr >> 16) & 0o777
                widget_mode = (
                    zf.getinfo(
                        "Payload/Chogumi.app/PlugIns/ChogumiWidgetsExtension.appex/ChogumiWidgetsExtension"
                    ).external_attr
                    >> 16
                ) & 0o777
                plist_mode = (zf.getinfo("Payload/Chogumi.app/Info.plist").external_attr >> 16) & 0o777
                self.assertEqual(main_mode, 0o755)
                self.assertEqual(widget_mode, 0o755)
                self.assertEqual(plist_mode, 0o644)

        # Invalid IPA without Payload/ root or missing executable bit must fail verify_ipa_archive.
        with tempfile.TemporaryDirectory() as tmp:
            bad_root_ipa = Path(tmp) / "bad-root.ipa"
            with zipfile.ZipFile(bad_root_ipa, "w") as zf:
                zf.writestr("Chogumi.app/Info.plist", b"plist")
            with self.assertRaises(release.ReleaseError):
                release.verify_ipa_archive(bad_root_ipa)

            non_exec_ipa = Path(tmp) / "non-exec.ipa"
            with zipfile.ZipFile(non_exec_ipa, "w") as zf:
                for entry in (
                    "Payload/Chogumi.app/Info.plist",
                    "Payload/Chogumi.app/Chogumi",
                    "Payload/Chogumi.app/Metadata.appintents/extract.actionsdata",
                    "Payload/Chogumi.app/PlugIns/ChogumiWidgetsExtension.appex/Info.plist",
                    "Payload/Chogumi.app/PlugIns/ChogumiWidgetsExtension.appex/ChogumiWidgetsExtension",
                ):
                    zinfo = zipfile.ZipInfo(entry, date_time=(2020, 1, 1, 0, 0, 0))
                    zinfo.create_system = 3
                    zinfo.external_attr = (stat.S_IFREG | 0o644) << 16
                    zf.writestr(zinfo, b"x")
            with self.assertRaises(release.ReleaseError):
                release.verify_ipa_archive(non_exec_ipa)

    def test_release_manifest_and_sha256_contract_alignment(self) -> None:
        version = release.BundleVersion("0.1.0", 1)
        ipa_name = release.ipa_filename_for(version.version_name)
        self.assertEqual(ipa_name, "Chogumi-0.1.0-Release-unsigned.ipa")

        digest = "a" * 64
        commit = "b" * 40
        manifest = release.build_release_manifest(
            version=version,
            ipa_filename=ipa_name,
            ipa_sha256=digest,
            source_commit=commit,
        )
        raw = release.serialize_release_manifest(manifest)
        decoded = release.parse_release_manifest(raw)
        self.assertEqual(decoded["versionName"], "0.1.0")
        self.assertEqual(decoded["versionCode"], 1)
        self.assertIs(type(decoded["versionCode"]), int)
        self.assertEqual(decoded["sha256"], {ipa_name: digest})

        # Verify shasum -a 256 -c compatibility of .sha256 checksum line.
        with tempfile.TemporaryDirectory() as tmp:
            stage = Path(tmp)
            ipa_file = stage / ipa_name
            ipa_bytes = b"sample unsigned ipa payload"
            ipa_file.write_bytes(ipa_bytes)
            real_sha = hashlib.sha256(ipa_bytes).hexdigest()
            checksum_file = stage / f"{ipa_name}.sha256"
            checksum_file.write_text(
                release.format_sha256_checksum_line(ipa_name, real_sha),
                encoding="utf-8",
            )
            proc = subprocess.run(
                ["shasum", "-a", "256", "-c", checksum_file.name],
                cwd=stage,
                capture_output=True,
                text=True,
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)

        # Invalid manifests must all raise ReleaseError.
        invalid_manifests: tuple[Any, ...] = (
            {"versionName": "0.1.0", "versionCode": True, "sha256": {ipa_name: digest}},
            {"versionName": "0.1.0", "versionCode": "1", "sha256": {ipa_name: digest}},
            {"versionName": "0.1.0", "versionCode": 0, "sha256": {ipa_name: digest}},
            {"versionName": "0.1.0", "versionCode": 1, "sha256": {"notes.txt": digest}},
            {
                "versionName": "0.1.0",
                "versionCode": 1,
                "sha256": {ipa_name: digest, "extra.ipa": digest},
            },
            {
                "versionName": "0.1.0",
                "versionCode": 1,
                "sha256": {f"sub/{ipa_name}": digest},
            },
            {
                "versionName": "0.1.0",
                "versionCode": 1,
                "sha256": {ipa_name: "A" * 64},
            },
            {
                "versionName": "0.1.0",
                "versionCode": 1,
                "sha256": {"Chogumi-0.2.0-Release-unsigned.ipa": digest},
            },
        )
        for bad_manifest in invalid_manifests:
            with self.subTest(manifest=bad_manifest), self.assertRaises(release.ReleaseError):
                release.parse_release_manifest(json.dumps(bad_manifest))

    def test_widget_embedded_frameworks_scan_and_non_macho_resources(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            app_bundle = _create_compliant_app_bundle(Path(tmp))
            fw_dir = (
                app_bundle
                / "PlugIns"
                / "ChogumiWidgetsExtension.appex"
                / "Frameworks"
                / "Helper.framework"
            )
            _write_plist(fw_dir / "Info.plist", {"CFBundleIdentifier": "io.github.touhougo.helper"})
            _write_executable(fw_dir / "Helper", b"\xcf\xfa\xed\xfe-clean-helper")

            def strict_inspector(binary_path: Path) -> tuple[str, str]:
                if binary_path.name == "Info.plist":
                    raise AssertionError("Non-Mach-O plist must not be passed to nm/otool")
                return _clean_macho_inspector()(binary_path)

            ver = release.verify_archived_app(app_bundle, inspect_macho=strict_inspector)
            self.assertEqual(ver, release.BundleVersion("0.1.0", 1))

            _write_executable(fw_dir / "Helper", b"\xcf\xfa\xed\xfe-chogumi_ech_create")
            with self.assertRaises(release.ReleaseError):
                release.verify_archived_app(app_bundle, inspect_macho=strict_inspector)

    def test_source_revision_requires_clean_worktree_unless_allow_dirty(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            subprocess.run(["git", "init", "-q"], cwd=repo, check=True)
            subprocess.run(["git", "config", "user.name", "Test"], cwd=repo, check=True)
            subprocess.run(["git", "config", "user.email", "test@example.com"], cwd=repo, check=True)
            tracked = repo / "README.md"
            tracked.write_text("hello\n", encoding="utf-8")
            subprocess.run(["git", "add", "README.md"], cwd=repo, check=True)
            subprocess.run(["git", "commit", "-q", "-m", "init"], cwd=repo, check=True)

            clean_sha = release.source_revision(repo, allow_dirty=False)
            self.assertRegex(clean_sha, r"^[0-9a-f]{40}$")

            # 保持 Git 状态干净，同时在本机放置被忽略的 OAuth 文件。
            config_dir = repo / ".git" / "info"
            (config_dir / "exclude").write_text("Config/OAuthApp.local.xcconfig\n", encoding="utf-8")
            local_oauth = repo / "Config" / "OAuthApp.local.xcconfig"
            local_oauth.parent.mkdir()
            local_oauth.write_text("OAUTH_CLIENT_ID = synthetic-local-id\n", encoding="utf-8")
            self.assertEqual(release.source_revision(repo), clean_sha)
            with tempfile.TemporaryDirectory() as staging:
                copied = release.prepare_archive_source(repo, clean_sha, Path(staging))
                self.assertEqual((copied / "README.md").read_text(encoding="utf-8"), "hello\n")
                self.assertFalse((copied / "Config" / local_oauth.name).exists())

            (repo / "untracked.txt").write_text("dirty\n", encoding="utf-8")
            with self.assertRaises(release.ReleaseError):
                release.source_revision(repo, allow_dirty=False)
            self.assertEqual(release.source_revision(repo, allow_dirty=True), f"{clean_sha}-dirty")

    def test_cli_rejects_dot_derived_data_before_xcodebuild(self) -> None:
        proc = subprocess.run(
            [sys.executable, "-I", str(SCRIPT_PATH), "--derived-data-path", "/tmp/.bad-dd"],
            capture_output=True,
            text=True,
        )
        self.assertEqual(proc.returncode, 1)
        self.assertIn("DerivedData", proc.stderr)

    def test_cli_requires_oauth_credentials_by_default(self) -> None:
        clean_env = {
            k: v
            for k, v in os.environ.items()
            if k not in ("CHOGUMI_OAUTH_CLIENT_ID", "CHOGUMI_OAUTH_CLIENT_SECRET")
        }
        proc = subprocess.run(
            [
                sys.executable,
                "-I",
                str(SCRIPT_PATH),
                "--source-repository",
                "Fixture/Chogumi-iOS",
            ],
            capture_output=True,
            text=True,
            env=clean_env,
        )
        self.assertEqual(proc.returncode, 1)
        self.assertIn("CHOGUMI_OAUTH_CLIENT_ID", proc.stderr)

    def test_release_workflow_injects_oauth_secrets_and_guards_tag_releases(self) -> None:
        workflow_path = SCRIPT_PATH.parents[2] / ".github" / "workflows" / "release.yml"
        workflow = workflow_path.read_text(encoding="utf-8")
        self.assertIn("CHOGUMI_OAUTH_CLIENT_ID: ${{ secrets.CHOGUMI_OAUTH_CLIENT_ID }}", workflow)
        self.assertIn(
            "CHOGUMI_OAUTH_CLIENT_SECRET: ${{ secrets.CHOGUMI_OAUTH_CLIENT_SECRET }}",
            workflow,
        )
        self.assertNotIn("OAUTH_CLIENT_ID=", workflow)
        self.assertNotIn("OAUTH_CLIENT_SECRET=", workflow)
        self.assertIn('"$GITHUB_EVENT_NAME" = "workflow_dispatch"', workflow)
        self.assertIn(
            "if: github.event_name == 'push' && startsWith(github.ref, 'refs/tags/v') && !github.event.repository.private",
            workflow,
        )


if __name__ == "__main__":
    unittest.main()
