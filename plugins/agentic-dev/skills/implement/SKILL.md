---
name: implement
description: Launch the Implementer role to implement a task with TDD (Red, Green, Refactor) following design.md, then write impl_report.md. Takes an optional step selector so a single implementation step can be run in isolation. User-invoked only.
disable-model-invocation: true
arguments: [task_name, step]
argument-hint: "<task_name> [step]"
context: fork
agent: agentic-dev:implementer
background: false
---

# Implementer の起動

対象タスクディレクトリ: `docs/tasks/$task_name/`（プロジェクトの `CLAUDE.md` に別の配置指示があればそれに従う）
出力先: `docs/tasks/$task_name/impl_report.md`

- **実装ステップの指定（step）**: `$step`
- **`$step` の指定があれば、そのステップだけを実施し、後続ステップには進まない**（例: `Step 5`、`Step 2-4`、`テストのみ`）。範囲外の作業が必要だと判断した場合は勝手に広げず、理由を添えてユーザーに確認する
- `$step` が空の場合は `design.md` の実装ステップを**先頭から順に**すべて実施する。途中で判断が必要になったらユーザーに確認する

`$task_name` が空の場合は作業を始めず、タスク名をユーザーに確認する。

## 手順

1. `design.md` を読み、実装内容とステップ順を把握する。`design_review.md` があれば指摘事項を確認する
2. `impl_report.md` の旧版と `impl_review.md` があれば差し戻し再実装であり、それらを一次入力とする。実装方針自体が変わるレベルの差し戻しでは、**新版を書く前に**旧版を `docs/tasks/$task_name/archive/impl_report_v<N>.md` へ退避する（**退避の要否は共通規約「成果物のバージョニング」の判定に従う**。旧版は `archive/` に無ければ git 履歴から読む）。指摘箇所のピンポイント修正で足りる場合は既存 `impl_report.md` への追記でよい
3. プロジェクトの `CLAUDE.md` の TDD 規約・コーディング規約に従い、各ステップで Red → Green → Refactor を回す
4. **git コミットは実行しない。** 設計のステップ単位で**コミット単位の提案**（区切り・メッセージ案・対象ファイル）を `impl_report.md` に書き、実行はユーザーに委ねる。メッセージ案にステップ番号を含めると `impl_review.md` の diff 範囲指定と対応が取れる
5. `impl_report.md` に、実施したステップ・検証結果・設計からの変更点・未対応事項を記録する

`design.md` が存在しない場合（Planner 省略時）は、実装と並行して設計判断を行ってよい。ただし要件解釈の選択・既存パターンからの逸脱・後続ロールが知るべき判断は `docs/decisions_log.md` に追記する。

テストコードによる Red → Green が適用できない作業（ドキュメント・設定の変更など）では、**代わりに何を完了条件として検証したかを `impl_report.md` に明記する**（検証コマンドとその結果）。「テストなし」で済ませない。
