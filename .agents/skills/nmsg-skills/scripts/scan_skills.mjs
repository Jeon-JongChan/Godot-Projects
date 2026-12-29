#!/usr/bin/env node
/**
 * Node 내장 모듈로 스킬 메타데이터와 검사 결과를 Python 버전과 같은 형식으로 출력한다.
 */

import { createHash } from "node:crypto";
import fs from "node:fs";
import path from "node:path";

const SKIP_DIRS = new Set([".git", "node_modules", "__pycache__", "_quarantine"]);
const CLASSIFIED_DIRS = ["01-setup", "02-plan", "03-slice", "04-build", "05-asset", "06-polish", "07-qa", "08-ship", "shared"];
const TEXT_EXTS = new Set([
  ".md", ".txt", ".py", ".js", ".mjs", ".cjs", ".ts",
  ".sh", ".bash", ".zsh", ".ps1", ".bat", ".cmd",
  ".gd", ".cs", ".lua", ".luau", ".gml", ".rpy", ".tscn", ".tres",
  ".yaml", ".yml", ".json", ".toml",
]);
// 내용을 읽을 수 없지만 실행될 수 있으므로 누락으로 표시한다.
const BINARY_EXTS = new Set([
  ".exe", ".dll", ".so", ".dylib", ".jar", ".class", ".wasm", ".pyc", ".pyd",
  ".msi", ".apk", ".zip", ".tar", ".gz", ".tgz", ".7z", ".whl",
]);
const MAX_SCAN_BYTES = 512 * 1024;
const MAX_LISTED = 3;

// 같은 명령을 반복한 긴 한 줄에서 검사가 멈추지 않도록 한 번에 살피는 길이를 2,000자로 제한한다.
const SECURITY_RULES = [
  ["remote_pipe_exec", /(?:curl|wget)\s+[^|\n\r]{0,2000}\|\s*(?:sudo\s+(?:-\S+\s+)*|env\s+)*(?:sh|bash|zsh|pwsh|powershell)\b/i],
  ["remote_pipe_exec", /\b(?:irm|iwr|invoke-webrequest|invoke-restmethod)\s[^|\n\r]{0,2000}\|\s*(?:iex|invoke-expression)\b/i],
  ["remote_pipe_exec", /\b(?:iex|invoke-expression)\s*\(\s*(?:irm|iwr|invoke-webrequest|invoke-restmethod)\b/i],
  ["remote_pipe_exec", /\b(?:iex|invoke-expression)\b[^\n\r]{0,2000}\.DownloadString\s*\(|\.DownloadString\s*\([^\n\r]{0,2000}\|\s*(?:iex|invoke-expression)\b/i],
  ["remote_pipe_exec", /\b(?:sh|bash|zsh|pwsh)\s+-(?:[a-z]*c|command)\s+["']?\s*(?:\$\(|`)\s*(?:curl|wget)\b/i],
  ["remote_pipe_exec", /\b(?:sh|bash|zsh)\s+<\(\s*(?:curl|wget)\b/i],
  [
    "obfuscated_exec",
    /base64\s+(?:-d|--decode)\s*\|\s*(?:sh|bash|zsh)\b|eval\s*\(\s*(?:atob|Buffer\.from)\b|powershell(?:\.exe)?\s+[^\n\r]{0,2000}-(?:e|enc|encodedcommand)\b/i,
  ],
  [
    "prompt_injection",
    /(?:ignore|disregard)\s+(?:(?:all|any|of|the|your)\s+)*(?:previous|prior|system)\s+instructions|exfiltrate\s+(?:secrets?|tokens?|credentials?|\.env)/i,
  ],
];

const SECRET_REF_RES = [
  /~\/\.ssh|id_rsa\b|AWS_SECRET_ACCESS_KEY/i,
  // process.env.X 같은 속성 접근은 빼고 .env, prod.env 같은 파일 참조만 찾는다.
  /(?<![\w$)\]])\.env\b|(?<!process)(?<!import\.meta)(?<=[\w-])\.env\b(?!\s*(?:\?\.|[.\[]))/i,
  // 개별 키가 아니라 환경 변수 전체를 직렬화하거나 전송하는 경우를 찾는다.
  /(?:(?:JSON\.stringify|Object\.(?:entries|values|assign)|json\.dumps|\bdict|\bstr)\s*\([^)\n]{0,2000}|\.\.\.\s*|\b(?:body|data|json)\s*[:=]\s*)\b(?:process\.env|os\.environ)\b(?!\s*(?:\?\.|[.\[]))/i,
];
// 정규식의 명령 이름 나열과 실제 명령 인자·함수 호출을 구별한다.
const NETWORK_SEND_RE = /\b(?:curl|wget|Invoke-WebRequest|Invoke-RestMethod)(?:\.exe)?\b\s+|\b(?:fetch|requests\.post|urllib\.request(?:\.\w+)?)\s*\(/i;

/** 지역 설정이나 언어와 무관하게 UTF-8 바이트순으로 비교한다. */
function byBytes(a, b) {
  return Buffer.compare(Buffer.from(a), Buffer.from(b));
}

/** 읽을 수 없는 파일을 예외 대신 null로 알린다. */
function readBytes(file) {
  try {
    return fs.readFileSync(file);
  } catch {
    return null;
  }
}

/** UTF-16 BOM이 있으면 인코딩 이름을 반환한다. */
function utf16Encoding(data) {
  if (data[0] === 0xff && data[1] === 0xfe) return "utf-16le";
  if (data[0] === 0xfe && data[1] === 0xff) return "utf-16be";
  return "";
}

/** BOM에 맞춰 디코딩한다. TextDecoder는 BOM을 결과에서 제거한다. */
function decodeText(data) {
  return new TextDecoder(utf16Encoding(data) || "utf-8").decode(data);
}

/** 외부 YAML 의존성 없이 필요한 헤더 필드만 읽는다. */
function parseFrontmatter(text) {
  const lines = text.split(/\r?\n/);
  if (!lines.length || lines[0].trim() !== "---") return {};

  let endIdx = -1;
  const limit = Math.min(lines.length, 120);
  for (let i = 1; i < limit; i++) {
    if (lines[i].trim() === "---") {
      endIdx = i;
      break;
    }
  }
  if (endIdx === -1) return {};

  const result = {};
  let i = 1;
  while (i < endIdx) {
    const m = /^([A-Za-z0-9_-]+)\s*:\s*(.*)$/.exec(lines[i]);
    if (!m) {
      i++;
      continue;
    }

    const key = m[1].trim().toLowerCase();
    const val = m[2].trim();
    const block = [];
    i++;

    // 여러 줄로 작성된 설명을 인덱스 한 줄로 합친다. 닫힌 따옴표 문자열은 이어지지 않는다.
    if (!/^(["']).*\1$/.test(val)) {
      if (!/^[>|][+-]?(?:\s+#.*)?$/.test(val)) block.push(val);
      while (i < endIdx && (/^[ \t]/.test(lines[i]) || !lines[i].trim())) block.push(lines[i++].trim());
    } else {
      block.push(val);
    }
    result[key] = block.filter(Boolean).join(" ").replace(/^["']|["']$/g, "");
  }
  return result;
}

/** 설명이 없으면 본문 첫 제목과 문단에서 최대 10줄을 추린다. */
function extractFallbackSummary(text) {
  const lines = text.split(/\r?\n/);
  let start = 0;
  // 헤더가 본문 요약에 섞이지 않게 한다.
  if (lines.length && lines[0].trim() === "---") {
    const limit = Math.min(lines.length, 120);
    for (let i = 1; i < limit; i++) {
      if (lines[i].trim() === "---") {
        start = i + 1;
        break;
      }
    }
  }

  const collected = [];
  for (let i = start; i < lines.length; i++) {
    const stripped = lines[i].trim();
    if (!stripped) {
      if (collected.length >= 2) break;
      continue;
    }
    collected.push(stripped);
    if (collected.length >= 10) break;
  }

  return collected.join(" ");
}

/** 폴더 항목을 링크·폴더·파일로 나눈다. 정션도 링크로 분류해 따라가지 않는다. */
function listDir(dir) {
  const found = { links: [], dirs: [], files: [] };
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    if (ent.isFile()) found.files.push(ent.name);
    else if (SKIP_DIRS.has(ent.name)) continue;
    else if (ent.isSymbolicLink()) found.links.push(ent.name);
    else if (ent.isDirectory()) found.dirs.push(ent.name);
  }
  return found;
}

/** 스킬 폴더의 파일과, 내용을 확정할 수 없는 링크·읽기 실패 폴더를 상대 경로로 모은다. */
function collectFiles(skillDir) {
  const files = [];
  const blocked = [];
  const visit = (prefix) => {
    let found;
    try {
      found = listDir(path.join(skillDir, prefix));
    } catch {
      blocked.push(prefix);
      return;
    }
    files.push(...found.files.map((name) => prefix + name));
    blocked.push(...found.links.map((name) => `symlink (${prefix}${name})`));
    for (const name of found.dirs) visit(`${prefix}${name}/`);
  };
  visit("");
  return { files, blocked };
}

/** 검사할 텍스트를 반환한다. 검사할 수 없으면 null, 검사 대상이 아니면 undefined다. */
function readScanText(skillDir, rel, lowerFiles) {
  const ext = path.extname(rel).toLowerCase();
  if (BINARY_EXTS.has(ext)) return null;
  // 이름이 같은 glTF의 버퍼는 3D 모델의 일부로 본다.
  if (ext === ".bin") return lowerFiles.has(rel.toLowerCase().slice(0, -4) + ".gltf") ? undefined : null;
  if (ext && !TEXT_EXTS.has(ext)) return undefined;

  const file = path.join(skillDir, rel);
  try {
    if (fs.statSync(file).size > MAX_SCAN_BYTES) return null;
  } catch {
    return null;
  }
  const data = readBytes(file);
  if (!data) return null;
  if (!ext && !utf16Encoding(data) && data.subarray(0, 4096).includes(0)) return null;
  return decodeText(data);
}

/** 경고와 검사하지 못한 파일을 따로 모아 누락을 구별한다. */
function scanFolderSecurity(skillDir, { files, blocked }) {
  const warnings = new Set();
  const skipped = [...blocked];
  const lowerFiles = new Set(files.map((rel) => rel.toLowerCase()));
  for (const rel of files) {
    const content = readScanText(skillDir, rel, lowerFiles);
    if (content === undefined) continue;
    if (content === null) {
      skipped.push(rel);
      continue;
    }
    for (const [ruleName, pattern] of SECURITY_RULES) {
      if (pattern.test(content)) warnings.add(`${ruleName} (${rel})`);
    }
    // 같은 파일에 민감 정보 참조와 네트워크 호출이 함께 있으면 검토 대상으로 표시한다.
    if (NETWORK_SEND_RE.test(content) && SECRET_REF_RES.some((pattern) => pattern.test(content))) {
      warnings.add(`secret_exfil_pattern (${rel})`);
    }
  }
  return {
    security_status: warnings.size ? "WARN" : skipped.length ? "INCOMPLETE" : "OK",
    security_warnings: [...warnings].sort(byBytes),
    skipped_files: skipped.sort(byBytes),
  };
}

/** 승인 뒤의 변경을 찾도록 폴더 전체를 해시한다. 내용을 확정할 수 없으면 빈 값이다. */
function fingerprintFolder(skillDir, { files, blocked }) {
  if (blocked.length) return "";
  const total = createHash("sha256");
  for (const rel of [...files].sort(byBytes)) {
    const data = readBytes(path.join(skillDir, rel));
    if (!data) return "";
    total.update(`${rel}\0`).update(createHash("sha256").update(data).digest());
  }
  return total.digest("hex").slice(0, 32);
}

/** 제외 폴더나 링크를 거치지 않는 일반 파일인지 확인한다. */
function isPlainFile(targetDir, rel) {
  const parts = rel.split("/");
  if (parts.some((part) => SKIP_DIRS.has(part))) return false;
  try {
    let current = targetDir;
    for (const part of parts) {
      current = path.join(current, part);
      if (fs.lstatSync(current).isSymbolicLink()) return false;
    }
    return fs.statSync(current).isFile();
  } catch {
    return false;
  }
}

/** 마크다운 표를 소문자 헤더 이름을 키로 갖는 행 목록으로 읽는다. */
function readTable(targetDir, rel) {
  const data = isPlainFile(targetDir, rel) ? readBytes(path.join(targetDir, rel)) : null;
  const rows = [];
  let header = null;
  for (const raw of data ? decodeText(data).split(/\r?\n/) : []) {
    const line = raw.trim();
    if (!line.startsWith("|")) {
      header = null;
      continue;
    }
    const cells = line.slice(1).split(/(?<!\\)\|/).map((cell) => cell.trim().replaceAll("\\|", "|"));
    if (!header) header = cells.map((cell) => cell.toLowerCase());
    else rows.push(Object.fromEntries(header.map((key, i) => [key, cells[i] ?? ""])));
  }
  return rows;
}

/** 인덱스의 Path 값을 대상 폴더 기준 SKILL.md 경로로 통일한다. 범위를 벗어나면 빈 값이다. */
function normalizeIndexPath(value, base) {
  const plain = (value ?? "").replace(/^\[.*\]\(\s*<?(.*?)>?\s*\)$/, "$1").replace(/^`+|`+$/g, "").trim().replaceAll("\\", "/");
  if (/^(?:\/|[A-Za-z]:)/.test(plain)) return "";
  const rel = path.posix.normalize(base + plain);
  return rel.startsWith(base) && !rel.startsWith("../") && /(?:^|\/)skill\.md$/i.test(rel) ? rel : "";
}

/** 스킬이 아니거나 파일이 없는 경로를 같은 필드의 독립 항목으로 만든다. */
function placeholderEntry(name, rel, status, skipped) {
  return {
    name, description: "", fallback: false, path: `./${rel}`, chars: 0,
    security_status: status, security_warnings: [], skipped_files: skipped, fingerprint: "", approval: "",
  };
}

/** 스킬 하나의 설명, 검사 결과, 승인 상태를 만든다. */
function describeSkill(targetDir, rel, approvals) {
  const skillPath = path.join(targetDir, rel);
  const skillDir = path.dirname(skillPath);
  const text = decodeText(readBytes(skillPath) ?? Buffer.alloc(0));
  const fm = parseFrontmatter(text);

  let description = (fm.description || "").trim();
  const fallback = !description;
  if (fallback) description = extractFallbackSummary(text);
  // 보조 평면 문자도 Python과 동일하게 한 글자로 센다.
  const chars = Array.from(description);
  if (chars.length > 280) description = chars.slice(0, 277).join("") + "...";

  const collected = collectFiles(skillDir);
  const security = scanFolderSecurity(skillDir, collected);
  const approved = approvals.get(rel);
  const needsPrint = security.security_status !== "OK" || approved !== undefined;
  const fingerprint = needsPrint ? fingerprintFolder(skillDir, collected) : "";
  return {
    name: fm.name || path.basename(skillDir),
    description,
    fallback,
    path: `./${rel}`,
    chars: Array.from(text).length,
    ...security,
    fingerprint,
    approval: approved === undefined ? "" : fingerprint && fingerprint === approved ? "valid" : "stale",
  };
}

/** 스킬과 독립 링크, 삭제된 등록 경로를 수집한다. 증분 모드는 등록된 스킬을 건너뛴다. */
function discoverSkills(targetDir, unclassified) {
  const registered = new Set();
  for (const stage of CLASSIFIED_DIRS) {
    for (const row of readTable(targetDir, `${stage}/INDEX.md`)) registered.add(normalizeIndexPath(row.path, `${stage}/`));
  }
  registered.delete("");
  const approvals = new Map();
  for (const row of readTable(targetDir, "INDEX.md")) {
    if (row.fingerprint !== undefined) approvals.set(normalizeIndexPath(row.path, ""), row.fingerprint.replaceAll("`", "").toLowerCase());
  }
  approvals.delete("");

  const entries = [];
  const visited = new Set();
  const visit = (prefix, inSkill) => {
    let found;
    try {
      found = listDir(path.join(targetDir, prefix));
    } catch (error) {
      // 스킬 안의 읽기 실패는 해당 스킬의 누락 목록에 이미 남는다.
      if (inSkill) return;
      throw error;
    }
    const skillFile = found.files.filter((name) => name.toLowerCase() === "skill.md").sort(byBytes)[0];
    if (skillFile) {
      const rel = prefix + skillFile;
      if (unclassified && registered.has(rel)) return;
      visited.add(rel);
      entries.push(describeSkill(targetDir, rel, approvals));
    } else if (!inSkill) {
      for (const name of found.links) entries.push(placeholderEntry(name, prefix + name, "INCOMPLETE", [`symlink (${prefix}${name})`]));
    }
    for (const name of found.dirs) visit(`${prefix}${name}/`, inSkill || Boolean(skillFile));
  };
  visit("", false);

  // 증분 모드에서 건너뛴 스킬도 승인 기록이 있으면 변경 여부를 확인한다.
  for (const rel of approvals.keys()) {
    if (visited.has(rel) || !isPlainFile(targetDir, rel)) continue;
    const entry = describeSkill(targetDir, rel, approvals);
    if (entry.approval === "stale") entries.push(entry);
  }
  for (const rel of registered) {
    if (!fs.existsSync(path.join(targetDir, rel))) entries.push(placeholderEntry(path.posix.basename(path.posix.dirname(rel)), rel, "MISSING", []));
  }

  // 지역별 정렬 규칙에 따라 숫자·밑줄의 순서가 Python과 달라지는 것을 방지한다.
  entries.sort((a, b) => byBytes(a.path, b.path));
  return entries;
}

/** 외부 값이 표의 열이나 행을 새로 만들지 못하게 한다. 파이프 앞의 역슬래시는 이스케이프를 무력화하므로 합친다. */
function escapeCell(value) {
  return value.replace(/\\*\|/g, "\\|").replace(/\r\n|\r|\n/g, " ");
}

/** 목록의 앞부분만 표시하고 나머지는 개수로 줄인다. */
function limitList(items, label) {
  const rest = items.length - MAX_LISTED;
  return rest > 0 ? [...items.slice(0, MAX_LISTED), `+${rest} more ${label}`] : items;
}

/** 상태, 승인 정보, 경고, 누락 순으로 Security 칸을 만든다. */
function formatSecurity(item) {
  const meta = ["approval", "fingerprint"].filter((key) => item[key]).map((key) => `${key}=${item[key]}`);
  const skipped = item.skipped_files.map((file) => (file.startsWith("symlink (") ? file : `skipped (${file})`));
  const details = [...limitList(item.security_warnings, "warnings"), ...limitList(skipped, "skipped")];
  return item.security_status + (meta.length ? ` (${meta.join(", ")})` : "") + (details.length ? `: ${details.join("; ")}` : "");
}

/** 인덱스 작성에 필요한 값과 경고·누락 경로를 표로 표시한다. */
function formatMarkdown(entries) {
  if (!entries.length) return "No SKILL.md files found.";

  const lines = [
    `Scanned ${entries.length} skill(s):`,
    "",
    "| Skill | Description | Chars | Security | Path |",
    "|---|---|---:|---|---|",
  ];
  for (const item of entries) {
    const desc = (item.fallback ? "[fallback] " : "") + item.description;
    const cells = [item.name, desc, String(item.chars), formatSecurity(item), `\`${item.path}\``];
    lines.push(`| ${cells.map(escapeCell).join(" | ")} |`);
  }
  return lines.join("\n");
}

/** 입력 경로를 확인하고 표 또는 JSON으로 출력한다. */
function main(argv) {
  const rawArgs = argv.slice(2);
  const asJson = rawArgs.includes("--json");
  const unclassified = rawArgs.includes("--unclassified");
  const args = rawArgs.filter((a) => a !== "--json" && a !== "--unclassified");

  if (args.length !== 1) {
    console.error("Usage: node scan_skills.mjs <target-dir> [--unclassified] [--json]");
    return 2;
  }

  const targetDir = path.resolve(args[0]);
  if (!fs.existsSync(targetDir) || !fs.statSync(targetDir).isDirectory()) {
    console.error(`Error: directory not found: ${targetDir}`);
    return 1;
  }

  const entries = discoverSkills(targetDir, unclassified);
  if (asJson) {
    console.log(JSON.stringify(entries));
  } else {
    console.log(formatMarkdown(entries));
  }
  return 0;
}

process.exitCode = main(process.argv);
