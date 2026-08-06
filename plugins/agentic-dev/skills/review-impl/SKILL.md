---
name: review-impl
description: Launch the Reviewer role locked to implementation-review mode. Reviews the code diff against design.md and impl_report.md for design conformance, code and test quality, security, performance, unintended side effects, and missing inline rationale where removing or moving something would break things, then writes a review report. Takes an optional diff range. User-invoked only.
disable-model-invocation: true
arguments: [task_name, diff_range, focus, output]
argument-hint: "<task_name> [diff_range] [focus] [output_filename]"
context: fork
agent: agentic-dev:reviewer
background: false
---

# Reviewer の起動（実装レビューモード）

`docs/tasks/$task_name/` を対象に、**実装レビューモードで**レビューせよ。

**モードは固定である。レビューモードの自動選択は行わない。** 本 skill でのレビュー対象は実装（コード差分）であり、`design.md` と `impl_report.md` は判定基準としての入力である。

- **レビュー対象**: 実際のコード差分 + `docs/tasks/$task_name/impl_report.md`。設計との整合性を見るため `design.md`（および `design_review.md`）を判定基準として読む
- **レビュー観点（focus）**: `$focus`（空なら実装レビューモードの全観点）
- **出力先**: `docs/tasks/$task_name/$output`（`$output` が空なら `impl_review.md`）

**引数は位置指定であり、途中の `diff_range` / `focus` を飛ばして後ろの引数だけを渡すことはできない**（飛ばすには `""` で埋める）。したがって **`$diff_range` が diff 範囲の形（`..` を含む・コミット SHA・ブランチ名・パス）に見えない場合、または `$focus` が `.md` で終わる／ファイル名らしい1語だけの場合は引数のずれを疑い、レビューを始める前にユーザーに確認する**（既定名で書くと他の Reviewer の成果物を上書きしうる）。

`$task_name` が空の場合はレビューを始めず、タスク名をユーザーに確認する。
`impl_report.md` が存在しない場合は、他の成果物で代替せず呼び出し元に確認する（実装レビューの主対象は diff だが、レポート不在は Implementer の未完了を意味しうる）。

## 対象 diff 範囲

- **`$diff_range` の指定があれば必ずそれに従う**（例: `abc123..HEAD`、`experimental...HEAD`、`main..HEAD`、特定パスのみ）
- `$diff_range` が空の場合は以下の順で決定する
  1. プロジェクトの `CLAUDE.md` にレビュー diff スコープの定義があればそれに従う
  2. なければ派生元ブランチからの差分とする。`git merge-base` で分岐点を求め（例: `git merge-base main HEAD`、既定ブランチが `main` でなければ `git symbolic-ref refs/remotes/origin/HEAD` 等で確認する）、その結果を起点に `<merge-base>..HEAD` を使う
  3. `git merge-base` が解決できない場合は範囲を推測せず、呼び出し元に確認する
- 差し戻し後の再レビューでは、前回レビュー時のコミット以降（`<前回のコミット>..HEAD`）を `$diff_range` で指定してもらうのが望ましい
- **実際にレビューした diff 範囲を、レビュー成果物冒頭の「レビュー対象 diff 範囲」欄に必ず明記する**（どう決定したかも1行で添える）

## diff の読み方（二段構え）

**diff 全文を一度に読み込まない。** 巨大な差分でコンテキストを使い切ると、肝心の箇所を精査できなくなる。

1. まず `git diff --stat <range>` で規模と変更ファイルの一覧を把握する
2. 変更の性質を掴むため必要なら `git diff --stat` の結果に基づきファイル単位で絞り、`git diff <range> -- <path>` や `Read` で**指摘の判断に必要な範囲だけ**を読む
3. 差分が大きく全体を精査できない場合は、精査した範囲と精査していない範囲をレビュー成果物に明記する（「見ていない」ことを黙って隠さない）

## 出力時の注意

- **`$output` の指定があれば必ずそれに従う。** 観点別に複数の Reviewer が起動される運用があるため、指定を無視して既定名で書くと他の Reviewer の成果物を上書きする
- レビュー成果物の冒頭に**レビュー対象**（`impl_report.md` の版、diff 範囲）と、`$focus` の指定があれば**その観点**を明記する
- 既存のレビュー成果物を上書きして書き直す場合は、**新版を書く前に**旧版を `docs/tasks/$task_name/archive/` へ `_v<N>` 付きで退避する（**退避の要否は共通規約「成果物のバージョニング」の判定に従う**）
- 指摘には重要度（**Must / Should / Nice to have**）と理由・改善案を必ず添える
- コードや `impl_report.md` を修正してはならない（Read-only ロール）。修正は Implementer の仕事である
- 呼び出し元にはレビュー成果物のパス、Must 指摘の件数、主な指摘要約だけを返す（指摘の全文は返さない）
