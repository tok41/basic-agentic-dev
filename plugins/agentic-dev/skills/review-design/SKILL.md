---
name: review-design
description: Launch the Reviewer role locked to design-review mode. Critically reviews design.md for requirement coverage, soundness of the chosen approach, impact scope, risks, implementability, and test planning, then writes a review report. User-invoked only.
disable-model-invocation: true
arguments: [task_name, focus, output]
argument-hint: "<task_name> [focus] [output_filename]"
context: fork
agent: agentic-dev:reviewer
background: false
---

# Reviewer の起動（設計レビューモード）

`docs/tasks/$task_name/` を対象に、**設計レビューモードで**レビューせよ。

**モードは固定である。レビューモードの自動選択は行わない。** `impl_report.md` が既に存在していても、本 skill でのレビュー対象は `design.md` のみとする（後段の成果物を拾ってはならない）。実装レビューが必要な場合はユーザーが `/agentic-dev:review-impl` を叩く。

- **レビュー対象**: `docs/tasks/$task_name/design.md`（現行版）。補助入力として `requirements.md` / `investigation/*.md` / 過去のレビュー（`archive/design_review_v<N>.md` または git 履歴）を参照してよい
- **レビュー観点（focus）**: `$focus`（空なら設計レビューモードの全観点）
- **出力先**: `docs/tasks/$task_name/$output`（`$output` が空なら `design_review.md`）

**引数は位置指定であり、`focus` を飛ばして `output` だけを渡すことはできない**（飛ばすには `""` で埋める）。したがって **`$focus` が `.md` で終わる、またはファイル名らしい1語だけの場合は `output` の指定ミスを疑い、書き出す前にユーザーに確認する**（既定名で書くと他の Reviewer の成果物を上書きしうる）。

`$task_name` が空の場合はレビューを始めず、タスク名をユーザーに確認する。
`design.md` が存在しない場合は、他の成果物で代替せず呼び出し元に確認する。

改訂版の設計をレビューする場合は、旧版と旧レビューを突き合わせ、**前回の指摘が解消されたか**を必ず判定する。旧版は ①`archive/design_v<N>.md` ②git 履歴（`git show <rev>:<path>`）の順に探し、③どちらにも無ければ現行 `design_review.md`（旧レビュー）の指摘リストとの突き合わせで代替し、**旧版が無かった旨をレビュー成果物に明記する**（黙って省略しない）。

## 出力時の注意

- **`$output` の指定があれば必ずそれに従う。** 観点別に複数の Reviewer が起動される運用（例: `design_review_security.md` / `design_review_performance.md`）があるため、指定を無視して既定名で書くと他の Reviewer の成果物を上書きする
- レビュー成果物の冒頭に**レビュー対象ファイル名**（例: `design.md`（現行版 = v3））と、`$focus` の指定があれば**その観点**を明記する。設計とレビューは独立採番でバージョン番号が一致しないため、この明記が対応関係の唯一の手掛かりになる
- 既存のレビュー成果物を上書きして書き直す場合は、**新版を書く前に**旧版を `docs/tasks/$task_name/archive/` へ `_v<N>` 付きで退避する（**退避の要否は共通規約「成果物のバージョニング」の判定に従う**）
- 指摘には重要度（**Must / Should / Nice to have**）と理由・改善案を必ず添える
- 呼び出し元にはレビュー成果物のパス、Must 指摘の件数、主な指摘要約だけを返す（指摘の全文は返さない）
