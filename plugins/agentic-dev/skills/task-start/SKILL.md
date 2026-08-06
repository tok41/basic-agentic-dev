---
name: task-start
description: Prepare a new agentic-dev task. Creates the task directory under docs/tasks/, bootstraps SESSION_LOG.md, decisions_log.md and HANDOVER.md from templates when missing (decision summaries under docs/summaries/ are not pre-created), appends a session-start entry, and shows which role skill to invoke next. Does not launch any role. User-invoked only.
disable-model-invocation: true
arguments: [task_name]
argument-hint: "<task_name>"
---

# タスク開始の準備

`$task_name` の作業ディレクトリを用意し、`docs/SESSION_LOG.md` に開始エントリを追記する。
**ロール（subagent）は起動しない。** この会話の中で準備だけを行い、最後に次に叩く skill を案内する。

`$task_name` が空の場合は何も作成せず、タスク名をユーザーに確認する（`kebab-case` を推奨）。

## 手順

1. プロジェクトルート（`docs/` を置く場所）を確認する。プロジェクトの `CLAUDE.md` にタスクディレクトリの別の配置指示があればそれに従う
2. `docs/tasks/$task_name/` を作成する。**既に存在する場合は作成せず**、中身を一覧してユーザーに報告し、続行するか確認する
3. `docs/SESSION_LOG.md` が無ければ `${CLAUDE_PLUGIN_ROOT}/skills/workflow-conventions/templates/session_log.md` を雛形に新規作成する。`docs/decisions_log.md` が無ければ同じ `templates/decisions_log.md` を雛形に新規作成する。`docs/HANDOVER.md`（申し送り。git 管理対象・ロールの起動時に必読）が無ければ同じ `templates/handover.md` を雛形に新規作成する。**`docs/summaries/$task_name.md`（決定サマリ）は事前作成しない** — 最初に追記するロールが雛形から作る（何も書かないタスクで空ファイルが残ると `grep` のノイズになる）
4. `docs/SESSION_LOG.md` の**末尾に**開始エントリを1件追記する（append-only。既存エントリは書き換えない）

   ```text
   ## YYYY-MM-DD HH:MM Main [$task_name] セッション開始

   - **今回の目標**: ...
   - **前提**: 既にある成果物・関連する経緯
   ```

   ロール名は、この時点ではまだロールを起動していないので `Main` とする（起動するロールが確定しているならそのロール名でもよい）。1エントリ1〜5行に収める
5. `docs/HANDOVER.md` の生きている申し送り項目、`docs/decisions_log.md` の末尾エントリと、関連する過去の経緯があればユーザーに要点を伝える

## 次に叩く skill の案内

**起動するロールはユーザーが決める**（ロール選択制）。以下の一覧を提示し、こちらから勝手にロールを起動しない。

| 次にやること | skill |
| --- | --- |
| 要件を整理・明確化する | `/agentic-dev:requirements <task_name>` |
| 既存コードを事実調査する | `/agentic-dev:investigate <task_name> <topic> [focus]` |
| 実装方針を設計する | `/agentic-dev:design <task_name> [focus]` |
| 要件をレビューする | `/agentic-dev:review-requirements <task_name> [focus] [output]` |
| 設計をレビューする | `/agentic-dev:review-design <task_name> [focus] [output]` |
| TDD で実装する | `/agentic-dev:implement <task_name> [step]` |
| 実装をレビューする | `/agentic-dev:review-impl <task_name> [diff_range] [focus] [output]` |

タスクの規模に応じた組み合わせの目安（軽量 = Implementer のみ／標準 = Planner + Implementer／レビュー込み／要件から／フル）を添えて提案してよいが、**実行はユーザーの指示を待つ**。
