#!/usr/bin/env python3
"""Static preflight validator for runtime-godot GDScript, scenes, and project.godot."""

from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / "runtime-godot"
EXCLUDED_PARTS = {"generado", ".godot", "android"}


def is_excluded(path: pathlib.Path) -> bool:
    return bool(EXCLUDED_PARTS.intersection(path.relative_to(ROOT).parts))


def is_intentional_bad_fixture(path: pathlib.Path) -> bool:
    rel = path.relative_to(ROOT).as_posix()
    return rel.startswith("tests/data/")


def strip_triple_strings_for_top_checks(lines: list[str]) -> list[str]:
    out: list[str] = []
    in_triple: str | None = None
    for line in lines:
        if in_triple is not None:
            if in_triple in line:
                in_triple = None
            out.append("")
            continue
        if '"""' in line and line.count('"""') % 2 == 1:
            in_triple = '"""'
        elif "'''" in line and line.count("'''") % 2 == 1:
            in_triple = "'''"
        out.append(line)
    return out


def check_file(path: pathlib.Path, issues: list[str], class_names: dict[str, str]) -> None:
    rel = path.relative_to(ROOT).as_posix()
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()

    # 1. Mixed indentation check (outside multiline strings)
    tab_lines = [i + 1 for i, l in enumerate(lines) if l.startswith("\t")]
    space_lines = [i + 1 for i, l in enumerate(lines) if re.match(r" +[^ #]", l)]
    if tab_lines and space_lines:
        issues.append(
            f"[MIXED_INDENT] {rel}: tabs at lines {tab_lines[:3]}, spaces at lines {space_lines[:3]}"
        )

    # 2. Preload existence check
    for idx, line in enumerate(lines, 1):
        m = re.search(r'preload\(\s*"([^"]+)"\s*\)', line)
        if m:
            target = m.group(1)
            if target.startswith("res://"):
                phys = ROOT / target[len("res://") :]
                if not phys.exists():
                    issues.append(f"[MISSING_PRELOAD] {rel}:{idx} -> {target}")

    if is_intentional_bad_fixture(path):
        return

    # 3. Bracket balance outside strings/comments
    paren = bracket = brace = 0
    in_str: str | None = None
    for idx, line in enumerate(lines, 1):
        escaped = False
        i = 0
        while i < len(line):
            c = line[i]
            if in_str is not None:
                if escaped:
                    escaped = False
                elif c == "\\" and len(in_str) == 1:
                    escaped = True
                elif line[i : i + len(in_str)] == in_str:
                    step = len(in_str)
                    in_str = None
                    i += step - 1
            else:
                if c == "#":
                    break
                if line[i : i + 3] in ('"""', "'''"):
                    in_str = line[i : i + 3]
                    i += 2
                elif c in ('"', "'"):
                    in_str = c
                elif c == "(":
                    paren += 1
                elif c == ")":
                    paren -= 1
                elif c == "[":
                    bracket += 1
                elif c == "]":
                    bracket -= 1
                elif c == "{":
                    brace += 1
                elif c == "}":
                    brace -= 1
            i += 1
        if paren < 0 or bracket < 0 or brace < 0:
            issues.append(f"[UNMATCHED_CLOSE] {rel}:{idx}")
            paren = max(0, paren)
            bracket = max(0, bracket)
            brace = max(0, brace)
    if paren != 0 or bracket != 0 or brace != 0 or in_str is not None:
        issues.append(
            f"[UNCLOSED_EOF] {rel}: paren={paren} bracket={bracket} brace={brace} str={in_str}"
        )

    # 4. Duplicate class_name, top-level symbols, and parent/same-scope local var redeclaration
    func_name: str | None = None
    scopes: list[tuple[int, dict[str, int]]] = []
    funcs: dict[str, int] = {}
    consts: dict[str, int] = {}
    triple_delim: str | None = None

    for idx, line in enumerate(lines, 1):
        if triple_delim is not None:
            if triple_delim in line:
                triple_delim = None
            continue
        if '"""' in line and line.count('"""') % 2 == 1:
            triple_delim = '"""'
        elif "'''" in line and line.count("'''") % 2 == 1:
            triple_delim = "'''"

        stripped = line.lstrip(" \t")
        if not stripped or stripped.startswith("#"):
            continue
        indent = len(line) - len(stripped)

        if indent == 0:
            cm = re.match(r"^class_name\s+([A-Za-z0-9_]+)", stripped)
            if cm:
                cn = cm.group(1)
                if cn in class_names:
                    issues.append(f"[DUP_CLASS_NAME] {rel}:{idx} {cn} (already in {class_names[cn]})")
                class_names[cn] = f"{rel}:{idx}"

            fm = re.match(r"^(static\s+)?func\s+([A-Za-z0-9_]+)\s*\(", stripped)
            if fm:
                func_name = fm.group(2)
                if func_name in funcs:
                    issues.append(f"[DUP_FUNC] {rel}:{idx} {func_name} (first at {funcs[func_name]})")
                funcs[func_name] = idx
                params_part = (
                    stripped.split("(", 1)[1].rsplit(")", 1)[0]
                    if "(" in stripped and ")" in stripped
                    else ""
                )
                pvars: dict[str, int] = {}
                for par in params_part.split(","):
                    pn = par.strip().split(":")[0].split("=")[0].strip()
                    if pn:
                        pvars[pn] = idx
                scopes = [(0, pvars)]
                continue

            km = re.match(r"^const\s+([A-Za-z0-9_]+)\b", stripped)
            if km:
                kn = km.group(1)
                if kn in consts:
                    issues.append(f"[DUP_CONST] {rel}:{idx} {kn} (first at {consts[kn]})")
                consts[kn] = idx

            if not stripped.startswith("@"):
                func_name = None
                scopes = []
            continue

        if func_name:
            while len(scopes) > 1 and indent < scopes[-1][0]:
                scopes.pop()
            if indent > scopes[-1][0]:
                scopes.append((indent, {}))
            vm = re.match(r"^var\s+([A-Za-z0-9_]+)\b", stripped)
            if vm:
                vn = vm.group(1)
                for _, scope_vars in scopes:
                    if vn in scope_vars:
                        issues.append(
                            f"[REDECLARED_LOCAL] {rel}:{idx} var {vn} shadows line {scope_vars[vn]} in {func_name}()"
                        )
                scopes[-1][1][vn] = idx


def main() -> int:
    if not ROOT.is_dir():
        print(f"ERROR: Missing directory {ROOT}", file=sys.stderr)
        return 2

    issues: list[str] = []
    class_names: dict[str, str] = {}

    gd_files = [p for p in sorted(ROOT.rglob("*.gd")) if not is_excluded(p)]
    for gd in gd_files:
        check_file(gd, issues, class_names)

    # Check .tscn ext_resource references
    tscn_files = [p for p in sorted(ROOT.rglob("*.tscn")) if not is_excluded(p)]
    for tscn in tscn_files:
        rel = tscn.relative_to(ROOT).as_posix()
        txt = tscn.read_text(encoding="utf-8")
        for m in re.finditer(r'path="(res://[^"]+)"', txt):
            target = m.group(1)
            phys = ROOT / target[len("res://") :]
            if not phys.exists():
                issues.append(f"[MISSING_TSCN_RES] {rel} -> {target}")

    # Check project.godot autoloads and main scene
    proj = ROOT / "project.godot"
    if not proj.exists():
        issues.append("[MISSING_PROJECT] runtime-godot/project.godot not found")
    else:
        ptxt = proj.read_text(encoding="utf-8")
        for m in re.finditer(r'res://[^\s"]+', ptxt):
            target = m.group(0)
            phys = ROOT / target[len("res://") :]
            if not phys.exists():
                issues.append(f"[MISSING_PROJECT_RES] project.godot -> {target}")

    print(f"Checked {len(gd_files)} .gd files and {len(tscn_files)} .tscn files.")
    if issues:
        print(f"FOUND {len(issues)} STATIC ISSUE(S):", file=sys.stderr)
        for item in issues:
            print(f"  - {item}", file=sys.stderr)
        return 1

    print("Preflight static check OK (0 issues).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
