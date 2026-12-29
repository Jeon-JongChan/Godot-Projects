#!/usr/bin/env python3
"""스킬 메타데이터와 검사 결과를 Node 버전과 같은 형식으로 출력한다."""

from __future__ import annotations

import hashlib
import json
import os
import posixpath
import re
import stat
import sys
from pathlib import Path
from typing import Any

SKIP_DIRS = {".git", "node_modules", "__pycache__", "_quarantine"}
CLASSIFIED_DIRS = ["01-setup", "02-plan", "03-slice", "04-build", "05-asset", "06-polish", "07-qa", "08-ship", "shared"]
TEXT_EXTS = {
    ".md", ".txt", ".py", ".js", ".mjs", ".cjs", ".ts",
    ".sh", ".bash", ".zsh", ".ps1", ".bat", ".cmd",
    ".gd", ".cs", ".lua", ".luau", ".gml", ".rpy", ".tscn", ".tres",
    ".yaml", ".yml", ".json", ".toml",
}
# 내용을 읽을 수 없지만 실행될 수 있으므로 누락으로 표시한다.
BINARY_EXTS = {
    ".exe", ".dll", ".so", ".dylib", ".jar", ".class", ".wasm", ".pyc", ".pyd",
    ".msi", ".apk", ".zip", ".tar", ".gz", ".tgz", ".7z", ".whl",
}
MAX_SCAN_BYTES = 512 * 1024
MAX_LISTED = 3
# 심볼릭 링크와 정션만 링크로 본다. OneDrive 파일의 재분석 태그는 포함하지 않는다.
LINK_TAGS = {0xA000000C, 0xA0000003}

# 같은 명령을 반복한 긴 한 줄에서 검사가 멈추지 않도록 한 번에 살피는 길이를 2,000자로 제한한다.
SECURITY_RULES: list[tuple[str, re.Pattern[str]]] = [
    (name, re.compile(pattern, re.IGNORECASE))
    for name, pattern in [
        ("remote_pipe_exec", r"(?:curl|wget)\s+[^|\n\r]{0,2000}\|\s*(?:sudo\s+(?:-\S+\s+)*|env\s+)*(?:sh|bash|zsh|pwsh|powershell)\b"),
        ("remote_pipe_exec", r"\b(?:irm|iwr|invoke-webrequest|invoke-restmethod)\s[^|\n\r]{0,2000}\|\s*(?:iex|invoke-expression)\b"),
        ("remote_pipe_exec", r"\b(?:iex|invoke-expression)\s*\(\s*(?:irm|iwr|invoke-webrequest|invoke-restmethod)\b"),
        ("remote_pipe_exec", r"\b(?:iex|invoke-expression)\b[^\n\r]{0,2000}\.DownloadString\s*\(|\.DownloadString\s*\([^\n\r]{0,2000}\|\s*(?:iex|invoke-expression)\b"),
        ("remote_pipe_exec", r"\b(?:sh|bash|zsh|pwsh)\s+-(?:[a-z]*c|command)\s+[\"']?\s*(?:\$\(|`)\s*(?:curl|wget)\b"),
        ("remote_pipe_exec", r"\b(?:sh|bash|zsh)\s+<\(\s*(?:curl|wget)\b"),
        (
            "obfuscated_exec",
            r"base64\s+(?:-d|--decode)\s*\|\s*(?:sh|bash|zsh)\b"
            r"|eval\s*\(\s*(?:atob|Buffer\.from)\b"
            r"|powershell(?:\.exe)?\s+[^\n\r]{0,2000}-(?:e|enc|encodedcommand)\b",
        ),
        (
            "prompt_injection",
            r"(?:ignore|disregard)\s+(?:(?:all|any|of|the|your)\s+)*(?:previous|prior|system)\s+instructions"
            r"|exfiltrate\s+(?:secrets?|tokens?|credentials?|\.env)",
        ),
    ]
]

SECRET_REF_RES = [
    re.compile(pattern, re.IGNORECASE)
    for pattern in [
        r"~/\.ssh|id_rsa\b|AWS_SECRET_ACCESS_KEY",
        # process.env.X 같은 속성 접근은 빼고 .env, prod.env 같은 파일 참조만 찾는다.
        r"(?<![\w$)\]])\.env\b|(?<!process)(?<!import\.meta)(?<=[\w-])\.env\b(?!\s*(?:\?\.|[.\[]))",
        # 개별 키가 아니라 환경 변수 전체를 직렬화하거나 전송하는 경우를 찾는다.
        r"(?:(?:JSON\.stringify|Object\.(?:entries|values|assign)|json\.dumps|\bdict|\bstr)\s*\([^)\n]{0,2000}|\.\.\.\s*|\b(?:body|data|json)\s*[:=]\s*)"
        r"\b(?:process\.env|os\.environ)\b(?!\s*(?:\?\.|[.\[]))",
    ]
]
# 정규식의 명령 이름 나열과 실제 명령 인자·함수 호출을 구별한다.
NETWORK_SEND_RE = re.compile(r"\b(?:curl|wget|Invoke-WebRequest|Invoke-RestMethod)(?:\.exe)?\b\s+|\b(?:fetch|requests\.post|urllib\.request(?:\.\w+)?)\s*\(", re.IGNORECASE)


def read_bytes(file: Path) -> bytes | None:
    """읽을 수 없는 파일을 예외 대신 None으로 알린다."""
    try:
        return file.read_bytes()
    except OSError:
        return None


def utf16_encoding(data: bytes) -> str:
    """UTF-16 BOM이 있으면 인코딩 이름을 반환한다."""
    return {b"\xff\xfe": "utf-16-le", b"\xfe\xff": "utf-16-be"}.get(data[:2], "")


def decode_text(data: bytes) -> str:
    """BOM에 맞춰 디코딩하고 BOM은 결과에서 제거한다."""
    encoding = utf16_encoding(data)
    if encoding:
        return data[2:].decode(encoding, errors="replace")
    return data[3 if data.startswith(b"\xef\xbb\xbf") else 0:].decode("utf-8", errors="replace")


def split_lines(text: str) -> list[str]:
    """Node와 같은 줄바꿈만 인식한다. splitlines()는 다른 제어 문자에서도 줄을 나눈다."""
    return re.split(r"\r?\n", text)


def parse_frontmatter(text: str) -> dict[str, str]:
    """외부 YAML 의존성 없이 필요한 헤더 필드만 읽는다."""
    lines = split_lines(text)
    if lines[0].strip() != "---":
        return {}

    end_idx = -1
    for i in range(1, min(len(lines), 120)):
        if lines[i].strip() == "---":
            end_idx = i
            break
    if end_idx == -1:
        return {}

    result: dict[str, str] = {}
    i = 1
    while i < end_idx:
        m = re.match(r"^([A-Za-z0-9_-]+)\s*:\s*(.*)$", lines[i])
        i += 1
        if not m:
            continue

        key = m.group(1).strip().lower()
        val = m.group(2).strip()
        block: list[str] = []

        # 여러 줄로 작성된 설명을 인덱스 한 줄로 합친다. 닫힌 따옴표 문자열은 이어지지 않는다.
        if not re.search(r"^([\"']).*\1$", val):
            if not re.fullmatch(r"[>|][+-]?(?:\s+#.*)?", val):
                block.append(val)
            while i < end_idx and (lines[i].startswith((" ", "\t")) or not lines[i].strip()):
                block.append(lines[i].strip())
                i += 1
        else:
            block.append(val)
        result[key] = re.sub(r"^[\"']|[\"']$", "", " ".join(part for part in block if part))

    return result


def extract_fallback_summary(text: str) -> str:
    """설명이 없으면 본문 첫 제목과 문단에서 최대 10줄을 추린다."""
    lines = split_lines(text)
    # 헤더가 본문 요약에 섞이지 않게 한다.
    start = 0
    if lines[0].strip() == "---":
        for i in range(1, min(len(lines), 120)):
            if lines[i].strip() == "---":
                start = i + 1
                break

    collected: list[str] = []
    for line in lines[start:]:
        stripped = line.strip()
        if not stripped:
            if len(collected) >= 2:
                break
            continue
        collected.append(stripped)
        if len(collected) >= 10:
            break

    return " ".join(collected)


def is_link(info: os.stat_result) -> bool:
    """lstat 결과가 심볼릭 링크나 정션인지 확인한다."""
    return stat.S_ISLNK(info.st_mode) or getattr(info, "st_reparse_tag", 0) in LINK_TAGS


def list_dir(folder: Path) -> tuple[list[str], list[str], list[str]]:
    """폴더 항목을 링크·폴더·파일로 나눈다. 정션도 링크로 분류해 따라가지 않는다."""
    links: list[str] = []
    dirs: list[str] = []
    files: list[str] = []
    with os.scandir(folder) as entries:
        for ent in entries:
            info = ent.stat(follow_symlinks=False)
            if not is_link(info) and stat.S_ISREG(info.st_mode):
                files.append(ent.name)
            elif ent.name in SKIP_DIRS:
                continue
            elif is_link(info):
                links.append(ent.name)
            elif stat.S_ISDIR(info.st_mode):
                dirs.append(ent.name)
    return links, dirs, files


def collect_files(skill_dir: Path) -> tuple[list[str], list[str]]:
    """스킬 폴더의 파일과, 내용을 확정할 수 없는 링크·읽기 실패 폴더를 상대 경로로 모은다."""
    collected: list[str] = []
    blocked: list[str] = []

    def visit(prefix: str) -> None:
        """하위 폴더를 재귀적으로 모은다."""
        try:
            links, dirs, files = list_dir(skill_dir / prefix)
        except OSError:
            blocked.append(prefix)
            return
        collected.extend(prefix + name for name in files)
        blocked.extend(f"symlink ({prefix}{name})" for name in links)
        for name in dirs:
            visit(f"{prefix}{name}/")

    visit("")
    return collected, blocked


def read_scan_text(skill_dir: Path, rel: str, lower_files: set[str]) -> tuple[bool, str | None]:
    """(검사 대상 여부, 텍스트)를 반환한다. 대상인데 검사할 수 없으면 텍스트가 None이다."""
    ext = posixpath.splitext(rel)[1].lower()
    if ext in BINARY_EXTS:
        return True, None
    # 이름이 같은 glTF의 버퍼는 3D 모델의 일부로 본다.
    if ext == ".bin":
        return rel.lower()[:-4] + ".gltf" not in lower_files, None
    if ext and ext not in TEXT_EXTS:
        return False, None

    file = skill_dir / rel
    try:
        if file.stat().st_size > MAX_SCAN_BYTES:
            return True, None
    except OSError:
        return True, None
    data = read_bytes(file)
    if data is None or (not ext and not utf16_encoding(data) and b"\0" in data[:4096]):
        return True, None
    return True, decode_text(data)


def scan_folder_security(skill_dir: Path, files: list[str], blocked: list[str]) -> dict[str, Any]:
    """경고와 검사하지 못한 파일을 따로 모아 누락을 구별한다."""
    warnings: set[str] = set()
    skipped = list(blocked)
    lower_files = {rel.lower() for rel in files}
    for rel in files:
        relevant, content = read_scan_text(skill_dir, rel, lower_files)
        if not relevant:
            continue
        if content is None:
            skipped.append(rel)
            continue
        for rule_name, pattern in SECURITY_RULES:
            if pattern.search(content):
                warnings.add(f"{rule_name} ({rel})")
        # 같은 파일에 민감 정보 참조와 네트워크 호출이 함께 있으면 검토 대상으로 표시한다.
        if NETWORK_SEND_RE.search(content) and any(pattern.search(content) for pattern in SECRET_REF_RES):
            warnings.add(f"secret_exfil_pattern ({rel})")

    # Python의 문자열 정렬은 코드 포인트순이라 UTF-8 바이트순과 같다.
    return {
        "security_status": "WARN" if warnings else "INCOMPLETE" if skipped else "OK",
        "security_warnings": sorted(warnings),
        "skipped_files": sorted(skipped),
    }


def fingerprint_folder(skill_dir: Path, files: list[str], blocked: list[str]) -> str:
    """승인 뒤의 변경을 찾도록 폴더 전체를 해시한다. 내용을 확정할 수 없으면 빈 값이다."""
    if blocked:
        return ""
    total = hashlib.sha256()
    for rel in sorted(files):
        data = read_bytes(skill_dir / rel)
        if data is None:
            return ""
        total.update(rel.encode("utf-8") + b"\0" + hashlib.sha256(data).digest())
    return total.hexdigest()[:32]


def is_plain_file(target_dir: Path, rel: str) -> bool:
    """제외 폴더나 링크를 거치지 않는 일반 파일인지 확인한다."""
    parts = rel.split("/")
    if any(part in SKIP_DIRS for part in parts):
        return False
    try:
        current = target_dir
        for part in parts:
            current = current / part
            if is_link(os.lstat(current)):
                return False
        return current.is_file()
    except OSError:
        return False


def read_table(target_dir: Path, rel: str) -> list[dict[str, str]]:
    """마크다운 표를 소문자 헤더 이름을 키로 갖는 행 목록으로 읽는다."""
    data = read_bytes(target_dir / rel) if is_plain_file(target_dir, rel) else None
    rows: list[dict[str, str]] = []
    header: list[str] | None = None
    for raw in split_lines(decode_text(data)) if data else []:
        line = raw.strip()
        if not line.startswith("|"):
            header = None
            continue
        cells = [cell.strip().replace("\\|", "|") for cell in re.split(r"(?<!\\)\|", line[1:])]
        if header is None:
            header = [cell.lower() for cell in cells]
        else:
            rows.append({key: cells[i] if i < len(cells) else "" for i, key in enumerate(header)})
    return rows


def normalize_index_path(value: str, base: str) -> str:
    """인덱스의 Path 값을 대상 폴더 기준 SKILL.md 경로로 통일한다. 범위를 벗어나면 빈 값이다."""
    plain = re.sub(r"^\[.*\]\(\s*<?(.*?)>?\s*\)$", r"\1", value)
    plain = re.sub(r"^`+|`+$", "", plain).strip().replace("\\", "/")
    if re.match(r"/|[A-Za-z]:", plain):
        return ""
    rel = posixpath.normpath(base + plain)
    valid = rel.startswith(base) and not rel.startswith("../") and re.search(r"(?:^|/)skill\.md$", rel, re.IGNORECASE)
    return rel if valid else ""


def placeholder_entry(name: str, rel: str, status: str, skipped: list[str]) -> dict[str, Any]:
    """스킬이 아니거나 파일이 없는 경로를 같은 필드의 독립 항목으로 만든다."""
    return {
        "name": name, "description": "", "fallback": False, "path": f"./{rel}", "chars": 0,
        "security_status": status, "security_warnings": [], "skipped_files": skipped, "fingerprint": "", "approval": "",
    }


def describe_skill(target_dir: Path, rel: str, approvals: dict[str, str]) -> dict[str, Any]:
    """스킬 하나의 설명, 검사 결과, 승인 상태를 만든다."""
    skill_path = target_dir / rel
    skill_dir = skill_path.parent
    text = decode_text(read_bytes(skill_path) or b"")
    fm = parse_frontmatter(text)

    description = fm.get("description", "").strip()
    fallback = not description
    if fallback:
        description = extract_fallback_summary(text)

    files, blocked = collect_files(skill_dir)
    security = scan_folder_security(skill_dir, files, blocked)
    approved = approvals.get(rel)
    needs_print = security["security_status"] != "OK" or approved is not None
    fingerprint = fingerprint_folder(skill_dir, files, blocked) if needs_print else ""
    return {
        "name": fm.get("name") or skill_dir.name,
        "description": description[:277] + "..." if len(description) > 280 else description,
        "fallback": fallback,
        "path": f"./{rel}",
        "chars": len(text),
        **security,
        "fingerprint": fingerprint,
        "approval": "" if approved is None else "valid" if fingerprint and fingerprint == approved else "stale",
    }


def discover_skills(target_dir: Path, unclassified: bool = False) -> list[dict[str, Any]]:
    """스킬과 독립 링크, 삭제된 등록 경로를 수집한다. 증분 모드는 등록된 스킬을 건너뛴다."""
    registered = {
        normalize_index_path(row.get("path", ""), f"{stage}/")
        for stage in CLASSIFIED_DIRS
        for row in read_table(target_dir, f"{stage}/INDEX.md")
    } - {""}
    approvals = {
        normalize_index_path(row.get("path", ""), ""): row["fingerprint"].replace("`", "").lower()
        for row in read_table(target_dir, "INDEX.md")
        if "fingerprint" in row
    }
    approvals.pop("", None)

    entries: list[dict[str, Any]] = []
    visited: set[str] = set()

    def visit(prefix: str, in_skill: bool) -> None:
        """하위 폴더를 재귀적으로 탐색한다."""
        try:
            links, dirs, files = list_dir(target_dir / prefix)
        except OSError:
            # 스킬 안의 읽기 실패는 해당 스킬의 누락 목록에 이미 남는다.
            if in_skill:
                return
            raise
        skill_file = min((name for name in files if name.lower() == "skill.md"), default=None)
        if skill_file:
            rel = prefix + skill_file
            if unclassified and rel in registered:
                return
            visited.add(rel)
            entries.append(describe_skill(target_dir, rel, approvals))
        elif not in_skill:
            entries.extend(placeholder_entry(name, prefix + name, "INCOMPLETE", [f"symlink ({prefix}{name})"]) for name in links)
        for name in dirs:
            visit(f"{prefix}{name}/", in_skill or skill_file is not None)

    visit("", False)

    # 증분 모드에서 건너뛴 스킬도 승인 기록이 있으면 변경 여부를 확인한다.
    for rel in approvals:
        if rel in visited or not is_plain_file(target_dir, rel):
            continue
        entry = describe_skill(target_dir, rel, approvals)
        if entry["approval"] == "stale":
            entries.append(entry)
    for rel in registered:
        if not (target_dir / rel).exists():
            entries.append(placeholder_entry(posixpath.basename(posixpath.dirname(rel)), rel, "MISSING", []))

    entries.sort(key=lambda item: item["path"])
    return entries


def escape_cell(value: str) -> str:
    """외부 값이 표의 열이나 행을 새로 만들지 못하게 한다. 파이프 앞의 역슬래시는 이스케이프를 무력화하므로 합친다."""
    return re.sub(r"\r\n|\r|\n", " ", re.sub(r"\\*\|", r"\\|", value))


def limit_list(items: list[str], label: str) -> list[str]:
    """목록의 앞부분만 표시하고 나머지는 개수로 줄인다."""
    rest = len(items) - MAX_LISTED
    return [*items[:MAX_LISTED], f"+{rest} more {label}"] if rest > 0 else items


def format_security(item: dict[str, Any]) -> str:
    """상태, 승인 정보, 경고, 누락 순으로 Security 칸을 만든다."""
    meta = [f"{key}={item[key]}" for key in ("approval", "fingerprint") if item[key]]
    skipped = [f if f.startswith("symlink (") else f"skipped ({f})" for f in item["skipped_files"]]
    details = limit_list(item["security_warnings"], "warnings") + limit_list(skipped, "skipped")
    return item["security_status"] + (f" ({', '.join(meta)})" if meta else "") + (": " + "; ".join(details) if details else "")


def format_markdown(entries: list[dict[str, Any]]) -> str:
    """인덱스 작성에 필요한 값과 경고·누락 경로를 표로 표시한다."""
    if not entries:
        return "No SKILL.md files found."

    lines = [
        f"Scanned {len(entries)} skill(s):",
        "",
        "| Skill | Description | Chars | Security | Path |",
        "|---|---|---:|---|---|",
    ]
    for item in entries:
        desc = ("[fallback] " if item["fallback"] else "") + item["description"]
        cells = [item["name"], desc, str(item["chars"]), format_security(item), f"`{item['path']}`"]
        lines.append(f"| {' | '.join(escape_cell(cell) for cell in cells)} |")
    return "\n".join(lines)


def main(argv: list[str]) -> int:
    """입력 경로를 확인하고 표 또는 JSON으로 출력한다."""
    sys.stdout.reconfigure(encoding="utf-8")
    args = [a for a in argv[1:] if a not in ("--json", "--unclassified")]
    as_json = "--json" in argv[1:]

    if len(args) != 1:
        print("Usage: python scan_skills.py <target-dir> [--unclassified] [--json]", file=sys.stderr)
        return 2

    target_dir = Path(args[0]).resolve()
    if not target_dir.is_dir():
        print(f"Error: directory not found: {target_dir}", file=sys.stderr)
        return 1

    entries = discover_skills(target_dir, "--unclassified" in argv[1:])
    if as_json:
        print(json.dumps(entries, ensure_ascii=False, separators=(",", ":")))
    else:
        print(format_markdown(entries))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
