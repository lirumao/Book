"""云端发布、轻量标签发版与在线门禁回归测试。"""
from __future__ import annotations

import base64
import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
import urllib.error
from argparse import Namespace
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "tools"
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import cloud_release  # noqa: E402
import publish  # noqa: E402
import quality  # noqa: E402
import release  # noqa: E402
import tag_release  # noqa: E402


class FakeResponse:
    def __init__(self, body: bytes = b"{}") -> None:
        self.body = body

    def read(self) -> bytes:
        return self.body

    def __enter__(self) -> "FakeResponse":
        return self

    def __exit__(self, exc_type, exc, tb) -> None:
        return None


class CloudTagTests(unittest.TestCase):
    def test_parse_release_tag_accepts_existing_version_format(self) -> None:
        self.assertEqual(
            cloud_release.parse_release_tag("v0.1.74+79"),
            (0, 1, 74, 79),
        )
        for invalid in (
            "0.1.74+79",
            "v0.1.74",
            "v0.1.74+79-rc1",
            "v1.2.3+4+5",
            "v",
        ):
            with self.subTest(tag=invalid), self.assertRaises(SystemExit):
                cloud_release.parse_release_tag(invalid)

    def test_tag_must_match_pubspec_version_strictly(self) -> None:
        version = (0, 1, 75, 80)
        self.assertEqual(
            cloud_release.ensure_tag_matches_pubspec("v0.1.75+80", version),
            version,
        )
        with self.assertRaises(SystemExit):
            cloud_release.ensure_tag_matches_pubspec("v0.1.75+81", version)
        with self.assertRaises(SystemExit):
            cloud_release.ensure_tag_matches_pubspec("v0.1.75+80", (0, 1, 74, 79))

    def test_commit_must_be_on_main_and_worktree_clean(self) -> None:
        ok = subprocess.CompletedProcess([], 0, stdout="", stderr="")
        with mock.patch.object(release, "run", return_value=ok):
            cloud_release.ensure_commit_on_main("abc123", "origin/main")
        with mock.patch.object(
            release, "run", return_value=subprocess.CompletedProcess([], 1, stdout="", stderr="")
        ):
            with self.assertRaises(SystemExit):
                cloud_release.ensure_commit_on_main("abc123", "origin/main")
        with mock.patch.object(release, "git_source_state", return_value=("abc123", True)):
            with self.assertRaises(SystemExit):
                cloud_release.ensure_worktree_clean()
        with mock.patch.object(release, "git_source_state", return_value=(None, False)):
            with self.assertRaises(SystemExit):
                cloud_release.ensure_worktree_clean()
        with mock.patch.object(release, "git_source_state", return_value=("abc123", False)):
            self.assertEqual(cloud_release.ensure_worktree_clean(), "abc123")

    def test_release_lookup_distinguishes_absent_and_failure(self) -> None:
        with mock.patch.object(cloud_release, "urlopen", return_value=FakeResponse()) as call:
            self.assertTrue(cloud_release.github_release_exists("v0.1.75+80", "lirumao/Book", "token"))
        request = call.call_args.args[0]
        self.assertIn("/releases/tags/v0.1.75%2B80", request.full_url)
        not_found = urllib.error.HTTPError(request.full_url, 404, "Not Found", None, None)
        with mock.patch.object(cloud_release, "urlopen", side_effect=not_found):
            self.assertFalse(cloud_release.github_release_exists("v0.1.75+80", "lirumao/Book", "token"))
        server_error = urllib.error.HTTPError(request.full_url, 500, "Error", None, None)
        with mock.patch.object(cloud_release, "urlopen", side_effect=server_error):
            with self.assertRaises(SystemExit):
                cloud_release.github_release_exists("v0.1.75+80", "lirumao/Book", "token")
        with mock.patch.object(
            cloud_release, "urlopen", side_effect=urllib.error.URLError("offline")
        ):
            with self.assertRaises(SystemExit):
                cloud_release.github_release_exists("v0.1.75+80", "lirumao/Book", "token")

    def test_existing_release_blocks_publish(self) -> None:
        with mock.patch.object(cloud_release, "github_release_exists", return_value=True):
            with self.assertRaises(SystemExit):
                cloud_release.ensure_release_absent("v0.1.75+80")
        with mock.patch.object(cloud_release, "github_release_exists", return_value=False):
            cloud_release.ensure_release_absent("v0.1.75+80")


class CloudSigningTests(unittest.TestCase):
    def _env(self, keystore: bytes = b"fake-keystore-bytes") -> dict[str, str]:
        return {
            "RELEASE_KEYSTORE_BASE64": base64.b64encode(keystore).decode("ascii"),
            "RELEASE_STORE_PASSWORD": "fake-store-secret",
            "RELEASE_KEY_ALIAS": "fake-alias",
            "RELEASE_KEY_PASSWORD": "fake-key-secret",
        }

    def test_restore_and_cleanup_signing_never_prints_values(self) -> None:
        keystore_bytes = b"fake-keystore-bytes"
        with tempfile.TemporaryDirectory() as tmp, mock.patch("builtins.print") as printed:
            root = Path(tmp)
            keystore, properties = cloud_release.restore_signing(root, self._env(keystore_bytes))
            self.assertEqual(keystore, root / "android/release-signing.keystore")
            self.assertEqual(keystore.read_bytes(), keystore_bytes)
            text = properties.read_text(encoding="utf-8")
            self.assertIn("storeFile=release-signing.keystore", text)
            self.assertIn("storePassword=fake-store-secret", text)
            self.assertIn("keyAlias=fake-alias", text)
            self.assertIn("keyPassword=fake-key-secret", text)
            output = " ".join(str(call) for call in printed.call_args_list)
            for secret in (
                "fake-store-secret",
                "fake-alias",
                "fake-key-secret",
                self._env()["RELEASE_KEYSTORE_BASE64"],
            ):
                self.assertNotIn(secret, output)
            with self.assertRaises(SystemExit):
                cloud_release.restore_signing(root, self._env(keystore_bytes))
            cloud_release.cleanup_signing(root)
            self.assertFalse(keystore.exists())
            self.assertFalse(properties.exists())

    def test_restore_signing_rejects_missing_or_invalid_secrets(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            env = self._env()
            env.pop("RELEASE_KEY_ALIAS")
            with self.assertRaises(SystemExit) as missing:
                cloud_release.restore_signing(root, env)
            self.assertIn("RELEASE_KEY_ALIAS", str(missing.exception))
            self.assertNotIn("fake-store-secret", str(missing.exception))
            bad = self._env()
            bad["RELEASE_KEYSTORE_BASE64"] = "not-base64!!!"
            with self.assertRaises(SystemExit):
                cloud_release.restore_signing(root, bad)
            newline = self._env()
            newline["RELEASE_KEY_PASSWORD"] = "line1\nline2"
            with self.assertRaises(SystemExit):
                cloud_release.restore_signing(root, newline)
            self.assertFalse((root / "android/release-signing.keystore").exists())


class CloudPublishTests(unittest.TestCase):
    def _manifest(self, apk: Path) -> dict[str, object]:
        data = apk.read_bytes()
        return {
            "package": release.APP_ID,
            "version": "0.1.75+80",
            "versionName": "0.1.75",
            "versionCode": 80,
            "abi": "arm64",
            "apk": apk.name,
            "apk_size": len(data),
            "apk_sha256": hashlib.sha256(data).hexdigest(),
            "cert_sha256": release.EXPECTED_CERT_SHA256,
            "source_commit": "abc123",
            "source_dirty": False,
            "built_at_utc": "2026-12-23T00:00:00+00:00",
        }

    def test_manifest_validation_rejects_identity_version_cert_and_dirty_mismatch(self) -> None:
        version = (0, 1, 75, 80)
        manifest = {
            "package": release.APP_ID,
            "version": "0.1.75+80",
            "versionName": "0.1.75",
            "versionCode": 80,
            "abi": "arm64",
            "cert_sha256": release.EXPECTED_CERT_SHA256,
            "source_commit": "abc123",
            "source_dirty": False,
        }
        cloud_release.validate_manifest_for_release(manifest, version, "abc123")
        for key, value in (
            ("package", "cn.kairox.leaf.other"),
            ("version", "0.1.74+79"),
            ("versionName", "0.1.74"),
            ("versionCode", 79),
            ("abi", "universal"),
            ("cert_sha256", "0" * 64),
            ("source_commit", "def456"),
            ("source_dirty", True),
        ):
            with self.subTest(key=key), self.assertRaises(SystemExit):
                cloud_release.validate_manifest_for_release(
                    dict(manifest, **{key: value}), version, "abc123"
                )

    def test_publish_reuses_existing_manifest_and_release_command(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            apk = root / "Book-0.1.75+80-arm64.apk"
            apk.write_bytes(b"verified-apk-bytes")
            manifest_path = root / (apk.name + ".manifest.json")
            manifest_path.write_text(json.dumps(self._manifest(apk)), encoding="utf-8")
            args = Namespace(
                tag="v0.1.75+80",
                expected_commit="abc123",
                main_ref="origin/main",
                abi="arm64",
                notes="",
            )
            completed = subprocess.CompletedProcess([], 0, stdout="", stderr="")
            with (
                mock.patch.object(release, "current_version", return_value=(0, 1, 75, 80)),
                mock.patch.object(cloud_release, "git_head", return_value="abc123"),
                mock.patch.object(cloud_release, "ensure_commit_on_main") as on_main,
                mock.patch.object(cloud_release, "ensure_release_absent") as absent,
                mock.patch.object(publish, "archived_paths", return_value=(apk, manifest_path)),
                mock.patch.object(
                    release, "verify_apk", return_value=release.EXPECTED_CERT_SHA256
                ),
                mock.patch.object(
                    cloud_release.subprocess, "run", return_value=completed
                ) as run_mock,
            ):
                cloud_release.cmd_publish(args)
        on_main.assert_called_once_with("abc123", "origin/main")
        absent.assert_called_once_with("v0.1.75+80")
        command = run_mock.call_args.args[0]
        self.assertEqual(command[:4], ["gh", "release", "create", "v0.1.75+80"])
        self.assertEqual(command[command.index("--title") + 1], "Book 0.1.75+80")
        self.assertEqual(command[command.index("--target") + 1], "abc123")
        notes = command[command.index("--notes") + 1]
        self.assertIn("Book 0.1.75+80（arm64）", notes)
        self.assertIn(release.EXPECTED_CERT_SHA256, notes)
        self.assertIn(str(apk), command)
        self.assertIn(str(manifest_path), command)

    def test_publish_does_not_upload_when_release_already_exists(self) -> None:
        args = Namespace(
            tag="v0.1.75+80",
            expected_commit="abc123",
            main_ref="origin/main",
            abi="arm64",
            notes="",
        )
        with (
            mock.patch.object(release, "current_version", return_value=(0, 1, 75, 80)),
            mock.patch.object(cloud_release, "git_head", return_value="abc123"),
            mock.patch.object(cloud_release, "ensure_commit_on_main"),
            mock.patch.object(
                cloud_release, "ensure_release_absent", side_effect=SystemExit("存在")
            ),
            mock.patch.object(cloud_release.subprocess, "run") as run_mock,
        ):
            with self.assertRaises(SystemExit):
                cloud_release.cmd_publish(args)
        run_mock.assert_not_called()


class TagReleaseTests(unittest.TestCase):
    def test_next_release_version_is_monotonic_and_updates_build(self) -> None:
        delivered = [("cn.kairox.leaf.epub", (0, 1, 74, 79), Path("old.apk"))]
        current, target = tag_release.next_release_version(
            "patch",
            current=(0, 1, 74, 79),
            delivered=delivered,
            history=[(0, 1, 74, 79), (0, 1, 73, 78)],
        )
        self.assertEqual(current, (0, 1, 74, 79))
        self.assertEqual(target, (0, 1, 75, 80))
        _, minor = tag_release.next_release_version(
            "minor", current=(0, 1, 74, 79), delivered=delivered, history=[]
        )
        self.assertEqual(minor, (0, 2, 0, 80))

    def test_existing_tag_is_rejected_and_push_is_atomic_without_force(self) -> None:
        tag_release.ensure_tag_available("v0.1.75+80", False, False)
        with self.assertRaises(SystemExit):
            tag_release.ensure_tag_available("v0.1.75+80", True, False)
        with self.assertRaises(SystemExit):
            tag_release.ensure_tag_available("v0.1.75+80", False, True)
        command = tag_release.atomic_push_command("v0.1.75+80")
        self.assertEqual(
            command,
            ["push", "--atomic", "origin", "main", "refs/tags/v0.1.75+80"],
        )
        self.assertNotIn("--force", command)
        self.assertNotIn("-f", command)


class WrapperModeTests(unittest.TestCase):
    def test_project_gradle_wrapper_keeps_executable_bit(self) -> None:
        result = quality.check_gradle_wrapper_mode(ROOT)
        self.assertTrue(result.ok, result.failures)


class OnlineQualityTests(unittest.TestCase):
    def test_online_and_local_dependency_commands_preserve_local_default(self) -> None:
        self.assertEqual(
            quality.flutter_pub_get_command(False),
            ["flutter", "pub", "get", "--offline"],
        )
        self.assertEqual(
            quality.flutter_pub_get_command(True),
            ["flutter", "pub", "get"],
        )
        local = quality.gradle_jvm_command(False)
        online = quality.gradle_jvm_command(True)
        self.assertIn("--offline", local)
        self.assertNotIn("--offline", online)
        self.assertNotIn("--no-daemon", local)
        self.assertIn("--no-daemon", online)
        self.assertTrue(local[0].endswith(("gradlew", "gradlew.bat")))

    def test_quality_steps_forward_online_flag(self) -> None:
        with mock.patch.object(quality, "_run_step", return_value=0) as step:
            quality._prepare_flutter(True)
            step.assert_called_with(["flutter", "pub", "get"])
            quality._prepare_flutter(False)
            step.assert_called_with(["flutter", "pub", "get", "--offline"])
        with mock.patch.object(quality, "_run_step", return_value=0) as step:
            quality._run_android_jvm(True)
            command = step.call_args.args[0]
            self.assertIn("--no-daemon", command)
            self.assertNotIn("--offline", command)
            self.assertEqual(step.call_args.kwargs["cwd"], quality.ROOT / "android")


class ReleaseOnlineTests(unittest.TestCase):
    def _run_cmd(
        self,
        *,
        skip_quality: bool,
        online: bool,
    ) -> tuple[mock.Mock, list[list[str]]]:
        current = (0, 1, 75, 80)
        calls: list[list[str]] = []

        def fake_run(command: list[str], **kwargs):
            calls.append(command)
            return subprocess.CompletedProcess(command, 0)

        args = Namespace(
            bump="patch",
            no_bump=True,
            same_version=False,
            abi="arm64",
            skip_quality=skip_quality,
            online=online,
        )
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            apk = root / "build/app/outputs/flutter-apk/app-release.apk"
            apk.parent.mkdir(parents=True)
            apk.write_bytes(b"apk")
            lock = mock.MagicMock()
            lock.__enter__.return_value = lock
            lock.__exit__.return_value = False
            quality_mock = mock.Mock()
            with mock.patch.multiple(
                release,
                ROOT=root,
                ReleaseLock=mock.Mock(return_value=lock),
                lock_path=mock.Mock(return_value=root / ".release.lock"),
                signing_preflight=mock.Mock(),
                git_source_state=mock.Mock(return_value=("abc123", False)),
                resolve_target=mock.Mock(return_value=(current, current, root / "dest.apk")),
                run=mock.Mock(side_effect=fake_run),
                run_quality_checks=quality_mock,
                verify_apk=mock.Mock(return_value=release.EXPECTED_CERT_SHA256),
                build_manifest=mock.Mock(return_value={"apk_sha256": "x"}),
                archive_artifact=mock.Mock(
                    return_value=(root / "dest.apk", root / "dest.manifest.json", "digest")
                ),
            ):
                release.cmd_release(args)
        return quality_mock, calls

    def test_cloud_flags_skip_quality_and_use_online_pub_get(self) -> None:
        quality_mock, calls = self._run_cmd(skip_quality=True, online=True)
        quality_mock.assert_not_called()
        self.assertEqual(calls[0], ["flutter", "pub", "get"])
        self.assertEqual(
            calls[1],
            ["flutter", "build", "apk", "--release", "--target-platform", "android-arm64"],
        )

    def test_local_default_still_runs_quality_and_offline_pub_get(self) -> None:
        quality_mock, calls = self._run_cmd(skip_quality=False, online=False)
        quality_mock.assert_called_once_with()
        self.assertEqual(calls[0], ["flutter", "pub", "get", "--offline"])
        self.assertEqual(release.pub_get_command(False), ["flutter", "pub", "get", "--offline"])
        self.assertEqual(release.pub_get_command(True), ["flutter", "pub", "get"])


if __name__ == "__main__":
    unittest.main()
