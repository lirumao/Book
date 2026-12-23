"""Book 本地构建/应急通道：递增版本、构建、校验并归档。

日常正式发版默认由推送版本标签触发 .github/workflows/release.yml 在云端完成；
本脚本保留用于本地构建或云端不可用时的应急通道，不自动发布 GitHub Release。

用法:
    python tools/build_apk.py [--bump patch|minor|major] [--no-bump]
                              [--same-version] [--abi arm64|universal]
                              [--clean] [--dry-run] [--output PATH]
    python tools/build_apk.py --dry-run

默认流程与 python tools/release.py release 一致：
执行签名预检与完整质量门禁，从 pubspec.yaml 读取版本，结合 Git 历史与已归档
APK 递增 PATCH 与 BUILD，构建 Release APK，校验包名/版本/架构/发布证书后归档到
../Book-archive/releases/Book-<版本>+<BUILD>-<abi>.apk。
--dry-run 只执行门禁并打印目标版本与归档路径，不修改版本号也不构建。
签名口令由 Gradle 从 android/key.properties 读取，不写入本脚本。
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import release  # noqa: E402


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Book 一键构建并归档 APK（默认递增 PATCH 与 BUILD）")
    parser.add_argument("--bump", choices=("patch", "minor", "major"), default="patch")
    parser.add_argument("--no-bump", action="store_true", help="不递增版本，重试当前未交付版本")
    parser.add_argument("--same-version", action="store_true", help="同版本其他 ABI 复用版本号")
    parser.add_argument("--abi", choices=("arm64", "universal"), default="arm64")
    parser.add_argument("--clean", action="store_true", help="构建前执行 flutter clean")
    parser.add_argument("--analyze", action="store_true", help="兼容参数；静态分析等质量门禁已默认执行")
    parser.add_argument("--dry-run", action="store_true", help="执行质量门禁并打印目标版本，不递增版本、不构建")
    parser.add_argument("--output", help="归档后再复制一份 APK 到指定路径")
    return parser.parse_args()


def run_checked(command: list[str]) -> None:
    print("$", " ".join(command), flush=True)
    try:
        release.run(command)
    except subprocess.CalledProcessError as exc:
        raise SystemExit(f"命令失败（退出码 {exc.returncode}）: {' '.join(command)}") from exc
    except FileNotFoundError as exc:
        raise SystemExit(f"找不到命令: {command[0]}") from exc


def main() -> None:
    args = parse_args()
    release.signing_preflight()
    if args.abi == "universal":
        print("提示: universal 包体积明显更大，交付请使用默认 arm64。", flush=True)

    if args.dry_run:
        release.run_quality_checks()
        current, target, dest = release.resolve_target(args)
        print(
            f"当前版本: {'.'.join(map(str, current[:3]))}+{current[3]}",
            flush=True,
        )
        print(
            f"目标版本: {'.'.join(map(str, target[:3]))}+{target[3]} ({args.abi})",
            flush=True,
        )
        print(f"归档路径: {dest}", flush=True)
        print("dry-run 完成：未修改版本号，未构建 APK。", flush=True)
        return

    if args.clean:
        run_checked(["flutter", "clean"])
        run_checked(["flutter", "pub", "get", "--offline"])

    try:
        release.cmd_release(args)
    except subprocess.CalledProcessError as exc:
        raise SystemExit(f"构建命令失败（退出码 {exc.returncode}）") from exc
    except FileNotFoundError as exc:
        raise SystemExit(f"找不到构建命令: {exc.filename}") from exc

    if args.output:
        version = release.current_version()
        version_text = f"{version[0]}.{version[1]}.{version[2]}+{version[3]}"
        archived = release.RELEASES_DIR / f"Book-{version_text}-{args.abi}.apk"
        dest = Path(args.output).expanduser().resolve()
        if dest != archived.resolve():
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(archived, dest)
            print(f"已导出: {dest}")


if __name__ == "__main__":
    main()
