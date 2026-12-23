"""Book 质量检查入口：契约检查、全量检查与增量检查。

用法:
    python tools/quality.py check [--online]
    python tools/quality.py incremental [--base REV]
    python tools/quality.py contracts

默认使用本地离线缓存（flutter pub get --offline、Gradle --offline）；
--online 用于全新云端 Runner，在线拉取依赖，不改变本地默认行为。
"""
from __future__ import annotations

import argparse
import json
import os
import platform
import re
import subprocess
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import release  # noqa: E402

EXPECTED_FLUTTER = "3.47.7"
EXPECTED_DART = "3.13.5"
EXPECTED_JAVA_MAJOR = 21
EXPECTED_GRADLE = "9.3.1"
EXPECTED_AGP = "9.1.0"
EXPECTED_KOTLIN = "2.4.0"

TEST_FILES_DOC = Path("docs/TEST_FILES.md")
TESTS_DIR = Path("test")
ANDROID_TEST_DIRS = (
    Path("android/app/src/test"),
)
TOOL_TESTS = ["-m", "unittest", "discover", "-s", "tools/tests", "-p", "test_*.py", "-v"]


@dataclass
class ContractResult:
    name: str
    summary: str
    failures: list[str] = field(default_factory=list)

    @property
    def ok(self) -> bool:
        return not self.failures


def run_command(
    args: list[str],
    *,
    check: bool = True,
    capture: bool = False,
    cwd: Path = ROOT,
) -> subprocess.CompletedProcess[str]:
    command: list[str] | str = args
    if os.name == "nt":
        command = subprocess.list2cmdline(args)
    return subprocess.run(
        command,
        cwd=cwd,
        check=check,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=os.name == "nt",
        capture_output=capture,
    )


def _git_lines(args: list[str]) -> list[str]:
    result = run_command(["git", *args], capture=True)
    return [line.strip() for line in result.stdout.splitlines() if line.strip()]


def _read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


# ---------------------------------------------------------------------------
# 静态契约
# ---------------------------------------------------------------------------


def check_test_registry(root: Path = ROOT) -> ContractResult:
    doc = root / TEST_FILES_DOC
    if not doc.is_file():
        return ContractResult("测试登记", "缺少测试登记文档", [str(TEST_FILES_DOC)])
    registered: set[str] = set()
    for line in _read(doc).splitlines():
        match = re.match(
            r"^\|\s*`((?:test|tools/tests|android/app/src/test)/[^`]+)`\s*\|",
            line,
        )
        if match:
            registered.add(match.group(1).replace("\\", "/"))
    actual = {
        path.relative_to(root).as_posix()
        for path in (root / TESTS_DIR).rglob("*.dart")
        if path.is_file()
    } if (root / TESTS_DIR).exists() else set()
    tool_tests = root / "tools" / "tests"
    if tool_tests.exists():
        actual.update(
            path.relative_to(root).as_posix()
            for path in tool_tests.glob("test_*.py")
            if path.is_file()
        )
    for directory in ANDROID_TEST_DIRS:
        folder = root / directory
        if folder.exists():
            actual.update(
                path.relative_to(root).as_posix()
                for path in folder.rglob("*.java")
                if path.is_file()
            )
    failures: list[str] = []
    for path in sorted(registered - actual):
        failures.append(f"已登记但不存在: {path}")
    for path in sorted(actual - registered):
        failures.append(f"未登记到 {TEST_FILES_DOC.as_posix()}: {path}")
    return ContractResult(
        "测试登记",
        f"{len(actual)} 个测试文件均已登记且存在",
        failures,
    )


def extract_dart_leaf_calls(root: Path = ROOT) -> set[str]:
    calls: set[str] = set()
    lib = root / "lib"
    if not lib.exists():
        return calls
    invoke_re = re.compile(
        r"\.invoke(?:Map|List)?Method(?:<[^>()]*>)?\(\s*'([^']+)'"
    )
    helper_re = re.compile(r"_invoke\(\s*'([^']+)'")
    for path in sorted(lib.rglob("*.dart")):
        source = _read(path)
        calls.update(invoke_re.findall(source))
        calls.update(helper_re.findall(source))
    return calls


def extract_java_leaf_cases(root: Path = ROOT) -> set[str]:
    java = root / "android/app/src/main/java/cn/kairox/leaf/MainActivity.java"
    if not java.is_file():
        return set()
    source = _read(java)
    start = source.find("switch(c.method)")
    end = source.find("default:r.notImplemented()", start)
    if start < 0 or end < 0:
        return set()
    return set(re.findall(r'case "([^"]+)"', source[start:end]))


def check_bridge_contract(root: Path = ROOT) -> ContractResult:
    dart = extract_dart_leaf_calls(root)
    java = extract_java_leaf_cases(root)
    failures: list[str] = []
    if not java:
        failures.append("无法从 MainActivity.java 提取 leaf 通道 switch 分支")
    for name in sorted(dart - java):
        failures.append(f"Dart 调用了原生未处理的 leaf 方法: {name}")
    for name in sorted(java - dart):
        failures.append(f"原生 leaf 分支没有对应的 Dart 调用: {name}")
    return ContractResult(
        "leaf 原生契约",
        f"Dart {len(dart)} 个调用与 MainActivity {len(java)} 个分支完全一致",
        failures,
    )


def check_required_files(root: Path = ROOT) -> ContractResult:
    required = [
        "analysis_options.yaml",
        "docs/ARCHITECTURE.md",
        "docs/TEST_FILES.md",
        "tools/quality.py",
        "tools/release.py",
        "tools/build_apk.py",
        "android/app/src/main/java/cn/kairox/leaf/MainActivity.java",
    ]
    failures = [f"缺少必需文件: {item}" for item in required if not (root / item).is_file()]
    return ContractResult("工程基线文件", f"{len(required)} 项必需文件存在", failures)


def check_gradle_wrapper_mode(root: Path = ROOT) -> ContractResult:
    result = run_command(
        ["git", "ls-files", "-s", "--", "android/gradlew"],
        capture=True,
        cwd=root,
    )
    line = result.stdout.strip()
    failures: list[str] = []
    if not line:
        failures.append("Git 未跟踪 android/gradlew")
    elif not line.startswith("100755 "):
        failures.append(f"android/gradlew 缺少可执行位（Git 模式应为 100755）: {line.split()[0]}")
    return ContractResult(
        "Gradle Wrapper 可执行位",
        "android/gradlew 在 Git 中为 100755",
        failures,
    )


def check_sensitive_and_generated_tracking(root: Path = ROOT) -> ContractResult:
    tracked = _git_lines(["ls-files"])
    sensitive = re.compile(
        r"(^|/)(key\.properties|local\.properties|\.env(\..*)?|.*\.(keystore|jks|p12|pfx|apk|aab))$",
        re.IGNORECASE,
    )
    failures: list[str] = []
    for path in tracked:
        normalized = path.replace("\\", "/")
        if sensitive.search(normalized):
            failures.append(f"敏感或安装包文件被 Git 跟踪: {normalized}")
        if normalized == "build/" or normalized.startswith("build/"):
            failures.append(f"生成物目录被 Git 跟踪: {normalized}")
    return ContractResult("敏感与生成物隔离", "Git 未跟踪签名、安装包或 build 产物", failures)


def check_version_baseline(root: Path = ROOT) -> ContractResult:
    previous_root = release.ROOT
    release.ROOT = root
    try:
        current = release.current_version()
        delivered, _ = release.delivered_versions()
    except SystemExit as exc:
        return ContractResult("版本基线", "无法读取版本基线", [str(exc)])
    finally:
        release.ROOT = previous_root
    failures: list[str] = []
    summary = f"当前 {'.'.join(map(str, current[:3]))}+{current[3]}"
    if delivered:
        latest = max(delivered, key=lambda item: (item[1][:3], item[1][3]))
        latest_version = latest[1]
        max_build = max(version[3] for _, version, _ in delivered)
        summary += (
            f"，最新已交付 {'.'.join(map(str, latest_version[:3]))}+{latest_version[3]}"
        )
        if current[:3] < latest_version[:3]:
            failures.append(
                f"pubspec 版本 {'.'.join(map(str, current[:3]))} 低于已交付版本 "
                f"{'.'.join(map(str, latest_version[:3]))}"
            )
        if current[3] < max_build:
            failures.append(f"BUILD {current[3]} 小于已交付最大 BUILD {max_build}")
        elif current[3] == latest_version[3] and current[:3] < latest_version[:3]:
            failures.append("BUILD 与已交付版本冲突")
    return ContractResult("版本基线", summary, failures)


def check_signing_assets(root: Path = ROOT) -> ContractResult:
    previous_root = release.ROOT
    release.ROOT = root
    try:
        release.signing_preflight()
    except SystemExit as exc:
        return ContractResult("发布签名资产", "发布签名资产检查失败", [str(exc)])
    finally:
        release.ROOT = previous_root
    return ContractResult("发布签名资产", "key.properties 与 keystore 存在且配置完整", [])


def _first_version(pattern: str, text: str) -> str | None:
    match = re.search(pattern, text)
    return match.group(1) if match else None


def check_toolchain(root: Path = ROOT) -> ContractResult:
    failures: list[str] = []
    summary: list[str] = []
    try:
        machine = json.loads(
            run_command(["flutter", "--version", "--machine"], capture=True).stdout
        )
    except (OSError, subprocess.CalledProcessError, json.JSONDecodeError) as exc:
        return ContractResult("工具链基线", "无法读取 Flutter 版本", [str(exc)])
    flutter = machine.get("frameworkVersion")
    dart = machine.get("dartSdkVersion")
    summary.append(f"Flutter {flutter}/Dart {dart}")
    if flutter != EXPECTED_FLUTTER:
        failures.append(f"Flutter 版本 {flutter} != {EXPECTED_FLUTTER}")
    if dart != EXPECTED_DART:
        failures.append(f"Dart 版本 {dart} != {EXPECTED_DART}")

    if sys.version_info[:2] != (3, 13):
        failures.append(
            f"Python {platform.python_version()} 不是 3.13（脚本依赖 3.13 环境）"
        )
    summary.append(f"Python {platform.python_version()}")

    try:
        java = run_command(["java", "-version"], capture=True)
        java_text = (java.stdout or "") + (java.stderr or "")
        major = _first_version(r'version "(\d+)', java_text)
        summary.append(f"Java {major}")
        if not major or int(major) != EXPECTED_JAVA_MAJOR:
            failures.append(f"Java 主版本 {major} != {EXPECTED_JAVA_MAJOR}")
    except (OSError, subprocess.CalledProcessError) as exc:
        failures.append(f"无法读取 Java 版本: {exc}")

    wrapper = root / "android/gradle/wrapper/gradle-wrapper.properties"
    settings = root / "android/settings.gradle.kts"
    if not wrapper.is_file() or not settings.is_file():
        failures.append("缺少 Gradle Wrapper 或 settings.gradle.kts")
    else:
        gradle = _first_version(r"gradle-([0-9.]+)-(?:bin|all)\.zip", _read(wrapper))
        settings_text = _read(settings)
        agp = _first_version(
            r'id\("com\.android\.application"\)\s+version\s+"([^"]+)"',
            settings_text,
        )
        kotlin = _first_version(
            r'id\("org\.jetbrains\.kotlin\.android"\)\s+version\s+"([^"]+)"',
            settings_text,
        )
        summary.append(f"Gradle {gradle}/AGP {agp}/Kotlin {kotlin}")
        if gradle != EXPECTED_GRADLE:
            failures.append(f"Gradle 版本 {gradle} != {EXPECTED_GRADLE}")
        if agp != EXPECTED_AGP:
            failures.append(f"AGP 版本 {agp} != {EXPECTED_AGP}")
        if kotlin != EXPECTED_KOTLIN:
            failures.append(f"Kotlin 版本 {kotlin} != {EXPECTED_KOTLIN}")
    return ContractResult("工具链基线", " / ".join(summary), failures)


def run_contracts(root: Path = ROOT) -> list[ContractResult]:
    return [
        check_required_files(root),
        check_test_registry(root),
        check_bridge_contract(root),
        check_gradle_wrapper_mode(root),
        check_sensitive_and_generated_tracking(root),
        check_version_baseline(root),
        check_signing_assets(root),
        check_toolchain(root),
    ]


def print_contracts(results: list[ContractResult]) -> bool:
    ok = True
    for result in results:
        if result.ok:
            print(f"[PASS] {result.name}: {result.summary}")
        else:
            ok = False
            print(f"[FAIL] {result.name}: {result.summary}")
            for failure in result.failures:
                print(f"       - {failure}")
    return ok


# ---------------------------------------------------------------------------
# 增量检查映射
# ---------------------------------------------------------------------------

SOUND_TEST = "test/leaf_sound_test.dart"
STATS_TESTS = [
    "test/leaf_statistics_projection_test.dart",
    "test/leaf_statistics_ui_test.dart",
    "test/leaf_stats_archive_ui_test.dart",
    "test/leaf_day_page_ui_test.dart",
    "test/stats_history_delete_route_test.dart",
]
READER_TEST = "test/reader_bookmarks_return_test.dart"
READER_ENGINE_TEST = "test/leaf_reader_engine_test.dart"
STATE_TEST = "test/leaf_state_and_annotations_test.dart"
EPUB_TEST = "test/leaf_epub_parser_test.dart"
TEXT_TEST = "test/leaf_text_and_session_test.dart"


def all_flutter_tests(root: Path = ROOT) -> list[str]:
    tests_dir = root / TESTS_DIR
    if not tests_dir.exists():
        return []
    return sorted(
        path.relative_to(root).as_posix()
        for path in tests_dir.rglob("*_test.dart")
        if path.is_file()
    )


def tests_for_changes(changed: list[str], root: Path = ROOT) -> list[str]:
    """返回需要运行的 Flutter 测试；无法精确映射时回退全量。"""
    all_tests = all_flutter_tests(root)
    if not changed:
        return []
    selected: set[str] = set()
    for raw in changed:
        path = raw.replace("\\", "/").lstrip("./")
        if not path:
            continue
        if path in all_tests:
            selected.add(path)
            continue
        if path.startswith("test/support/"):
            return all_tests
        if path.startswith("android/app/src/test/"):
            continue
        if path.startswith("lib/sound/") or path == "lib/sound.dart":
            selected.add(SOUND_TEST)
            continue
        if path.startswith("lib/stats/") or path in {
            "lib/reading_stats_projection.dart",
            "lib/reading_rows.dart",
            "lib/history_store.dart",
        }:
            selected.update(STATS_TESTS)
            continue
        if path in {"lib/annotation_anchor.dart", "lib/annotation_index.dart"}:
            selected.update([*STATS_TESTS, STATE_TEST, READER_TEST])
            continue
        if path in {"lib/txt_import.dart"}:
            selected.add(TEXT_TEST)
            continue
        if path in {"lib/reader_positions.dart", "lib/reading_state_io.dart"}:
            selected.update([STATE_TEST, READER_TEST])
            continue
        if path in {"lib/reader/reading_layout.dart", "lib/layout_index.dart"}:
            selected.update([READER_TEST, READER_ENGINE_TEST])
            continue
        if path.startswith("lib/reader/") or re.match(
            r"lib/reader_[^/]+\.dart$", path
        ):
            selected.add(READER_TEST)
            continue
        if path.startswith(("docs/", "AGENTS.md", "README.md")):
            continue
        if path.endswith((".md", ".txt", ".svg")) and path.startswith("tools/"):
            continue
        # pubspec、analysis_options、main/shelf/engine/epub、Android、资源等
        # 影响范围无法精确裁剪，保守回退全部 Flutter 测试。
        if path.startswith(
            (
                "lib/",
                "android/",
                "shaders/",
                "assets/",
                "fixtures/",
                "typefaces/",
            )
        ) or path in {"pubspec.yaml", "pubspec.lock", "analysis_options.yaml"}:
            return all_tests
    return [path for path in all_tests if path in selected]


def changed_files(base: str) -> list[str]:
    tracked = _git_lines(
        ["diff", "--name-only", "--diff-filter=ACMRD", base, "--"]
    )
    untracked = _git_lines(["ls-files", "--others", "--exclude-standard"])
    return sorted(set(tracked + untracked))


# ---------------------------------------------------------------------------
# 命令
# ---------------------------------------------------------------------------


def _run_step(args: list[str], *, cwd: Path = ROOT) -> int:
    print(f"$ {' '.join(args)}", flush=True)
    started = time.perf_counter()
    try:
        result = run_command(args, check=False, cwd=cwd)
    except OSError as exc:
        print(f"无法执行命令: {exc}", file=sys.stderr)
        return 1
    elapsed = time.perf_counter() - started
    if result.returncode != 0:
        print(
            f"失败（退出码 {result.returncode}，耗时 {elapsed:.2f}s）: {' '.join(args)}",
            file=sys.stderr,
        )
        return result.returncode
    print(f"完成（{elapsed:.2f}s）")
    return 0


def flutter_pub_get_command(online: bool = False) -> list[str]:
    command = ["flutter", "pub", "get"]
    if not online:
        command.append("--offline")
    return command


def gradle_jvm_command(online: bool = False) -> list[str]:
    command = [str(_gradlew()), ":app:testDebugUnitTest"]
    if not online:
        command.append("--offline")
    else:
        command.append("--no-daemon")
    command.append("--console=plain")
    return command


def _prepare_flutter(online: bool = False) -> int:
    return _run_step(flutter_pub_get_command(online))


def _analyze() -> int:
    return _run_step(["flutter", "analyze", "--no-pub"])


def _run_flutter_tests(tests: list[str] | None = None) -> int:
    return _run_step(
        ["flutter", "test", "--no-pub", "--reporter", "expanded", *(tests or [])]
    )


def _run_tool_tests() -> int:
    return _run_step([sys.executable, *TOOL_TESTS])


def _gradlew() -> Path:
    return ROOT / "android" / ("gradlew.bat" if os.name == "nt" else "gradlew")


def _run_android_jvm(online: bool = False) -> int:
    print("==> Android 原生 JVM 单元测试")
    return _run_step(gradle_jvm_command(online), cwd=ROOT / "android")


def cmd_contracts(args: argparse.Namespace) -> int:
    return 0 if print_contracts(run_contracts(ROOT)) else 1


def cmd_android_jvm(args: argparse.Namespace) -> int:
    return _run_android_jvm(bool(getattr(args, "online", False)))


def cmd_check(args: argparse.Namespace) -> int:
    online = bool(getattr(args, "online", False))
    print("==> 工程契约")
    if not print_contracts(run_contracts(ROOT)):
        return 1
    print("==> 自动化工具自测")
    code = _run_tool_tests()
    if code:
        return code
    print("==> 依赖获取" + ("（在线）" if online else "（离线）"))
    code = _prepare_flutter(online)
    if code:
        return code
    code = _run_android_jvm(online)
    if code:
        return code
    print("==> 静态分析")
    code = _analyze()
    if code:
        return code
    print("==> 全量 Flutter 测试")
    code = _run_flutter_tests()
    if code:
        return code
    print("全量检查通过。")
    return 0


def cmd_incremental(args: argparse.Namespace) -> int:
    try:
        changed = changed_files(args.base)
    except subprocess.CalledProcessError as exc:
        print(f"无法计算相对 {args.base} 的变更: {exc}", file=sys.stderr)
        return 1
    print(f"==> 增量基线: {args.base}")
    if changed:
        for path in changed:
            print(f"    {path}")
    else:
        print("    工作区无差异")

    print("==> 工程契约")
    if not print_contracts(run_contracts(ROOT)):
        return 1

    tool_changed = any(
        path.startswith("tools/") and path.endswith(".py") for path in changed
    )
    if tool_changed:
        print("==> 自动化工具自测（tools 变更）")
        code = _run_tool_tests()
        if code:
            return code

    if any(path.startswith("android/") for path in changed):
        code = _run_android_jvm()
        if code:
            return code

    flutter_inputs = [
        path
        for path in changed
        if path.endswith(".dart")
        or path in {"pubspec.yaml", "pubspec.lock", "analysis_options.yaml"}
        or path.startswith(("android/", "shaders/", "assets/"))
    ]
    if not flutter_inputs:
        print("没有需要运行 Flutter 分析的变更。")
        return 0

    print("==> 依赖与静态分析")
    code = _prepare_flutter() or _analyze()
    if code:
        return code

    tests = tests_for_changes(changed, ROOT)
    if not tests:
        print("没有匹配到需要运行的 Flutter 测试。")
        return 0
    print("==> 增量 Flutter 测试")
    for path in tests:
        print(f"    {path}")
    code = _run_flutter_tests(tests)
    if code:
        return code
    print("增量检查通过。")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Book 工程契约与质量检查")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("contracts", help="仅执行静态工程契约检查")
    check = sub.add_parser("check", help="执行契约、工具自测、依赖获取、Android JVM、静态分析、全量 Flutter 测试")
    check.add_argument(
        "--online",
        action="store_true",
        help="在线拉取 Flutter/Gradle 依赖（云端 Runner 使用；本地默认离线）",
    )
    android_jvm = sub.add_parser("android-jvm", help="仅执行 Android 原生 JVM 单元测试")
    android_jvm.add_argument(
        "--online",
        action="store_true",
        help="在线运行 Gradle（云端 Runner 使用；本地默认离线）",
    )
    incremental = sub.add_parser("incremental", help="按 Git 变更运行契约、分析与相关测试")
    incremental.add_argument(
        "--base",
        default="HEAD",
        help="比较基线（默认 HEAD，检查工作区相对 HEAD 的变更）",
    )
    args = parser.parse_args()
    if args.command == "contracts":
        return cmd_contracts(args)
    if args.command == "android-jvm":
        return cmd_android_jvm(args)
    if args.command == "check":
        return cmd_check(args)
    return cmd_incremental(args)


if __name__ == "__main__":
    raise SystemExit(main())
