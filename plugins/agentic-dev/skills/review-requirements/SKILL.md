---
name: review-requirements
description: Launch the Reviewer role locked to requirements-review mode. Critically reviews requirements.md for completeness, clarity, consistency, scope, feasibility, and verifiable acceptance criteria, then writes a review report. User-invoked only.
disable-model-invocation: true
arguments: [task_name, focus, output]
argument-hint: "<task_name> [focus] [output_filename]"
context: fork
agent: agentic-dev:reviewer
background: false
---

# Reviewer の起動（要件レビューモード）

`docs/tasks/$task_name/` を対象に、**要件レビューモードで**レビューせよ。

**モードは固定である。レビューモードの自動選択は行わない。** `design.md` や `impl_report.md` が既に存在していても、本 skill でのレビュー対象は `requirements.md` のみとする（後段の成果物を拾ってはならない）。

- **レビュー対象**: `docs/tasks/$task_name/requirements.md`（現行版）。補助入力として `investigation/*.md` を参照してよい
- **レビュー観点（focus）**: `$focus`（空なら要件レビューモードの全観点）
- **出力先**: `docs/tasks/$task_name/$output`（`$output` が空なら `requirements_review.md`）

**引数は位置指定であり、`focus` を飛ばして `output` だけを渡すことはできない**（飛ばすには `""` で埋める）。したがって **`$focus` が `.md` で終わる、またはファイル名らしい1語だけの場合は `output` の指定ミスを疑い、書き出す前にユーザーに確認する**（既定名で書くと他の Reviewer の成果物を上書きしうる）。

`$task_name` が空の場合はレビューを始めず、タスク名をユーザーに確認する。
`requirements.md` が存在しない場合は、他の成果物で代替せず呼び出し元に確認する。

## 出力時の注意

- **`$output` の指定があれば必ずそれに従う。** 観点別に複数の Reviewer が起動される運用があるため、指定を無視して既定名で書くと他の Reviewer の成果物を上書きする
- レビュー成果物の冒頭に**レビュー対象ファイル名**（例: `requirements.md`（現行版）／`archive/requirements_v2.md`）と、`$focus` の指定があれば**その観点**を明記する
- 既存のレビュー成果物を上書きして書き直す場合は、**新版を書く前に**旧版を `docs/tasks/$task_name/archive/` へ `_v<N>` 付きで退避する（**退避の要否は共通規約「成果物のバージョニング」の判定に従う**）
- 指摘には重要度（**Must / Should / Nice to have**）と理由・改善案を必ず添える
- 呼び出し元にはレビュー成果物のパス、Must 指摘の件数、主な指摘要約だけを返す（指摘の全文は返さない）
