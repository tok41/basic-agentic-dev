# Basic Agentic Dev

Claude Code の subagent 機能を使ったエージェントベース開発のためのワークフロー定義集。

ロール定義（`agents/`）とドキュメントテンプレート（`docs/templates/`）を git 管理して育て、各プロジェクトに展開して使う。

## セットアップ

リポジトリを clone した後、subagent を Claude Code の user-level に展開する:

```bash
./scripts/sync-agents.sh
```

`agents/*.md` が `~/.claude/agents/` にコピーされ、Claude Code から user-level subagent として利用可能になる。

`CLAUDE_AGENTS_DIR` 環境変数で配置先を上書きできる（例: project-level `.claude/agents/` に置きたい場合）。

```bash
CLAUDE_AGENTS_DIR=./.claude/agents ./scripts/sync-agents.sh
```

## ロール定義を編集する

ロール定義の**ソース・オブ・トゥルース**は本リポジトリの `agents/<name>.md`。`~/.claude/agents/<name>.md` はそのコピーとして運用する。

1. 本リポジトリの `agents/<name>.md` を編集する（ソースを直す）
2. `~/.claude/agents/` に反映する:

   ```bash
   ./scripts/sync-agents.sh
   ```

   差分のあるファイルだけ表示するので、何が更新されたか見える。
3. リポジトリの変更を git にコミットする

> **注意**: `~/.claude/agents/<name>.md` を直接編集してはいけない（ソースとずれて運用が崩れる）。修正は必ずリポジトリ側 → `sync-agents.sh` の順に行う。

## 他のプロジェクトへ展開する

このワークフローを別プロジェクトで使いたい場合は、bootstrap スクリプトで `CLAUDE.md` と `docs/templates/` を展開する:

```bash
./scripts/bootstrap-project.sh <target-dir>
```

- subagent 定義 (`agents/`) は `~/.claude/agents/` に配置済みなのでコピー不要（全プロジェクトから使える）
- 既存ファイルは上書きせず、差分があれば `diff` コマンドの提案を表示するだけ（手動マージ前提）
- 採用先プロジェクトでは通常 `docs/tasks/` を git track する想定なので、本リポジトリの `.gitignore` はコピーされない（個別判断する）

## ロール一覧

| ロール | subagent 名 | 役割 |
| --- | --- | --- |
| RequirementsAnalyst | `requirements-analyst` | 要件の整理・明確化（WHAT） |
| Investigator | `investigator` | 既存コードの事実調査（Read-only） |
| Planner | `planner` | 設計・実装方針の立案（HOW） |
| Implementer | `implementer` | TDD による実装 |
| Reviewer | `reviewer` | 要件・設計・実装のレビュー（Read-only） |

各ロールの詳細は `agents/<name>.md` のシステムプロンプトを参照。

## 基本的な開発フロー

タスクごとに `docs/tasks/<task_name>/` を切り、必要なロールを**ユーザーが選択して**順に起動する。

```text
(任意) RequirementsAnalyst  →  requirements.md
            ↓
(任意) Investigator          →  investigation/<topic>.md
            ↓
       Planner               →  design.md
            ↓
(任意) Reviewer (設計レビュー) →  design_review.md
            ↓
       Implementer           →  impl_report.md
            ↓
(任意) Reviewer (実装レビュー) →  impl_review.md
```

**ロール選択制**: タスクの規模・リスクに応じて起動ロールをユーザーが決める。軽微な変更なら Implementer のみ、大きな機能なら全ロール、といった選択ができる。詳細は [`CLAUDE.md`](./CLAUDE.md) 参照。

プロジェクト全体で `docs/SESSION_LOG.md`（セッション通史）と `docs/decisions_log.md`（判断記録）を共有し、セッションをまたいで作業を引き継ぐ。

## ディレクトリ構成

```text
.
├── README.md                  # 本ドキュメント（ツールキットのメンテ手順）
├── CLAUDE.md                  # プロジェクト運用ガイド（展開先にコピーされる配布物）
├── agents/                    # subagent 定義のソース
│   ├── requirements-analyst.md
│   ├── investigator.md
│   ├── planner.md
│   ├── implementer.md
│   └── reviewer.md
├── docs/
│   ├── templates/             # ドキュメントテンプレート
│   ├── SESSION_LOG.md         # （gitignore）プロジェクト通史
│   ├── decisions_log.md       # （gitignore）判断記録
│   └── tasks/                 # （gitignore）タスクごとの成果物
└── scripts/
    ├── sync-agents.sh         # agents/ → ~/.claude/agents/ 同期
    └── bootstrap-project.sh   # CLAUDE.md と docs/templates/ を他プロジェクトへ展開
```

`agents/` と `docs/templates/` はワークフローを構成する**ツールキット**として git 管理する。
`docs/SESSION_LOG.md` / `docs/decisions_log.md` / `docs/tasks/` は本リポジトリでは gitignore している（このリポジトリ自身はワークフロー定義の置き場であり、個別タスクの実績を蓄える場所ではないため）。展開先プロジェクトでは通常これらを git 管理する。

`CLAUDE.md` は `bootstrap-project.sh` でそのまま展開先にコピーされる配布物なので、**ツールキットリポジトリ固有の手順（`agents/` の編集、`scripts/` の実行など）を書かない**。それらは本 README に置く。

## 詳細ドキュメント

- [`CLAUDE.md`](./CLAUDE.md) — ロール運用方針、ワークフロー詳細、要件と設計のスコープ境界、バージョニングルール
- [`agents/<role>.md`](./agents/) — 各ロールのシステムプロンプト
- [`docs/templates/`](./docs/templates/) — 各ドキュメントの書式テンプレート
