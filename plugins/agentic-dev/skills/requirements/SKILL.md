---
name: requirements
description: Launch the RequirementsAnalyst role to clarify and document the requirements (the WHAT) for a task, producing requirements.md in the task directory. Use when requirements are ambiguous, UX is involved, or acceptance criteria are undefined. User-invoked only.
disable-model-invocation: true
arguments: [task_name]
argument-hint: "<task_name>"
context: fork
agent: agentic-dev:requirements-analyst
background: false
---

# RequirementsAnalyst の起動

対象タスクディレクトリ: `docs/tasks/$task_name/`（プロジェクトの `CLAUDE.md` に別の配置指示があればそれに従う）
出力先: `docs/tasks/$task_name/requirements.md`

`$task_name` が空の場合は作業を始めず、タスク名をユーザーに確認する。

## ヒアリングの背景・既知の制約の集め方

背景は引数では渡されない。**以下を自分で読んで把握し、それでも足りない部分をユーザーにヒアリングする**（ヒアリング自体が本ロールの一次職務）。

1. プロジェクトの `CLAUDE.md`（プロジェクト固有のルール・制約）
2. `docs/tasks/$task_name/investigation/*.md`（あれば既知の技術的制約の一次情報）
3. `docs/tasks/$task_name/requirements.md` の旧版と `requirements_review.md`（差し戻し改訂時の一次入力。旧版は新版を書く前に `archive/requirements_v<N>.md` へ退避する（**退避の要否は共通規約「成果物のバージョニング」の判定に従う**）。旧版は `archive/` または git 履歴から読む）
4. `docs/HANDOVER.md`（生きている申し送り。起動時の必読対象）、`docs/decisions_log.md` と `docs/SESSION_LOG.md` の末尾エントリ（過去の判断・経緯）
5. この skill の起動時にユーザーが会話で添えた説明

曖昧な点を推測で埋めず、確認事項として残すか、その場でユーザーに問う。

## 要件と設計のスコープ境界

**要件 = ユーザー／ステークホルダーから見える WHAT**（外から見た挙動・制約）。**設計 = 開発者の関心事である HOW**（内部構造・実装方針）。
判断に迷ったら「**ユーザーと合意すべき内容**」= 要件、「**開発チーム内で決める内容**」= 設計。

`requirements.md` に含めるもの:

- 機能要件 / 非機能要件 / 制約条件 / 受け入れ基準
- ユーザーシナリオ・ユースケース
- 外部から見える画面仕様、公開 API の I/F 契約
- ビジネスロジック上のデータ項目（概念レベル）

アーキテクチャ・内部 API・DB スキーマ・処理フロー（実装レベル）・使用ライブラリ選定・エラーハンドリング戦略・最適化方針は**書かない**（Planner の `design.md` 側）。

グレーゾーンは以下のように振り分ける（要件側に入るもの）。

| 項目 | 理由 |
| --- | --- |
| 画面レイアウト（ワイヤーフレーム） | ユーザー体験の要件 |
| ステータスの状態遷移図（業務上） | 業務ルール |
| 公開 REST API の I/F | 外部契約 |
| レスポンスタイムの SLA | 非機能要件 |

対になる「UI コンポーネントの分解 / 実装上のステート管理設計 / 内部サービス間通信の I/F / DB インデックス設計」は設計側である。
**両方に関わる内容は、要件側に「〜が可能であること」と要求として書き、実現手段は設計に委ねる。**
