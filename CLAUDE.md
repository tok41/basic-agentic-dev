# basic-agentic-dev リポジトリ運用ガイド

本リポジトリは Claude Code plugin `agentic-dev`（ロール分担開発ワークフロー）の**ソース**であり、同時にその配布カタログ（marketplace `tok41-tools`）でもある。

**本ファイルは配布物ではない。** 利用者向けの導入・運用手順は [`README.md`](./README.md) にある。

ワークフローの運用規約（ロール一覧、ロール選択制、タスクディレクトリ構成、`SESSION_LOG.md` / `decisions_log.md` の記載ルール、成果物のバージョニング、担保レベルの区分）は `plugins/agentic-dev/skills/workflow-conventions/SKILL.md` にある。要件と設計のスコープ境界は `plugins/agentic-dev/skills/{requirements,design}/SKILL.md` にある。**本ファイルに重複させない**（単一ソース化が本 plugin の主目的である）。

## 本リポジトリを開発するとき

インストールも marketplace 登録も不要。

```bash
claude --plugin-dir ./plugins/agentic-dev
```

- ロール定義や skill を直すときは `plugins/agentic-dev/` を編集し、`/reload-plugins` で再読み込みする（セッション再起動は不要）。`~/.claude/agents/` を書き換えて試してはいけない
- `claude plugin validate ./plugins/agentic-dev` で構造を検証する
- `./tests/smoke.sh`（静的・API キー不要）が 0 fail であることを確認する。Claude Code 本体を更新したら `./tests/smoke.sh --dynamic` も実行する
- 配布物（`plugins/` 配下）にテスト専用の skill やプローブを混ぜない。動的検査は `$TMPDIR` の plugin コピー側で行う
- `plugin.json` の `version` を上げて push すると利用側に配れる（詳細は README のメンテ手順）

## 本リポジトリ自身の作業成果物の扱い

- `docs/tasks/` / `docs/SESSION_LOG.md` / `docs/decisions_log.md` は **gitignore している**（本リポジトリはワークフロー定義の置き場であり、個別タスクの実績を蓄える場所ではないため）
- **したがって成果物の旧版は git から復元できない。** 成果物を改訂するときは `workflow-conventions` の規約どおり、新版を書く**前**に旧版を `docs/tasks/<task_name>/archive/<name>_v<N>.md` へ**手動で退避**する（初回退避は `_v1`、次は `_v2`）
- 退避・差し戻しの理由は `docs/decisions_log.md` に追記する（append-only。退避しない）
- 後続タスク `toolkit-hardening`（C群）は `docs/tasks/toolkit-modernization/archive/` の旧版を引き継ぎ資料として読む前提なので、退避を省略しないこと

## このリポジトリでロールを使うとき

`/agentic-dev:task-start <task_name>` から始める（plugin 未インストールなら上記 `--plugin-dir` で起動する）。

- **ロールの起動はユーザーが明示指定する。** メイン Claude 側から勝手にロール（subagent）を起動・追加しない。提案はしてよいが実行はユーザー承認後
- ロール（subagent）の会話ログはコンテキストに取り込まず、成果物ドキュメント（`requirements.md` / `design.md` / `impl_report.md` / `*_review.md` 等）のみを参照する

**この2行は本ファイル（`CLAUDE.md`）に置くこと。** 宛先はメイン Claude であり、plugin 側（ロール定義・`workflow-conventions` skill）はロールの起動コンテキストにしか載らないため、ここから消すと届く先が無くなる。利用者向けの同じ案内は README の「導入したら、プロジェクトの `CLAUDE.md` に2行だけ置く」にある。
