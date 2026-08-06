---
name: design
description: Launch the Planner role to design the implementation approach for a task, producing design.md with alternatives, risks, and ordered implementation steps. Use after requirements are clear and before implementation. Also use to revise a design after a design review. User-invoked only.
disable-model-invocation: true
arguments: [task_name, focus]
argument-hint: "<task_name> [focus]"
context: fork
agent: agentic-dev:planner
background: false
---

# Planner の起動

対象タスクディレクトリ: `docs/tasks/$task_name/`（プロジェクトの `CLAUDE.md` に別の配置指示があればそれに従う）
出力先: `docs/tasks/$task_name/design.md`

- **設計の焦点（focus）**: `$focus`
- `$focus` が空の場合は焦点の指定なしとして扱い、タスク全体を対象に通常の設計を行う
- `$focus` に「特定モジュールに絞る」「実装ステップの分割方針」「この代替案も比較する」等の指定があれば**必ずそれに従う**

`$task_name` が空の場合は作業を始めず、タスク名をユーザーに確認する。

## 入力

`requirements.md` / `investigation/*.md` があれば一次入力として使う。
`design.md` の旧版と `design_review.md` があれば差し戻し改訂であり、**新版を書く前に**旧版を `docs/tasks/$task_name/archive/design_v<N>.md` へ退避する（**退避の要否は共通規約「成果物のバージョニング」の判定に従う**）。旧版は `archive/` に無ければ git 履歴から取得し、レビュー指摘への対応状況を新版に明記する。

調査が不足している場合、調査量が小さければ自分で調べる。大きい場合は `/agentic-dev:investigate <task_name> <topic> <focus>` の起動をユーザーに提案する（自分では他ロールを起動しない）。

## 実装ステップの書き方

`design.md` の実装ステップは、後で `/agentic-dev:implement <task_name> <step>` の `step` 引数で**個別に名指しできる粒度**で番号を振る（例: 「Step 3: ...」）。1ステップ = 1コミット = ロールバック単位を基本とし、各ステップにロールバック手順を書く。

## 要件と設計のスコープ境界

**設計 = 開発者の関心事である HOW**（内部構造・実装方針）。**要件 = ユーザー／ステークホルダーから見える WHAT**。
判断に迷ったら「**開発チーム内で決める内容**」= 設計、「**ユーザーと合意すべき内容**」= 要件。

`design.md` に含めるもの:

- アーキテクチャ・コンポーネント構成 / 内部 API・関数設計
- DB スキーマ・データモデル（実装レベル）/ 画面コンポーネントの実装設計
- 処理フロー・状態遷移（実装レベル）/ エラーハンドリング戦略
- 使用ライブラリ選定 / パフォーマンス最適化方針

グレーゾーンは以下のように振り分ける（設計側に入るもの）。

| 項目 | 理由 |
| --- | --- |
| UI コンポーネントの分解 | 実装詳細 |
| 実装上のステート管理設計 | 内部実装 |
| 内部サービス間通信の I/F | 実装詳細 |
| DB インデックス設計 | 実装手段 |

対になる「画面レイアウト（ワイヤーフレーム）/ 業務上の状態遷移図 / 公開 REST API の I/F / レスポンスタイムの SLA」は要件側である。
**要件側に「〜が可能であること」と書かれた要求に対し、設計はそれをどう実現するかを書く。** 要件そのものを設計ドキュメントで作り変えない。要件の追加・変更が必要だと判断したら、勝手に決めずユーザーに確認する（必要なら `/agentic-dev:requirements` の起動を提案する）。
