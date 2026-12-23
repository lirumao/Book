#!/usr/bin/env python3
"""自动生成 Book 项目依赖图（模块/文件/符号级）。

默认使用标准库做快速静态分析：
- Dart: import / export / part / part of，MethodChannel 契约
- Java: import 与跨文件类引用
- 外部依赖节点（package: / Android / Flutter SDK）
如存在 Serena 语义缓存（build/dependency-graph/serena-cache.json，或通过
--serena-cache 指定），会合并 Serena find_referencing_symbols 的跨文件符号引用。

输出到 build/dependency-graph/：
- book-dependency-graph.json   完整图数据（模块边、文件边、符号边、热点、环）
- book-dependency-graph.html   自包含交互式依赖图
- book-module-dependencies.svg 模块级静态总览图
"""

from __future__ import annotations

import argparse
import json
import math
import os
import posixpath
import re
import subprocess
import sys
from collections import defaultdict
from datetime import datetime
from pathlib import Path

ROOT_DEFAULT = Path(__file__).resolve().parent.parent
OUT_DEFAULT = ROOT_DEFAULT / "build" / "dependency-graph"

MODULE_META = {
    "app": ("App 入口/主库", "#4f8cff"),
    "shared": ("Shared 共享", "#8b95a7"),
    "ui": ("UI/主题/玻璃", "#a06bff"),
    "reader": ("Reader 阅读", "#2eb67d"),
    "stats": ("Stats 统计/标注", "#f5a623"),
    "shelf": ("Shelf 书架/导入", "#e85d75"),
    "epub": ("EPUB 解析引擎", "#00a6b8"),
    "sound": ("Sound 音效", "#d4a017"),
    "android": ("Android 原生", "#56b4e9"),
    "test": ("测试", "#7f8c8d"),
    "external": ("外部依赖", "#6b7280"),
}


def norm(p: str) -> str:
    return str(p).replace("\\", "/")


def module_of(path: str) -> str:
    if path.startswith("android/app/src/main/java/"):
        return "android"
    if path.startswith("test/"):
        return "test"
    if path.startswith("lib/sound/"):
        return "sound"
    if path.startswith("lib/epub/") or path.startswith("lib/epub") or path == "lib/engine.dart":
        return "epub"
    if path.startswith("lib/stats/") or path.startswith("lib/stats"):
        return "stats"
    if path.startswith("lib/shelf/") or path.startswith("lib/shelf") or path in (
        "lib/txt_import.dart", "lib/import_feedback.dart",
    ):
        return "shelf"
    if path.startswith("lib/reader/") or path.startswith("lib/reader") or path in (
        "lib/layout_index.dart", "lib/inline_note.dart", "lib/reading_rows.dart",
    ):
        return "reader"
    base = path.rsplit("/", 1)[-1]
    if base.startswith("annotation_"):
        return "stats"
    if base in (
        "book_appearance.dart", "book_glass_tokens.dart", "book_native_glass.dart",
        "dock.dart", "dock_glass.dart", "leaf_visual.dart", "selection_glass.dart",
    ):
        return "ui"
    if path == "lib/main.dart":
        return "app"
    if base in ("history_store.dart", "reading_stats_projection.dart", "reading_state_io.dart"):
        return "stats"
    if base in ("epub_first_open.dart", "epub_snapshot.dart", "navigation_index.dart"):
        return "epub"
    if base in ("shelf_covers.dart", "shelf_projection.dart"):
        return "shelf"
    return "shared"


def discover_files(root: Path) -> list[str]:
    try:
        out = subprocess.check_output(["git", "ls-files"], cwd=root, text=True, encoding="utf-8")
        files = [norm(x) for x in out.splitlines() if x.strip()]
    except Exception:
        files = [norm(str(p.relative_to(root))) for p in root.rglob("*") if p.is_file()]
    result = [
        f for f in files
        if (f.startswith("lib/") and f.endswith(".dart"))
        or (f.startswith("test/") and f.endswith(".dart"))
        or (f.startswith("android/app/src/main/java/") and f.endswith(".java"))
    ]
    return sorted(set(result))


def read_texts(root: Path, files: list[str]) -> dict[str, str]:
    texts = {}
    for f in files:
        try:
            texts[f] = (root / f).read_text(encoding="utf-8", errors="replace")
        except Exception:
            texts[f] = ""
    return texts


def parse_dart_symbols(text: str) -> list[tuple[str, str]]:
    symbols = []
    type_re = re.compile(
        r"^(?:abstract\s+|sealed\s+|base\s+|final\s+|interface\s+)?(class|mixin|enum|extension|typedef)\s+([A-Za-z_]\w*)",
        re.MULTILINE,
    )
    for m in type_re.finditer(text):
        symbols.append((m.group(1).capitalize(), m.group(2)))
    func_re = re.compile(r"^(?:[A-Za-z_][\w<>, ?]*\s+)?([A-Za-z_]\w*)\s*\(", re.MULTILINE)
    keywords = {"if", "for", "while", "switch", "catch", "return", "assert", "const", "final", "var"}
    for m in func_re.finditer(text):
        name = m.group(1)
        if name in keywords:
            continue
        # 排除缩进的类成员构造等：仅列首列顶格声明
        line_start = text.rfind("\n", 0, m.start()) + 1
        if m.start() != line_start:
            continue
        if not any(n == name for _, n in symbols):
            symbols.append(("Function", name))
    return symbols


def parse_java_symbols(text: str) -> list[tuple[str, str]]:
    symbols = []
    for m in re.finditer(
        r"^(?:(?:public|final|abstract|sealed|non-sealed)\s+)*class\s+([A-Za-z_]\w*)",
        text, re.MULTILINE,
    ):
        symbols.append(("Class", m.group(1)))
    return symbols


def extract_overview_symbols(ov: dict, is_java: bool) -> list[tuple[str, str]]:
    out = []
    if not isinstance(ov, dict):
        return out
    for kind, items in ov.items():
        if not isinstance(items, list):
            continue
        for item in items:
            if isinstance(item, str):
                name = item
            elif isinstance(item, dict) and kind == "Class":
                name = next(iter(item.keys()), None)
            else:
                continue
            if not name:
                continue
            if is_java and kind != "Class":
                continue
            if not is_java and str(name).startswith("_"):
                continue
            out.append((kind, name))
    return out


def parse_dart_directives(text: str):
    pat = re.compile(r"^\s*(import|export|part\s+of|part)\s+['\"]([^'\"]+)['\"]", re.MULTILINE)
    for m in pat.finditer(text):
        yield m.group(1).strip(), m.group(2)


def xml_escape(s) -> str:
    return str(s).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;")


def build_graph(root: Path, serena_cache: Path | None = None) -> dict:
    files = discover_files(root)
    file_set = set(files)
    texts = read_texts(root, files)

    cache = {}
    if serena_cache and serena_cache.exists():
        try:
            cache = json.loads(serena_cache.read_text(encoding="utf-8"))
        except Exception as exc:
            print(f"警告：读取 Serena 缓存失败：{exc}", file=sys.stderr)

    overviews = cache.get("overviews", {}) if isinstance(cache, dict) else {}

    nodes = {}
    java_classes = defaultdict(list)
    for f in files:
        text = texts[f]
        is_java = f.endswith(".java")
        if isinstance(overviews.get(f), dict) and "overview" in overviews[f]:
            syms = extract_overview_symbols(overviews[f]["overview"], is_java)
        else:
            syms = parse_java_symbols(text) if is_java else parse_dart_symbols(text)
        public_syms = [{"name": n, "kind": k} for k, n in syms if not str(n).startswith("_")]
        nodes[f] = {
            "id": f,
            "label": posixpath.basename(f),
            "dir": posixpath.dirname(f),
            "module": module_of(f),
            "language": "java" if is_java else "dart",
            "loc": text.count("\n") + (1 if text else 0),
            "symbol_count": len(syms),
            "public_symbol_count": len(public_syms),
            "symbols": public_syms[:200],
        }
        if is_java:
            for _, cls in (parse_java_symbols(text) or syms):
                if cls not in java_classes[f]:
                    java_classes[f].append(cls)

    external_nodes = {}

    def ensure_external(pkg: str, kind: str = "package") -> str:
        key = f"ext:{pkg}"
        if key not in nodes and key not in external_nodes:
            external_nodes[key] = {
                "id": key, "label": pkg, "dir": "", "module": "external",
                "language": "external", "loc": 0, "symbol_count": 0,
                "public_symbol_count": 0, "symbols": [], "external_kind": kind,
            }
        return key

    edges = {}

    def add_edge(src: str, dst: str, kind: str, count: int = 1, extra: dict | None = None):
        key = (src, dst)
        if key not in edges:
            edges[key] = {
                "source": src, "target": dst, "kinds": [],
                "import_count": 0, "semantic_count": 0, "part_count": 0, "channel_count": 0,
            }
        e = edges[key]
        if kind not in e["kinds"]:
            e["kinds"].append(kind)
        if kind in ("import", "export"):
            e["import_count"] += count
        elif kind == "semantic":
            e["semantic_count"] += count
        elif kind == "part":
            e["part_count"] = max(e["part_count"], count)
        elif kind == "channel":
            e["channel_count"] += count
        if extra:
            e.setdefault("extra", []).append(extra)

    unresolved = []
    # Dart 指令
    for f in files:
        if not f.endswith(".dart"):
            continue
        for keyword, spec in parse_dart_directives(texts[f]):
            if keyword == "part":
                target = posixpath.normpath(posixpath.join(posixpath.dirname(f), spec))
                if target in file_set:
                    add_edge(f, target, "part")
                else:
                    unresolved.append({"file": f, "kind": "part", "spec": spec})
            elif keyword == "part of":
                if spec.startswith("package:leaf/"):
                    target = "lib/" + spec[len("package:leaf/"):]
                else:
                    target = posixpath.normpath(posixpath.join(posixpath.dirname(f), spec))
                if target in file_set:
                    add_edge(target, f, "part")
                else:
                    unresolved.append({"file": f, "kind": "part of", "spec": spec})
            else:
                if spec.startswith("dart:"):
                    continue
                if spec.startswith("package:"):
                    rest = spec[len("package:"):]
                    pkg, _, sub = rest.partition("/")
                    if pkg == "leaf":
                        target = "lib/" + sub
                        if target in file_set:
                            add_edge(f, target, keyword if keyword == "import" else "export")
                        else:
                            unresolved.append({"file": f, "kind": keyword, "spec": spec})
                    else:
                        add_edge(f, ensure_external(pkg), "import")
                    continue
                target = posixpath.normpath(posixpath.join(posixpath.dirname(f), spec))
                if target in file_set:
                    add_edge(f, target, keyword if keyword == "import" else "export")
                else:
                    unresolved.append({"file": f, "kind": keyword, "spec": spec})

    # Java import 与静态类引用
    for f in files:
        if not f.endswith(".java"):
            continue
        for m in re.finditer(r"^\s*import\s+(?:static\s+)?([\w.*]+);", texts[f], re.MULTILINE):
            imp = m.group(1)
            if imp.startswith("cn.kairox.leaf") or imp.startswith("java.") or imp.startswith("javax."):
                continue
            if imp.startswith("android"):
                pkg = "android-sdk"
            elif imp.startswith("io.flutter"):
                pkg = "flutter-sdk"
            elif imp.startswith("org.xmlpull"):
                pkg = "xmlpull"
            else:
                pkg = imp.split(".")[0]
            add_edge(f, ensure_external(pkg, "java-import"), "import")

    for src_file, classes in java_classes.items():
        body = texts[src_file]
        for dst_file, dst_classes in java_classes.items():
            if src_file == dst_file:
                continue
            count = 0
            for cls in dst_classes:
                for line in body.splitlines():
                    s = line.strip()
                    if s.startswith("import ") or s.startswith("//") or s.startswith("*") or ("class " + cls) in s:
                        continue
                    count += len(re.findall(r"(?<![\w$])" + re.escape(cls) + r"(?![\w$])", line))
            if count:
                add_edge(src_file, dst_file, "semantic", count, {"static_java_ref": True})

    # MethodChannel 契约（基于源码字符串证据）
    main_dart = "lib/main.dart"
    history_dart = "lib/history_store.dart"
    sound_dart = "lib/sound/leaf_sound.dart"
    main_activity = "android/app/src/main/java/cn/kairox/leaf/MainActivity.java"
    history_java = "android/app/src/main/java/cn/kairox/leaf/LeafHistoryStore.java"
    if main_dart in texts and main_activity in texts:
        if "MethodChannel('leaf')" in texts[main_dart] and '"leaf"' in texts[main_activity]:
            add_edge(main_dart, main_activity, "channel", 1, {"reason": "MethodChannel('leaf')"})
    if history_dart in texts and history_java in texts:
        if "leaf/history.v1" in texts[history_dart] and '"leaf/history.v1"' in texts[history_java]:
            add_edge(history_dart, history_java, "channel", 1, {"reason": "leaf/history.v1"})
    if sound_dart in texts and main_activity in texts:
        if '"soundPlay"' in texts[main_activity] and "soundPlay" in texts[sound_dart]:
            c = int("soundSilence" in texts[main_activity] and "soundSilence" in texts[sound_dart]) + 1
            add_edge(sound_dart, main_activity, "channel", c, {"reason": "soundPlay/soundSilence"})

    # Serena 语义引用
    symbol_edges = defaultdict(int)
    ref_data = cache.get("refs", {}) if isinstance(cache, dict) else {}
    refs_list = ref_data.get("refs", []) if isinstance(ref_data, dict) else []
    ref_errors = []
    refs_ok = 0
    for item in refs_list:
        if "error" in item:
            ref_errors.append({"file": item["file"], "name": item["name"], "error": str(item["error"])[:300]})
            continue
        refs_ok += 1
        dst_file = norm(item["file"])
        dst_name = item["name"]
        refs = item.get("refs") or {}
        if not isinstance(refs, dict):
            continue
        for src_file, kinds in refs.items():
            src_file = norm(src_file)
            if not isinstance(kinds, dict):
                continue
            for entries in kinds.values():
                if not isinstance(entries, list):
                    continue
                for entry in entries:
                    if not isinstance(entry, dict):
                        continue
                    src_sym = f"{src_file}::{entry.get('name_path', '?')}"
                    dst_sym = f"{dst_file}::{dst_name}"
                    symbol_edges[(src_file, src_sym, dst_file, dst_sym)] += 1
                    if src_file in nodes and dst_file in nodes and src_file != dst_file:
                        add_edge(src_file, dst_file, "semantic", 1)

    fallback = cache.get("fallback", {}) if isinstance(cache, dict) else {}
    fallback_symbols = []
    for key, info in fallback.items():
        target = info.get("target", {})
        dst_file = norm(target.get("file", ""))
        dst_name = target.get("name", "?")
        if dst_file not in nodes:
            continue
        fallback_symbols.append(f"{dst_file}::{dst_name}")
        for src_file, count in info.get("files", {}).items():
            src_file = norm(src_file)
            if src_file not in nodes or src_file == dst_file or not count:
                continue
            add_edge(src_file, dst_file, "semantic", int(count), {"fallback": f"pattern:{dst_name}"})
            symbol_edges[(src_file, f"{src_file}::(pattern:{dst_name})", dst_file, f"{dst_file}::{dst_name}")] += int(count)

    nodes.update(external_nodes)
    final_edges = []
    for e in edges.values():
        if e["source"] not in nodes or e["target"] not in nodes:
            unresolved.append({"edge": [e["source"], e["target"]]})
            continue
        e["weight"] = e["semantic_count"] * 2 + e["import_count"] + e["part_count"] + e["channel_count"] * 3
        final_edges.append(e)

    # 模块聚合
    module_edges_map = {}
    module_internal = defaultdict(int)
    for e in final_edges:
        sm, tm = nodes[e["source"]]["module"], nodes[e["target"]]["module"]
        if sm == tm:
            module_internal[sm] += 1
            continue
        key = (sm, tm)
        if key not in module_edges_map:
            module_edges_map[key] = {
                "source": sm, "target": tm, "import_count": 0, "semantic_count": 0,
                "part_count": 0, "channel_count": 0, "file_edge_count": 0, "weight": 0,
            }
        me = module_edges_map[key]
        for field in ("import_count", "semantic_count", "part_count", "channel_count"):
            me[field] += e[field]
        me["file_edge_count"] += 1
        me["weight"] += e["weight"]

    in_deg, out_deg = defaultdict(int), defaultdict(int)
    for e in final_edges:
        out_deg[e["source"]] += e["weight"]
        in_deg[e["target"]] += e["weight"]
    for nid, n in nodes.items():
        n["in_weight"] = in_deg[nid]
        n["out_weight"] = out_deg[nid]
        n["degree"] = in_deg[nid] + out_deg[nid]

    # 热点符号
    sym_total, sym_cross = defaultdict(int), defaultdict(int)
    sym_src = defaultdict(set)
    cross_file_symbol_edges = 0
    for (sf, ss, df, ds), count in symbol_edges.items():
        sym_total[ds] += count
        if sf != df:
            sym_cross[ds] += count
            sym_src[ds].add(sf)
            cross_file_symbol_edges += 1
    ranked = sorted(sym_total.keys(), key=lambda s: (-sym_cross[s], -sym_total[s], s))[:30]
    top_symbols = [
        {"symbol": s, "count": sym_cross[s], "total_count": sym_total[s], "source_files": sorted(sym_src[s])[:8]}
        for s in ranked
    ]

    # 循环依赖（强连通分量）
    adj = defaultdict(list)
    for e in final_edges:
        if e["source"] == e["target"]:
            continue
        if nodes[e["source"]]["module"] in ("external", "test") or nodes[e["target"]]["module"] in ("external", "test"):
            continue
        if nodes[e["source"]]["language"] == "external" or nodes[e["target"]]["language"] == "external":
            continue
        adj[e["source"]].append(e["target"])
    idx = 0
    indices, low, stack, on_stack, sccs = {}, {}, [], set(), []

    def strongconnect(v):
        nonlocal idx
        indices[v] = low[v] = idx
        idx += 1
        stack.append(v)
        on_stack.add(v)
        for w in adj.get(v, []):
            if w not in indices:
                strongconnect(w)
                low[v] = min(low[v], low[w])
            elif w in on_stack:
                low[v] = min(low[v], indices[w])
        if low[v] == indices[v]:
            comp = []
            while True:
                w = stack.pop()
                on_stack.remove(w)
                comp.append(w)
                if w == v:
                    break
            if len(comp) > 1:
                sccs.append(sorted(comp))

    sys.setrecursionlimit(10000)
    involved = set()
    for e in final_edges:
        if e["source"] != e["target"]:
            involved.add(e["source"])
            involved.add(e["target"])
    for v in sorted(involved):
        if v in nodes and nodes[v]["module"] not in ("external", "test") and v not in indices and v in adj:
            strongconnect(v)
    sccs.sort(key=lambda c: (-len(c), c))

    symbol_edges_list = [
        {"source_file": sf, "source_symbol": ss, "target_file": df, "target_symbol": ds, "count": count}
        for (sf, ss, df, ds), count in sorted(symbol_edges.items(), key=lambda kv: (-kv[1], kv[0]))
    ]
    source_count = sum(1 for f in files if not f.startswith("test/"))
    return {
        "meta": {
            "project": "Book",
            "generated_at": datetime.now().astimezone().isoformat(timespec="seconds"),
            "generated_by": "tools/dependency_graph.py（静态 import/part/Java 引用/通道"
                            + (" + Serena 语义引用缓存" if cache else "，未使用 Serena 缓存")
                            + "）",
            "root": norm(str(root)),
            "source_files": source_count,
            "test_files": sum(1 for f in files if f.startswith("test/")),
            "java_files": sum(1 for f in files if f.endswith(".java")),
            "serena_cache_used": bool(cache),
            "reference_targets": len(ref_data.get("targets", [])) if isinstance(ref_data, dict) else 0,
            "reference_targets_ok": refs_ok,
            "ref_errors": ref_errors[:20],
            "fallback_symbols": fallback_symbols,
            "semantic_symbol_edges": len(symbol_edges),
            "cross_file_symbol_edges": cross_file_symbol_edges,
            "file_edges": len(final_edges),
            "module_edges": len(module_edges_map),
            "unresolved": unresolved[:50],
            "top_symbols": top_symbols,
            "cycles": [{"files": c, "modules": sorted({nodes[f]["module"] for f in c})} for c in sccs[:15]],
            "channel_evidence": [],
            "module_internal_edges": dict(module_internal),
        },
        "modules": [
            {
                "id": m, "label": v[0], "color": v[1],
                "file_count": sum(1 for n in nodes.values() if n["module"] == m),
                "loc": sum(n["loc"] for n in nodes.values() if n["module"] == m),
            }
            for m, v in MODULE_META.items()
        ],
        "nodes": list(nodes.values()),
        "edges": final_edges,
        "module_edges": list(module_edges_map.values()),
        "symbol_edges": symbol_edges_list,
        "symbol_edges_count": len(symbol_edges),
    }


def write_module_svg(graph: dict, path: Path) -> None:
    mods = {m["id"]: m for m in graph["modules"]}
    visible = [m for m in graph["modules"] if m["file_count"] > 0 and m["id"] != "test"]
    visible.sort(key=lambda m: list(MODULE_META).index(m["id"]))
    if not visible:
        return
    W, H = 1440, 940
    cx, cy = W / 2, 485
    rx, ry = 480, 300
    n = len(visible)
    pos = {}
    for i, m in enumerate(visible):
        ang = -1.5708 + i * (2 * 3.141592653589793) / n
        pos[m["id"]] = (cx + rx * math.cos(ang), cy + ry * math.sin(ang))
    mod_edges = [
        e for e in graph["module_edges"]
        if e["source"] in pos and e["target"] in pos and e["source"] != e["target"]
    ]

    def edge_style(e):
        if e["channel_count"]:
            return "#dc2626", 2.2, "2 4", 0.9
        if e["semantic_count"]:
            return "#2563eb", 1.2 + min(2.2, math.log10(1 + e["semantic_count"]) * 0.9), "", 0.55
        if e["part_count"] and not e["import_count"]:
            return "#9333ea", 1.4, "5 4", 0.6
        return "#64748b", 0.9 + min(1.5, math.log10(1 + e["import_count"]) * 0.6), "", 0.4

    lines = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" role="img" aria-label="Book 模块依赖图">',
        '<defs>',
        '<marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="5" markerHeight="5" orient="auto-start-reverse"><path d="M 0 0 L 10 5 L 0 10 z" fill="#94a3b8"/></marker>',
        '<style>text{font-family:"Segoe UI","Microsoft YaHei",system-ui,sans-serif}</style>',
        '</defs>',
        f'<rect width="{W}" height="{H}" fill="#fbfcfd"/>',
        '<text x="42" y="46" font-size="23" font-weight="700" fill="#111827">Book 模块依赖图</text>',
        '<text x="42" y="70" font-size="12" fill="#667085">数据来源：' + xml_escape(graph["meta"].get("generated_by", "")) + ' · 箭头为依赖指向</text>',
    ]
    # 边
    curve_mid = {}
    for e in sorted(mod_edges, key=lambda x: x["weight"]):
        x1, y1 = pos[e["source"]]
        x2, y2 = pos[e["target"]]
        color, width, dash, opacity = edge_style(e)
        dx, dy = x2 - x1, y2 - y1
        dist = max(1.0, (dx * dx + dy * dy) ** 0.5)
        ux, uy = dx / dist, dy / dist
        x1 += ux * 44; y1 += uy * 44; x2 -= ux * 52; y2 -= uy * 52
        # 轻微弯曲避免中心重叠
        mx, my = (x1 + x2) / 2, (y1 + y2) / 2
        bend = -0.10 * dist if (e["source"] < e["target"]) else 0.10 * dist
        qx, qy = mx - (y2 - y1) / dist * bend, my + (x2 - x1) / dist * bend
        curve_mid[(e["source"], e["target"])] = (0.25 * x1 + 0.5 * qx + 0.25 * x2, 0.25 * y1 + 0.5 * qy + 0.25 * y2)
        dash_attr = f' stroke-dasharray="{dash}"' if dash else ""
        lines.append(
            f'<path d="M {x1:.1f} {y1:.1f} Q {qx:.1f} {qy:.1f} {x2:.1f} {y2:.1f}" fill="none" '
            f'stroke="{color}" stroke-width="{width:.2f}" stroke-opacity="{opacity}"{dash_attr} marker-end="url(#arrow)"/>'
        )
    # 边的数量标签（只标较重要的边，避免过密）
    for e in sorted(mod_edges, key=lambda x: -x["weight"])[:16]:
        mx, my = curve_mid.get((e["source"], e["target"]), (0, 0))
        label = str(e["file_edge_count"])
        lines.append(
            f'<text x="{mx:.1f}" y="{my:.1f}" text-anchor="middle" font-size="10.5" fill="#475569" '
            f'paint-order="stroke" stroke="#fbfcfd" stroke-width="4">{label}</text>'
        )
    # 节点
    for m in visible:
        x, y = pos[m["id"]]
        radius = 20 + (m["file_count"] ** 0.5) * 5.2
        color = m["color"]
        lines.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{radius:.1f}" fill="{color}" fill-opacity="0.88" stroke="#fff" stroke-width="2"/>')
        lines.append(f'<text x="{x:.1f}" y="{y-radius-12:.1f}" text-anchor="middle" font-size="13.5" font-weight="650" fill="#1f2937">{xml_escape(m["label"])}</text>')
        lines.append(f'<text x="{x:.1f}" y="{y+radius+17:.1f}" text-anchor="middle" font-size="10.5" fill="#667085">{m["file_count"]} 文件 · {m["loc"]} 行</text>')
    # 图例
    legend_y = H - 52
    lines.append('<line x1="42" y1="' + str(H - 78) + '" x2="' + str(W - 42) + '" y2="' + str(H - 78) + '" stroke="#e4e7ec"/>')
    legend = [
        ("#dc2626", "2 4", "MethodChannel 契约"),
        ("#9333ea", "5 4", "part / part of"),
        ("#2563eb", "", "语义引用"),
        ("#64748b", "", "import / export"),
    ]
    lx = 46
    for color, dash, label in legend:
        dash_attr = f' stroke-dasharray="{dash}"' if dash else ""
        lines.append(f'<line x1="{lx}" y1="{legend_y}" x2="{lx+28}" y2="{legend_y}" stroke="{color}" stroke-width="2.2"{dash_attr}/>')
        lines.append(f'<text x="{lx+36}" y="{legend_y+4}" font-size="11.5" fill="#475569">{xml_escape(label)}</text>')
        lx += 190
    lines.append(f'<text x="{W-42}" y="{legend_y+4}" text-anchor="end" font-size="11" fill="#98a2b3">线上数字为文件关系边数 · 测试模块默认省略</text>')
    lines.append("</svg>")
    path.write_text("\n".join(lines), encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser(description="生成 Book 项目依赖图")
    ap.add_argument("--root", default=str(ROOT_DEFAULT), help="项目根目录")
    ap.add_argument("--output", default=str(OUT_DEFAULT), help="输出目录")
    ap.add_argument("--serena-cache", default=None, help="Serena 语义引用缓存 JSON（默认尝试 输出目录/serena-cache.json）")
    args = ap.parse_args()
    root = Path(args.root).resolve()
    out_dir = Path(args.output).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    cache_path = Path(args.serena_cache) if args.serena_cache else out_dir / "serena-cache.json"
    if args.serena_cache and not cache_path.exists():
        print(f"警告：指定的 Serena 缓存不存在：{cache_path}", file=sys.stderr)
    graph = build_graph(root, cache_path if cache_path.exists() else None)
    json_path = out_dir / "book-dependency-graph.json"
    json_path.write_text(json.dumps(graph, ensure_ascii=False, indent=2), encoding="utf-8")
    ui_graph = {
        "meta": {k: v for k, v in graph["meta"].items() if k != "channel_evidence"},
        "modules": graph["modules"], "nodes": graph["nodes"],
        "edges": graph["edges"], "module_edges": graph["module_edges"],
        "symbol_edges_count": graph.get("symbol_edges_count", len(graph.get("symbol_edges", []))),
    }
    data_str = json.dumps(ui_graph, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")
    html_path = out_dir / "book-dependency-graph.html"
    html_path.write_text(HTML_TEMPLATE.replace("__GRAPH_JSON__", data_str), encoding="utf-8")
    svg_path = out_dir / "book-module-dependencies.svg"
    write_module_svg(graph, svg_path)
    m = graph["meta"]
    print(f"已生成依赖图：{out_dir}")
    print(f"  文件: {m['source_files']} 生产 + {m['test_files']} 测试; 模块边: {m['module_edges']}; 文件边: {m['file_edges']}; 符号引用边: {m['semantic_symbol_edges']}")
    print(f"  Serena 缓存: {'已使用' if m['serena_cache_used'] else '未使用（静态分析）'}; 引用目标成功: {m['reference_targets_ok']}/{m['reference_targets']}; 模式回退: {len(m['fallback_symbols'])}")
    print("  ", json_path)
    print("  ", html_path)
    print("  ", svg_path)
    return 0


HTML_TEMPLATE = '<!DOCTYPE html>\n<html lang="zh-CN">\n<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n<title>Book 依赖图 · Serena</title>\n<style>\n  :root {\n    --bg: #f6f7f9;\n    --panel: #ffffff;\n    --line: #e4e7ec;\n    --text: #1d2430;\n    --muted: #667085;\n    --accent: #2563eb;\n    --mono: ui-monospace, "Cascadia Code", Consolas, monospace;\n    font-family: "Segoe UI", "Microsoft YaHei", system-ui, sans-serif;\n  }\n  * { box-sizing: border-box; }\n  html, body { height: 100%; margin: 0; }\n  body { background: var(--bg); color: var(--text); display: flex; flex-direction: column; overflow: hidden; }\n  header {\n    display: flex; align-items: center; gap: 20px; padding: 12px 18px;\n    background: var(--panel); border-bottom: 1px solid var(--line); flex-wrap: wrap;\n  }\n  .title { display: flex; flex-direction: column; gap: 2px; }\n  .title h1 { font-size: 17px; margin: 0; font-weight: 650; letter-spacing: .01em; }\n  .title span { font-size: 12px; color: var(--muted); }\n  .stats { display: flex; gap: 16px; margin-left: 6px; flex-wrap: wrap; }\n  .stat { display: flex; flex-direction: column; font-size: 11px; color: var(--muted); line-height: 1.3; }\n  .stat b { font-size: 15px; color: var(--text); font-weight: 650; font-variant-numeric: tabular-nums; }\n  .spacer { flex: 1; }\n  .seg { display: inline-flex; border: 1px solid var(--line); border-radius: 8px; padding: 2px; background: #f0f2f5; }\n  .seg button {\n    border: 0; background: transparent; padding: 6px 12px; border-radius: 6px; cursor: pointer;\n    font-size: 12px; font-weight: 600; color: var(--muted);\n  }\n  .seg button.active { background: var(--panel); color: var(--text); box-shadow: 0 1px 2px rgba(16,24,40,.12); }\n  .btn {\n    border: 1px solid var(--line); background: var(--panel); color: var(--text);\n    padding: 6px 11px; border-radius: 7px; font-size: 12px; cursor: pointer;\n  }\n  .btn:hover { border-color: #cbd5e1; background: #fafbfc; }\n  main { flex: 1; min-height: 0; display: grid; grid-template-columns: 275px minmax(0, 1fr) 330px; }\n  aside { background: var(--panel); overflow-y: auto; padding: 14px; }\n  aside.left { border-right: 1px solid var(--line); }\n  aside.right { border-left: 1px solid var(--line); }\n  section + section { margin-top: 18px; }\n  h2 { font-size: 12px; color: var(--muted); text-transform: uppercase; letter-spacing: .06em; margin: 0 0 8px; font-weight: 650; }\n  input[type="search"] {\n    width: 100%; padding: 8px 10px; border: 1px solid var(--line); border-radius: 7px;\n    font-size: 12px; outline: none; background: #fbfcfd;\n  }\n  input[type="search"]:focus { border-color: var(--accent); box-shadow: 0 0 0 3px rgba(37,99,235,.12); }\n  .check-row { display: flex; align-items: center; gap: 7px; padding: 4px 0; font-size: 12px; cursor: pointer; user-select: none; }\n  .check-row input { accent-color: var(--accent); margin: 0; }\n  .check-row .swatch { width: 10px; height: 10px; border-radius: 3px; flex: 0 0 auto; }\n  .check-row .name { flex: 1; }\n  .check-row .count { color: var(--muted); font-variant-numeric: tabular-nums; font-size: 11px; }\n  .edge-swatch { width: 22px; height: 0; border-top: 2px solid var(--muted); flex: 0 0 auto; }\n  .edge-swatch.semantic { border-top-color: #2563eb; }\n  .edge-swatch.part { border-top: 2px dashed #9333ea; }\n  .edge-swatch.channel { border-top: 2px dotted #dc2626; }\n  .graph-wrap { position: relative; min-width: 0; background: #fbfcfd; overflow: hidden; }\n  #graph { width: 100%; height: 100%; display: block; cursor: grab; touch-action: none; }\n  #graph.panning { cursor: grabbing; }\n  .hint {\n    position: absolute; left: 12px; bottom: 10px; font-size: 11px; color: var(--muted);\n    background: rgba(255,255,255,.86); border: 1px solid var(--line); border-radius: 6px; padding: 5px 8px;\n    pointer-events: none;\n  }\n  .legend-inline {\n    position: absolute; right: 12px; top: 10px; display: flex; gap: 12px; font-size: 11px; color: var(--muted);\n    background: rgba(255,255,255,.9); border: 1px solid var(--line); border-radius: 6px; padding: 5px 9px;\n    pointer-events: none;\n  }\n  .legend-inline span { display: inline-flex; align-items: center; gap: 5px; }\n  .legend-inline i { width: 18px; height: 0; border-top: 2px solid; display: inline-block; }\n  #tooltip {\n    position: fixed; z-index: 30; pointer-events: none; display: none; max-width: 380px;\n    background: #111827; color: #f8fafc; border-radius: 8px; padding: 8px 10px; font-size: 12px;\n    line-height: 1.45; box-shadow: 0 8px 28px rgba(0,0,0,.22);\n  }\n  #tooltip .muted { color: #cbd5e1; font-size: 11px; }\n  .detail-empty { color: var(--muted); font-size: 12px; line-height: 1.65; }\n  .node-title { font-size: 14px; font-weight: 650; margin: 0 0 2px; word-break: break-word; }\n  .path { font-family: var(--mono); font-size: 10.5px; color: var(--muted); word-break: break-all; }\n  .badges { display: flex; flex-wrap: wrap; gap: 6px; margin: 9px 0 12px; }\n  .badge { font-size: 11px; padding: 2px 7px; border-radius: 999px; background: #eef2f7; color: #344054; }\n  .metrics { display: grid; grid-template-columns: 1fr 1fr; gap: 7px; margin: 10px 0 14px; }\n  .metric { border: 1px solid var(--line); border-radius: 8px; padding: 7px 9px; }\n  .metric .k { font-size: 10px; color: var(--muted); }\n  .metric .v { font-size: 14px; font-weight: 650; font-variant-numeric: tabular-nums; }\n  .dep-list { display: flex; flex-direction: column; gap: 4px; }\n  .dep-item {\n    display: flex; align-items: center; gap: 7px; padding: 5px 7px; border-radius: 6px;\n    font-size: 11.5px; cursor: pointer; border: 1px solid transparent;\n  }\n  .dep-item:hover { background: #f3f6fa; border-color: var(--line); }\n  .dep-item .dot { width: 8px; height: 8px; border-radius: 50%; flex: 0 0 auto; }\n  .dep-item .label { flex: 1; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }\n  .dep-item .meta { color: var(--muted); font-size: 10.5px; white-space: nowrap; }\n  .symbol-list { display: flex; flex-direction: column; gap: 3px; }\n  .symbol-item { display: flex; gap: 7px; align-items: baseline; font-size: 11.5px; padding: 2px 0; }\n  .symbol-item code { font-family: var(--mono); font-size: 10.5px; color: #344054; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; flex: 1; }\n  .symbol-item .meta { color: var(--muted); font-size: 10.5px; white-space: nowrap; }\n  .top-table { width: 100%; border-collapse: collapse; font-size: 11.5px; }\n  .top-table td { padding: 4px 0; vertical-align: top; border-bottom: 1px solid #f1f3f5; }\n  .top-table td:last-child { text-align: right; color: var(--muted); font-variant-numeric: tabular-nums; white-space: nowrap; padding-left: 8px; }\n  .top-table code { font-family: var(--mono); font-size: 10.5px; }\n  .muted { color: var(--muted); }\n  .small { font-size: 11px; line-height: 1.55; }\n  .pill { display: inline-block; padding: 1px 6px; border-radius: 4px; background: #eef2f7; font-size: 10.5px; margin-right: 4px; }\n  .file-chip { display: inline-block; font-size: 10.5px; padding: 2px 6px; border: 1px solid var(--line); border-radius: 5px; margin: 0 4px 4px 0; cursor: pointer; background: #fff; }\n  .file-chip:hover { border-color: var(--accent); color: var(--accent); }\n  #svg-node-label { pointer-events: none; user-select: none; }\n  @media (max-width: 1180px) {\n    main { grid-template-columns: 240px minmax(0, 1fr) 290px; }\n  }\n  @media (prefers-reduced-motion: reduce) { * { transition: none !important; animation: none !important; } }\n</style>\n</head>\n<body>\n<header>\n  <div class="title">\n    <h1>Book 依赖图</h1>\n    <span id="subtitle">Serena MCP 语义引用 + import/part/通道关系</span>\n  </div>\n  <div class="stats" id="stats"></div>\n  <div class="spacer"></div>\n  <div class="seg" role="tablist" aria-label="视图切换">\n    <button id="view-module" role="tab" aria-selected="true" class="active">模块视图</button>\n    <button id="view-file" role="tab" aria-selected="false">文件视图</button>\n  </div>\n  <button class="btn" id="fit-btn" title="适应窗口">适应窗口</button>\n  <button class="btn" id="download-btn" title="下载当前视图 SVG">下载 SVG</button>\n</header>\n<main>\n  <aside class="left">\n    <section>\n      <h2>搜索</h2>\n      <input type="search" id="search" placeholder="文件名或符号名，如 reading_layout / find" autocomplete="off">\n    </section>\n    <section id="module-filters">\n      <h2>模块</h2>\n      <div id="module-list"></div>\n    </section>\n    <section id="edge-filters">\n      <h2>关系类型</h2>\n      <label class="check-row"><input type="checkbox" data-edge="import" checked><span class="edge-swatch"></span><span class="name">import / export</span></label>\n      <label class="check-row"><input type="checkbox" data-edge="semantic" checked><span class="edge-swatch semantic"></span><span class="name">语义引用（Serena）</span></label>\n      <label class="check-row"><input type="checkbox" data-edge="part" checked><span class="edge-swatch part"></span><span class="name">part / part of</span></label>\n      <label class="check-row"><input type="checkbox" data-edge="channel" checked><span class="edge-swatch channel"></span><span class="name">MethodChannel 契约</span></label>\n    </section>\n    <section>\n      <h2>热点文件（被依赖）</h2>\n      <table class="top-table" id="top-files"></table>\n    </section>\n    <section>\n      <h2>热点符号（跨文件引用）</h2>\n      <table class="top-table" id="top-symbols"></table>\n    </section>\n    <section>\n      <h2>循环依赖</h2>\n      <div id="cycle-summary" class="small muted"></div>\n    </section>\n  </aside>\n  <div class="graph-wrap" id="graph-wrap">\n    <svg id="graph" role="img" aria-label="Book 项目依赖关系图"></svg>\n    <div class="legend-inline" id="legend"></div>\n    <div class="hint">滚轮缩放 · 拖拽平移 · 点击节点查看依赖 · 悬停查看详情</div>\n  </div>\n  <aside class="right" id="details"></aside>\n</main>\n<div id="tooltip"></div>\n<script id="graph-data" type="application/json">__GRAPH_JSON__</script>\n<script>\n(function () {\n  "use strict";\n  const GRAPH = JSON.parse(document.getElementById("graph-data").textContent);\n  const SVGNS = "http://www.w3.org/2000/svg";\n  const modulesById = Object.fromEntries(GRAPH.modules.map(m => [m.id, m]));\n  const moduleColor = id => (modulesById[id] ? modulesById[id].color : "#6b7280");\n  const moduleLabel = id => (modulesById[id] ? modulesById[id].label : id);\n\n  const state = {\n    view: "module",\n    selected: null,\n    search: "",\n    hiddenModules: new Set(),\n    edgeTypes: new Set(["import", "semantic", "part", "channel"]),\n    transform: { x: 0, y: 0, k: 1 },\n  };\n  // 默认在文件视图隐藏测试与外部节点，保持主图聚焦；可在左侧勾选显示\n  const fileDefaultHidden = new Set(["test", "external"]);\n  const moduleDefaultHidden = new Set(["test"]);\n\n  const svg = document.getElementById("graph");\n  const wrap = document.getElementById("graph-wrap");\n  const tooltip = document.getElementById("tooltip");\n  const details = document.getElementById("details");\n  const searchInput = document.getElementById("search");\n\n  function esc(s) {\n    return String(s).replace(/[&<>"\']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", \'"\': "&quot;", "\'": "&#39;" }[c]));\n  }\n  function shortLabel(n) {\n    return n.label.replace(/\\.(dart|java)$/, "");\n  }\n  function fmt(n) {\n    return Number(n || 0).toLocaleString("zh-CN");\n  }\n  function edgeHasType(e, t) {\n    if (t === "import") return e.import_count > 0;\n    return (e[t + "_count"] || 0) > 0;\n  }\n  function edgeEnabled(e) {\n    return e.kinds.some(k => {\n      const t = k === "export" ? "import" : k;\n      return state.edgeTypes.has(t) && (t !== "import" || e.import_count > 0 || e.kinds.includes("export"));\n    });\n  }\n  function edgeMainType(e) {\n    if (e.channel_count > 0) return "channel";\n    if (e.semantic_count > 0) return "semantic";\n    if (e.part_count > 0 && e.import_count === 0) return "part";\n    return "import";\n  }\n  function edgeStyle(e, type) {\n    const t = type || edgeMainType(e);\n    if (t === "channel") return { stroke: "#dc2626", width: 2.2, dash: "2 4", opacity: 0.9 };\n    if (t === "part") return { stroke: "#9333ea", width: 1.4, dash: "5 4", opacity: 0.4 };\n    if (t === "semantic") {\n      const w = 1 + Math.min(2.4, Math.log10(1 + (e.semantic_count || 0)) * 1.15);\n      return { stroke: "#2563eb", width: w, dash: "", opacity: 0.34 };\n    }\n    const w = 0.8 + Math.min(1.6, Math.log10(1 + (e.import_count || 0)) * 0.7);\n    return { stroke: "#64748b", width: w, dash: "", opacity: 0.22 };\n  }\n  function edgeTitle(e) {\n    const parts = [];\n    if (e.import_count) parts.push("import " + e.import_count);\n    if (e.semantic_count) parts.push("语义引用 " + e.semantic_count);\n    if (e.part_count) parts.push("part " + e.part_count);\n    if (e.channel_count) parts.push("channel " + e.channel_count);\n    return parts.join(" · ");\n  }\n\n  function buildModuleGraph() {\n    const hidden = state.hiddenModules;\n    const nodes = GRAPH.modules\n      .filter(m => m.file_count > 0 || m.id === "external" || m.id === "test")\n      .filter(m => !hidden.has(m.id))\n      .map(m => {\n        const files = GRAPH.nodes.filter(n => n.module === m.id);\n        const degrees = files.reduce((a, n) => a + (n.degree || 0), 0);\n        return {\n          id: m.id, label: m.label, module: m.id, loc: m.loc, file_count: m.file_count,\n          symbol_count: files.reduce((a, n) => a + (n.public_symbol_count || 0), 0),\n          degree: degrees, in_weight: files.reduce((a, n) => a + (n.in_weight || 0), 0),\n          out_weight: files.reduce((a, n) => a + (n.out_weight || 0), 0),\n          members: files.map(n => n.id),\n          isModule: true,\n        };\n      });\n    const visibleIds = new Set(nodes.map(n => n.id));\n    const edges = GRAPH.module_edges\n      .map(e => ({ ...e, kinds: e.kinds || deriveKinds(e) }))\n      .filter(e => visibleIds.has(e.source) && visibleIds.has(e.target) && edgeEnabled(e));\n    return { nodes, edges, isModule: true };\n  }\n  function deriveKinds(e) {\n    const out = [];\n    if (e.import_count) out.push("import");\n    if (e.semantic_count) out.push("semantic");\n    if (e.part_count) out.push("part");\n    if (e.channel_count) out.push("channel");\n    return out;\n  }\n  function buildFileGraph() {\n    const hidden = state.hiddenModules;\n    const nodes = GRAPH.nodes.filter(n => !hidden.has(n.module)).map(n => ({ ...n, isModule: false }));\n    const visibleIds = new Set(nodes.map(n => n.id));\n    const edges = GRAPH.edges.filter(e => visibleIds.has(e.source) && visibleIds.has(e.target) && edgeEnabled(e));\n    return { nodes, edges, isModule: false };\n  }\n  function currentGraph() { return state.view === "module" ? buildModuleGraph() : buildFileGraph(); }\n\n  function mulberry32(a) {\n    return function () {\n      let t = a += 0x6D2B79F5;\n      t = Math.imul(t ^ t >>> 15, t | 1);\n      t ^= t + Math.imul(t ^ t >>> 7, t | 61);\n      return ((t ^ t >>> 14) >>> 0) / 4294967296;\n    };\n  }\n\n  function layoutGraph(graph) {\n    const nodes = graph.nodes;\n    const edges = graph.edges;\n    const isModule = graph.isModule;\n    const clusters = [];\n    if (!nodes.length) return { nodes, edges, bounds: { minX: 0, maxX: 1000, minY: 0, maxY: 700 }, clusters };\n\n    if (isModule) {\n      const cx = 720, cy = 450, rx = 505, ry = 322;\n      const ordered = [...nodes].sort((a, b) => {\n        const order = GRAPH.modules.map(m => m.id);\n        return order.indexOf(a.id) - order.indexOf(b.id);\n      });\n      ordered.forEach((node, i) => {\n        const a = -Math.PI / 2 + i * Math.PI * 2 / ordered.length;\n        node._x = cx + rx * Math.cos(a);\n        node._y = cy + ry * Math.sin(a);\n      });\n      return {\n        nodes, edges, clusters,\n        bounds: { minX: cx - rx - 55, maxX: cx + rx + 70, minY: cy - ry - 55, maxY: cy + ry + 80 },\n      };\n    }\n\n    // 文件视图：按模块分组的确定性网格打包，避免力导向布局挤成一团\n    const visibleModules = [...new Set(nodes.map(n => n.module))];\n    const order = GRAPH.modules.map(m => m.id).filter(id => visibleModules.includes(id));\n    const padX = 28, topPad = 48, spacingX = 168, spacingY = 80, gap = 52, maxRowWidth = 2320;\n    const groups = order.map(mid => {\n      const members = nodes.filter(n => n.module === mid)\n        .sort((a, b) => (b.degree || 0) - (a.degree || 0) || a.id.localeCompare(b.id));\n      const cols = Math.max(1, Math.ceil(Math.sqrt(members.length * 1.55)));\n      const rows = Math.ceil(members.length / cols);\n      return {\n        mid, members, cols, rows,\n        boxW: padX * 2 + (cols - 1) * spacingX,\n        boxH: topPad + (rows - 1) * spacingY + 66,\n      };\n    });\n    // 大模块先放，便于紧凑排布\n    groups.sort((a, b) => b.members.length - a.members.length || order.indexOf(a.mid) - order.indexOf(b.mid));\n    let x = 0, y = 0, rowH = 0, maxW = 0;\n    for (const g of groups) {\n      if (x > 0 && x + g.boxW > maxRowWidth) {\n        x = 0; y += rowH + gap; rowH = 0;\n      }\n      g.x = x; g.y = y;\n      x += g.boxW + gap;\n      rowH = Math.max(rowH, g.boxH);\n      maxW = Math.max(maxW, g.x + g.boxW);\n      g.members.forEach((node, idx) => {\n        const r = Math.floor(idx / g.cols);\n        const c = idx % g.cols;\n        const inRow = Math.min(g.cols, g.members.length - r * g.cols);\n        const offset = (g.cols - inRow) * spacingX / 2;\n        node._x = g.x + padX + offset + c * spacingX;\n        node._y = g.y + topPad + r * spacingY;\n      });\n      clusters.push({\n        module: g.mid, x: g.x, y: g.y, w: g.boxW, h: g.boxH,\n        label: moduleLabel(g.mid), color: moduleColor(g.mid), count: g.members.length,\n      });\n    }\n    const maxH = y + rowH;\n    // 重要节点：默认低缩放时显示高连接度节点的标签\n    const ranked = [...nodes].sort((a, b) => (b.degree || 0) - (a.degree || 0));\n    ranked.forEach((n, i) => { n._important = i < 12; });\n    return { nodes, edges, bounds: { minX: -20, maxX: maxW + 20, minY: -20, maxY: maxH + 20 }, clusters };\n  }\n\n  let current = null;\n  let currentLayout = null;\n  let nodeEls = new Map();\n  let edgeEls = [];\n  let selectedSet = null;\n  let neighborSet = null;\n  let searchMatches = null;\n\n  const viewBox = { w: 1440, h: 900 };\n\n  function fitTransform() {\n    if (!currentLayout || !currentLayout.nodes.length) return { x: 0, y: 0, k: 1 };\n    const b = currentLayout.bounds;\n    const isModule = state.view === "module";\n    const pad = isModule ? 26 : 28;\n    const bw = Math.max(1, b.maxX - b.minX);\n    const bh = Math.max(1, b.maxY - b.minY);\n    const k = Math.min((viewBox.w - pad * 2) / bw, (viewBox.h - pad * 2) / bh);\n    const x = (viewBox.w - bw * k) / 2 - b.minX * k;\n    const y = (viewBox.h - bh * k) / 2 - b.minY * k;\n    return { x, y, k };\n  }\n\n  function applyTransform() {\n    const g = svg.querySelector("#viewport");\n    if (!g) return;\n    const t = state.transform;\n    g.setAttribute("transform", `translate(${t.x},${t.y}) scale(${t.k})`);\n    document.querySelectorAll(".node-label,.cluster-label").forEach(el => {\n      const base = Number(el.dataset.font || 12);\n      el.setAttribute("font-size", (base / Math.sqrt(t.k)).toFixed(2));\n    });\n    updateLabelVisibility();\n  }\n\n  function updateLabelVisibility() {\n    const isModule = state.view === "module";\n    const zoomed = (state.transform.k || 1) >= 0.98;\n    const hits = state._searchHits || null;\n    nodeEls.forEach((obj, id) => {\n      const show = isModule || zoomed || obj.data._important || id === state.selected || (hits && hits.has(id));\n      obj.label.style.display = show ? "" : "none";\n    });\n  }\n\n  function render() {\n    hideTooltip();\n    state._searchHits = null;\n    current = currentGraph();\n    currentLayout = layoutGraph(current);\n    state.transform = fitTransform();\n    svg.setAttribute("viewBox", `0 0 ${viewBox.w} ${viewBox.h}`);\n    svg.setAttribute("preserveAspectRatio", "xMidYMid meet");\n    while (svg.firstChild) svg.removeChild(svg.firstChild);\n    const defs = document.createElementNS(SVGNS, "defs");\n    defs.innerHTML = `\n      <marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="5" markerHeight="5" orient="auto-start-reverse">\n        <path d="M 0 0 L 10 5 L 0 10 z" fill="#94a3b8"></path>\n      </marker>\n      <marker id="arrow-sel" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">\n        <path d="M 0 0 L 10 5 L 0 10 z" fill="#e11d48"></path>\n      </marker>\n    `;\n    svg.appendChild(defs);\n    const g = document.createElementNS(SVGNS, "g");\n    g.setAttribute("id", "viewport");\n    svg.appendChild(g);\n    const clusterLayer = document.createElementNS(SVGNS, "g");\n    clusterLayer.setAttribute("id", "clusters");\n    g.appendChild(clusterLayer);\n    const edgeLayer = document.createElementNS(SVGNS, "g");\n    edgeLayer.setAttribute("id", "edges");\n    g.appendChild(edgeLayer);\n    const nodeLayer = document.createElementNS(SVGNS, "g");\n    nodeLayer.setAttribute("id", "nodes");\n    g.appendChild(nodeLayer);\n\n    const isModule = state.view === "module";\n    if (!isModule && currentLayout.clusters) {\n      for (const c of currentLayout.clusters) {\n        const rect = document.createElementNS(SVGNS, "rect");\n        rect.setAttribute("x", c.x.toFixed(1)); rect.setAttribute("y", c.y.toFixed(1));\n        rect.setAttribute("width", c.w.toFixed(1)); rect.setAttribute("height", c.h.toFixed(1));\n        rect.setAttribute("rx", "14");\n        rect.setAttribute("fill", c.color); rect.setAttribute("fill-opacity", "0.055");\n        rect.setAttribute("stroke", c.color); rect.setAttribute("stroke-opacity", "0.32");\n        rect.setAttribute("stroke-dasharray", "5 5");\n        clusterLayer.appendChild(rect);\n        const cl = document.createElementNS(SVGNS, "text");\n        cl.setAttribute("class", "cluster-label");\n        cl.dataset.font = "15";\n        cl.setAttribute("x", (c.x + 13).toFixed(1)); cl.setAttribute("y", (c.y + 23).toFixed(1));\n        cl.setAttribute("fill", c.color); cl.setAttribute("font-weight", "700");\n        cl.setAttribute("font-size", "15");\n        cl.setAttribute("paint-order", "stroke"); cl.setAttribute("stroke", "#fbfcfd"); cl.setAttribute("stroke-width", "4");\n        cl.setAttribute("pointer-events", "none");\n        cl.textContent = `${c.label} · ${c.count}`;\n        clusterLayer.appendChild(cl);\n      }\n    }\n    const topEdgeKeys = new Set(\n      [...current.edges].sort((a, b) => (b.weight || 0) - (a.weight || 0)).slice(0, isModule ? 12 : 0)\n        .map(e => e.source + ">" + e.target)\n    );\n    const maxDegree = Math.max(1, ...current.nodes.map(n => n.degree || 0));\n    const nodeRadius = node => {\n      if (node.id === "external" && isModule) return 28;\n      if (isModule) return 34 + Math.sqrt((node.file_count || 0)) * 6.0;\n      const deg = Math.max(0, node.degree || 0);\n      return 5.5 + Math.min(10, Math.log10(1 + deg) * 3.6);\n    };\n    const posMap = new Map(current.nodes.map(n => [n.id, { x: n._x, y: n._y, r: nodeRadius(n) }]));\n\n    // Edges\n    edgeEls = [];\n    const byPair = new Map();\n    for (const e of current.edges) {\n      const s = posMap.get(e.source), t = posMap.get(e.target);\n      if (!s || !t || e.source === e.target) continue;\n      const type = edgeMainType(e);\n      const st = edgeStyle(e, type);\n      const dx = t.x - s.x, dy = t.y - s.y;\n      const d = Math.hypot(dx, dy) || 1;\n      const ux = dx / d, uy = dy / d;\n      const x1 = s.x + ux * (s.r + 2), y1 = s.y + uy * (s.r + 2);\n      const x2 = t.x - ux * (t.r + 5), y2 = t.y - uy * (t.r + 5);\n      const path = document.createElementNS(SVGNS, "line");\n      path.setAttribute("x1", x1.toFixed(1)); path.setAttribute("y1", y1.toFixed(1));\n      path.setAttribute("x2", x2.toFixed(1)); path.setAttribute("y2", y2.toFixed(1));\n      path.setAttribute("stroke", st.stroke);\n      path.setAttribute("stroke-width", (isModule ? st.width * 1.15 : st.width).toFixed(2));\n      path.setAttribute("stroke-opacity", isModule ? Math.min(0.75, st.opacity + 0.18) : st.opacity);\n      if (st.dash) path.setAttribute("stroke-dasharray", st.dash);\n      path.setAttribute("marker-end", "url(#arrow)");\n      path.setAttribute("class", "edge");\n      path.dataset.source = e.source; path.dataset.target = e.target;\n      path.dataset.mainType = type;\n      const title = document.createElementNS(SVGNS, "title");\n      title.textContent = `${displayName(e.source)} → ${displayName(e.target)}\\n${edgeTitle(e)}`;\n      path.appendChild(title);\n      path.style.pointerEvents = "stroke";\n      path.style.cursor = "pointer";\n      edgeLayer.appendChild(path);\n      edgeEls.push({ el: path, data: e });\n      if (isModule && e.file_edge_count && topEdgeKeys.has(e.source + ">" + e.target)) {\n        const label = document.createElementNS(SVGNS, "text");\n        const mx = (x1 + x2) / 2, my = (y1 + y2) / 2;\n        label.setAttribute("x", mx.toFixed(1)); label.setAttribute("y", my.toFixed(1));\n        label.setAttribute("text-anchor", "middle");\n        label.setAttribute("font-size", "10.5");\n        label.setAttribute("class", "edge-label");\n        label.setAttribute("fill", "#475569");\n        label.setAttribute("paint-order", "stroke");\n        label.setAttribute("stroke", "#fbfcfd");\n        label.setAttribute("stroke-width", "4");\n        label.setAttribute("pointer-events", "none");\n        label.textContent = String(e.file_edge_count);\n        edgeLayer.appendChild(label);\n      }\n      byPair.set(e.source + ">" + e.target, e);\n    }\n\n    // Nodes\n    nodeEls = new Map();\n    for (const node of current.nodes) {\n      const p = posMap.get(node.id);\n      const grp = document.createElementNS(SVGNS, "g");\n      grp.setAttribute("class", "node");\n      grp.setAttribute("transform", `translate(${p.x.toFixed(1)},${p.y.toFixed(1)})`);\n      grp.dataset.id = node.id;\n      grp.style.cursor = "pointer";\n      grp.setAttribute("tabindex", "0");\n      grp.setAttribute("role", "button");\n      grp.setAttribute("aria-label", displayName(node.id) + " " + moduleLabel(node.module));\n      const circle = document.createElementNS(SVGNS, "circle");\n      circle.setAttribute("r", p.r.toFixed(1));\n      const color = moduleColor(node.module);\n      circle.setAttribute("fill", color);\n      circle.setAttribute("fill-opacity", node.module === "external" ? "0.35" : "0.86");\n      circle.setAttribute("stroke", "#ffffff");\n      circle.setAttribute("stroke-width", "1.6");\n      circle.setAttribute("data-node-circle", node.id);\n      grp.appendChild(circle);\n      const title = document.createElementNS(SVGNS, "title");\n      title.textContent = nodeTooltip(node);\n      grp.appendChild(title);\n      const label = document.createElementNS(SVGNS, "text");\n      label.setAttribute("class", "node-label");\n      label.dataset.font = isModule ? "14" : "12";\n      label.setAttribute("y", (p.r + (isModule ? 20 : 15)).toFixed(1));\n      label.setAttribute("text-anchor", "middle");\n      label.setAttribute("fill", "#1f2937");\n      label.setAttribute("font-size", isModule ? "14" : "12");\n      label.setAttribute("font-weight", isModule ? "650" : "500");\n      label.setAttribute("paint-order", "stroke");\n      label.setAttribute("stroke", "#fbfcfd");\n      label.setAttribute("stroke-width", "4");\n      label.textContent = displayName(node.id);\n      grp.appendChild(label);\n      if (!isModule && node.language === "java") {\n        const dot = document.createElementNS(SVGNS, "circle");\n        dot.setAttribute("r", "2.3"); dot.setAttribute("cx", (p.r * 0.72).toFixed(1)); dot.setAttribute("cy", (-p.r * 0.72).toFixed(1));\n        dot.setAttribute("fill", "#0f172a"); dot.setAttribute("stroke", "#fff"); dot.setAttribute("stroke-width", "1");\n        grp.appendChild(dot);\n      }\n      grp.addEventListener("mouseenter", ev => showNodeTooltip(ev, node));\n      grp.addEventListener("mousemove", ev => moveTooltip(ev));\n      grp.addEventListener("mouseleave", hideTooltip);\n      grp.addEventListener("click", ev => { ev.stopPropagation(); selectNode(node.id); });\n      grp.addEventListener("keydown", ev => { if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); selectNode(node.id); } });\n      nodeLayer.appendChild(grp);\n      nodeEls.set(node.id, { el: grp, circle, label, data: node });\n    }\n    applyTransform();\n    applySearch();\n    applySelection();\n    updateStats();\n    renderDetails();\n    renderLegend();\n  }\n\n  function displayName(id) {\n    if (id.startsWith("ext:")) return id.slice(4);\n    const n = GRAPH.nodes.find(x => x.id === id);\n    if (state.view === "module" || (modulesById[id] && !n)) {\n      return moduleLabel(id);\n    }\n    if (n) return shortLabel(n);\n    return id;\n  }\n  function nodeTooltip(node) {\n    if (node.isModule) {\n      return `${node.label}\\n文件 ${node.file_count} · LOC ${fmt(node.loc)} · 公开符号 ${fmt(node.symbol_count)}\\n点击查看模块成员与依赖`;\n    }\n    if (node.language === "external") return `外部依赖：${node.label}\\n点击查看引用它的文件`;\n    return `${node.id}\\n模块：${moduleLabel(node.module)} · ${node.language.toUpperCase()} · LOC ${fmt(node.loc)}\\n公开符号 ${fmt(node.public_symbol_count)} · 依赖权重 ${fmt(node.degree)}`;\n  }\n\n  function showNodeTooltip(ev, node) {\n    tooltip.innerHTML = `<div>${esc(nodeTooltip(node)).replace(/\\n/g, "<br>")}</div>`;\n    tooltip.style.display = "block";\n    moveTooltip(ev);\n  }\n  function moveTooltip(ev) {\n    const pad = 14;\n    const rect = tooltip.getBoundingClientRect();\n    let x = ev.clientX + pad, y = ev.clientY + pad;\n    if (x + rect.width > window.innerWidth - 8) x = ev.clientX - rect.width - pad;\n    if (y + rect.height > window.innerHeight - 8) y = ev.clientY - rect.height - pad;\n    tooltip.style.left = Math.max(8, x) + "px";\n    tooltip.style.top = Math.max(8, y) + "px";\n  }\n  function hideTooltip() { tooltip.style.display = "none"; }\n\n  function selectNode(id) {\n    if (state.selected === id) {\n      state.selected = null;\n    } else {\n      state.selected = id;\n    }\n    applySelection();\n    renderDetails();\n  }\n\n  function applySelection() {\n    const selected = state.selected;\n    let incoming = new Set(), outgoing = new Set();\n    if (selected && current) {\n      current.edges.forEach(e => {\n        if (e.source === selected) outgoing.add(e.target);\n        if (e.target === selected) incoming.add(e.source);\n      });\n    }\n    nodeEls.forEach((obj, id) => {\n      const isSel = id === selected;\n      const isIn = incoming.has(id), isOut = outgoing.has(id);\n      obj.el.style.opacity = (!selected || isSel || isIn || isOut) ? "1" : "0.22";\n      obj.circle.setAttribute("stroke", isSel ? "#111827" : "#ffffff");\n      obj.circle.setAttribute("stroke-width", isSel ? "3" : "1.6");\n      if (isSel) obj.circle.setAttribute("r", (Number(obj.circle.getAttribute("r")) || 8));\n    });\n    edgeEls.forEach(({ el, data }) => {\n      const base = edgeStyle(data, edgeMainType(data));\n      el.style.opacity = "1";\n      el.setAttribute("stroke", base.stroke);\n      el.setAttribute("stroke-width", base.width.toFixed(2));\n      el.setAttribute("stroke-opacity", state.view === "module" ? "0.62" : base.opacity);\n      el.setAttribute("marker-end", "url(#arrow)");\n      if (!selected) return;\n      const isOut = data.source === selected;\n      const isIn = data.target === selected;\n      if (isOut || isIn) {\n        el.setAttribute("stroke-opacity", "1");\n        el.setAttribute("stroke-width", Math.max(2, base.width * 1.25).toFixed(2));\n        el.setAttribute("stroke", isOut ? "#e11d48" : "#0284c7");\n        el.setAttribute("marker-end", "url(#arrow-sel)");\n      } else {\n        el.style.opacity = "0.06";\n      }\n    });\n    updateLabelVisibility();\n  }\n\n  function applySearch() {\n    const q = state.search.trim().toLowerCase();\n    if (!q || !current) {\n      state._searchHits = null;\n      nodeEls.forEach(obj => { obj.el.style.filter = ""; obj.el.style.opacity = "1"; });\n      applySelection();\n      updateLabelVisibility();\n      return;\n    }\n    const hits = new Set();\n    nodeEls.forEach((obj, id) => {\n      const n = obj.data;\n      let hit = displayName(id).toLowerCase().includes(q) || id.toLowerCase().includes(q);\n      if (!hit && n.symbols) hit = n.symbols.some(s => s.name.toLowerCase().includes(q));\n      if (!hit && n.isModule) hit = (n.label || "").toLowerCase().includes(q);\n      if (hit) hits.add(id);\n      obj.el.style.filter = hit ? "" : "grayscale(1)";\n      obj.el.style.opacity = hit ? "1" : "0.16";\n    });\n    state._searchHits = hits;\n    edgeEls.forEach(({ el }) => { el.style.opacity = "0.08"; });\n    updateLabelVisibility();\n  }\n\n  function renderLegend() {\n    const legend = document.getElementById("legend");\n    if (state.view === "module") {\n      legend.innerHTML = `<span><i style="border-color:#dc2626;border-top-style:dotted"></i>channel</span>\n        <span><i style="border-color:#2563eb"></i>语义引用/import</span>\n        <span><i style="border-color:#9333ea;border-top-style:dashed"></i>part</span>`;\n    } else {\n      legend.innerHTML = `<span><i style="border-color:#dc2626;border-top-style:dotted"></i>channel</span>\n        <span><i style="border-color:#9333ea;border-top-style:dashed"></i>part</span>\n        <span><i style="border-color:#2563eb"></i>语义引用</span>\n        <span><i style="border-color:#64748b"></i>import</span>\n        <span><i style="width:7px;height:7px;border:0;border-radius:50%;background:#64748b;display:inline-block"></i>Java</span>`;\n    }\n  }\n\n  function updateStats() {\n    const m = GRAPH.meta;\n    document.getElementById("stats").innerHTML = `\n      <div class="stat"><b>${m.source_files}</b><span>生产源码文件</span></div>\n      <div class="stat"><b>${m.reference_targets_ok}/${m.reference_targets}</b><span>Serena 引用查询</span></div>\n      <div class="stat"><b>${fmt(m.semantic_symbol_edges)}</b><span>符号级引用边</span></div>\n      <div class="stat"><b>${fmt(m.file_edges)}</b><span>文件关系边</span></div>\n      <div class="stat"><b>${m.elapsed_s != null ? m.elapsed_s + "s" : "-"}</b><span>采集耗时</span></div>\n    `;\n    document.getElementById("subtitle").textContent = `数据来源：${m.generated_by} · ${m.project}`;\n  }\n\n  function renderDetails() {\n    if (!state.selected) {\n      const m = GRAPH.meta;\n      const cycles = m.cycles || [];\n      details.innerHTML = `\n        <section>\n          <h2>使用说明</h2>\n          <div class="detail-empty">\n            当前显示 <b>${state.view === "module" ? "模块视图" : "文件视图"}</b>。\n            点击节点查看它的依赖与被依赖关系；左侧可切换模块、关系类型或搜索文件/符号。\n            实线箭头表示“依赖指向”，蓝色为 Serena 语义引用，灰色为 import/export，紫色虚线为 part，红色点线为 MethodChannel 契约。\n          </div>\n        </section>\n        <section>\n          <h2>图表摘要</h2>\n          <div class="metrics">\n            <div class="metric"><div class="k">文件节点</div><div class="v">${GRAPH.nodes.filter(n => n.language !== "external" && n.module !== "test").length}</div></div>\n            <div class="metric"><div class="k">模块</div><div class="v">${GRAPH.modules.filter(x => x.file_count > 0).length}</div></div>\n            <div class="metric"><div class="k">语义引用边</div><div class="v">${fmt(m.semantic_symbol_edges)}</div></div>\n            <div class="metric"><div class="k">循环分量</div><div class="v">${cycles.length}</div></div>\n          </div>\n        </section>\n        <section>\n          <h2>Serena 分析范围</h2>\n          <div class="detail-empty">\n            对 ${m.reference_targets} 个顶层公开符号执行了 <code>find_referencing_symbols</code>，\n            其中 ${m.reference_targets_ok} 个成功返回；同时用 <code>search_for_pattern</code> 提取 import / part / MethodChannel 证据。\n            Dart 语义分析覆盖完整；Java 由 JDT LS 提供部分引用，非项目文件的跨文件引用需结合 <code>rg</code> 核对。\n          </div>\n        </section>\n        <section>\n          <h2>数据文件</h2>\n          <div class="detail-empty small">\n            同目录下 <span class="pill">book-dependency-graph.json</span> 包含完整节点、文件边、模块边与符号级边；\n            <span class="pill">book-module-dependencies.svg</span> 为静态模块总览图。\n          </div>\n        </section>\n      `;\n      return;\n    }\n    const node = GRAPH.nodes.find(n => n.id === state.selected);\n    const mod = GRAPH.modules.find(m => m.id === state.selected);\n    if (state.view === "module" && mod) {\n      const outEdges = GRAPH.module_edges.filter(e => e.source === mod.id);\n      const inEdges = GRAPH.module_edges.filter(e => e.target === mod.id);\n      const members = GRAPH.nodes.filter(n => n.module === mod.id).sort((a, b) => (b.degree || 0) - (a.degree || 0));\n      details.innerHTML = `\n        <section>\n          <h2>模块</h2>\n          <div class="node-title">${esc(mod.label)}</div>\n          <div class="path">${esc(mod.id)}</div>\n          <div class="badges"><span class="badge">${mod.file_count} 个文件</span><span class="badge">${fmt(mod.loc)} 行</span><span class="badge">内部边 ${fmt((GRAPH.meta.module_internal_edges || {})[mod.id] || 0)}</span></div>\n          <div class="metrics">\n            <div class="metric"><div class="k">出向关系</div><div class="v">${outEdges.length}</div></div>\n            <div class="metric"><div class="k">入向关系</div><div class="v">${inEdges.length}</div></div>\n          </div>\n        </section>\n        <section>\n          <h2>依赖的模块（出向）</h2>\n          <div class="dep-list">${outEdges.length ? outEdges.sort((a,b)=>b.weight-a.weight).map(e => depItem(e.target, e, "out")).join("") : `<div class="muted small">无</div>`}</div>\n        </section>\n        <section>\n          <h2>被依赖（入向）</h2>\n          <div class="dep-list">${inEdges.length ? inEdges.sort((a,b)=>b.weight-a.weight).map(e => depItem(e.source, e, "in")).join("") : `<div class="muted small">无</div>`}</div>\n        </section>\n        <section>\n          <h2>模块成员（点击转到文件视图）</h2>\n          <div>${members.slice(0, 80).map(n => `<span class="file-chip" data-file="${esc(n.id)}">${esc(shortLabel(n))}</span>`).join("")}</div>\n        </section>\n      `;\n      details.querySelectorAll(".dep-item").forEach(el => el.addEventListener("click", () => selectNode(el.dataset.id)));\n      details.querySelectorAll(".file-chip").forEach(el => el.addEventListener("click", () => {\n        switchView("file");\n        const fileId = el.dataset.file;\n        const moduleHidden = fileDefaultHidden.has(GRAPH.nodes.find(n => n.id === fileId).module);\n        if (moduleHidden) {\n          state.hiddenModules.delete(GRAPH.nodes.find(n => n.id === fileId).module);\n          syncModuleChecks();\n        }\n        render();\n        selectNode(fileId);\n      }));\n      return;\n    }\n    if (!node) {\n      details.innerHTML = `<div class="detail-empty">未找到节点。</div>`;\n      return;\n    }\n    const outEdges = GRAPH.edges.filter(e => e.source === node.id);\n    const inEdges = GRAPH.edges.filter(e => e.target === node.id);\n    const symbols = node.symbols || [];\n    details.innerHTML = `\n      <section>\n        <h2>${node.module === "external" ? "外部依赖" : "文件"}</h2>\n        <div class="node-title">${esc(displayName(node.id))}</div>\n        <div class="path">${esc(node.id)}</div>\n        <div class="badges">\n          <span class="badge" style="background:${moduleColor(node.module)}22;color:${moduleColor(node.module)}">${esc(moduleLabel(node.module))}</span>\n          <span class="badge">${node.language}</span>\n          ${node.module === "external" ? "" : `<span class="badge">${fmt(node.loc)} 行</span><span class="badge">${fmt(node.public_symbol_count)} 公开符号</span>`}\n        </div>\n      </section>\n      ${node.module === "external" ? "" : `\n      <section>\n        <h2>文件依赖（出向 ${outEdges.length}）</h2>\n        <div class="dep-list">${outEdges.length ? outEdges.sort((a,b)=>b.weight-a.weight).slice(0,100).map(e => depItem(e.target, e, "out")).join("") : `<div class="muted small">无内部依赖</div>`}</div>\n      </section>\n      <section>\n        <h2>被依赖（入向 ${inEdges.length}）</h2>\n        <div class="dep-list">${inEdges.length ? inEdges.sort((a,b)=>b.weight-a.weight).slice(0,100).map(e => depItem(e.source, e, "in")).join("") : `<div class="muted small">无入向依赖</div>`}</div>\n      </section>\n      ${symbols.length ? `<section><h2>公开符号（${symbols.length}）</h2><div class="symbol-list">${symbols.slice(0, 80).map(s => `<div class="symbol-item"><code>${esc(s.name)}</code><span class="meta">${esc(s.kind)}</span></div>`).join("")}</div></section>` : ""}`}\n    `;\n    details.querySelectorAll(".dep-item").forEach(el => el.addEventListener("click", () => {\n      const targetId = el.dataset.id;\n      if (state.view === "module") {\n        selectNode(targetId);\n      } else {\n        const targetModule = GRAPH.nodes.find(n => n.id === targetId)?.module;\n        if (targetModule && state.hiddenModules.has(targetModule)) {\n          state.hiddenModules.delete(targetModule);\n          syncModuleChecks();\n          render();\n        }\n        selectNode(targetId);\n      }\n    }));\n  }\n  function depItem(id, e, dir) {\n    const label = state.view === "module" ? moduleLabel(id) : displayName(id);\n    const color = state.view === "module" ? moduleColor(id) : (GRAPH.nodes.find(n => n.id === id)?.module ? moduleColor(GRAPH.nodes.find(n => n.id === id).module) : "#6b7280");\n    const meta = [];\n    if (e.import_count) meta.push("import " + e.import_count);\n    if (e.semantic_count) meta.push("引用 " + e.semantic_count);\n    if (e.part_count) meta.push("part " + e.part_count);\n    if (e.channel_count) meta.push("channel " + e.channel_count);\n    return `<div class="dep-item" data-id="${esc(id)}" title="${esc(id)} · ${esc(meta.join(" · "))}"><span class="dot" style="background:${color}"></span><span class="label">${esc(label)}</span><span class="meta">${dir === "out" ? "→" : "←"} ${esc(meta.join(" · "))}</span></div>`;\n  }\n\n  function renderSidebar() {\n    const moduleList = document.getElementById("module-list");\n    const counts = {};\n    GRAPH.modules.forEach(m => counts[m.id] = m.file_count);\n    moduleList.innerHTML = GRAPH.modules.filter(m => m.file_count > 0 || m.id === "test").map(m => `\n      <label class="check-row">\n        <input type="checkbox" data-module="${esc(m.id)}" ${state.hiddenModules.has(m.id) ? "" : "checked"}>\n        <span class="swatch" style="background:${m.color}"></span>\n        <span class="name" title="${esc(m.label)}">${esc(m.label)}</span>\n        <span class="count">${m.file_count}</span>\n      </label>\n    `).join("");\n    moduleList.querySelectorAll("input[data-module]").forEach(cb => {\n      cb.addEventListener("change", () => {\n        if (cb.checked) state.hiddenModules.delete(cb.dataset.module);\n        else state.hiddenModules.add(cb.dataset.module);\n        state.selected = null;\n        render();\n      });\n    });\n    document.querySelectorAll("input[data-edge]").forEach(cb => {\n      cb.addEventListener("change", () => {\n        if (cb.checked) state.edgeTypes.add(cb.dataset.edge);\n        else state.edgeTypes.delete(cb.dataset.edge);\n        render();\n      });\n    });\n    const topFiles = [...GRAPH.nodes]\n      .filter(n => n.language !== "external" && n.module !== "test")\n      .sort((a, b) => (b.in_weight || 0) - (a.in_weight || 0)).slice(0, 12);\n    document.getElementById("top-files").innerHTML = topFiles.map(n => `\n      <tr data-file="${esc(n.id)}" style="cursor:pointer"><td><code title="${esc(n.id)}">${esc(shortLabel(n))}</code></td><td>${fmt(n.in_weight)}</td></tr>\n    `).join("");\n    document.querySelectorAll("#top-files tr").forEach(tr => tr.addEventListener("click", () => {\n      const id = tr.dataset.file;\n      const mod = GRAPH.nodes.find(n => n.id === id)?.module;\n      switchView("file");\n      if (mod && state.hiddenModules.has(mod)) { state.hiddenModules.delete(mod); syncModuleChecks(); render(); }\n      else render();\n      selectNode(id);\n    }));\n    const syms = (GRAPH.meta.top_symbols || []).slice(0, 14);\n    document.getElementById("top-symbols").innerHTML = syms.map(s => {\n      const parts = s.symbol.split("::");\n      const file = parts[0], name = parts.slice(1).join("::");\n      const shortFile = file.split("/").pop();\n      return `<tr><td><code title="${esc(s.symbol)}">${esc(name)}</code><div class="muted" style="font-size:10px">${esc(shortFile)}</div></td><td>${fmt(s.count)}</td></tr>`;\n    }).join("");\n    const cycles = GRAPH.meta.cycles || [];\n    if (!cycles.length) {\n      document.getElementById("cycle-summary").textContent = "未检测到文件级循环依赖（按 import / part / 语义引用 / channel 聚合，排除测试与外部节点）。";\n    } else {\n      const total = cycles.reduce((a, c) => a + c.files.length, 0);\n      document.getElementById("cycle-summary").innerHTML = `发现 <b>${cycles.length}</b> 个强连通分量，涉及 <b>${total}</b> 个文件。${cycles.slice(0, 3).map(c => `<div style="margin-top:4px">${c.files.length} 个文件：${esc(c.files.slice(0, 4).map(f => f.split("/").pop()).join(", "))}${c.files.length > 4 ? " …" : ""}</div>`).join("")}<div style="margin-top:4px">同库 part 文件之间通过共享作用域互相引用，因此形成同一强连通分量属预期现象。</div>`;\n    }\n  }\n  function syncModuleChecks() {\n    document.querySelectorAll("input[data-module]").forEach(cb => {\n      cb.checked = !state.hiddenModules.has(cb.dataset.module);\n    });\n  }\n\n  function switchView(view) {\n    if (state.view === view) return;\n    state.view = view;\n    state.selected = null;\n    state.hiddenModules = new Set(view === "module" ? moduleDefaultHidden : fileDefaultHidden);\n    syncModuleChecks();\n    document.getElementById("view-module").classList.toggle("active", view === "module");\n    document.getElementById("view-file").classList.toggle("active", view === "file");\n    document.getElementById("view-module").setAttribute("aria-selected", view === "module");\n    document.getElementById("view-file").setAttribute("aria-selected", view === "file");\n    render();\n  }\n\n  // Pan / zoom\n  let panning = false, last = null;\n  function localPoint(ev) {\n    const pt = svg.createSVGPoint();\n    pt.x = ev.clientX; pt.y = ev.clientY;\n    return pt.matrixTransform(svg.getScreenCTM().inverse());\n  }\n  svg.addEventListener("wheel", ev => {\n    ev.preventDefault();\n    const pt = localPoint(ev);\n    const factor = Math.exp(-ev.deltaY * 0.0012);\n    const k = Math.max(0.25, Math.min(6, state.transform.k * factor));\n    const f = k / state.transform.k;\n    state.transform = {\n      k,\n      x: pt.x - (pt.x - state.transform.x) * f,\n      y: pt.y - (pt.y - state.transform.y) * f,\n    };\n    applyTransform();\n  }, { passive: false });\n  svg.addEventListener("pointerdown", ev => {\n    if (ev.target.closest && ev.target.closest(".node")) return;\n    panning = true; last = { x: ev.clientX, y: ev.clientY };\n    svg.classList.add("panning");\n    svg.setPointerCapture(ev.pointerId);\n  });\n  svg.addEventListener("pointermove", ev => {\n    if (!panning) return;\n    const dx = ev.clientX - last.x, dy = ev.clientY - last.y;\n    const k = state.transform.k;\n    // 屏幕像素换算到 viewBox 坐标\n    const rect = svg.getBoundingClientRect();\n    const scale = Math.min(rect.width / viewBox.w, rect.height / viewBox.h);\n    state.transform.x += dx / (scale * k);\n    state.transform.y += dy / (scale * k);\n    last = { x: ev.clientX, y: ev.clientY };\n    applyTransform();\n  });\n  svg.addEventListener("pointerup", () => { panning = false; svg.classList.remove("panning"); });\n  svg.addEventListener("click", ev => {\n    if (ev.target === svg || ev.target.tagName === "line") {\n      if (state.selected) { state.selected = null; applySelection(); renderDetails(); }\n    }\n  });\n\n  document.getElementById("view-module").addEventListener("click", () => switchView("module"));\n  document.getElementById("view-file").addEventListener("click", () => switchView("file"));\n  document.getElementById("fit-btn").addEventListener("click", () => { state.transform = fitTransform(); applyTransform(); });\n  document.getElementById("download-btn").addEventListener("click", () => {\n    const clone = svg.cloneNode(true);\n    clone.setAttribute("xmlns", SVGNS);\n    clone.setAttribute("width", viewBox.w);\n    clone.setAttribute("height", viewBox.h);\n    const bg = document.createElementNS(SVGNS, "rect");\n    bg.setAttribute("width", viewBox.w); bg.setAttribute("height", viewBox.h); bg.setAttribute("fill", "#fbfcfd");\n    clone.insertBefore(bg, clone.firstChild);\n    const blob = new Blob([clone.outerHTML], { type: "image/svg+xml;charset=utf-8" });\n    const a = document.createElement("a");\n    a.href = URL.createObjectURL(blob);\n    a.download = "book-dependency-" + state.view + ".svg";\n    a.click();\n    setTimeout(() => URL.revokeObjectURL(a.href), 1000);\n  });\n  searchInput.addEventListener("input", () => { state.search = searchInput.value; applySearch(); });\n\n  // init\n  state.hiddenModules = new Set(moduleDefaultHidden);\n  renderSidebar();\n  render();\n})();\n</script>\n</body>\n</html>\n'


if __name__ == "__main__":
    raise SystemExit(main())
