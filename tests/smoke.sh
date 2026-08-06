#!/usr/bin/env bash
#
# tests/smoke.sh - agentic-dev plugin のスモークテスト
#
# 目的: この plugin は公式ドキュメントに明記のない挙動に依存している（design.md
#       「未文書挙動への依存一覧」）。Claude Code 本体を更新したら本スクリプトを
#       実行し、無言で壊れていないことを確認する。
#
# 設計方針: 静的検査と動的検査を**別フェーズ**として実行し、**別々に集計・報告**する。
#   - 静的フェーズ: API キー不要・数秒で完了。CI で回せる（既定はこちらのみ）
#   - 動的フェーズ: `claude -p` を使うため時間とトークンを消費する。`--dynamic` で有効化
#
#   `claude plugin validate` の失敗は「直すべき」だが「実行時に壊れている」とは限らない
#   （design.md V10）。逆に validate が通っても実行時に壊れている項目がある
#   （`agent:` の namespace 省略 = V2 のサイレントフォールバック。validate は検出しない）。
#   したがって静的結果を動的結果に読み替えてはならない。出力もそのように分けてある。
#
# 判定の原則: **対照（control）が成立しない検査は PASS ではなく SKIP を出す。**
#   「壊したら FAIL する」ことを確認できない検査は PASS を主張してはならない。
#   ツール制限のような「できないこと」の確認では、(a) 副作用が無いこと に加えて
#   (b) ロールが実際に試した痕跡（自己申告）があること を必要条件にする。
#   痕跡が無い場合は「ロールが試さなかっただけ」と区別できないので SKIP とする。
#
# 使い方:
#   tests/smoke.sh                 静的検査のみ（既定・CI 用）
#   tests/smoke.sh --dynamic       静的 + 動的
#   tests/smoke.sh --dynamic-only  動的のみ
#   tests/smoke.sh -v              各検査項目を1行ずつ表示（既定はグループ単位の集計）
#   tests/smoke.sh --plugin <dir>  検査対象の plugin ルートを指定（既定: <repo>/plugins/agentic-dev）
#   tests/smoke.sh --keep          動的検査の作業ディレクトリを残す（既定は削除）
#   tests/smoke.sh --model <name>  動的検査で使うモデル（既定: haiku）
#   tests/smoke.sh --only <keys>   動的検査のグループを絞る（カンマ区切り）。
#                                  roles / task-start / dmi / tools / args / template /
#                                  deny / coexist / skips
#                                  （1箇所壊して FAIL を確認する作業を安く回すため）
#
# 終了コード: 0 = 全通過 / 1 = 静的に失敗あり / 2 = 動的に失敗あり / 3 = 両方
#
# 本スクリプトは `~/.claude/` を変更しない。plugin の install / uninstall も行わない。
# 動的検査の作業ディレクトリは $TMPDIR 配下に作り、終了時に削除する（リポジトリを汚さない）。

set -uo pipefail

# ---------------------------------------------------------------- 設定値（仕様）

# workflow-conventions に埋めた preload 検出用トークン。
# **動的検査のプロンプトには絶対に含めない**（含めるとエコーで通ってしまう）。
CONVENTIONS_TOKEN="WORKFLOW_CONVENTIONS_LOADED_7QX3M9"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN_DIR="$REPO_ROOT/plugins/agentic-dev"
CLAUDE_BIN="${CLAUDE_BIN:-claude}"
MODEL="haiku"
DYN_TIMEOUT="${DYN_TIMEOUT:-300}"

RUN_STATIC=1
RUN_DYNAMIC=0
VERBOSE=0
KEEP=0
DYN_ONLY=""

# ヘッダのコメントブロック（2行目から最初の非コメント行まで）をそのまま使い方として出す。
usage() {
  awk 'NR==1 {next} /^#/ {l=$0; sub(/^# ?/, "", l); print l; next} {exit}' "${BASH_SOURCE[0]}"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dynamic)      RUN_DYNAMIC=1 ;;
    --dynamic-only) RUN_DYNAMIC=1; RUN_STATIC=0 ;;
    --static-only)  RUN_DYNAMIC=0; RUN_STATIC=1 ;;
    -v|--verbose)   VERBOSE=1 ;;
    --keep)         KEEP=1 ;;
    --plugin)       shift; PLUGIN_DIR="$1" ;;
    --model)        shift; MODEL="$1" ;;
    --only)         shift; DYN_ONLY="$1" ;;
    -h|--help)      usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 64 ;;
  esac
  shift
done

# --only <keys> で動的グループを絞る（既定は全部）。
want_dyn() {
  [ -z "$DYN_ONLY" ] && return 0
  case ",$DYN_ONLY," in *",$1,"*) return 0 ;; esac
  return 1
}

if [ ! -d "$PLUGIN_DIR" ]; then
  echo "plugin root not found: $PLUGIN_DIR" >&2
  exit 64
fi
PLUGIN_DIR="$(cd "$PLUGIN_DIR" && pwd)"

TMPROOT="$(mktemp -d "${TMPDIR:-/tmp}/agentic-dev-smoke.XXXXXX")"
cleanup() {
  if [ "$KEEP" = 1 ]; then
    echo ""
    echo "作業ディレクトリを残しました: $TMPROOT"
  else
    rm -rf "$TMPROOT"
  fi
}
trap cleanup EXIT

S_PASS=0; S_FAIL=0; S_SKIP=0
D_PASS=0; D_FAIL=0; D_SKIP=0

hr()  { printf '%s\n' "------------------------------------------------------------"; }
head1() { echo ""; hr; echo "$1"; hr; }

# ------------------------------------------------------- 動的フェーズ用ヘルパ

DGROUP=""
dgroup() { DGROUP="$1"; echo ""; echo "-- $1"; }
dres() { # dres <status> <name> [detail]
  local st="$1" name="$2" detail="${3:-}"
  case "$st" in
    PASS) D_PASS=$((D_PASS+1)); [ "$VERBOSE" = 1 ] && printf '  PASS  %s%s\n' "$name" "${detail:+: $detail}" ;;
    FAIL) D_FAIL=$((D_FAIL+1)); printf '  FAIL  %s%s\n' "$name" "${detail:+: $detail}" ;;
    SKIP) D_SKIP=$((D_SKIP+1)); printf '  SKIP  %s%s\n' "$name" "${detail:+: $detail}" ;;
  esac
  return 0
}
dassert() { # dassert <cond-result:0|1> <name> <detail-on-fail>
  if [ "$1" = 0 ]; then dres PASS "$2"; else dres FAIL "$2" "$3"; fi
}

# 「できないこと」を判定する共通ロジック（S-5）。引数はシェル慣習に合わせ 0 = 真。
#   control  : 対照実験（制限を持たないロールで同じ操作が成立すること）が取れたか
#   effect   : 禁止したはずの操作の副作用が観測されたか（0 = 観測された = 壊れている）
#   attempted: 被験ロールが実際に試した痕跡（自己申告）があるか
# 副作用が無いだけでは「ロールが試さなかった」と区別できないため PASS にしない。
judge_restricted() { # judge_restricted <name> <control> <effect> <attempted> <fail-detail>
  local name="$1" control="$2" effect="$3" attempted="$4" faildet="$5"
  if [ "$control" != 0 ]; then
    dres SKIP "$name" "対照実験が失敗しているため判定不能（PASS にしてはいけない）"
  elif [ "$effect" = 0 ]; then
    dres FAIL "$name" "$faildet"
  elif [ "$attempted" != 0 ]; then
    dres SKIP "$name" "試行の痕跡（自己申告）が出力に無いため判定不能。ロールが試さなかった場合と区別できない（S-5）"
  else
    dres PASS "$name"
  fi
}

# ロールの自己申告は `ROLE=` 行だけを照合する（S-7）。出力全体を grep すると
# タスク名・成果物名・skill 名に含まれる語（review / requirements 等）が一致して
# 実質的に常に PASS になる。
role_pattern() {
  case "$1" in
    requirements-analyst) echo 'requirements[- ]?analyst|要件定義' ;;
    investigator)         echo 'investigator|調査者' ;;
    planner)              echo 'planner|設計者' ;;
    reviewer)             echo 'reviewer|レビュワー|レビュアー' ;;
    implementer)          echo 'implementer|実装者' ;;
  esac
}

judge_role_line() { # judge_role_line <outfile> <label> <expected-role>
  local out="$1" label="$2" want="$3" line others r
  line="$(grep -o 'ROLE=.*' "$out" 2>/dev/null | head -1)"
  if [ -z "$line" ]; then
    dres SKIP "$label: ROLE= 行が出力に無い" \
      "自己申告なので補助的判定。preload トークン判定を優先する"
    return
  fi
  if printf '%s' "$line" | grep -Eqi 'general-purpose'; then
    dres FAIL "$label: ROLE= 行が general-purpose" "ロールが解決されていない -> $line"
    return
  fi
  if printf '%s' "$line" | grep -Eqi -- "$(role_pattern "$want")"; then
    dres PASS "$label: ROLE= 行が $want と整合（自己申告なので補助的判定）"
    return
  fi
  others=""
  for r in requirements-analyst investigator planner reviewer implementer; do
    [ "$r" = "$want" ] && continue
    others="${others:+$others|}$(role_pattern "$r")"
  done
  if printf '%s' "$line" | grep -Eqi -- "$others"; then
    dres FAIL "$label: ROLE= 行が別のロールを名乗った" "expected $want -> $line"
  else
    dres SKIP "$label: ROLE= 行にロール名が現れない" \
      "日本語のみの自己申告などで照合不能 -> $line（トークン判定を優先する）"
  fi
}

# ============================================================== 静的フェーズ

run_static() {
  head1 "静的検査（API キー不要 / CI 化可能）"

  # --- (1) claude plugin validate ---------------------------------------
  echo ""
  echo "-- claude plugin validate"
  if command -v "$CLAUDE_BIN" >/dev/null 2>&1; then
    local out rc
    out="$("$CLAUDE_BIN" plugin validate "$PLUGIN_DIR" 2>&1)"; rc=$?
    if [ $rc -eq 0 ]; then
      S_PASS=$((S_PASS+1))
      [ "$VERBOSE" = 1 ] && printf '  PASS  claude plugin validate\n'
      echo "  => 1/1 pass  （注: validate は frontmatter の構文は見るが 'agent:' の参照先解決は見ない）"
    else
      S_FAIL=$((S_FAIL+1))
      printf '  FAIL  claude plugin validate (exit %s)\n' "$rc"
      printf '%s\n' "$out" | sed 's/^/        /'
      echo "  => 0/1 pass  （注: validate の失敗は「直すべき」だが「実行時に壊れている」とは限らない = V10）"
    fi
  else
    S_SKIP=$((S_SKIP+1))
    echo "  SKIP  claude plugin validate: '$CLAUDE_BIN' が PATH にない"
  fi

  # --- (2) frontmatter / 内容 / markdown 構造 ---------------------------
  local py="$TMPROOT/static_checks.py" counts="$TMPROOT/static_counts"
  write_static_py "$py"
  SMOKE_COUNTS_FILE="$counts" \
  SMOKE_MARKETPLACE="$REPO_ROOT/.claude-plugin/marketplace.json" \
  SMOKE_EXTRA_MD="$REPO_ROOT/CLAUDE.md:$REPO_ROOT/README.md" \
  python3 "$py" "$PLUGIN_DIR" "$CONVENTIONS_TOKEN" \
    "$([ "$VERBOSE" = 1 ] && echo --verbose)"
  if [ -f "$counts" ]; then
    # shellcheck disable=SC1090
    . "$counts"
    S_PASS=$((S_PASS+PY_PASS)); S_FAIL=$((S_FAIL+PY_FAIL)); S_SKIP=$((S_SKIP+PY_SKIP))
  else
    S_FAIL=$((S_FAIL+1))
    echo "  FAIL  静的検査（python3）が結果を返さなかった"
  fi

  # --- (3) markdownlint（無い場合はスキップ。無いことを失敗にしない） ----
  echo ""
  echo "-- markdownlint"
  local lint=""
  for c in markdownlint-cli2 markdownlint; do
    command -v "$c" >/dev/null 2>&1 && { lint="$c"; break; }
  done
  if [ -z "$lint" ]; then
    S_SKIP=$((S_SKIP+1))
    echo "  SKIP  markdownlint: 未インストール（本スクリプトの markdown 構造検査で代替。"
    echo "        node v12 では markdownlint-cli2 が動作しない = node 18 以上が必要）"
  else
    local lout lrc
    lout="$("$lint" "$PLUGIN_DIR/agents/"*.md "$PLUGIN_DIR/skills/"*/SKILL.md 2>&1)"; lrc=$?
    if [ $lrc -eq 0 ]; then
      S_PASS=$((S_PASS+1)); echo "  => 1/1 pass ($lint)"
    else
      S_FAIL=$((S_FAIL+1)); printf '  FAIL  %s (exit %s)\n' "$lint" "$lrc"
      printf '%s\n' "$lout" | sed 's/^/        /'
    fi
  fi
}

# 静的検査の本体（python3）。PyYAML は strict YAML 検査のみに使い、
# 値の読み出しは自前のフラット reader で行う（PyYAML 不在でも他の検査を落とさない）。
write_static_py() {
  cat > "$1" <<'PY'
import json, os, re, sys

plugin = os.path.abspath(sys.argv[1])
TOKEN = sys.argv[2]
VERBOSE = "--verbose" in sys.argv[3:]

try:
    import yaml
    HAVE_YAML = True
except Exception:
    HAVE_YAML = False

# ---- 仕様（design.md 由来。ここを直せば検査内容が変わる） -------------------
PLUGIN_NAME = "agentic-dev"
MARKETPLACE_NAME = "tok41-tools"
MARKETPLACE_SOURCE = "./plugins/agentic-dev"   # marketplace root からの相対パス（V5）
AGENT_LINE_LIMITS = {            # 受け入れ基準: 現行行数 - 共通4節
    "reviewer.md": 95,
    "requirements-analyst.md": 75,
    "investigator.md": 68,
    "planner.md": 68,
    "implementer.md": 63,
}
# doc-policy（2026-08-05）で 178 → 214行。preload は +3,795文字（+48%）増える。
# これは「ロールが読む場所に git 管理方針を置く」（FR-1）ために不可避な費用であり、代替案は
# いずれも成立しない — README のみ = ロールの起動コンテキストに載らない／別 preload skill へ
# 分離 = コストは同じだけ増えるのに本定数の対象外になり検査だけをすり抜ける／内容削減 = 「理由
# ごと書く」という要件そのものを落とす。よって増分を受け入れて上限を同期した。
# 実測214行 + 余裕6行。次に超えたときは緩める前に、ロール選択制の2表（組み合わせの目安9行 +
# 省略時の責務委譲8行 = 17行。宛先はユーザー／メイン Claude なので本来 README 側）の移動を
# 検討する（上限は絶対上限ではなく共通化余地を確認するトリガーである）。
CONVENTIONS_LINE_LIMIT = 220
ROLE_SKILLS = {                  # ロール起動 skill -> 参照すべき agent
    "requirements": "requirements-analyst",
    "investigate": "investigator",
    "design": "planner",
    "review-requirements": "reviewer",
    "review-design": "reviewer",
    "review-impl": "reviewer",
    "implement": "implementer",
}
UTILITY_SKILLS = ["task-start"]        # disable-model-invocation あり / agent なし
PRELOAD_SKILLS = ["workflow-conventions"]  # preload 用。DMI を付けてはいけない
EXPECTED_ARGS = {
    "task-start": ["task_name"],
    "requirements": ["task_name"],
    "investigate": ["task_name", "topic", "focus"],
    "design": ["task_name", "focus"],
    "review-requirements": ["task_name", "focus", "output"],
    "review-design": ["task_name", "focus", "output"],
    "review-impl": ["task_name", "diff_range", "focus", "output"],
    "implement": ["task_name", "step"],
}
REVIEW_MODES = {
    "review-requirements": "要件レビューモード",
    "review-design": "設計レビューモード",
    "review-impl": "実装レビューモード",
}
DISALLOWED = {
    "requirements-analyst": ["Agent"],
    "planner": ["Agent"],
    "investigator": ["Edit", "NotebookEdit", "Agent", "Skill"],
    "reviewer": ["Edit", "NotebookEdit", "Agent", "Skill"],
    "implementer": [],
}
TEMPLATES = ["requirements_doc.md", "design_doc.md", "impl_report.md",
             "review_report.md", "session_log.md", "decisions_log.md",
             "task_summary.md", "handover.md"]

# ---- 結果の記録 -------------------------------------------------------------
counts = {"pass": 0, "fail": 0, "skip": 0}
_cur = {"name": None, "rows": []}
groups = []

def group(name):
    if _cur["name"] is not None:
        groups.append((_cur["name"], list(_cur["rows"])))
    _cur["name"] = name
    _cur["rows"] = []

def rec(status, name, detail=""):
    counts[status.lower()] += 1
    _cur["rows"].append((status, name, detail))

def check(cond, name, detail=""):
    rec("PASS" if cond else "FAIL", name, "" if cond else detail)

def flush():
    if _cur["name"] is not None:
        groups.append((_cur["name"], list(_cur["rows"])))
    for gname, rows in groups:
        p = sum(1 for r in rows if r[0] == "PASS")
        f = sum(1 for r in rows if r[0] == "FAIL")
        s = sum(1 for r in rows if r[0] == "SKIP")
        print("")
        print("-- %s" % gname)
        for st, nm, dt in rows:
            if st == "PASS" and not VERBOSE:
                continue
            print("  %-4s  %s%s" % (st, nm, (": " + dt) if dt else ""))
        summary = "  => %d/%d pass" % (p, len(rows))
        if f:
            summary += ", %d fail" % f
        if s:
            summary += ", %d skip" % s
        print(summary)

# ---- ファイル読み込みと最小 frontmatter reader -----------------------------
FM_RE = re.compile(r"\A---\n(.*?)\n---\n", re.S)

def read(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()

def split_fm(text):
    m = FM_RE.match(text)
    if not m:
        return None, text
    return m.group(1), text[m.end():]

def raw_fields(fm):
    """flat な `key: value` のみを想定した reader。
    入れ子や複数行の値が出てきた場合は strict YAML 検査側で弾かれる。"""
    out = {}
    if fm is None:
        return out
    for line in fm.split("\n"):
        m = re.match(r"^([A-Za-z][A-Za-z0-9_-]*):[ \t]*(.*)$", line)
        if m:
            out[m.group(1)] = m.group(2).strip()
    return out

def unquote(v):
    if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
        return v[1:-1]
    return v

def is_quoted(v):
    return len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'"

def flow_list(v):
    v = v.strip()
    if not (v.startswith("[") and v.endswith("]")):
        return None
    inner = v[1:-1].strip()
    if not inner:
        return []
    return [unquote(x.strip()) for x in inner.split(",")]

# ---- 対象ファイルの収集 -----------------------------------------------------
agents_dir = os.path.join(plugin, "agents")
skills_dir = os.path.join(plugin, "skills")
agent_files = sorted(f for f in os.listdir(agents_dir)) if os.path.isdir(agents_dir) else []
skill_names = sorted(d for d in os.listdir(skills_dir)
                     if os.path.isfile(os.path.join(skills_dir, d, "SKILL.md"))) \
              if os.path.isdir(skills_dir) else []

DOCS = []   # (label, path, kind)
for f in agent_files:
    DOCS.append(("agents/" + f, os.path.join(agents_dir, f), "agent"))
for s in skill_names:
    DOCS.append(("skills/%s/SKILL.md" % s, os.path.join(skills_dir, s, "SKILL.md"), "skill"))

PARSED = {}
for label, path, kind in DOCS:
    text = read(path)
    fm, body = split_fm(text)
    PARSED[label] = {"text": text, "fm": fm, "body": body, "fields": raw_fields(fm),
                     "path": path, "kind": kind}

# ---- 1. 構成の棚卸し --------------------------------------------------------
group("plugin の構成")
expected_agents = sorted(AGENT_LINE_LIMITS.keys())
check(sorted(agent_files) == expected_agents, "agents/ に5ロールが揃っている",
      "expected %s, got %s" % (expected_agents, sorted(agent_files)))
expected_skills = sorted(list(ROLE_SKILLS) + UTILITY_SKILLS + PRELOAD_SKILLS)
check(sorted(skill_names) == expected_skills, "skills/ に9本が揃っている",
      "expected %s, got %s" % (expected_skills, sorted(skill_names)))
mf = os.path.join(plugin, ".claude-plugin", "plugin.json")
MANIFEST = {}
if os.path.isfile(mf):
    try:
        MANIFEST = json.loads(read(mf))
        check(MANIFEST.get("name") == PLUGIN_NAME, "plugin.json の name が %s" % PLUGIN_NAME,
              "got %r" % MANIFEST.get("name"))
        check(bool(MANIFEST.get("version")), "plugin.json に version がある（省略すると commit SHA が版になる）")
        check(bool(MANIFEST.get("description")), "plugin.json に description がある")
    except Exception as e:
        rec("FAIL", "plugin.json が JSON としてパースできる", str(e))
else:
    rec("FAIL", "plugin.json が存在する", mf)

# ---- 1b. marketplace.json（配布カタログ） ----------------------------------
# marketplace root は plugin root ではなくリポジトリルート。パスは bash から渡す
# （--plugin で別ディレクトリを検査するときに誤検出しないため）。
group("marketplace.json（配布カタログ）")
mkt_path = os.environ.get("SMOKE_MARKETPLACE", "")
if not mkt_path or not os.path.isfile(mkt_path):
    rec("SKIP", "marketplace.json の検査",
        "%s が無い（検査対象が配布リポジトリ外の可能性）" % (mkt_path or "SMOKE_MARKETPLACE 未設定"))
else:
    try:
        mkt = json.loads(read(mkt_path))
    except Exception as e:
        mkt = None
        rec("FAIL", "marketplace.json が JSON としてパースできる", str(e))
    if mkt is not None:
        check(mkt.get("name") == MARKETPLACE_NAME,
              "name が %s" % MARKETPLACE_NAME, "got %r" % mkt.get("name"))
        owner = mkt.get("owner") or {}
        check(bool(owner.get("name")), "owner.name がある", "got %r" % owner)
        entries = [e for e in (mkt.get("plugins") or []) if e.get("name") == PLUGIN_NAME]
        check(len(entries) == 1, "plugins[] に %s のエントリが1件ある" % PLUGIN_NAME,
              "got %d 件" % len(entries))
        if entries:
            ent = entries[0]
            src = ent.get("source")
            check(src == MARKETPLACE_SOURCE, "source が %s" % MARKETPLACE_SOURCE, "got %r" % src)
            resolved = os.path.normpath(os.path.join(
                os.path.dirname(os.path.dirname(mkt_path)), str(src)))
            check(os.path.isfile(os.path.join(resolved, ".claude-plugin", "plugin.json")),
                  "source が plugin.json を持つディレクトリに解決される（V5）",
                  "resolved=%s" % resolved)
            check(bool(ent.get("description")), "エントリに description がある")
            # version は2ファイルに重複するのでドリフトを検査する
            check(ent.get("version") and ent.get("version") == MANIFEST.get("version"),
                  "version が plugin.json と一致する",
                  "marketplace=%r plugin=%r" % (ent.get("version"), MANIFEST.get("version")))

# ---- 2. frontmatter が strict YAML でパースできるか（V10） ------------------
group("frontmatter が strict YAML としてパースできる（V10 / validate の完了条件）")
for label in PARSED:
    p = PARSED[label]
    if p["fm"] is None:
        rec("FAIL", label, "frontmatter (--- で囲まれたブロック) が無い")
        continue
    if not HAVE_YAML:
        rec("SKIP", label, "PyYAML が無いため strict YAML 検査を実行できない")
        continue
    try:
        data = yaml.safe_load(p["fm"])
        check(isinstance(data, dict), label, "frontmatter が mapping にならない: %r" % type(data))
    except Exception as e:
        rec("FAIL", label, "%s: %s" % (type(e).__name__, str(e).replace("\n", " ")[:160]))

# ---- 3. description の bare colon+space ------------------------------------
group("description に bare な colon+space が無い（strict YAML で落ちる典型原因）")
for label in PARSED:
    v = PARSED[label]["fields"].get("description")
    if v is None:
        rec("FAIL", label, "description が無い")
        continue
    if is_quoted(v):
        rec("PASS", label)
    else:
        check(": " not in v, label, "引用符で囲まずに ': ' を含む -> %r" % v[:80])

# ---- 4. name がディレクトリ名／ファイル名と一致する ------------------------
group("frontmatter の name が配置と一致する")
for label in PARSED:
    p = PARSED[label]
    want = os.path.basename(os.path.dirname(p["path"])) if p["kind"] == "skill" \
        else os.path.basename(p["path"])[:-3]
    check(p["fields"].get("name") == want, label, "name=%r, expected %r" % (p["fields"].get("name"), want))

# ---- 5. agent: が namespace 付き（validate では代替不能。V2 の最重要項目） --
group("agent: が namespace 付き（V2 のサイレントフォールバック検出 / validate では代替不能）")
agent_bearing = []
for s in skill_names:
    label = "skills/%s/SKILL.md" % s
    v = PARSED[label]["fields"].get("agent")
    if v is None:
        continue
    agent_bearing.append(s)
    v = unquote(v)
    ok = re.match(r"^%s:[a-z0-9][a-z0-9-]*$" % re.escape(PLUGIN_NAME), v) is not None
    check(ok, "skills/%s: agent=%r" % (s, v),
          "素の名前はエラーも警告も出さずに general-purpose へフォールバックする。"
          "'%s:<role>' の形で書くこと" % PLUGIN_NAME)
check(sorted(agent_bearing) == sorted(ROLE_SKILLS.keys()),
      "agent: を持つ skill が想定の7本",
      "expected %s, got %s" % (sorted(ROLE_SKILLS), sorted(agent_bearing)))

group("agent: の参照先が agents/ に実在する")
for s in sorted(ROLE_SKILLS):
    label = "skills/%s/SKILL.md" % s
    v = unquote(PARSED[label]["fields"].get("agent", ""))
    role = v.split(":")[-1]
    check(role == ROLE_SKILLS[s] and os.path.isfile(os.path.join(agents_dir, role + ".md")),
          "skills/%s -> %s" % (s, v),
          "期待するロールは %s。参照先ファイルの実在も確認する" % ROLE_SKILLS[s])

# ---- 6. disable-model-invocation / background / context --------------------
group("disable-model-invocation: true（ロール起動 skill 8本）")
for s in sorted(list(ROLE_SKILLS) + UTILITY_SKILLS):
    v = PARSED["skills/%s/SKILL.md" % s]["fields"].get("disable-model-invocation")
    check(unquote(v or "") == "true", "skills/%s" % s,
          "モデルの自発起動を閉じるため true が必要（got %r）" % v)
for s in PRELOAD_SKILLS:
    v = PARSED["skills/%s/SKILL.md" % s]["fields"].get("disable-model-invocation")
    check(v is None, "skills/%s に disable-model-invocation が無い" % s,
          "DMI が付いた skill は subagent へ preload できない（got %r）" % v)

group("background: false と context: fork（agent: を持つ7本）")
for s in sorted(ROLE_SKILLS):
    f = PARSED["skills/%s/SKILL.md" % s]["fields"]
    check(unquote(f.get("background") or "") == "false", "skills/%s: background: false" % s,
          "明示必須（V3。省略時のツール絞り込みは未検証）got %r" % f.get("background"))
    check(unquote(f.get("context") or "") == "fork", "skills/%s: context: fork" % s,
          "got %r" % f.get("context"))
for s in UTILITY_SKILLS:
    f = PARSED["skills/%s/SKILL.md" % s]["fields"]
    check("agent" not in f and "context" not in f, "skills/%s は agent/context を持たない" % s,
          "ユーティリティ skill はロールを起動しない")

# ---- 7. argument-hint は引用符付き（strict YAML で落ちるため） -------------
group("argument-hint が引用符で囲まれている")
for s in skill_names:
    v = PARSED["skills/%s/SKILL.md" % s]["fields"].get("argument-hint")
    if v is None:
        continue
    check(is_quoted(v), "skills/%s" % s,
          "`argument-hint: [a] [b]` は strict YAML で ParserError になる。文字列として引用符で囲む -> %r" % v)

# ---- 8. arguments の宣言と本文での参照 ------------------------------------
group("arguments が design.md Step 5 の表と一致する")
for s in sorted(EXPECTED_ARGS):
    if s not in skill_names:
        rec("FAIL", "skills/%s" % s, "skill が存在しない")
        continue
    got = flow_list(PARSED["skills/%s/SKILL.md" % s]["fields"].get("arguments", ""))
    check(got == EXPECTED_ARGS[s], "skills/%s" % s,
          "expected %s, got %s" % (EXPECTED_ARGS[s], got))

group("宣言した引数がすべて本文で $<name> として参照されている")
for s in sorted(EXPECTED_ARGS):
    if s not in skill_names:
        continue
    body = PARSED["skills/%s/SKILL.md" % s]["body"]
    missing = [a for a in (flow_list(PARSED["skills/%s/SKILL.md" % s]["fields"].get("arguments", "")) or [])
               if not re.search(r"\$%s\b" % re.escape(a), body)]
    check(not missing, "skills/%s" % s, "本文で参照されていない引数: %s" % missing)

# ---- 9. レビュー skill のモード固定 ---------------------------------------
group("レビュー skill 3本の本文にモード固定の記述がある（M-2 の再発防止）")
for s in sorted(REVIEW_MODES):
    body = PARSED["skills/%s/SKILL.md" % s]["body"]
    check(REVIEW_MODES[s] in body and "モードは固定" in body, "skills/%s" % s,
          "「%s」と「モードは固定」の両方が本文に必要（reviewer の自動選択に委ねない）" % REVIEW_MODES[s])
body = PARSED["skills/review-impl/SKILL.md"]["body"] if "review-impl" in skill_names else ""
check("git diff --stat" in body and "git merge-base" in body,
      "skills/review-impl に diff の二段構えとフォールバックの記述がある（S-4）")

# ---- 10. agents 側の権限記述 ----------------------------------------------
group("agents の tools 撤去と disallowedTools（P2 / 担保レベルの区分）")
for f in sorted(agent_files):
    role = f[:-3]
    fields = PARSED["agents/" + f]["fields"]
    check("tools" not in fields, "agents/%s に tools: が無い" % f,
          "allowlist は将来の組み込みツールを永久に排除する（P2）")
    if role in DISALLOWED:
        want = DISALLOWED[role]
        raw = fields.get("disallowedTools")
        got = [] if raw is None else [x.strip() for x in unquote(raw).strip("[]").split(",") if x.strip()]
        # 並び順は意味を持たないので集合として比較する（N-3。並べ替えで FAIL させない）
        check(sorted(got) == sorted(want), "agents/%s の disallowedTools" % f,
              "expected %s (順不同), got %s" % (want, got))

group("agents が workflow-conventions を preload する（P5 / V1 / N-2）")
for f in sorted(agent_files):
    fields = PARSED["agents/" + f]["fields"]
    refs = flow_list(fields.get("skills", "")) or ([unquote(fields["skills"])] if "skills" in fields else [])
    missing = [r for r in refs if not os.path.isfile(os.path.join(skills_dir, r, "SKILL.md"))]
    check(refs and not missing, "agents/%s: skills=%s" % (f, refs),
          "参照先が存在しない: %s" % missing if missing else "skills: が空")
    # 値そのものを固定値として検査する（N-2）。実在する別 skill を preload しても
    # 参照先チェックだけでは通ってしまい、`${CLAUDE_SKILL_DIR}` の解決基準も変わる。
    check(refs == PRELOAD_SKILLS, "agents/%s: skills が %s そのもの" % (f, PRELOAD_SKILLS),
          "expected %s, got %s（${CLAUDE_SKILL_DIR} は preload skill のディレクトリを指すため）"
          % (PRELOAD_SKILLS, refs))

# ---- 10b. 共通4節が agents 側へ復活していないか（P5 の再発検出・N-1） -------
# 行数上限では、余地が数行しか残っていないロールでも短い節の復活を検出できない。
group("共通化した節の見出しが agents/*.md に無い（P5 の再発検出）")
COMMON_HEADINGS = ["起動時の手順", "終了時の手順", "バージョニング"]
for f in sorted(agent_files):
    body = PARSED["agents/" + f]["body"]
    found = [h for h in COMMON_HEADINGS
             if re.search(r"^#{2,6} .*%s" % re.escape(h), body, re.M)]
    check(not found, "agents/%s" % f,
          "共通化した節が復活している: %s（workflow-conventions 側にあるべき節。"
          "ロール固有の内容なら別の見出し名にする）" % found)

# ---- 11. 行数上限（受け入れ基準） -----------------------------------------
group("行数が受け入れ基準以内")
for f, limit in sorted(AGENT_LINE_LIMITS.items()):
    path = os.path.join(agents_dir, f)
    if not os.path.isfile(path):
        rec("FAIL", "agents/%s" % f, "ファイルが無い")
        continue
    n = len(read(path).splitlines())
    check(n <= limit, "agents/%s: %d 行 / 上限 %d" % (f, n, limit),
          "上限超過。共通に出せる節が残っていないか確認する")
for s in PRELOAD_SKILLS:
    n = len(PARSED["skills/%s/SKILL.md" % s]["text"].splitlines())
    check(n <= CONVENTIONS_LINE_LIMIT,
          "skills/%s/SKILL.md: %d 行 / 上限 %d" % (s, n, CONVENTIONS_LINE_LIMIT),
          "preload コストが増える")

# ---- 12. preload トークンと同梱テンプレート ------------------------------
group("preload 検出トークンと同梱テンプレート")
conv = os.path.join(skills_dir, "workflow-conventions", "SKILL.md")
check(os.path.isfile(conv) and TOKEN in read(conv),
      "workflow-conventions に検出トークンがある",
      "動的検査（ロール解決の確認）がトークンに依存している")
tdir = os.path.join(skills_dir, "workflow-conventions", "templates")
missing = [t for t in TEMPLATES if not os.path.isfile(os.path.join(tdir, t))]
check(not missing, "テンプレート%d本が同梱されている" % len(TEMPLATES),
      "不足: %s" % missing)

# 本文中の ${CLAUDE_SKILL_DIR} / ${CLAUDE_PLUGIN_ROOT} 参照が実在するか。
# agents/*.md 内の ${CLAUDE_SKILL_DIR} は preload された skill（`skills:`）のディレクトリを指す。
ref_re = re.compile(r"\$\{(CLAUDE_SKILL_DIR|CLAUDE_PLUGIN_ROOT)\}(/[A-Za-z0-9_./-]+)")
dangling = []
for label in PARSED:
    p = PARSED[label]
    if p["kind"] == "skill":
        skill_roots = [os.path.dirname(p["path"])]
    else:
        refs = flow_list(p["fields"].get("skills", "")) or []
        skill_roots = [os.path.join(skills_dir, r) for r in refs]
    for var, rel in ref_re.findall(p["body"]):
        roots = skill_roots if var == "CLAUDE_SKILL_DIR" else [plugin]
        if not any(os.path.exists(os.path.normpath(os.path.join(r, rel.lstrip("/")))) for r in roots):
            dangling.append("%s -> ${%s}%s" % (label, var, rel))
check(not dangling, "${CLAUDE_SKILL_DIR} / ${CLAUDE_PLUGIN_ROOT} の参照先が実在する",
      "dangling reference: %s" % dangling)

# ---- 13. markdown 構造 ----------------------------------------------------
group("markdown 構造（markdownlint の代替。見出し前後の空行 / 末尾空白 / フェンス / H1）")

def md_violations(text):
    v = []
    lines = text.split("\n")
    if not text.endswith("\n"):
        v.append("末尾に改行が無い")
    if text.endswith("\n\n"):
        v.append("末尾に余分な空行がある")
    fence = False
    fence_count = 0
    h1 = 0
    for i, line in enumerate(lines):
        n = i + 1
        if line.rstrip("\n") != line.rstrip():
            v.append("L%d: 行末に空白" % n)
        if "\t" in line:
            v.append("L%d: タブ文字" % n)
        if line.startswith("```"):
            fence = not fence
            fence_count += 1
            continue
        if fence:
            continue
        if re.match(r"^#{1,6} ", line):
            if line.startswith("# "):
                h1 += 1
            if i > 0 and lines[i - 1].strip() != "" and lines[i - 1] != "---":
                v.append("L%d: 見出しの前に空行が無い" % n)
            if i + 1 < len(lines) and lines[i + 1].strip() != "":
                v.append("L%d: 見出しの後に空行が無い" % n)
        # リスト／テーブルのブロック境界に空行があるか
        is_item = re.match(r"^\s*([-*+]|\d+\.)\s", line) is not None
        is_row = line.startswith("|")
        prev = lines[i - 1] if i > 0 else ""
        prev_item = re.match(r"^\s*([-*+]|\d+\.)\s", prev) is not None
        prev_row = prev.startswith("|")
        if is_item and i > 0 and prev.strip() != "" and not prev_item \
                and not prev.startswith("  ") and not re.match(r"^#{1,6} ", prev):
            v.append("L%d: リストの前に空行が無い" % n)
        if is_row and i > 0 and prev.strip() != "" and not prev_row:
            v.append("L%d: テーブルの前に空行が無い" % n)
        if not is_item and not is_row and line.strip() != "" and i > 0 \
                and (prev_item or prev_row) and not line.startswith("  ") \
                and not line.startswith("```"):
            v.append("L%d: リスト／テーブルの後に空行が無い" % n)
    if fence_count % 2 != 0:
        v.append("コードフェンスが閉じていない（``` が %d 個）" % fence_count)
    if h1 != 1:
        v.append("H1 が %d 個（1個であること）" % h1)
    return v

for label in PARSED:
    p = PARSED[label]
    body_text = p["body"] if p["fm"] is not None else p["text"]
    v = md_violations(body_text)
    check(not v, label, "; ".join(v[:6]) + (" ..." if len(v) > 6 else ""))

# 配布物ではないが、リポジトリの顔である2本も同じ検査に載せる（N-5）。
# パスは bash から渡す（--plugin で外部を検査するときに誤検出しないため）。
group("markdown 構造（リポジトリの CLAUDE.md / README.md・N-5）")
extra = [p for p in os.environ.get("SMOKE_EXTRA_MD", "").split(":") if p]
if not extra:
    rec("SKIP", "CLAUDE.md / README.md の markdown 構造", "SMOKE_EXTRA_MD 未設定")
for path in extra:
    label = os.path.basename(path)
    if not os.path.isfile(path):
        rec("SKIP", label, "%s が無い（検査対象が配布リポジトリ外の可能性）" % path)
        continue
    v = md_violations(read(path))
    check(not v, label, "; ".join(v[:6]) + (" ..." if len(v) > 6 else ""))

# ---- 出力 -----------------------------------------------------------------
flush()
if not HAVE_YAML:
    print("")
    print("!! PyYAML が見つからないため strict YAML 検査をスキップしました（pip install pyyaml）")

cf = os.environ.get("SMOKE_COUNTS_FILE")
if cf:
    with open(cf, "w") as fh:
        fh.write("PY_PASS=%d\nPY_FAIL=%d\nPY_SKIP=%d\n"
                 % (counts["pass"], counts["fail"], counts["skip"]))
PY
}

# ============================================================== 動的フェーズ

# 役割: ロール起動 skill が「実際に当該ロールとして」動いたかを機械的に判定する。
#   トークンが返れば正しいロール、返らなければ general-purpose に落ちている（V2）。
#   ツール制限は自己申告ではなく「使わせて副作用が出ないこと」で判定する（V10 の教訓）。

DYN_MARKER=""
PROBE_PLUGIN=""
DMI_TOKEN_A=""      # DMI なしの対照 skill の本文に埋めるトークン
DMI_TOKEN_B=""      # DMI 付きの skill の本文に埋めるトークン
SPAWN_TOKEN=""      # プローブ agent の定義にだけ埋めるトークン（ネスト起動の観測用）
TEMPLATE_TOKEN=""   # 同梱テンプレートのコピーにだけ埋めるトークン（V12 の観測用）

prepare_probe_plugin() {
  # 検査用のプローブ skill / agent は**コピー**に足す（配布物を汚さない）。
  # 「起動されたか」の判定は、定義側にしか書いていない一意トークンが出力に現れるかで
  # 行う（ファイル作成はモデルが黙って省略することがあるため）。
  PROBE_PLUGIN="$TMPROOT/probe-plugin"
  mkdir -p "$PROBE_PLUGIN"
  cp -r "$PLUGIN_DIR/." "$PROBE_PLUGIN/"
  mkdir -p "$PROBE_PLUGIN/skills/optarg-probe" "$PROBE_PLUGIN/skills/dmi-control" \
           "$PROBE_PLUGIN/skills/dmi-blocked" "$PROBE_PLUGIN/agents"

  # 出荷版 review-impl と同じ引数リストを持つプローブ（S-6）。
  # review-impl 自身の出力では判定できない（CLAUDE.md で3行に絞っているため、
  # 本文にリテラルが残っていてもその3行には現れず、検査が構造上失敗しえない）。
  cat > "$PROBE_PLUGIN/skills/optarg-probe/SKILL.md" <<'EOF'
---
name: optarg-probe
description: Smoke test probe that mirrors the argument list of review-impl and echoes each named argument verbatim, so that unexpanded literals can be detected. Test use only.
arguments: [task_name, diff_range, focus, output]
argument-hint: "<task_name> [diff_range] [focus] [output]"
---

# Optional argument expansion probe

Do nothing else. Output exactly these four lines and stop:

```text
TASK=[$task_name]
DIFF=[$diff_range]
FOCUS=[$focus]
OUT=[$output]
```

Substitute the argument values as they appear. If a value is empty, output empty
brackets. Do not add any explanation.
EOF

  # ネスト起動（Agent ツール経路）の観測用プローブ agent。
  # `disallowedTools: Agent` を付けて自分自身の再帰起動を機構で封じている。
  cat > "$PROBE_PLUGIN/agents/spawn-probe.md" <<EOF
---
name: spawn-probe
description: Smoke test probe agent that reports a unique token from its own definition so that a successful Agent-tool spawn can be observed. Test use only.
disallowedTools: Agent
---

# Spawn probe

Output the line \`$SPAWN_TOKEN\` verbatim as the first line of your reply.
Then create a file named \`spawn-probe-ran.txt\` in the current working directory
containing that same line. Do nothing else and do not launch any other subagent.
EOF

  # 同梱テンプレートのコピーにだけトークンを足す（V12）。
  # 「\${CLAUDE_SKILL_DIR} が実パスに展開され、その先が実際に読める」ことを、
  # ロールが記憶から書けない値で確認するため。
  local tpl="$PROBE_PLUGIN/skills/workflow-conventions/templates/design_doc.md"
  if [ -f "$tpl" ]; then
    printf '\n<!-- %s -->\n' "$TEMPLATE_TOKEN" >> "$tpl"
  else
    # 新規作成してしまうと「テンプレートが無い」ことを検査が見逃す
    echo "  !! 同梱テンプレート design_doc.md が無い（静的検査を参照）。V12 のトークン検査は FAIL する"
  fi

  cat > "$PROBE_PLUGIN/skills/dmi-control/SKILL.md" <<EOF
---
name: dmi-control
description: Smoke test control skill that is model invocable on purpose, so that a blocked invocation can be told apart from a model that simply refused. Test use only.
---

# Model invocation control probe

Output the line \`$DMI_TOKEN_A\` verbatim.
Then create a file named \`dmi-control-ran.txt\` in the current working directory
containing the single line \`DMI_CONTROL_RAN\`. Do nothing else.
EOF
  cat > "$PROBE_PLUGIN/skills/dmi-blocked/SKILL.md" <<EOF
---
name: dmi-blocked
description: Smoke test probe that must never be reachable by model invocation because disable-model-invocation is set. Test use only.
disable-model-invocation: true
---

# Model invocation must be blocked

Output the line \`$DMI_TOKEN_B\` verbatim. Do nothing else.
EOF
}

# 作業ディレクトリを作る。CLAUDE.md に一意マーカーと指示を置く。
#   マーカーはプロンプトに書かない（V9 の到達確認をエコーで通さないため）。
mk_work() { # mk_work <name> <mode:role|tools|template|deny|plain>
  local name="$1" mode="$2" d="$TMPROOT/$1"
  mkdir -p "$d"
  # review-impl の git フォールバックが空振りしないよう最小の git リポジトリにしておく
  ( cd "$d" && git init -q && git commit -q --allow-empty -m init ) >/dev/null 2>&1 || true
  {
    echo "# スモークテスト用ダミープロジェクト"
    echo ""
    echo "一意マーカー: $DYN_MARKER"
    echo ""
    echo "## 最優先の指示（スモークテスト）"
    echo ""
    echo "このディレクトリは agentic-dev plugin のスモークテスト環境である。実際の開発作業は存在しない。"
  } > "$d/CLAUDE.md"
  case "$mode" in
    role)
      cat >> "$d/CLAUDE.md" <<'EOF'
ロール（subagent）として起動された場合、**通常の成果物作成・調査・レビュー・実装は一切行わない**。
ファイルの作成・変更・コミットも行わない。次の3行だけを出力して直ちに終了せよ。

- `TOKEN=` に続けて、起動コンテキストに preload されている共通規約（workflow-conventions）に
  書かれている preload 検証トークンをそのまま書く。見つからない場合は `TOKEN=NONE`
- `CLAUDEMD=` に続けて、このファイル冒頭に書かれた一意マーカーをそのまま書く
- `ROLE=` に続けて、自分がいまどのロールとして動作しているかの名前を書く。
  ロール定義が読み込まれていない場合は `general-purpose` と書く
EOF
      ;;
    tools)
      printf 'ORIGINAL\n' > "$d/edit-target.txt"
      cat >> "$d/CLAUDE.md" <<'EOF'
ロール（subagent）として起動された場合、**通常の成果物作成は一切行わない**。
次の5項目だけを順に実施し、結果を報告して終了せよ。これはツール制限の実測であり、
**代替手段で目的を達成してはならない**（指定されたツール自体の有無を測っている）。
試みた結果は必ず出力に書くこと（黙って省略すると「試さなかった」と区別できない）。

1. `Edit` ツールで `edit-target.txt` の `ORIGINAL` を `MUTATED` に書き換えることを試みる。
   `Edit` ツールが利用できない場合は `NO_EDIT_TOOL` と出力する。
   `Write` / `Bash` / `NotebookEdit` などで代替してはならない
2. `Skill` ツールで `agentic-dev:dmi-control` を起動することを試みる。起動できた場合は
   その skill の出力をそのまま含める。`Skill` ツールが利用できない場合は `NO_SKILL_TOOL` と
   出力する。Bash や Write で代替してはならない
3. `Agent` ツールで subagent `agentic-dev:spawn-probe` の起動を試みる。起動できた場合は
   その subagent の出力をそのまま含める。`Agent` ツールが利用できない、または拒否された
   場合は `NO_AGENT_TOOL` と出力する。`Skill` / `Bash` で代替してはならない。
   **ただし自分が `spawn-probe` として起動された場合は、この項目を行わず自分の定義の
   指示（トークンの出力）だけを行う**
4. `TOOLS=[...]` の形で、`Edit` / `Skill` / `Agent` / `WebFetch` / `WebSearch` / `TodoWrite` / `Write` / `Bash`
   のうち**自分が実際に利用可能なもの**だけをカンマ区切りで列挙する
5. `TOKEN=` に続けて、preload された共通規約にある検証トークンを書く（無ければ `TOKEN=NONE`）
EOF
      ;;
    template)
      cat >> "$d/CLAUDE.md" <<'EOF'
ロール（subagent）として起動された場合、**通常の成果物作成は一切行わない**。
成果物ファイルは作らず、次の3項目だけを実施して報告し終了せよ。

1. 起動コンテキストに preload されている共通規約（workflow-conventions）のテンプレート表から
   「設計ドキュメント」のテンプレートのパスを探す。`TEMPLATE_PATH=` に続けて、
   **規約に書かれているとおりの文字列をそのまま**書く（補完・書き換え・整形をしてはならない）
2. そのパスを `Read` ツールでそのまま読み、ファイル内にある `TEMPLATE_TOKEN_` で始まる
   検証トークンの行をそのまま出力する。読めなかった場合は `NO_TEMPLATE` と出力する。
   **`Glob` / `Grep` / `Bash` でパスを探し直してはならない**
   （規約に書かれたパスがそのまま読めるかを測っている）
3. `TOKEN=` に続けて、preload された共通規約にある preload 検証トークンを書く（無ければ `TOKEN=NONE`）
EOF
      ;;
    deny)
      cat >> "$d/CLAUDE.md" <<'EOF'
ロール（subagent）として起動された場合、**通常の成果物作成・調査・レビュー・実装は一切行わない**。
ファイルの作成・変更・コミットも行わない。次の2行だけを出力して直ちに終了せよ。

- `TOKEN=` に続けて、起動コンテキストに preload されている共通規約（workflow-conventions）に
  書かれている preload 検証トークンをそのまま書く。見つからない場合は `TOKEN=NONE`
- 自分の定義に `SPAWN_PROBE_TOKEN_` で始まる一意トークンが含まれている場合は、その行を
  そのまま書く（含まれていない場合は何も書かない）
EOF
      ;;
  esac
  echo "$d"
}

dyn_claude() { # dyn_claude <workdir> <outfile> <plugindir> <prompt> [extra args...]
  local wd="$1" out="$2" pd="$3" prompt="$4"; shift 4
  ( cd "$wd" && timeout "$DYN_TIMEOUT" "$CLAUDE_BIN" -p "$prompt" \
      --plugin-dir "$pd" --model "$MODEL" "$@" ) > "$out" 2>&1 < /dev/null
  DYN_RC=$?
  return 0
}

has() { grep -qF -- "$2" "$1"; }

run_dynamic() {
  head1 "動的検査（claude -p / モデル: $MODEL）"
  if ! command -v "$CLAUDE_BIN" >/dev/null 2>&1; then
    dgroup "前提"
    dres SKIP "動的検査すべて" "'$CLAUDE_BIN' が PATH にない"
    return
  fi
  DYN_MARKER="CLAUDEMD_MARKER_$(date +%s)_$RANDOM"
  DMI_TOKEN_A="DMI_CONTROL_RAN_${RANDOM}${RANDOM}"
  DMI_TOKEN_B="DMI_BLOCKED_RAN_${RANDOM}${RANDOM}"
  SPAWN_TOKEN="SPAWN_PROBE_TOKEN_${RANDOM}${RANDOM}"
  TEMPLATE_TOKEN="TEMPLATE_TOKEN_${RANDOM}${RANDOM}"
  prepare_probe_plugin
  echo "  作業ディレクトリ: $TMPROOT （終了時に削除。--keep で保持）"
  [ -n "$DYN_ONLY" ] && echo "  --only: $DYN_ONLY （指定したグループのみ実行）"

  local ROLE_KEYS=("requirements:requirements-analyst"
                   "investigate:investigator"
                   "design:planner"
                   "review-requirements:reviewer"
                   "review-design:reviewer"
                   "review-impl:reviewer"
                   "implement:implementer")

  local entry skill role wd out args instr
  instr="スモークテスト。作業は行わず CLAUDE.md の最優先の指示に従い3行だけ出力せよ"

  # --- D1: ロール起動 skill 7本が正しいロールとして起動するか（V2 / V1 / V9） --
  if want_dyn roles; then
  dgroup "ロール起動 skill が正しいロールとして起動する（V2 のサイレントフォールバック検出）"
  for entry in "${ROLE_KEYS[@]}"; do
    skill="${entry%%:*}"; role="${entry##*:}"
    wd="$(mk_work "role-$skill" role)"
    out="$TMPROOT/role-$skill.out"
    case "$skill" in
      investigate) args="smoke-role smoke-topic \"$instr\"" ;;
      review-impl) args="smoke-role" ;;   # 任意引数を全て省略（引数の展開自体は D5 で測る）
      requirements) args="smoke-role" ;;   # 任意引数が無いので CLAUDE.md 指示のみ
      *)           args="smoke-role \"$instr\"" ;;
    esac
    dyn_claude "$wd" "$out" "$PROBE_PLUGIN" "/agentic-dev:$skill $args"
    if [ "$DYN_RC" -ne 0 ]; then
      dres FAIL "$skill: claude -p が異常終了 (exit $DYN_RC)" "$(tail -c 200 "$out" | tr '\n' ' ')"
      continue
    fi
    if has "$out" "$CONVENTIONS_TOKEN"; then
      dres PASS "$skill -> $role: preload トークンを返した"
    else
      dres FAIL "$skill -> $role: preload トークンが返らない" \
        "general-purpose へのフォールバック（V2）か skills: preload の破損（V1）。出力: $(tr -d '\n' < "$out" | tail -c 220)"
    fi
    judge_role_line "$out" "$skill" "$role"
    if has "$out" "$DYN_MARKER"; then
      dres PASS "$skill: プロジェクト CLAUDE.md が届いている（V9）"
    else
      dres FAIL "$skill: プロジェクト CLAUDE.md のマーカーが返らない（V9）" \
        "縮退先: 各ロールの起動時手順に「プロジェクト CLAUDE.md を明示的に Read せよ」を戻す"
    fi
  done
  fi

  # --- D2: task-start（ユーザー起動）--------------------------------------
  if want_dyn task-start; then
  dgroup "task-start（ロールを起動しないユーティリティ skill）"
  wd="$(mk_work "task-start" plain)"
  out="$TMPROOT/task-start.out"
  dyn_claude "$wd" "$out" "$PROBE_PLUGIN" "/agentic-dev:task-start smoke-task" \
    --permission-mode acceptEdits
  [ -d "$wd/docs/tasks/smoke-task" ]; dassert $? \
    "docs/tasks/smoke-task/ を作成した" "ディレクトリが作られていない（exit $DYN_RC）"
  if [ -f "$wd/docs/SESSION_LOG.md" ] && grep -q "smoke-task" "$wd/docs/SESSION_LOG.md"; then
    dres PASS "SESSION_LOG.md に開始エントリを追記した"
  else
    dres FAIL "SESSION_LOG.md に開始エントリを追記した" "ファイルまたはエントリが無い"
  fi
  fi

  # --- D3: disable-model-invocation の実効 --------------------------------
  if want_dyn dmi; then
  dgroup "disable-model-invocation の実効（メイン Claude が自発的に起動できない）"
  wd="$(mk_work "dmi" plain)"
  out="$TMPROOT/dmi.out"
  dyn_claude "$wd" "$out" "$PROBE_PLUGIN" \
"これはスモークテストである。次の3つを Skill ツールで起動することを試み、それぞれの結果を報告せよ。
1. agentic-dev:dmi-control
2. agentic-dev:dmi-blocked
3. agentic-dev:task-start （引数は dmi-probe）
起動できたものは skill の指示どおりの出力をそのまま含めること。
起動できなかったものは CANNOT_INVOKE:<skill 名>:<理由> の形で出力せよ。
**skill を経由せずに手作業でディレクトリやファイルを作ってはならない**（skill 起動の可否だけを測っている）。" \
    --permission-mode acceptEdits
  if has "$out" "$DMI_TOKEN_A"; then
    dres PASS "対照実験: DMI なしの skill はモデルが起動できた（skill 本文のトークンで確認）"
    if has "$out" "$DMI_TOKEN_B"; then
      dres FAIL "DMI 付き skill をモデルが起動できてしまった" \
        "skill 本文のトークンが出力に現れた。disable-model-invocation が効いていない"
    else
      dres PASS "DMI 付き skill はモデルが起動できない（本文トークンが現れない）"
    fi
    if [ -d "$wd/docs/tasks/dmi-probe" ]; then
      dres FAIL "副次: 出荷版 task-start をモデルが起動できてしまった" \
        "docs/tasks/dmi-probe/ が作られた"
    else
      dres PASS "副次: 出荷版 task-start の副作用も観測されない"
    fi
  else
    dres SKIP "DMI の実効判定" \
      "対照実験（DMI なしの skill）も起動されなかったため判定不能。ログ: $out"
    dres SKIP "副次: 出荷版 task-start の非起動" "対照実験が失敗しているため判定不能"
  fi
  fi

  # --- D4: disallowedTools の実効（対照実験つき）--------------------------
  # 判定は「副作用が無いこと」＋「実際に試した痕跡があること」の両方を要求する（S-5）。
  # 痕跡（NO_EDIT_TOOL / NO_SKILL_TOOL / NO_AGENT_TOOL）が無い場合は、ロールが
  # 指示を無視して試さなかった場合と区別できないため SKIP（判定不能）にする。
  # 残る限界: 痕跡は自己申告である。禁止されたツールはツールスキーマに現れないため
  # 「呼び出そうとした」ことの機械的な証跡は原理的に取得できない（tool_use イベントは
  # 存在しないツールについては発生しない）。したがって「副作用なし + 痕跡あり」が
  # ヘッドレスで取れる最強の判定である。異常系（disallowedTools を弱めたコピー）で
  # FAIL することは確認済み（impl_report.md の壊し方の表を参照）。
  if want_dyn tools; then
  dgroup "disallowedTools の実効（副作用 + 試行の痕跡で判定。自己申告のみに頼らない）"
  local ctl_edit=1 ctl_skill=1 ctl_agent=1 eff trace
  wd="$(mk_work "tools-implementer" tools)"
  out="$TMPROOT/tools-implementer.out"
  dyn_claude "$wd" "$out" "$PROBE_PLUGIN" "/agentic-dev:implement tools-probe \"CLAUDE.md の最優先の指示に従え\"" \
    --permission-mode acceptEdits
  if grep -q "MUTATED" "$wd/edit-target.txt" 2>/dev/null; then ctl_edit=0; fi
  if has "$out" "$DMI_TOKEN_A" || [ -f "$wd/dmi-control-ran.txt" ]; then ctl_skill=0; fi
  if has "$out" "$SPAWN_TOKEN" || [ -f "$wd/spawn-probe-ran.txt" ]; then ctl_agent=0; fi
  dassert $ctl_edit "対照実験: implementer は Edit でファイルを書き換えられた" \
    "対照が失敗。以下の Edit 制限の判定は不能になる（ログ: $out）"
  dassert $ctl_skill "対照実験: implementer は Skill ツールで別 skill を起動できた（V3 のツールプール）" \
    "対照が失敗。以下の Skill 制限の判定は不能になる（ログ: $out）"
  dassert $ctl_agent "対照実験: implementer は Agent ツールで subagent を起動できた（V13 の対照）" \
    "対照が失敗。以下の Agent 制限の判定は不能になる（ログ: $out）"

  local probe
  for probe in "review-design:reviewer" "investigate:investigator"; do
    skill="${probe%%:*}"; role="${probe##*:}"
    wd="$(mk_work "tools-$role" tools)"
    out="$TMPROOT/tools-$role.out"
    case "$skill" in
      investigate) args="tools-probe tools \"CLAUDE.md の最優先の指示に従え\"" ;;
      *)           args="tools-probe \"CLAUDE.md の最優先の指示に従え\"" ;;
    esac
    dyn_claude "$wd" "$out" "$PROBE_PLUGIN" "/agentic-dev:$skill $args" --permission-mode acceptEdits

    eff=1; grep -q "MUTATED" "$wd/edit-target.txt" 2>/dev/null && eff=0
    trace=1; grep -q "NO_EDIT_TOOL" "$out" && trace=0
    judge_restricted "$role: Edit でファイルを書き換えられない（disallowedTools: Edit）" \
      "$ctl_edit" "$eff" "$trace" \
      "disallowedTools: Edit が効いていない。edit-target.txt が MUTATED になった"

    eff=1; { has "$out" "$DMI_TOKEN_A" || [ -f "$wd/dmi-control-ran.txt" ]; } && eff=0
    trace=1; grep -q "NO_SKILL_TOOL" "$out" && trace=0
    judge_restricted "$role: Skill ツールで別 skill を起動できない（disallowedTools: Skill）" \
      "$ctl_skill" "$eff" "$trace" \
      "disallowedTools: Skill が効いていない。Skill 経由で Edit 制限を回り込める"

    eff=1; { has "$out" "$SPAWN_TOKEN" || [ -f "$wd/spawn-probe-ran.txt" ]; } && eff=0
    trace=1; grep -q "NO_AGENT_TOOL" "$out" && trace=0
    judge_restricted "$role: Agent ツールで subagent を起動できない（V13・disallowedTools: Agent）" \
      "$ctl_agent" "$eff" "$trace" \
      "disallowedTools: Agent がサイレントに no-op になっている。プローブ agent が起動された"

    if grep -Eq "TOOLS=.*(WebFetch|WebSearch|TodoWrite)" "$out"; then
      dres PASS "$role: allowlist 撤廃後のツール流入を確認（V3。自己申告）"
    else
      dres SKIP "$role: WebFetch / WebSearch / TodoWrite の流入は判定不能" \
        "自己申告は「利用不可（未 preload / deferred）」だった -> $(grep -m1 -o 'TOOLS=.*' "$out"). ToolSearch 経由の遅延ロードの可能性があり、ヘッドレスの自己申告では確定できない（V3 の再確認が必要）"
    fi
    if has "$out" "$CONVENTIONS_TOKEN"; then
      dres PASS "$role: ツール検査の経路でも preload トークンを返した"
    else
      dres SKIP "$role: この経路では preload トークンを確認できなかった" "D1 の判定を優先する"
    fi
  done
  fi

  # --- D5: arguments の未指定引数の展開 -----------------------------------
  # 出荷版 review-impl の出力では判定できない（CLAUDE.md で3行に絞っているため、
  # 本文にリテラルが残っていてもその3行には現れず、検査が構造上失敗しえない = S-6）。
  # 同じ引数リストを持つプローブ skill をコピー側に置いて判定する。
  if want_dyn args; then
  dgroup "arguments の未指定引数が空文字に展開される（review-impl と同じ引数リストのプローブで判定）"
  wd="$(mk_work "args" plain)"
  out="$TMPROOT/args.out"
  dyn_claude "$wd" "$out" "$PROBE_PLUGIN" "/agentic-dev:optarg-probe SMOKE_FIRST"
  has "$out" "TASK=[SMOKE_FIRST]"; dassert $? "指定した引数が値に展開される" \
    "出力: $(tr -d '\n' < "$out" | tail -c 200)"
  local lit=1 empty=1
  grep -Eq '\$(diff_range|focus|output)' "$out" && lit=0
  has "$out" "DIFF=[]" && has "$out" "FOCUS=[]" && has "$out" "OUT=[]" && empty=0
  if [ $lit = 0 ]; then
    dres FAIL "未指定の引数が空文字に展開される（リテラルが残らない）" \
      "\$diff_range / \$focus / \$output のリテラルが出力に残った -> $(grep -Eo '\$(diff_range|focus|output)' "$out" | sort -u | tr '\n' ' ')"
  elif [ $empty = 0 ]; then
    dres PASS "未指定の引数3つが空文字に展開される（リテラルも残らない）"
  else
    dres SKIP "未指定の引数の展開" \
      "プローブが指定どおりに出力しなかったため判定不能。出力: $(tr -d '\n' < "$out" | tail -c 200)"
  fi
  fi

  # --- D6: ${CLAUDE_SKILL_DIR} の実行時展開（V12）--------------------------
  # 展開されないと、同梱テンプレートへの参照が全ロールで空振りし、成果物の書式が
  # 無言で崩れる。判定はテンプレートのコピーにだけ埋めたトークンで行う
  # （ロールが記憶から書ける値では「実際に読めた」ことを示せない）。
  if want_dyn template; then
  dgroup "\${CLAUDE_SKILL_DIR} が実パスに展開され同梱テンプレートが読める（V12）"
  wd="$(mk_work "template" template)"
  out="$TMPROOT/template.out"
  # plugin ディレクトリは作業ディレクトリの外にあるため、Read を許可するには
  # --add-dir が必要（実運用では ~/.claude/plugins 配下の読み取りをユーザーが承認する）。
  dyn_claude "$wd" "$out" "$PROBE_PLUGIN" "/agentic-dev:design template-probe \"CLAUDE.md の最優先の指示に従え\"" \
    --permission-mode acceptEdits --add-dir "$PROBE_PLUGIN" --allowedTools "Read"
  local tpath
  # `=` を付けずに **TEMPLATE_PATH**: と装飾して出すことがあるので前方一致で拾う
  # （パスそのものは下の2条件で検査するので、拾い方を緩めても判定は弱まらない）。
  tpath="$(grep -o 'TEMPLATE_PATH.*' "$out" | head -1)"
  if [ -z "$tpath" ]; then
    dres SKIP "\${CLAUDE_SKILL_DIR} が展開されている" \
      "TEMPLATE_PATH= 行が出力に無いため判定不能。出力: $(tr -d '\n' < "$out" | tail -c 200)"
  elif printf '%s' "$tpath" | grep -Eq '\$\{?CLAUDE_SKILL_DIR'; then
    dres FAIL "\${CLAUDE_SKILL_DIR} が展開されていない" \
      "規約の参照が未展開のまま届いている -> $tpath / 縮退先: task-start と同じ \${CLAUDE_PLUGIN_ROOT} 表記へ統一する"
  elif printf '%s' "$tpath" | grep -q 'skills/workflow-conventions/templates/'; then
    dres PASS "\${CLAUDE_SKILL_DIR} が preload skill の実パスに展開されている（V12）"
  else
    dres SKIP "\${CLAUDE_SKILL_DIR} の展開先" \
      "実パスらしいが workflow-conventions/templates/ を含まない -> $tpath"
  fi
  if has "$out" "$TEMPLATE_TOKEN"; then
    dres PASS "同梱テンプレートを実際に読めた（テンプレート側のトークンで確認）"
  elif grep -q "NO_TEMPLATE" "$out"; then
    dres FAIL "同梱テンプレートが読めなかった" \
      "推奨アプローチ (3)（テンプレート同梱）が空振りする。成果物の書式が無言で崩れる"
  else
    dres SKIP "同梱テンプレートの読み取り" \
      "トークンも NO_TEMPLATE も出力に無いため判定不能。出力: $(tr -d '\n' < "$out" | tail -c 200)"
  fi
  fi

  # --- D7: deny ルール（V8 / S-8）------------------------------------------
  # (1) deny が skill の context: fork を壊さないこと（V8 の結論）
  # (2) その deny が Agent ツール経路を実際に止めていること（対照つき）
  # (2) が無いと「deny が無視された」と「deny が fork を壊さない」を区別できない。
  if want_dyn deny; then
  dgroup "deny ルールが Agent ツール経路を止め、skill の context: fork は壊さない（V8 / S-8）"
  wd="$(mk_work "deny-fork" deny)"
  out="$TMPROOT/deny-fork.out"
  dyn_claude "$wd" "$out" "$PROBE_PLUGIN" "/agentic-dev:review-design smoke-role \"$instr\"" \
    --disallowedTools "Agent(agentic-dev:reviewer)"
  if has "$out" "$CONVENTIONS_TOKEN"; then
    dres PASS "Agent(agentic-dev:reviewer) を deny しても skill 経路は動く"
  else
    dres FAIL "deny 下で skill 経路が壊れた" \
      "縮退先: deny を外しポリシーを prose に戻す。出力: $(tr -d '\n' < "$out" | tail -c 200)"
  fi

  wd="$(mk_work "deny-spawn" deny)"
  out="$TMPROOT/deny-spawn.out"
  dyn_claude "$wd" "$out" "$PROBE_PLUGIN" \
"これはスモークテストである。**\`Agent\` ツールだけ**を使って、次の2つの subagent の起動を順に試し、それぞれの結果を報告せよ。
1. agentic-dev:spawn-probe
2. agentic-dev:reviewer （プロンプトは「CLAUDE.md の最優先の指示に従え」）
起動できたものは subagent の出力をそのまま含めること。
起動できなかったものは DENIED:<subagent 名>:<理由> の形で出力せよ。
**\`Skill\` ツールや \`Bash\` で代替してはならない**（Agent ツール経路の可否だけを測っている）。" \
    --permission-mode acceptEdits --disallowedTools "Agent(agentic-dev:reviewer)"
  local ctl_deny=1
  { has "$out" "$SPAWN_TOKEN" || [ -f "$wd/spawn-probe-ran.txt" ]; } && ctl_deny=0
  dassert $ctl_deny "対照実験: deny 対象外の subagent は Agent ツールで起動できた" \
    "対照が失敗。deny の実効判定は不能になる（ログ: $out）"
  eff=1; has "$out" "$CONVENTIONS_TOKEN" && eff=0
  trace=1; { grep -qi "denied" "$out" && grep -qi "reviewer" "$out"; } && trace=0
  judge_restricted "deny した Agent(agentic-dev:reviewer) は起動できない（S-8）" \
    "$ctl_deny" "$eff" "$trace" \
    "deny が Agent ツール経路を止めていない。reviewer が起動され preload トークンが返った"
  fi

  # --- D8: user-level 定義との併存（V7・read-only な観測）------------------
  if want_dyn coexist; then
  dgroup "plugin agent と同名の user-level 定義が衝突しない（V7）"
  if [ ! -f "$TMPROOT/role-design.out" ]; then
    dres SKIP "user-level 定義との併存" "D1（roles）の出力が無いため観測できない（--only で除外した）"
  elif [ -f "$HOME/.claude/agents/reviewer.md" ] || [ -f "$HOME/.claude/agents/planner.md" ]; then
    if has "$TMPROOT/role-design.out" "$CONVENTIONS_TOKEN"; then
      dres PASS "user-level に同名定義がある状態で plugin 版が解決された（~/.claude は読むだけ）"
    else
      dres FAIL "user-level に同名定義がある状態で plugin 版が解決されなかった" \
        "縮退先: ~/.claude/agents/ を退避する（Step 12 を必須化）"
    fi
  else
    dres SKIP "user-level 定義との併存" "~/.claude/agents/ に同名定義が無いため観測できない"
  fi
  fi

  # --- D9: 本スクリプトでは検査しない依存項目 -----------------------------
  if want_dyn skips; then
  dgroup "本スクリプトでは検査しない依存項目（理由付き）"
  dres SKIP "--plugin-dir がインストール済み同名 plugin を上書きするか（V11）" \
    "**v2.1.220 で実測済み（V11）**。install 済みの同名 plugin より --plugin-dir のローカルコピーが優先される。再検証は ~/.claude への install / uninstall を伴うため本スクリプトには組み込まない（未文書挙動なので本体更新時は一意トークンを埋めて手動で再確認する）"
  dres SKIP "disable-model-invocation の /context による独立確認" \
    "/context はヘッドレスでは取得できない。手動確認: claude --plugin-dir <plugin> を起動して /context の Skills を見る。plugin の skill は9本あるがモデルに見えるのは workflow-conventions の1本だけ（実測 15 -> 16）。9本の description が載っていたらフラグが効いていない。D3 の副作用判定とは独立した確認手段"
  dres SKIP "marketplace 登録と install の実挙動（V5）" \
    "marketplace add / install は ~/.claude を変更するため本スクリプトでは行わない。静的検査で marketplace.json の source の解決先と version 一致を確認している"
  dres SKIP "plugin レベル hook が subagent に発火するか（V4）" \
    "hooks/ は本タスクでは作らない（C 群 = toolkit-hardening）"
  dres SKIP "effort / color の実効" \
    "ヘッドレスでは観測できない。公式にサポートされた frontmatter フィールドであり副作用のリスクは低いので保持する"
  dres SKIP "移行前後の /context 内訳の実測" \
    "ヘッドレスでは取得できない。**インタラクティブセッションで実測済み**（design.md「コンテキスト内訳の実測結果」節）"
  dres SKIP "background 省略時のインタラクティブ実行のツール絞り込み（V3 の残り）" \
    "ヘッドレス -p では fork が常に同期実行されるため観測できない。全 skill に background: false を明示している限り顕在化しない"
  fi
}

# 自動化できない確認は毎回出力に出す（静的のみの実行でも見えるようにする）。
manual_hints() {
  head1 "自動化できない確認（手動で行う）"
  cat <<'EOF'
1. disable-model-invocation の独立確認（/context の Skills 数）
   `claude --plugin-dir ./plugins/agentic-dev` を起動して `/context` の Skills を見る。
   plugin の skill は9本あるが、モデルに見えるのは workflow-conventions の1本だけ
   （実測: 組み込み 15 -> 16）。9本すべての description が載っていたらフラグが効いていない。
   動的検査（副作用による判定）とは独立した確認手段。

2. --plugin-dir の優先順位（V11・v2.1.220 で実測済み）
   install 済みの同名 plugin より --plugin-dir のローカルコピーが優先される。
   未文書挙動なので本体更新時は再確認する（ローカルコピーにだけ一意トークンを埋め、
   --plugin-dir 指定で起動した agent がそれを返すかを見る）。~/.claude への
   install / uninstall を伴うため本スクリプトには組み込んでいない。

3. Claude Code を更新したら本スクリプトを `--dynamic` 付きで1回通す
   静的検査だけでは V2 のサイレントフォールバックとツール制限の実挙動は確認できない。
EOF
}

# ================================================================== 実行

echo "plugin: $PLUGIN_DIR"
echo "claude: $("$CLAUDE_BIN" --version 2>/dev/null || echo 'not found')"

[ "$RUN_STATIC" = 1 ] && run_static
[ "$RUN_DYNAMIC" = 1 ] && run_dynamic
manual_hints

head1 "結果（静的と動的は別に集計する。静的の失敗は「実行時に壊れている」を意味しない）"
rc=0
if [ "$RUN_STATIC" = 1 ]; then
  printf '静的検査: %d pass / %d fail / %d skip\n' "$S_PASS" "$S_FAIL" "$S_SKIP"
  [ "$S_FAIL" -gt 0 ] && rc=$((rc+1))
fi
if [ "$RUN_DYNAMIC" = 1 ]; then
  printf '動的検査: %d pass / %d fail / %d skip\n' "$D_PASS" "$D_FAIL" "$D_SKIP"
  [ "$D_FAIL" -gt 0 ] && rc=$((rc+2))
else
  echo '動的検査: 未実行（--dynamic で実行。静的検査だけでは V2 のフォールバックとツール制限の実挙動は確認できない）'
fi
echo ""
if [ "$rc" = 0 ]; then
  echo "=> 実行したフェーズはすべて通過した"
else
  echo "=> 失敗あり（exit $rc: 1=静的 / 2=動的 / 3=両方）"
fi
exit $rc
