---
name: investigate
description: Launch the Investigator role for a focused fact-finding investigation of existing code, data structures, or processing flows. Writes investigation/<topic>.md in the task directory. Facts only, no design proposals. User-invoked only.
disable-model-invocation: true
arguments: [task_name, topic, focus]
argument-hint: "<task_name> <topic> [focus]"
context: fork
agent: agentic-dev:investigator
background: false
---

# Investigator の起動

対象タスクディレクトリ: `docs/tasks/$task_name/`（プロジェクトの `CLAUDE.md` に別の配置指示があればそれに従う）

- **調査観点（focus）**: `$focus`
- **トピック名（topic）**: `$topic`
- **出力先**: `docs/tasks/$task_name/investigation/$topic.md`

## 引数が空のときの扱い

- `$task_name` が空: 作業を始めずタスク名をユーザーに確認する
- `$topic` が空: 出力ファイル名を決められないため、`$focus` から適切な `kebab-case` のトピック名を提案し、**ユーザーの了承を得てから**書き出す
- `$focus` が空: 調査観点が特定できない依頼を推測で進めない。**調査を始める前に**「何を明らかにしたいのか」をユーザーに確認する（この skill が渡す指定は `topic` と `focus` の2つだけであり、`focus` が無いと網羅的な棚卸しになって成果物が使えなくなる）

`$focus` に複数の観点が含まれる場合も、出力は `$topic` の1ファイルにまとめる。観点ごとにファイルを分けたい場合はトピックを変えて skill を再度起動してもらう（`$topic` が異なれば上書き事故は起きない）。

## 手順

1. `docs/tasks/$task_name/investigation/$topic.md` が既に存在するか確認する。存在し、かつ書き直す場合は**新版を書く前に**旧版を `docs/tasks/$task_name/archive/` へ `<topic>_v<N>.md` という名前で退避する（`<topic>` は `$topic`、初回退避は `_v1`。**退避の要否は共通規約「成果物のバージョニング」の判定に従う**）（軽微な追記・訂正は退避せずその場で更新してよい）
2. `$focus` の観点に対してコードを読み、**事実のみ**を整理する。設計提案・改善案・推測は書かない
3. 記述には必ず該当コードのファイルパスと行番号を添える
4. 出力後、呼び出し元には出力ファイルのパスと主要な事実だけを要約して返す（調査の全文は返さない）

網羅性よりも `$focus` に対する正確さを優先する。`$focus` の範囲外で重大な問題を見つけた場合は、事実として報告し対処は提案しない。
