"""本地轻量发版：递增版本、提交、打不可变标签并推送，触发云端发布。

用法:
    python tools/tag_release.py --bump patch [--dry-run]
    python tools/tag_release.py --bump minor
    python tools/tag_release.py --bump major

只做版本提交与标签推送；完整质量门禁、正式签名构建、验签和 GitHub Release
由 .github/workflows/release.yml 在标签推送后云端完成。
失败时不复用、不移动标签，修复后升新版本重发。
"""
from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import publish  # noqa: E402
import release  # noqa: E402


def next_release_version(
    bump: str,
    current: tuple[int, int, int, int] | None = None,
    delivered: list[tuple[str, tuple[int, int, int, int], Path]] | None = None,
    history: list[tuple[int, int, int, int]] | None = None,
) -> tuple[tuple[int, int, int, int], tuple[int, int, int, int]]:
    if current is None:
        current = release.current_version()
    if delivered is None:
        delivered, _ = release.delivered_versions()
    if history is None:
        history = release.git_versions()
    target = release.next_version(current, bump, history, delivered)
    release.validate_target(target, False, delivered)
    return current, target


def ensure_tag_available(tag: str, local_exists: bool, remote_exists: bool) -> None:
    if local_exists or remote_exists:
        raise SystemExit(f"标签已存在，拒绝复用或移动: {tag}")


def local_tag_exists(tag: str) -> bool:
    result = release.run(
        ["git", "rev-parse", "-q", "--verify", f"refs/tags/{tag}"],
        check=False,
        capture=True,
    )
    return result.returncode == 0


def remote_tag_exists(tag: str) -> bool:
    result = git(["ls-remote", "--tags", "origin", f"refs/tags/{tag}"], capture=True)
    return bool(result.stdout.strip())


def atomic_push_command(tag: str) -> list[str]:
    return ["push", "--atomic", "origin", "main", f"refs/tags/{tag}"]


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Book 轻量发版：递增版本、提交、打不可变标签并推送触发云端发布"
    )
    parser.add_argument("--bump", choices=("patch", "minor", "major"), default="patch")
    parser.add_argument("--dry-run", action="store_true", help="只校验并打印发布计划，不提交、不打标签、不推送")
    return parser.parse_args()


def git(args: list[str], *, capture: bool = False) -> subprocess.CompletedProcess[str]:
    return publish.git(args, capture=capture)


def main() -> None:
    args = parse_args()
    publish.ensure_on_main(publish.current_branch())
    publish.check_remote_sync()

    current, target = next_release_version(args.bump)
    version_text = publish.format_version(target)
    tag = publish.release_tag(target)
    ensure_tag_available(tag, local_tag_exists(tag), remote_tag_exists(tag))

    dirty = publish.git_files()
    if dirty:
        print("工作区存在未提交改动，拒绝创建发布提交：", flush=True)
        for name in dirty:
            print(f"  {name}", flush=True)
        raise SystemExit("请先提交或清理改动；云端门禁会在标签推送后重新完整验证")

    if args.dry_run:
        print("发布计划（dry-run，不执行任何写操作）:", flush=True)
        print(f"  当前版本: {publish.format_version(current)}", flush=True)
        print(f"  目标版本: {version_text}  Tag: {tag}", flush=True)
        print(f"  提交信息: chore(release): 发布 {version_text}", flush=True)
        print(f"  推送目标: origin/main 与 refs/tags/{tag}（原子推送）", flush=True)
        print("dry-run 完成：未修改版本号、未提交、未打标签、未推送。", flush=True)
        return

    release.write_version(version_text)
    git(["add", "--", "pubspec.yaml"])
    git(["commit", "-m", f"chore(release): 发布 {version_text}"])
    git(["tag", "-a", tag, "-m", f"Book {version_text}"])
    print(f"已创建发布提交与标签: {tag}", flush=True)
    try:
        git(atomic_push_command(tag))
    except subprocess.CalledProcessError as exc:
        raise SystemExit(
            f"推送 main 与标签失败（退出码 {exc.returncode}）；"
            f"本地提交与标签 {tag} 保留，排查后不要移动或强推已有标签"
        ) from exc
    print(f"已推送 main 与 {tag}，云端发布流程已触发。", flush=True)


if __name__ == "__main__":
    main()
