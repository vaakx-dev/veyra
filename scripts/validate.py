#!/usr/bin/env python3
from __future__ import annotations

import ast
import io
import json
import re
import sys
import tokenize
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent

SKIP_DIRS = {".git", "__pycache__", ".venv", "venv", "work", "out"}
SKIP_SUFFIXES = {".md", ".pyc", ".png", ".jpg", ".iso", ".qcow2"}
SKIP_NAMES = {".gitignore", "qmldir"}

C_STYLE_SUFFIXES = {".qml", ".kdl"}
HASH_STYLE_SUFFIXES = {".sh", ".yml", ".yaml", ".ini", ".fish", ".toml", ".conf", ".cfg", ".txt"}


def iter_repo_files() -> list[Path]:
    files: list[Path] = []
    for path in sorted(REPO_ROOT.rglob("*")):
        if not path.is_file():
            continue
        if any(part in SKIP_DIRS for part in path.parts):
            continue
        files.append(path)
    return files


def validate_json_files(files: list[Path]) -> list[str]:
    errors: list[str] = []
    for path in files:
        if path.suffix != ".json":
            continue
        try:
            json.loads(path.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"{path.relative_to(REPO_ROOT)}: invalid JSON: {exc}")
    return errors


def strip_c_strings_and_find_comments(text: str) -> tuple[list[tuple[int, str]], str]:
    comments: list[tuple[int, str]] = []
    cleaned: list[str] = []
    i = 0
    n = len(text)
    line = 1
    prev_sig = ""

    while i < n:
        ch = text[i]
        if ch == "\n":
            line += 1
            cleaned.append(ch)
            i += 1
            continue

        if ch in ('"', "'", "`"):
            quote = ch
            cleaned.append(" ")
            i += 1
            while i < n:
                c = text[i]
                if c == "\\":
                    i += 2
                    cleaned.append("  ")
                    continue
                if c == "\n":
                    line += 1
                    cleaned.append("\n")
                    i += 1
                    continue
                cleaned.append(" ")
                i += 1
                if c == quote:
                    break
            prev_sig = quote
            continue

        if ch == "/" and i + 1 < n:
            nxt = text[i + 1]
            if nxt == "/":
                end = text.find("\n", i)
                snippet = text[i:] if end == -1 else text[i:end]
                comments.append((line, snippet.strip()))
                i = n if end == -1 else end
                continue
            if nxt == "*":
                end = text.find("*/", i + 2)
                snippet = text[i:] if end == -1 else text[i : end + 2]
                comments.append((line, snippet.splitlines()[0].strip()))
                if end == -1:
                    break
                line += text[i : end + 2].count("\n")
                i = end + 2
                continue
            if prev_sig in ("", "(", "[", "{", ",", "=", ":", ";", "!", "?", "&", "|", "+", "-", "*", "%", "\n"):
                j = i + 1
                in_class = False
                is_regex = False
                while j < n and text[j] != "\n":
                    rc = text[j]
                    if rc == "\\":
                        j += 2
                        continue
                    if rc == "[":
                        in_class = True
                    elif rc == "]":
                        in_class = False
                    elif rc == "/" and not in_class:
                        is_regex = True
                        j += 1
                        while j < n and text[j].isalpha():
                            j += 1
                        break
                    j += 1
                if is_regex:
                    cleaned.append(" " * (j - i))
                    i = j
                    prev_sig = "/"
                    continue

        cleaned.append(ch)
        if not ch.isspace():
            prev_sig = ch
        i += 1

    return comments, "".join(cleaned)


def find_hash_comments(text: str) -> list[tuple[int, str]]:
    comments: list[tuple[int, str]] = []
    for lineno, line in enumerate(text.splitlines(), 1):
        stripped = line.strip()
        if lineno == 1 and stripped.startswith("#!"):
            continue
        in_single = False
        in_double = False
        escaped = False
        for idx, ch in enumerate(line):
            if escaped:
                escaped = False
                continue
            if ch == "\\" and not in_single:
                escaped = True
                continue
            if ch == "'" and not in_double:
                in_single = not in_single
                continue
            if ch == '"' and not in_single:
                in_double = not in_double
                continue
            if ch == "#" and not in_single and not in_double:
                if idx == 0 or line[idx - 1].isspace():
                    comments.append((lineno, line[idx:].strip()))
                    break
    return comments


def audit_python_file(path: Path, text: str) -> list[str]:
    errors: list[str] = []
    rel = path.relative_to(REPO_ROOT)
    for tok in tokenize.generate_tokens(io.StringIO(text).readline):
        if tok.type == tokenize.COMMENT:
            if tok.start[0] == 1 and tok.string.startswith("#!"):
                continue
            errors.append(f"{rel}:{tok.start[0]}: comment found: {tok.string}")
    tree = ast.parse(text, filename=str(rel))
    for node in ast.walk(tree):
        if isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)):
            if node.body and isinstance(node.body[0], ast.Expr):
                val = node.body[0].value
                if isinstance(val, ast.Constant) and isinstance(val.value, str):
                    errors.append(f"{rel}:{node.body[0].lineno}: docstring comment found")
    return errors


def audit_comments(files: list[Path]) -> list[str]:
    errors: list[str] = []
    for path in files:
        if path.suffix in SKIP_SUFFIXES or path.name in SKIP_NAMES:
            continue
        rel = path.relative_to(REPO_ROOT)
        text = path.read_text(encoding="utf-8")
        if path.suffix == ".py" or path.name == "veyra":
            errors.extend(audit_python_file(path, text))
        elif path.suffix in C_STYLE_SUFFIXES:
            comments, _ = strip_c_strings_and_find_comments(text)
            for lineno, snippet in comments:
                errors.append(f"{rel}:{lineno}: comment found: {snippet}")
        elif path.suffix in HASH_STYLE_SUFFIXES or path.name == ".bash_profile":
            for lineno, snippet in find_hash_comments(text):
                errors.append(f"{rel}:{lineno}: comment found: {snippet}")
    return errors


def extract_qml_members(path: Path) -> set[str]:
    text = path.read_text(encoding="utf-8")
    members: set[str] = set()
    prop_re = re.compile(r"\b(?:readonly\s+)?property\s+\w+(?:<\w+>)?\s+(\w+)\s*:")
    func_re = re.compile(r"\bfunction\s+(\w+)\s*\(")
    for match in prop_re.finditer(text):
        members.add(match.group(1))
    for match in func_re.finditer(text):
        members.add(match.group(1))
    return members


def check_balanced_delimiters(path: Path, cleaned_text: str) -> list[str]:
    errors: list[str] = []
    rel = path.relative_to(REPO_ROOT)
    pairs = {"{": "}", "(": ")", "[": "]"}
    closing = {v: k for k, v in pairs.items()}
    stack: list[tuple[str, int]] = []
    line = 1
    for ch in cleaned_text:
        if ch == "\n":
            line += 1
        elif ch in pairs:
            stack.append((ch, line))
        elif ch in closing:
            if not stack or stack[-1][0] != closing[ch]:
                errors.append(f"{rel}:{line}: unmatched '{ch}'")
                return errors
            stack.pop()
    if stack:
        open_ch, open_line = stack[-1]
        errors.append(f"{rel}:{open_line}: unclosed '{open_ch}'")
    return errors


def validate_qml_files(files: list[Path]) -> list[str]:
    errors: list[str] = []
    theme_members = extract_qml_members(REPO_ROOT / "shell" / "config" / "Theme.qml")
    config_members = extract_qml_members(REPO_ROOT / "shell" / "config" / "Config.qml")
    ref_re = re.compile(r"\b(Theme|Config)\.([A-Za-z_]\w*)")

    for path in files:
        if path.suffix != ".qml":
            continue
        rel = path.relative_to(REPO_ROOT)
        text = path.read_text(encoding="utf-8")
        _, cleaned = strip_c_strings_and_find_comments(text)
        errors.extend(check_balanced_delimiters(path, cleaned))

        for lineno, line in enumerate(cleaned.splitlines(), 1):
            for match in ref_re.finditer(line):
                target, member = match.group(1), match.group(2)
                known = theme_members if target == "Theme" else config_members
                if member not in known:
                    errors.append(f"{rel}:{lineno}: unknown {target} member '{member}'")
    return errors


def validate_kdl_files(files: list[Path]) -> list[str]:
    errors: list[str] = []
    for path in files:
        if path.suffix != ".kdl":
            continue
        text = path.read_text(encoding="utf-8")
        _, cleaned = strip_c_strings_and_find_comments(text)
        errors.extend(check_balanced_delimiters(path, cleaned))
    return errors


def main() -> int:
    files = iter_repo_files()
    errors: list[str] = []
    errors.extend(validate_json_files(files))
    errors.extend(audit_comments(files))
    errors.extend(validate_qml_files(files))
    errors.extend(validate_kdl_files(files))

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    json_count = sum(1 for p in files if p.suffix == ".json")
    qml_count = sum(1 for p in files if p.suffix == ".qml")
    kdl_count = sum(1 for p in files if p.suffix == ".kdl")
    print(f"OK: {json_count} JSON files, {qml_count} QML files, {kdl_count} KDL files, 0 comments across {len(files)} files.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
