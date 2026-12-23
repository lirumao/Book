"""工程自动化回归测试：版本算法、契约检查与增量测试映射。"""
from __future__ import annotations

import hashlib
import json
import sys
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "tools"
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import build_apk  # noqa: E402
import publish  # noqa: E402
import quality  # noqa: E402
import release  # noqa: E402


class VersionTests(unittest.TestCase):
    def test_parse_version_accepts_project_format(self) -> None:
        self.assertEqual(release.parse_version("0.1.67+72"), (0, 1, 67, 72))
        with self.assertRaises(SystemExit):
            release.parse_version("0.1.67")

    def test_next_version_uses_highest_known_version_and_build(self) -> None:
        current = (0, 1, 67, 72)
        history = [(0, 1, 67, 72), (0, 1, 65, 70)]
        delivered = [("cn.kairox.leaf.epub", (0, 1, 67, 72), Path("a.apk"))]
        self.assertEqual(
            release.next_version(current, "patch", history, delivered),
            (0, 1, 68, 73),
        )
        self.assertEqual(
            release.next_version(current, "minor", history, delivered),
            (0, 2, 0, 73),
        )
        self.assertEqual(
            release.next_version(current, "major", history, delivered),
            (1, 0, 0, 73),
        )
        newer_history = [(1, 2, 3, 90)]
        self.assertEqual(
            release.next_version(current, "patch", newer_history, delivered),
            (1, 2, 4, 91),
        )

    def test_validate_target_rejects_reuse_and_non_monotonic_build(self) -> None:
        delivered = [
            ("cn.kairox.leaf.epub", (0, 1, 67, 72), Path("Book-0.1.67+72-arm64.apk")),
            ("cn.kairox.leaf.epub", (0, 1, 67, 72), Path("Book-0.1.67+72-universal.apk")),
            ("cn.kairox.leaf.epub", (0, 1, 65, 70), Path("Book-0.1.65+70-arm64.apk")),
        ]
        release.validate_target((0, 1, 68, 73), False, delivered)
        release.validate_target((0, 1, 67, 72), True, delivered)
        with self.assertRaises(SystemExit):
            release.validate_target((0, 1, 67, 73), False, delivered)
        with self.assertRaises(SystemExit):
            release.validate_target((0, 1, 68, 72), False, delivered)
        with self.assertRaises(SystemExit):
            release.validate_target((0, 1, 66, 75), True, delivered)
        with self.assertRaises(SystemExit):
            release.validate_target((0, 1, 67, 71), True, delivered)

    def test_resolve_target_is_side_effect_free_and_same_version_reuses_current(self) -> None:
        args = Namespace(bump="patch", no_bump=False, same_version=False, abi="arm64")
        with tempfile.TemporaryDirectory() as tmp, mock.patch.multiple(
            release,
            current_version=mock.Mock(return_value=(0, 1, 67, 72)),
            delivered_versions=mock.Mock(
                return_value=(
                    [("cn.kairox.leaf.epub", (0, 1, 67, 72), Path("old.apk"))],
                    set(),
                )
            ),
            git_versions=mock.Mock(return_value=[]),
            RELEASES_DIR=Path(tmp),
        ):
            current, target, dest = release.resolve_target(args)
            self.assertEqual(current, (0, 1, 67, 72))
            self.assertEqual(target, (0, 1, 68, 73))
            self.assertEqual(dest.name, "Book-0.1.68+73-arm64.apk")
            same = Namespace(bump="patch", no_bump=False, same_version=True, abi="universal")
            _, target, dest = release.resolve_target(same)
            self.assertEqual(target, (0, 1, 67, 72))
            self.assertEqual(dest.name, "Book-0.1.67+72-universal.apk")

    def test_duplicate_destination_is_rejected_before_version_write(self) -> None:
        args = Namespace(bump="patch", no_bump=False, same_version=False, abi="arm64")
        with tempfile.TemporaryDirectory() as tmp:
            existing = Path(tmp) / "Book-0.1.68+73-arm64.apk"
            existing.write_bytes(b"apk")
            with mock.patch.multiple(
                release,
                current_version=mock.Mock(return_value=(0, 1, 67, 72)),
                delivered_versions=mock.Mock(
                    return_value=(
                        [("cn.kairox.leaf.epub", (0, 1, 67, 72), Path("old.apk"))],
                        set(),
                    )
                ),
                git_versions=mock.Mock(return_value=[]),
                RELEASES_DIR=Path(tmp),
            ):
                with self.assertRaises(SystemExit):
                    release.resolve_target(args)


    def test_release_lock_blocks_concurrent_publisher_and_recovers_after_exit(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / ".release.lock"
            with release.ReleaseLock(path):
                with self.assertRaises(SystemExit):
                    release.ReleaseLock(path).__enter__()
            with release.ReleaseLock(path):
                pass

    def test_archive_artifact_writes_manifest_atomically_and_refuses_overwrite(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            apk = root / "app-release.apk"
            data = b"verified-apk-bytes"
            apk.write_bytes(data)
            manifest = {
                "package": release.APP_ID,
                "version": "0.1.69+74",
                "apk_sha256": hashlib.sha256(data).hexdigest(),
                "apk_size": len(data),
                "cert_sha256": release.EXPECTED_CERT_SHA256,
                "source_commit": "abc123",
                "source_dirty": False,
            }
            dest = root / "archive" / "Book-0.1.69+74-arm64.apk"
            archived, manifest_path, digest = release.archive_artifact(apk, dest, manifest)
            self.assertEqual(archived, dest)
            self.assertEqual(digest, manifest["apk_sha256"])
            self.assertEqual(dest.read_bytes(), data)
            self.assertEqual(json.loads(manifest_path.read_text(encoding="utf-8")), manifest)
            self.assertEqual(
                list(dest.parent.glob("*.tmp-*")),
                [],
            )
            with self.assertRaises(SystemExit):
                release.archive_artifact(apk, dest, manifest)
            self.assertEqual(dest.read_bytes(), data)

            bad = dict(manifest, apk_sha256="0" * 64)
            bad_dest = root / "archive" / "Book-0.1.70+75-arm64.apk"
            with self.assertRaises(SystemExit):
                release.archive_artifact(apk, bad_dest, bad)
            self.assertFalse(bad_dest.exists())
            self.assertFalse(bad_dest.with_name(bad_dest.name + ".manifest.json").exists())
            self.assertEqual(list(dest.parent.glob("*.tmp-*")), [])


class ContractTests(unittest.TestCase):
    def test_real_project_contracts_pass(self) -> None:
        results = quality.run_contracts(ROOT)
        failures = [
            f"{result.name}: {failure}"
            for result in results
            for failure in result.failures
        ]
        self.assertEqual(failures, [])

    def test_registry_reports_missing_and_unregistered_tests(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "test").mkdir()
            (root / "docs").mkdir()
            (root / "test/a_test.dart").write_text("void main() {}\n", encoding="utf-8")
            (root / "test/b_test.dart").write_text("void main() {}\n", encoding="utf-8")
            doc = root / "docs/TEST_FILES.md"
            doc.write_text(
                "| 路径 | 说明 |\n|---|---|\n"
                "| `test/a_test.dart` | A |\n"
                "| `test/gone_test.dart` | G |\n",
                encoding="utf-8",
            )
            result = quality.check_test_registry(root)
            self.assertFalse(result.ok)
            self.assertTrue(any("b_test.dart" in item for item in result.failures))
            self.assertTrue(any("gone_test.dart" in item for item in result.failures))
            doc.write_text(
                "| 路径 | 说明 |\n|---|---|\n"
                "| `test/a_test.dart` | A |\n"
                "| `test/b_test.dart` | B |\n",
                encoding="utf-8",
            )
            self.assertTrue(quality.check_test_registry(root).ok)
            android = root / "android/app/src/test/java/cn/kairox/leaf/ATest.java"
            android.parent.mkdir(parents=True)
            android.write_text("class ATest {}\n", encoding="utf-8")
            result = quality.check_test_registry(root)
            self.assertFalse(result.ok)
            self.assertTrue(any("ATest.java" in item for item in result.failures))
            doc.write_text(
                doc.read_text(encoding="utf-8")
                + "| `android/app/src/test/java/cn/kairox/leaf/ATest.java` | A |\n",
                encoding="utf-8",
            )
            self.assertTrue(quality.check_test_registry(root).ok)

    def test_quality_has_no_device_instrumented_test_flow(self) -> None:
        for name in (
            "_run_android_instrumented",
            "connected_android_device",
            "_adb",
            "cmd_android_instrumented",
        ):
            self.assertFalse(hasattr(quality, name))
        for forbidden in ("android-instrumented", "androidTest", "_adb"):
            self.assertNotIn(forbidden, (TOOLS / "quality.py").read_text(encoding="utf-8"))

    def test_bridge_contract_detects_missing_or_unused_native_case(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "lib").mkdir()
            (root / "lib/main.dart").write_text(
                "final bridge = MethodChannel('leaf');\n"
                "Future<void> f() => bridge.invokeMethod('home');\n",
                encoding="utf-8",
            )
            java = root / "android/app/src/main/java/cn/kairox/leaf/MainActivity.java"
            java.parent.mkdir(parents=True)
            java.write_text(
                "switch(c.method){\n"
                ' case "home": r.success(null); break;\n'
                ' case "stale": r.success(null); break;\n'
                " default:r.notImplemented();\n}\n",
                encoding="utf-8",
            )
            result = quality.check_bridge_contract(root)
            self.assertFalse(result.ok)
            self.assertTrue(any("stale" in item for item in result.failures))

    def test_incremental_mapping_selects_domain_tests_or_falls_back(self) -> None:
        all_tests = quality.all_flutter_tests(ROOT)
        self.assertGreaterEqual(len(all_tests), 7)
        self.assertEqual(
            quality.tests_for_changes(["lib/sound/leaf_sound.dart"], ROOT),
            [quality.SOUND_TEST],
        )
        self.assertEqual(
            set(quality.tests_for_changes(["lib/stats/stats_view.dart"], ROOT)),
            set(quality.STATS_TESTS),
        )
        self.assertEqual(
            quality.tests_for_changes(["lib/reader/bookmarks_model.dart"], ROOT),
            [quality.READER_TEST],
        )
        self.assertEqual(
            set(quality.tests_for_changes(["lib/reader/reading_layout.dart"], ROOT)),
            {quality.READER_TEST, quality.READER_ENGINE_TEST},
        )
        self.assertEqual(
            set(quality.tests_for_changes(["lib/reading_state_io.dart"], ROOT)),
            {quality.STATE_TEST, quality.READER_TEST},
        )
        self.assertEqual(
            quality.tests_for_changes(["lib/txt_import.dart"], ROOT),
            [quality.TEXT_TEST],
        )
        self.assertEqual(
            set(quality.tests_for_changes(["lib/annotation_anchor.dart"], ROOT)),
            {*quality.STATS_TESTS, quality.STATE_TEST, quality.READER_TEST},
        )
        self.assertEqual(
            quality.tests_for_changes(["lib/main.dart"], ROOT),
            all_tests,
        )
        self.assertEqual(
            quality.tests_for_changes(["test/leaf_sound_test.dart"], ROOT),
            [quality.SOUND_TEST],
        )
        self.assertEqual(
            quality.tests_for_changes(["test/support/leaf_stats_fixture.dart"], ROOT),
            all_tests,
        )
        self.assertEqual(quality.tests_for_changes(["docs/ARCHITECTURE.md"], ROOT), [])
        self.assertEqual(quality.tests_for_changes(["tools/quality.py"], ROOT), [])
        self.assertEqual(
            quality.tests_for_changes(
                ["android/app/src/test/java/cn/kairox/leaf/ATest.java"], ROOT
            ),
            [],
        )
        self.assertFalse((ROOT / "android/app/src/androidTest").exists())
        self.assertEqual(
            quality.tests_for_changes(
                ["android/app/src/main/java/cn/kairox/leaf/EpubArchive.java"], ROOT
            ),
            all_tests,
        )

    def test_release_entry_points_are_callable(self) -> None:
        for module in (build_apk, publish):
            with self.subTest(module=module.__name__):
                self.assertTrue(callable(module.main))


class PublishTests(unittest.TestCase):
    def test_format_version_tag_and_title(self) -> None:
        version = (0, 1, 69, 74)
        self.assertEqual(publish.format_version(version), "0.1.69+74")
        self.assertEqual(publish.release_tag(version), "v0.1.69+74")
        self.assertEqual(publish.release_title(version), "Book 0.1.69+74")

    def test_archived_paths_follow_release_archive_naming(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            with mock.patch.object(publish.release, "RELEASES_DIR", Path(tmp)):
                apk, manifest_path = publish.archived_paths((0, 1, 69, 74), "arm64")
            self.assertEqual(apk.name, "Book-0.1.69+74-arm64.apk")
            self.assertEqual(
                manifest_path.name, "Book-0.1.69+74-arm64.apk.manifest.json"
            )
            self.assertEqual(manifest_path.parent, apk.parent)

    def test_release_notes_include_manifest_evidence_and_extra(self) -> None:
        manifest = {
            "package": release.APP_ID,
            "version": "0.1.69+74",
            "abi": "arm64",
            "apk": "Book-0.1.69+74-arm64.apk",
            "apk_size": 12345,
            "apk_sha256": "a" * 64,
            "cert_sha256": release.EXPECTED_CERT_SHA256,
            "source_commit": "abc123",
            "source_dirty": False,
            "built_at_utc": "2026-12-21T00:00:00+00:00",
        }
        notes = publish.release_notes(manifest, "人工补充说明")
        self.assertIn("Book 0.1.69+74（arm64）", notes)
        self.assertIn("a" * 64, notes)
        self.assertIn("abc123", notes)
        self.assertIn("人工补充说明", notes)
        self.assertNotIn("未提交改动", notes)
        dirty_notes = publish.release_notes(dict(manifest, source_dirty=True))
        self.assertIn("工作区存在未提交改动", dirty_notes)

    def test_verify_archived_rejects_size_and_digest_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / "Book-0.1.69+74-arm64.apk"
            data = b"archived-apk"
            apk.write_bytes(data)
            manifest = {
                "apk_size": len(data),
                "apk_sha256": hashlib.sha256(data).hexdigest(),
            }
            publish.verify_archived(apk, manifest)
            with self.assertRaises(SystemExit):
                publish.verify_archived(apk, dict(manifest, apk_size=len(data) + 1))
            with self.assertRaises(SystemExit):
                publish.verify_archived(apk, dict(manifest, apk_sha256="0" * 64))
            with self.assertRaises(SystemExit):
                publish.verify_archived(Path(tmp) / "missing.apk", manifest)

    def test_load_manifest_rejects_missing_and_invalid_json(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            with self.assertRaises(SystemExit):
                publish.load_manifest(root / "missing.json")
            bad = root / "bad.json"
            bad.write_text("not json", encoding="utf-8")
            with self.assertRaises(SystemExit):
                publish.load_manifest(bad)
            good = root / "good.json"
            good.write_text('{"version": "0.1.69+74"}', encoding="utf-8")
            self.assertEqual(
                publish.load_manifest(good), {"version": "0.1.69+74"}
            )

    def test_guards_require_main_branch_and_unpublished_tag(self) -> None:
        publish.ensure_on_main("main")
        with self.assertRaises(SystemExit):
            publish.ensure_on_main("feat/publish")
        with self.assertRaises(SystemExit):
            publish.ensure_on_main("HEAD")
        publish.ensure_release_available("v0.1.69+74", False)
        with self.assertRaises(SystemExit):
            publish.ensure_release_available("v0.1.69+74", True)

    def test_parse_porcelain_handles_rename_and_blank_lines(self) -> None:
        text = " M lib/main.dart\n?? tools/publish.py\nR  old/name.dart -> lib/new_name.dart\n\n"
        self.assertEqual(
            publish.parse_porcelain(text),
            ["lib/main.dart", "tools/publish.py", "lib/new_name.dart"],
        )

    def test_release_create_command_requires_concrete_target(self) -> None:
        args = (
            "v0.1.72+77",
            "Book 0.1.72+77",
            "notes",
            "40b3006" + "0" * 33,
            Path("Book-0.1.72+77-arm64.apk"),
            Path("Book-0.1.72+77-arm64.apk.manifest.json"),
        )
        command = publish.release_create_command(*args)
        self.assertEqual(command[:4], ["gh", "release", "create", "v0.1.72+77"])
        self.assertEqual(command[command.index("--target") + 1], args[3])
        with self.assertRaises(SystemExit):
            publish.release_create_command(*args[:3], "HEAD", *args[4:])
        with self.assertRaises(SystemExit):
            publish.release_create_command(*args[:3], "", *args[4:])

    def test_release_namespace_maps_skip_build_to_no_bump(self) -> None:
        args = Namespace(
            bump="minor", no_bump=False, abi="arm64", skip_build=True
        )
        namespace = publish.release_namespace(args)
        self.assertEqual(namespace.bump, "minor")
        self.assertTrue(namespace.no_bump)
        self.assertFalse(namespace.same_version)
        self.assertEqual(namespace.abi, "arm64")


if __name__ == "__main__":
    unittest.main()
