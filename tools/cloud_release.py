"""云端发布辅助命令：标签校验、签名材料还原与清理、Release 防重复发布。

仅供 .github/workflows/release.yml 使用；本地日常发版使用 tools/tag_release.py。
任何日志输出都不包含口令或 keystore 内容。
"""
from __future__ import annotations

import argparse
import base64
import binascii
import os
import subprocess
import sys
import urllib.error
import urllib.parse
from pathlib import Path
from typing import Mapping
from urllib.request import Request, urlopen

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import publish  # noqa: E402
import release  # noqa: E402

SIGNING_KEYSTORE_NAME = "release-signing.keystore"
SIGNING_KEYSTORE = Path("android") / SIGNING_KEYSTORE_NAME
SIGNING_PROPERTIES = Path("android") / "key.properties"


def parse_release_tag(tag: str) -> tuple[int, int, int, int]:
    """解析 v<MAJOR.MINOR.PATCH+BUILD> 标签，兼容现有发布标签格式。"""
    if not tag.startswith("v") or not release.VERSION_RE.match(tag[1:]):
        raise SystemExit(f"标签格式非法（应兼容 v<MAJOR.MINOR.PATCH+BUILD>）: {tag!r}")
    return release.parse_version(tag[1:])


def ensure_tag_matches_pubspec(
    tag: str, current: tuple[int, int, int, int]
) -> tuple[int, int, int, int]:
    target = parse_release_tag(tag)
    version_text = publish.format_version(current)
    if target != current or tag != f"v{version_text}":
        raise SystemExit(f"标签 {tag} 与 pubspec.yaml 版本 {version_text} 不一致")
    return target


def git_head() -> str:
    return release.run(["git", "rev-parse", "HEAD"], capture=True).stdout.strip()


def ensure_worktree_clean() -> str:
    commit, dirty = release.git_source_state()
    if dirty or not commit:
        raise SystemExit("发布工作区存在未提交改动或无法读取提交，拒绝发布")
    return commit


def ensure_commit_on_main(commit: str, main_ref: str = "origin/main") -> None:
    if not commit:
        raise SystemExit("缺少发布提交哈希")
    result = release.run(
        ["git", "merge-base", "--is-ancestor", commit, main_ref],
        check=False,
        capture=True,
    )
    if result.returncode != 0:
        raise SystemExit(f"标签提交 {commit} 不在 {main_ref} 历史中，拒绝发布")


def github_release_exists(tag: str, repo: str, token: str) -> bool:
    if not repo or "/" not in repo:
        raise SystemExit("GITHUB_REPOSITORY 无效")
    if not token:
        raise SystemExit("缺少 GITHUB_TOKEN，无法查询 GitHub Release")
    encoded = urllib.parse.quote(tag, safe="")
    request = Request(
        f"https://api.github.com/repos/{repo}/releases/tags/{encoded}",
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {token}",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "Book-Release-Workflow",
        },
    )
    try:
        with urlopen(request, timeout=30) as response:
            response.read()
            return True
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return False
        raise SystemExit(f"查询 GitHub Release 失败: HTTP {exc.code}") from exc
    except urllib.error.URLError as exc:
        raise SystemExit(f"无法连接 GitHub API 查询 Release: {exc.reason}") from exc


def ensure_release_absent(
    tag: str, repo: str | None = None, token: str | None = None
) -> None:
    repo = repo if repo is not None else os.environ.get("GITHUB_REPOSITORY", "")
    token = token if token is not None else os.environ.get("GITHUB_TOKEN", "")
    if github_release_exists(tag, repo, token):
        raise SystemExit(f"GitHub Release 已存在，拒绝覆盖或重复发布: {tag}")


def _required_env(env: Mapping[str, str], name: str) -> str:
    value = env.get(name, "")
    if not value:
        raise SystemExit(f"缺少发布签名环境变量: {name}")
    if "\n" in value or "\r" in value:
        raise SystemExit(f"发布签名环境变量包含非法换行: {name}")
    return value


def restore_signing(
    root: Path = ROOT, env: Mapping[str, str] | None = None
) -> tuple[Path, Path]:
    """从环境变量还原正式签名材料；绝不输出任何字段值。"""
    values = os.environ if env is None else env
    encoded = _required_env(values, "RELEASE_KEYSTORE_BASE64")
    store_password = _required_env(values, "RELEASE_STORE_PASSWORD")
    key_alias = _required_env(values, "RELEASE_KEY_ALIAS")
    key_password = _required_env(values, "RELEASE_KEY_PASSWORD")
    try:
        keystore_bytes = base64.b64decode("".join(encoded.split()), validate=True)
    except (binascii.Error, ValueError) as exc:
        raise SystemExit("RELEASE_KEYSTORE_BASE64 不是合法 Base64") from exc
    if not keystore_bytes:
        raise SystemExit("RELEASE_KEYSTORE_BASE64 解码为空")
    keystore = root / SIGNING_KEYSTORE
    properties = root / SIGNING_PROPERTIES
    if keystore.exists() or properties.exists():
        raise SystemExit("目标签名文件已存在，拒绝覆盖")
    keystore.parent.mkdir(parents=True, exist_ok=True)
    keystore.write_bytes(keystore_bytes)
    properties.write_text(
        "\n".join(
            [
                f"storeFile={SIGNING_KEYSTORE_NAME}",
                f"storePassword={store_password}",
                f"keyAlias={key_alias}",
                f"keyPassword={key_password}",
                "",
            ]
        ),
        encoding="utf-8",
    )
    for path in (keystore, properties):
        try:
            os.chmod(path, 0o600)
        except OSError:
            pass
    print("已还原云端正式签名材料", flush=True)
    return keystore, properties


def cleanup_signing(root: Path = ROOT) -> None:
    for relative in (SIGNING_KEYSTORE, SIGNING_PROPERTIES):
        (root / relative).unlink(missing_ok=True)


def validate_manifest_for_release(
    manifest: dict[str, object],
    version: tuple[int, int, int, int],
    source_commit: str,
) -> None:
    version_text = publish.format_version(version)
    expected = {
        "package": release.APP_ID,
        "version": version_text,
        "versionName": f"{version[0]}.{version[1]}.{version[2]}",
        "versionCode": version[3],
        "abi": "arm64",
        "cert_sha256": release.EXPECTED_CERT_SHA256,
        "source_commit": source_commit,
    }
    for key, value in expected.items():
        actual = manifest.get(key)
        if key == "cert_sha256" and isinstance(actual, str):
            actual = actual.lower()
        if actual != value:
            raise SystemExit(f"来源清单 {key} 不一致: {actual!r} != {value!r}")
    if manifest.get("source_dirty"):
        raise SystemExit("来源清单标记构建时工作区存在未提交改动，拒绝发布")


def cmd_verify_tag(args: argparse.Namespace) -> None:
    tag = args.tag or os.environ.get("GITHUB_REF_NAME", "")
    if not tag:
        raise SystemExit("缺少发布标签名")
    version = ensure_tag_matches_pubspec(tag, release.current_version())
    commit = ensure_worktree_clean()
    expected = args.expected_commit or os.environ.get("GITHUB_SHA", "")
    if expected and commit != expected:
        raise SystemExit(f"当前提交 {commit} 与触发提交 {expected} 不一致")
    ensure_commit_on_main(commit, args.main_ref)
    ensure_release_absent(tag)
    print(
        f"发布预检通过: {tag} ({publish.format_version(version)}) @ {commit}",
        flush=True,
    )


def cmd_publish(args: argparse.Namespace) -> None:
    tag = args.tag or os.environ.get("GITHUB_REF_NAME", "")
    if not tag:
        raise SystemExit("缺少发布标签名")
    version = ensure_tag_matches_pubspec(tag, release.current_version())
    commit = git_head()
    expected = args.expected_commit or os.environ.get("GITHUB_SHA", "")
    if expected and commit != expected:
        raise SystemExit(f"当前提交 {commit} 与触发提交 {expected} 不一致")
    ensure_commit_on_main(commit, args.main_ref)
    ensure_release_absent(tag)

    apk, manifest_path = publish.archived_paths(version, args.abi)
    manifest = publish.load_manifest(manifest_path)
    validate_manifest_for_release(manifest, version, commit)
    publish.verify_archived(apk, manifest)
    cert = release.verify_apk(apk, version, args.abi)
    if cert != release.EXPECTED_CERT_SHA256:
        raise SystemExit(f"发布证书摘要不一致: {cert}")

    command = publish.release_create_command(
        tag,
        publish.release_title(version),
        publish.release_notes(manifest, args.notes),
        commit,
        apk,
        manifest_path,
    )
    print("$", " ".join(command[:5]), f"... {apk.name} {manifest_path.name}", flush=True)
    try:
        result = subprocess.run(
            command,
            cwd=release.ROOT,
            text=True,
            encoding="utf-8",
            errors="replace",
            check=False,
        )
    except OSError as exc:
        raise SystemExit(f"无法执行 gh release create: {exc}") from exc
    if result.returncode != 0:
        raise SystemExit(
            f"GitHub Release 创建失败（退出码 {result.returncode}）；"
            "标签与已有产物保留，修复后必须递增新版本重发"
        )
    print(f"发布完成: {tag}（APK 与 manifest 已上传）", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description="Book 云端发布辅助工具")
    sub = parser.add_subparsers(dest="command", required=True)

    verify = sub.add_parser("verify-tag", help="校验标签、提交、分支与 Release 状态")
    verify.add_argument("--tag", default="")
    verify.add_argument("--expected-commit", default="")
    verify.add_argument("--main-ref", default="origin/main")

    sub.add_parser("restore-signing", help="从环境变量还原临时签名材料")
    sub.add_parser("cleanup-signing", help="清理临时签名材料")

    publish_parser = sub.add_parser("publish", help="校验产物并创建 GitHub Release")
    publish_parser.add_argument("--tag", default="")
    publish_parser.add_argument("--expected-commit", default="")
    publish_parser.add_argument("--main-ref", default="origin/main")
    publish_parser.add_argument("--abi", choices=("arm64",), default="arm64")
    publish_parser.add_argument("--notes", default="")

    args = parser.parse_args()
    if args.command == "verify-tag":
        cmd_verify_tag(args)
    elif args.command == "restore-signing":
        restore_signing()
    elif args.command == "cleanup-signing":
        cleanup_signing()
    else:
        cmd_publish(args)


if __name__ == "__main__":
    main()
