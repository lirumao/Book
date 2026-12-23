"""Book 应急手动发布通道：代码提交、签名构建、推送与 GitHub Release。

日常正式发版默认由推送版本标签触发 .github/workflows/release.yml 在云端完成；
本脚本保留作云端不可用时的应急手动通道，未经明确授权不要日常绕过云端。
本地还应避免用它替代 tools/tag_release.py 的轻量发版流程。

用法:
    python tools/publish.py -m "feat: xxx" [--bump patch|minor|major]
                            [--no-bump] [--abi arm64] [--notes TEXT]
    python tools/publish.py --dry-run
    python tools/publish.py --skip-build

默认流程：
1. 校验当前分支为 main、 gh 已登录、`origin` 可达且本地不落后于 origin/main；
2. 工作区有未提交改动时，必须用 -m/--message 提交代码（独立的代码提交）；
3. 复用 release.cmd_release 执行完整质量门禁、递增版本、离线签名构建、
   验签并归档 APK 与来源清单到仓库外 Book-archive/releases/；
4. 提交 pubspec 版本递增（chore(release) 提交），推送 main；
5. 用 gh release create 创建 v<版本> 发行版，把 APK 与 manifest 作为附件
   上传到 GitHub Release（附件不进入 Git 历史）。

--dry-run 只执行全量门禁并打印目标版本与归档路径，不提交、不构建、不推送。
--skip-build 跳过第 3 步，校验已归档 APK 的 SHA-256 后直接提交（工作区改动）、
   推送并发版，用于构建成功但 gh 发版失败后的重试。
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import release  # noqa: E402


def format_version(version: tuple[int, int, int, int]) -> str:
    return f"{version[0]}.{version[1]}.{version[2]}+{version[3]}"


def release_tag(version: tuple[int, int, int, int]) -> str:
    return f"v{format_version(version)}"


def release_title(version: tuple[int, int, int, int]) -> str:
    return f"Book {format_version(version)}"


def archived_paths(
    version: tuple[int, int, int, int], abi: str
) -> tuple[Path, Path]:
    apk = release.RELEASES_DIR / f"Book-{format_version(version)}-{abi}.apk"
    return apk, apk.with_name(apk.name + ".manifest.json")


def load_manifest(path: Path) -> dict[str, object]:
    if not path.is_file():
        raise SystemExit(f"来源清单不存在: {path}")
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise SystemExit(f"来源清单不是合法 JSON: {path}: {exc}") from exc
    if not isinstance(data, dict):
        raise SystemExit(f"来源清单格式非法: {path}")
    return data


def verify_archived(apk: Path, manifest: dict[str, object]) -> None:
    """上传 Release 前复算 APK 大小与 SHA-256，必须与来源清单一致。"""
    if not apk.is_file():
        raise SystemExit(f"已归档 APK 不存在: {apk}")
    data = apk.read_bytes()
    if len(data) != manifest.get("apk_size"):
        raise SystemExit(f"APK 大小与来源清单不一致: {apk}")
    if hashlib.sha256(data).hexdigest() != manifest.get("apk_sha256"):
        raise SystemExit(f"APK SHA-256 与来源清单不一致: {apk}")


def release_notes(manifest: dict[str, object], extra: str = "") -> str:
    lines = [
        f"Book {manifest.get('version')}（{manifest.get('abi')}）",
        "",
        f"- 包名：{manifest.get('package')}",
        f"- APK：{manifest.get('apk')}",
        f"- 大小：{manifest.get('apk_size')} 字节",
        f"- SHA-256：{manifest.get('apk_sha256')}",
        f"- 发布证书 SHA-256：{manifest.get('cert_sha256')}",
        f"- 源码提交：{manifest.get('source_commit')}",
        f"- 构建时间（UTC）：{manifest.get('built_at_utc')}",
    ]
    if manifest.get("source_dirty"):
        lines.append("- 注意：构建时工作区存在未提交改动（以来源清单为准）")
    if extra.strip():
        lines += ["", extra.strip()]
    return "\n".join(lines) + "\n"


def parse_porcelain(text: str) -> list[str]:
    files: list[str] = []
    for line in text.splitlines():
        if not line.strip():
            continue
        # porcelain 格式: "XY <path>"（前三字符为状态码与空格，不能先 strip 再切片），
        # 重命名时为 "old -> new"，保留新路径。
        path = line[3:] if len(line) > 3 and line[2] == " " else line.strip()
        if " -> " in path:
            path = path.rsplit(" -> ", 1)[1]
        files.append(path.strip().strip('"'))
    return files


def ensure_on_main(branch: str) -> None:
    if branch != "main":
        raise SystemExit(f"发布必须在 main 分支执行，当前分支: {branch or '(detached HEAD)'}")


def ensure_release_available(tag: str, exists: bool) -> None:
    if exists:
        raise SystemExit(f"GitHub Release 已存在，拒绝覆盖: {tag}")


def git(args: list[str], *, check: bool = True, capture: bool = False) -> subprocess.CompletedProcess[str]:
    return release.run(["git", *args], check=check, capture_output=capture)


def git_files(*paths: str) -> list[str]:
    result = git(["status", "--porcelain", "--", *paths], capture=True)
    return parse_porcelain(result.stdout)


def current_branch() -> str:
    return git(["rev-parse", "--abbrev-ref", "HEAD"], capture=True).stdout.strip()


def release_create_command(
    tag: str, title: str, notes: str, target: str, apk: Path, manifest_path: Path
) -> list[str]:
    """GitHub Release 要求 target_commitish 为分支名或完整提交哈希，不接受 HEAD。"""
    if not target or target.upper() == "HEAD":
        raise SystemExit(f"Release 目标提交无效: {target!r}")
    return [
        "gh", "release", "create", tag,
        "--title", title,
        "--notes", notes,
        "--target", target,
        str(apk), str(manifest_path),
    ]


def gh_available() -> None:
    if not shutil.which("gh"):
        raise SystemExit("找不到 gh 命令，请先安装 GitHub CLI 并登录")
    result = subprocess.run(
        ["gh", "auth", "status"], capture_output=True, text=True, encoding="utf-8", errors="replace", check=False,
    )
    if result.returncode != 0:
        raise SystemExit("gh 未登录（gh auth status 失败），请先执行 gh auth login")


def release_exists(tag: str) -> bool:
    result = subprocess.run(
        ["gh", "release", "view", tag], capture_output=True, text=True, encoding="utf-8", errors="replace", check=False,
    )
    return result.returncode == 0


def check_remote_sync() -> None:
    git(["fetch", "origin", "main"])
    behind = git(
        ["rev-list", "--count", "HEAD..origin/main"], capture=True
    ).stdout.strip()
    if behind.isdigit() and int(behind) > 0:
        raise SystemExit(
            f"本地落后 origin/main 共 {behind} 个提交，请先 git pull --ff-only 再发布"
        )


def commit_all(message: str) -> None:
    git(["add", "-A"])
    git(["commit", "-m", message])
    print(f"已提交代码改动: {message}", flush=True)


def commit_version_bump(version: tuple[int, int, int, int]) -> None:
    changed = git_files("pubspec.yaml", "pubspec.lock")
    if not changed:
        print("pubspec 版本未变化，跳过版本提交", flush=True)
        return
    git(["add", "--", "pubspec.yaml", "pubspec.lock"])
    git(["commit", "-m", f"chore(release): 发布 {format_version(version)}"])
    print(f"已提交版本递增: {release_tag(version)}", flush=True)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Book 一键提交、构建并发布到 GitHub Release（APK 作附件）")
    parser.add_argument("-m", "--message", help="工作区有未提交改动时的代码提交信息")
    parser.add_argument("--bump", choices=("patch", "minor", "major"), default="patch")
    parser.add_argument("--no-bump", action="store_true", help="不递增版本重试当前未交付版本（APK 尚未归档时使用；已归档请用 --skip-build）")
    parser.add_argument("--abi", choices=("arm64", "universal"), default="arm64")
    parser.add_argument("--notes", default="", help="追加到 Release 说明末尾的文字")
    parser.add_argument("--dry-run", action="store_true", help="只跑门禁并打印发布计划，不提交、不构建、不推送")
    parser.add_argument("--skip-build", action="store_true", help="跳过构建，校验已归档 APK 后直接推送并发版")
    return parser.parse_args()


def release_namespace(args: argparse.Namespace) -> argparse.Namespace:
    return argparse.Namespace(
        bump=args.bump,
        no_bump=args.no_bump or args.skip_build,
        same_version=False,
        abi=args.abi,
    )


def print_plan(args: argparse.Namespace) -> None:
    branch = current_branch()
    ensure_on_main(branch)
    gh_available()
    release.signing_preflight()
    release.run_quality_checks()
    if args.skip_build:
        target = release.current_version()
        dest, _ = archived_paths(target, args.abi)
        if not dest.is_file():
            raise SystemExit(f"--skip-build 要求已归档 APK 存在: {dest}")
    else:
        _, target, dest = release.resolve_target(release_namespace(args))
    tag = release_tag(target)
    ensure_release_available(tag, release_exists(tag))
    dirty = git_files()
    print("发布计划（dry-run，不执行任何写操作）:", flush=True)
    if dirty:
        print(f"  未提交改动 {len(dirty)} 个文件，正式执行需 -m 提交信息:")
        for name in dirty:
            print(f"    {name}")
    else:
        print("  工作区干净，无需代码提交")
    print(f"  目标版本: {format_version(target)}  Tag: {tag}", flush=True)
    print(f"  APK 归档路径: {dest}", flush=True)
    print(f"  Release 标题: {release_title(target)}（附件: APK + manifest.json）", flush=True)
    print("  推送目标: origin/main", flush=True)
    print("dry-run 完成：未提交、未构建、未推送、未创建 Release。", flush=True)


def main() -> None:
    args = parse_args()
    if args.dry_run:
        print_plan(args)
        return

    ensure_on_main(current_branch())
    gh_available()
    check_remote_sync()

    dirty = git_files()
    if dirty and not args.message:
        print("工作区存在未提交改动，拒绝在无提交信息时发布：", flush=True)
        for name in dirty:
            print(f"  {name}", flush=True)
        raise SystemExit("请使用 -m/--message 给出代码提交信息后重试")
    if dirty:
        print("未提交改动:", flush=True)
        for name in dirty:
            print(f"  {name}", flush=True)
        commit_all(args.message)

    if args.skip_build:
        print("跳过构建（--skip-build），使用已归档 APK", flush=True)
    else:
        release.cmd_release(release_namespace(args))
        commit_version_bump(release.current_version())

    version = release.current_version()
    tag = release_tag(version)
    ensure_release_available(tag, release_exists(tag))
    apk, manifest_path = archived_paths(version, args.abi)
    manifest = load_manifest(manifest_path)
    if str(manifest.get("version")) != format_version(version):
        raise SystemExit(
            f"来源清单版本不一致: {manifest.get('version')} != {format_version(version)}"
        )
    verify_archived(apk, manifest)

    print("$ git push origin main", flush=True)
    git(["push", "origin", "main"])

    target = git(["rev-parse", "HEAD"], capture=True).stdout.strip()
    command = release_create_command(
        tag,
        release_title(version),
        release_notes(manifest, args.notes),
        target,
        apk,
        manifest_path,
    )
    print("$", " ".join(command[:5]), f"... {apk.name} {manifest_path.name}", flush=True)
    try:
        result = subprocess.run(
            command, cwd=release.ROOT, text=True, encoding="utf-8", errors="replace", check=False,
        )
    except OSError as exc:
        raise SystemExit(f"无法执行 gh release create: {exc}") from exc
    if result.returncode != 0:
        raise SystemExit(
            f"GitHub Release 创建失败（退出码 {result.returncode}）；"
            "APK 已归档、代码已推送，修复后用 --skip-build 重试发版"
        )
    print(f"发布完成: {tag}（APK 已作为 Release 附件上传）", flush=True)


if __name__ == "__main__":
    main()
