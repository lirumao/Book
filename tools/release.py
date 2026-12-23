"""Book 发布工具：版本冲突校验、递增、ARM64 构建、APK 验签与归档。

用法:
    python tools/release.py check
    python tools/release.py release [--bump patch|minor|major] [--no-bump]
                                    [--same-version] [--abi arm64]
                                    [--skip-quality] [--online]

release 会先执行完整质量门禁（tools/quality.py check）与签名资产预检，
再递增版本、离线构建、校验包名/版本/签名/架构并归档。
--skip-quality 仅用于质量门禁已在独立任务中通过的云端构建；
--online 仅用于全新云端 Runner 在线拉取依赖，本地默认仍为离线。
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PUBSPEC = ROOT / "pubspec.yaml"
APP_ID = "cn.kairox.leaf.epub"
EXPECTED_CERT_SHA256 = "bd0b76867b8d5063611e644adad593d90763ec86beb9b2819ea9adbf20fc310d"
VERSION_RE = re.compile(r"^(\d+)\.(\d+)\.(\d+)\+(\d+)$")
PUBSPEC_VERSION_RE = re.compile(r"(?m)^version:[ \t]*(\S+)[ \t]*$")
ARCHIVE_ROOT = Path(os.environ.get("BOOK_ARCHIVE", ROOT.parent / "Book-archive"))
RELEASES_DIR = Path(os.environ.get("BOOK_RELEASE_DIR", ARCHIVE_ROOT / "releases"))


def run(args: list[str] | str, **kwargs) -> subprocess.CompletedProcess[str]:
    if isinstance(args, list):
        command: list[str] | str = subprocess.list2cmdline(args) if os.name == "nt" else args
    else:
        command = args
    check = kwargs.pop("check", True)
    capture = kwargs.pop("capture", None)
    if capture is not None:
        kwargs["capture_output"] = capture
    return subprocess.run(
        command,
        cwd=ROOT,
        check=check,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=os.name == "nt" and isinstance(command, str),
        **kwargs,
    )


def pub_get_command(online: bool = False) -> list[str]:
    command = ["flutter", "pub", "get"]
    if not online:
        command.append("--offline")
    return command


def parse_version(text: str) -> tuple[int, int, int, int]:
    match = VERSION_RE.match(text.strip())
    if not match:
        raise SystemExit(f"版本号格式非法（应为 MAJOR.MINOR.PATCH+BUILD）: {text!r}")
    return tuple(int(part) for part in match.groups())  # type: ignore[return-value]


def current_version() -> tuple[int, int, int, int]:
    match = PUBSPEC_VERSION_RE.search(PUBSPEC.read_text(encoding="utf-8"))
    if not match:
        raise SystemExit("pubspec.yaml 缺少 version 字段")
    return parse_version(match.group(1))


def write_version(version: str) -> None:
    text = PUBSPEC.read_text(encoding="utf-8")
    updated, count = PUBSPEC_VERSION_RE.subn(f"version: {version}", text, count=1)
    if count != 1:
        raise SystemExit("无法写入 pubspec.yaml 的 version 字段")
    PUBSPEC.write_text(updated, encoding="utf-8", newline="")


def sdk_dir() -> Path | None:
    props = ROOT / "android" / "local.properties"
    if props.exists():
        for line in props.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("sdk.dir="):
                value = line.split("=", 1)[1].strip().replace("\\\\", "\\").replace("\\:", ":")
                candidate = Path(value)
                if candidate.exists():
                    return candidate
    for key in ("ANDROID_HOME", "ANDROID_SDK_ROOT"):
        value = os.environ.get(key)
        if value and Path(value).exists():
            return Path(value)
    return None


def build_tool(name: str) -> str | None:
    sdk = sdk_dir()
    if sdk:
        tools = sorted((sdk / "build-tools").glob("*"), reverse=True)
        for folder in tools:
            for suffix in ("", ".bat", ".exe"):
                candidate = folder / f"{name}{suffix}"
                if candidate.exists():
                    return str(candidate)
    return shutil.which(name)


def signing_preflight() -> None:
    """校验发布签名配置存在且可定位 keystore；不回显任何口令。"""
    props = ROOT / "android" / "key.properties"
    if not props.exists():
        raise SystemExit("缺少 android/key.properties，无法进行 Release 构建")
    store_file: str | None = None
    for line in props.read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        if key.strip() == "storeFile":
            store_file = value.strip().replace("\\\\", "\\")
            break
    if not store_file:
        raise SystemExit("android/key.properties 缺少 storeFile 配置")
    keystore = (ROOT / "android" / store_file).resolve()
    if not keystore.exists():
        raise SystemExit(f"发布签名文件不存在: {keystore}")


def lock_path() -> Path:
    """发布锁放在归档目录旁，不进入仓库工作区。"""
    return RELEASES_DIR.parent / ".release.lock"


class ReleaseLock:
    """跨进程非阻塞发布锁，防止两个构建同时选择同一版本或写归档。"""

    def __init__(self, path: Path):
        self.path = path
        self._file = None

    def __enter__(self) -> "ReleaseLock":
        self.path.parent.mkdir(parents=True, exist_ok=True)
        handle = open(self.path, "a+b")
        self._file = handle
        try:
            handle.seek(0, os.SEEK_END)
            if handle.tell() == 0:
                handle.write(b"0")
                handle.flush()
            handle.seek(0)
            if os.name == "nt":
                import msvcrt

                msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl

                fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            handle.close()
            self._file = None
            raise SystemExit(
                f"另一个发布进程正在运行，拒绝并发发布（锁: {self.path}）"
            ) from exc
        return self

    def __exit__(self, exc_type, exc, tb) -> None:
        handle = self._file
        self._file = None
        if handle is None:
            return
        try:
            if os.name == "nt":
                import msvcrt

                handle.seek(0)
                msvcrt.locking(handle.fileno(), msvcrt.LK_UNLCK, 1)
            else:
                import fcntl

                fcntl.flock(handle.fileno(), fcntl.LOCK_UN)
        except OSError:
            pass
        finally:
            handle.close()


def git_source_state() -> tuple[str | None, bool]:
    """记录构建开始时的源码提交与工作区是否含未提交改动。"""
    try:
        commit = run(["git", "rev-parse", "HEAD"], capture=True, check=False).stdout.strip()
        status = run(["git", "status", "--porcelain"], capture=True, check=False).stdout
        return (commit or None), bool(status.strip())
    except OSError:
        return None, True


def build_manifest(
    apk: Path,
    target: tuple[int, int, int, int],
    abi: str,
    cert_sha256: str,
    source_commit: str | None,
    source_dirty: bool,
) -> dict[str, object]:
    data = apk.read_bytes()
    version_text = f"{target[0]}.{target[1]}.{target[2]}+{target[3]}"
    return {
        "package": APP_ID,
        "version": version_text,
        "versionName": f"{target[0]}.{target[1]}.{target[2]}",
        "versionCode": target[3],
        "abi": abi,
        "apk": apk.name,
        "apk_size": len(data),
        "apk_sha256": hashlib.sha256(data).hexdigest(),
        "cert_sha256": cert_sha256.lower(),
        "source_commit": source_commit,
        "source_dirty": source_dirty,
        "built_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
    }


def archive_artifact(apk: Path, dest: Path, manifest: dict[str, object]) -> tuple[Path, Path, str]:
    """先校验摘要再原子归档 APK 与来源清单；任何已存在目标都拒绝覆盖。"""
    if dest.exists():
        raise SystemExit(f"拒绝覆盖已有交付 APK: {dest}")
    manifest_path = dest.with_name(dest.name + ".manifest.json")
    dest.parent.mkdir(parents=True, exist_ok=True)
    temporary = dest.with_name(f".{dest.name}.tmp-{os.getpid()}")
    temporary_manifest = manifest_path.with_name(f".{manifest_path.name}.tmp-{os.getpid()}")
    try:
        shutil.copy2(apk, temporary)
        digest = hashlib.sha256(temporary.read_bytes()).hexdigest()
        if digest != manifest.get("apk_sha256"):
            raise SystemExit("归档前 APK SHA-256 复算不一致，已取消归档")
        if temporary.stat().st_size != manifest.get("apk_size"):
            raise SystemExit("归档前 APK 大小不一致，已取消归档")
        if dest.exists() or manifest_path.exists():
            raise SystemExit(f"拒绝覆盖已有交付产物: {dest}")
        temporary_manifest.write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        os.replace(temporary, dest)
        os.replace(temporary_manifest, manifest_path)
        return dest, manifest_path, digest
    finally:
        temporary.unlink(missing_ok=True)
        temporary_manifest.unlink(missing_ok=True)


def run_quality_checks() -> None:
    """构建前执行完整质量门禁；任何检查失败都阻止递增版本与构建。"""
    command = [sys.executable, str(ROOT / "tools" / "quality.py"), "check"]
    print("$", " ".join(command), flush=True)
    try:
        result = subprocess.run(command, cwd=ROOT)
    except OSError as exc:
        raise SystemExit(f"无法启动质量检查: {exc}") from exc
    if result.returncode != 0:
        raise SystemExit(f"质量检查失败（退出码 {result.returncode}），已阻止发布构建")


def git_versions() -> list[tuple[int, int, int, int]]:
    try:
        result = run(
            ["git", "log", "--follow", "-p", "--", "pubspec.yaml"],
            capture_output=True,
            check=False,
        )
    except OSError:
        return []
    found: list[tuple[int, int, int, int]] = []
    for line in result.stdout.splitlines():
        match = re.match(r"^[+-]version:\s*(\S+)\s*$", line)
        if match and VERSION_RE.match(match.group(1)):
            found.append(parse_version(match.group(1)))
    return found


def apk_info(path: Path) -> tuple[str | None, tuple[int, int, int, int] | None]:
    aapt2 = build_tool("aapt2")
    if aapt2:
        try:
            result = subprocess.run(
                [aapt2, "dump", "badging", str(path)],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                check=False,
            )
            match = re.search(
                r"package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'",
                result.stdout,
            )
            if match:
                name, code, version = match.groups()
                return name, parse_version(f"{version}+{code}")
        except OSError:
            pass
    match = re.match(r"Book-(\d+\.\d+\.\d+)(?:\+(\d+))?", path.name)
    if match:
        return APP_ID, parse_version(f"{match.group(1)}+{match.group(2) or '0'}")
    return None, None


def delivered_versions() -> tuple[list[tuple[str, tuple[int, int, int, int], Path]], set[str]]:
    entries: list[tuple[str, tuple[int, int, int, int], Path]] = []
    names: set[str] = set()
    if RELEASES_DIR.exists():
        for apk in sorted(RELEASES_DIR.glob("*.apk")):
            name, version = apk_info(apk)
            if version:
                entries.append((name or "", version, apk))
            names.add(apk.name)
    return entries, names


def next_version(current: tuple[int, int, int, int], bump: str, history: list[tuple[int, int, int, int]], delivered: list[tuple[str, tuple[int, int, int, int], Path]]) -> tuple[int, int, int, int]:
    all_known = [current, *history, *(version for _, version, _ in delivered)]
    base_version = max((v[:3] for v in all_known))
    max_build = max(v[3] for v in all_known)
    major, minor, patch = base_version
    if bump == "major":
        major, minor, patch = major + 1, 0, 0
    elif bump == "minor":
        minor, patch = minor + 1, 0
    else:
        patch += 1
    return major, minor, patch, max_build + 1


def validate_target(
    target: tuple[int, int, int, int],
    same_version: bool,
    delivered: list[tuple[str, tuple[int, int, int, int], Path]] | None = None,
) -> None:
    if delivered is None:
        delivered, _ = delivered_versions()
    semver = target[:3]
    build = target[3]
    max_build = max((version[3] for _, version, _ in delivered), default=0)
    if not same_version:
        conflicts = [str(path) for _, version, path in delivered if version[:3] == semver]
        if conflicts:
            raise SystemExit(f"版本冲突：{'.'.join(map(str, semver))} 已被交付使用: {', '.join(conflicts)}")
        if build <= max_build:
            raise SystemExit(f"构建号冲突：{build} 必须大于已交付最大构建号 {max_build}")
    else:
        delivered_semver = [v for _, v, _ in delivered if v[:3] == semver]
        if not delivered_semver:
            raise SystemExit(
                f"同版本复用要求 {'.'.join(map(str, semver))} 已有交付 APK，"
                "首次交付请按正常流程递增版本"
            )
        if build < max_build:
            raise SystemExit(f"构建号 {build} 小于已交付最大构建号 {max_build}")


def resolve_target(
    args: argparse.Namespace,
) -> tuple[tuple[int, int, int, int], tuple[int, int, int, int], Path]:
    """计算并校验目标版本与归档路径；不修改任何文件。"""
    current = current_version()
    delivered, _ = delivered_versions()
    history = git_versions()
    if args.same_version or args.no_bump:
        target = current
    else:
        target = next_version(current, args.bump, history, delivered)
    validate_target(target, args.same_version, delivered)
    version_text = f"{target[0]}.{target[1]}.{target[2]}+{target[3]}"
    dest = RELEASES_DIR / f"Book-{version_text}-{args.abi}.apk"
    if dest.exists():
        raise SystemExit(f"拒绝覆盖已有交付 APK: {dest}")
    return current, target, dest


def verify_apk(apk: Path, version: tuple[int, int, int, int], abi: str) -> str:
    aapt2 = build_tool("aapt2")
    apksigner = build_tool("apksigner")
    if not aapt2 or not apksigner:
        raise SystemExit("找不到 aapt2 或 apksigner，请检查 Android SDK")
    badging = subprocess.run(
        [aapt2, "dump", "badging", str(apk)],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=True,
    ).stdout
    match = re.search(
        r"package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'",
        badging,
    )
    if not match:
        raise SystemExit("无法读取 APK 包信息")
    name, code, version_name = match.groups()
    expected_name = ".".join(map(str, version[:3]))
    if name != APP_ID:
        raise SystemExit(f"包名不一致: {name} != {APP_ID}")
    if version_name != expected_name or int(code) != version[3]:
        raise SystemExit(
            f"APK 版本不一致: {version_name}+{code} != {expected_name}+{version[3]}"
        )
    native = re.search(r"native-code: (.*)", badging)
    codes = re.findall(r"'([^']+)'", native.group(1)) if native else []
    if abi == "arm64" and codes != ["arm64-v8a"]:
        raise SystemExit(f"目标架构不一致: {codes} != ['arm64-v8a']")
    sig = subprocess.run(
        [apksigner, "verify", "--print-certs", str(apk)],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=True,
    ).stdout
    cert = re.search(r"certificate SHA-256 digest: ([0-9a-fA-F]{64})", sig)
    if not cert:
        raise SystemExit("无法读取 APK 签名证书")
    if cert.group(1).lower() != EXPECTED_CERT_SHA256:
        raise SystemExit(f"签名证书不匹配: {cert.group(1)}")
    print(f"APK 校验通过: {name} {version_name}+{code} {codes} cert={cert.group(1)}")
    return cert.group(1).lower()


def cmd_check(args: argparse.Namespace) -> None:
    current = current_version()
    print(f"当前 pubspec 版本: {'.'.join(map(str, current[:3]))}+{current[3]}")
    delivered, _ = delivered_versions()
    for name, version, path in delivered:
        print(f"已交付: {name} {'.'.join(map(str, version[:3]))}+{version[3]} ({path.name})")
    if delivered:
        latest = max(delivered, key=lambda item: (item[1][:3], item[1][3]))
        max_build = max(version[3] for _, version, _ in delivered)
        print(f"最新已交付: {'.'.join(map(str, latest[1][:3]))}+{latest[1][3]}")
        if current[:3] < latest[1][:3]:
            raise SystemExit(
                f"当前版本 {'.'.join(map(str, current[:3]))} 低于最新已交付版本 "
                f"{'.'.join(map(str, latest[1][:3]))}"
            )
        if current[3] < max_build:
            raise SystemExit(f"当前 BUILD {current[3]} 小于已交付最大 BUILD {max_build}")
        if current[3] > max_build:
            print(f"当前有未交付版本: {'.'.join(map(str, current[:3]))}+{current[3]}")


def cmd_release(args: argparse.Namespace) -> None:
    with ReleaseLock(lock_path()):
        signing_preflight()
        source_commit, source_dirty = git_source_state()
        if not bool(getattr(args, "skip_quality", False)):
            run_quality_checks()
        current, target, dest = resolve_target(args)
        version_text = f"{target[0]}.{target[1]}.{target[2]}+{target[3]}"
        if args.same_version:
            print(f"复用已交付版本: {version_text} ({args.abi})")
        elif args.no_bump:
            print(f"使用现有版本: {version_text}")
        else:
            write_version(version_text)
            print(f"版本已递增: {'.'.join(map(str, current[:3]))}+{current[3]} -> {version_text}")

        try:
            run(pub_get_command(bool(getattr(args, "online", False))))
            build_args = ["flutter", "build", "apk", "--release"]
            if args.abi == "arm64":
                build_args += ["--target-platform", "android-arm64"]
            run(build_args)

            apk = ROOT / "build" / "app" / "outputs" / "flutter-apk" / "app-release.apk"
            if not apk.exists():
                raise SystemExit(f"构建产物不存在: {apk}")
            cert = verify_apk(apk, target, args.abi)
            manifest = build_manifest(
                apk,
                target,
                args.abi,
                cert,
                source_commit,
                source_dirty,
            )
            _, manifest_path, digest = archive_artifact(apk, dest, manifest)
        except subprocess.CalledProcessError as exc:
            raise SystemExit(
                f"构建命令失败（退出码 {exc.returncode}）；未归档任何 APK。"
                f"修复后可执行 python tools/build_apk.py --no-bump 重试当前版本 {version_text}"
            ) from exc
        print(f"源码提交: {source_commit or 'unknown'} dirty={source_dirty}")
        print(f"已归档: {dest}")
        print(f"来源清单: {manifest_path}")
        print(f"SHA-256: {digest}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Book 版本校验与发布工具")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("check", help="检查当前版本与已交付版本")
    release = sub.add_parser("release", help="递增版本、构建、校验并归档 APK")
    release.add_argument("--bump", choices=("patch", "minor", "major"), default="patch")
    release.add_argument("--no-bump", action="store_true", help="重试同一未交付版本")
    release.add_argument("--same-version", action="store_true", help="同版本其他 ABI 复用版本号")
    release.add_argument("--abi", choices=("arm64", "universal"), default="arm64")
    release.add_argument(
        "--skip-quality",
        action="store_true",
        help="跳过构建前质量门禁（仅用于质量门禁已在独立任务中通过的云端发布）",
    )
    release.add_argument(
        "--online",
        action="store_true",
        help="在线拉取 Flutter 依赖（云端 Runner 使用；本地默认离线）",
    )
    args = parser.parse_args()
    if args.command == "check":
        cmd_check(args)
    else:
        cmd_release(args)


if __name__ == "__main__":
    main()
