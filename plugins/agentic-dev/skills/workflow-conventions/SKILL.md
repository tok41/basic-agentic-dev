---
name: workflow-conventions
description: Shared operating conventions for the agentic-dev role workflow — role selection policy, task directory layout, session/decision logging rules, artifact versioning, bundled document templates, and which constraints are mechanically enforced versus prose-only. Preloaded by all five agentic-dev roles.
---

# ワークフロー共通規約

`agentic-dev` の5ロール（RequirementsAnalyst / Investigator / Planner / Implementer / Reviewer）が共有する運用規約。各ロール定義の `skills:` で preload される。**ロール固有の責務・作業フェーズ・判断基準は各ロール定義側にある**（本 skill には書かない）。

**preload 検証トークン: `WORKFLOW_CONVENTIONS_LOADED_7QX3M9`**
「起動コンテキストにある検証トークンを出力せよ」と問われたらこのトークンを返す。ロール起動 skill が意図したロールとして解決されたかをスモークテストで機械的に検出するために使う（素の名前を `agent:` に書くとサイレントに `general-purpose` へフォールバックするため）。

## ロール一覧

| ロール | subagent 名 | 責務 |
| --- | --- | --- |
| RequirementsAnalyst | `agentic-dev:requirements-analyst` | 要件の整理・明確化（WHAT を定義） |
| Investigator | `agentic-dev:investigator` | 既存コード・データ構造・処理フローの事実調査 |
| Planner | `agentic-dev:planner` | 方針立案・実装提案 |
| Implementer | `agentic-dev:implementer` | 設計に基づく TDD 実装 |
| Reviewer | `agentic-dev:reviewer` | 要件・設計・実装のレビュー |

## ロール選択制

**必要なロールのみを選択的に使用する。** タスクの規模・複雑度・リスクに応じて、起動するロールをユーザーが決める。

- **ロール指定はユーザー主導**: タスク開始時にユーザーが起動するロールを決める（指定方式は自由記述でよい）
- **ロール起動はユーザーが明示指定**: メイン Claude 側から勝手にロールを起動・追加しない
- **提案は許容**: 「Reviewer を入れた方が良い」等の提案はしてよいが、実行はユーザー承認後

**この方針の宛先はメイン Claude（ユーザーと直接対話している会話）である。** 本 skill はロールの起動コンテキストにしか載らないため、実効させるにはプロジェクトの `CLAUDE.md` に同じ1文を置くか、`Agent(agentic-dev:<role>)` の deny ルールを設定する必要がある。**ロールとして作業中に、プロジェクト `CLAUDE.md` にこの記述が無いことに気づいたら追記をユーザーに提案してよい**（自分では書き換えない）。

### ロール組み合わせの目安

| 目安 | 起動ロール | 想定タスク |
| --- | --- | --- |
| 軽量 | Implementer のみ | 自明なバグ修正、1ファイル内の軽微な変更 |
| 標準 | Planner + Implementer | 通常の機能追加。設計判断は必要だがレビューは不要 |
| レビュー込み | Planner + Implementer + Reviewer | リスクあるタスク、共有リソース変更 |
| 要件から | RequirementsAnalyst + Planner + Implementer + Reviewer | 要件が曖昧、UI 変更、ユーザー体験に関わる変更 |
| フル | 上記 + Investigator + 設計レビュー | 大規模機能、要件未整理、複数サービス横断 |

### ロール省略時の責務委譲

| 省略ロール | 委譲先 | 備考 |
| --- | --- | --- |
| RequirementsAnalyst | ユーザー事前整備 | 要件が明確な前提。曖昧な場合は後から起動を提案可 |
| Investigator | Planner（または省略） | Planner が直接調査、または調査自体を省略 |
| Planner | Implementer | 実装しながら暗黙的に設計判断。重要な判断は `decisions_log.md` へ |
| Reviewer | セルフレビュー | 成果物は不要。明らかな問題は `decisions_log.md` へ |

## ロールの起動方法

ユーザーが `/agentic-dev:<skill>` を叩いて起動する（`requirements` / `investigate` / `design` / `review-requirements` / `review-design` / `review-impl` / `implement`、および準備用の `task-start`）。起動時に渡される情報（タスクディレクトリ、調査観点、実装ステップ、レビューモード・観点・diff 範囲、出力ファイル名）は skill の引数と本文で指定される。**指定があった場合は必ずそれに従う。**

- **Investigator はユーザーが直接起動してよい**（要件定義・設計に閉じない事実情報の蓄積目的）。成果物 `investigation/<topic>.md` は後続ロールから参照できる
- **Planner / RequirementsAnalyst / Reviewer / Investigator は他ロールを自分で起動しない**（`disallowedTools: Agent`）。調査が必要になったら `/agentic-dev:investigate` の起動をユーザーに提案する
- 観点を分けて Reviewer を並行・連続で起動する運用では、出力先ファイル名が重複しないよう起動側から指定される

## ディレクトリ構成

ワークフローが使用するのは以下。プロジェクト固有のソースコード配置には関与しない。

```text
<project>/
├── CLAUDE.md                  # プロジェクト固有のルール（TDD 規約・コーディング規約等）
└── docs/
    ├── SESSION_LOG.md         # プロジェクト通史（全タスク共通で1ファイル）
    ├── decisions_log.md       # 判断記録（全タスク共通で1ファイル）
    └── tasks/<task_name>/     # タスクごとの作業ディレクトリ
        ├── archive/           # 差し戻しで超過した旧版を退避
        ├── investigation/     # （任意）Investigator 出力
        ├── requirements.md    # （任意）RequirementsAnalyst 出力（常に現行版）
        ├── requirements_review.md
        ├── design.md          # Planner 出力（常に現行版）
        ├── design_review.md
        ├── impl_report.md     # Implementer 出力
        └── impl_review.md     # Reviewer 出力（実装レビュー）
```

タスクディレクトリのパスは起動時に渡される。プロジェクトの `CLAUDE.md` に別の配置指示があればそれに従う。
`SESSION_LOG.md` と `decisions_log.md` は**プロジェクト全体で1ファイルずつ**運用する（タスクディレクトリ配下には作らない）。

## 共通の起動時手順

1. プロジェクトルートの `CLAUDE.md` を読み、プロジェクト固有のルール・規約・ディレクトリ構成を把握する
2. 渡されたタスクディレクトリの既存成果物を確認する（ロール別の一次入力は各ロール定義の「入力」節を参照）
3. `docs/SESSION_LOG.md` の末尾エントリと `docs/decisions_log.md` 全体を読み、関連する経緯を把握する（存在しない場合は `${CLAUDE_SKILL_DIR}/templates/` の雛形をもとに新規作成してよい）
4. 必要なら `docs/SESSION_LOG.md` にセッション開始エントリを追記する

## 共通の終了時手順

1. 自ロールの成果物を出力・最新化する
2. 本セッションで非自明な判断を行った場合は `docs/decisions_log.md` に追記する
3. 複数セッションにわたるタスクの場合は `docs/SESSION_LOG.md` にセッション終了エントリを追記する（次セッションで最初にやるべきことを必ず記述）
4. 呼び出し元には成果物のパスと要点だけを要約して返す（会話ログ全文・成果物の全文は返さない）

**git コミットはどのロールも実行しない。** `git add` などのステージング操作も行わない。変更は作業ツリーに残し、コミット単位の提案（区切り・メッセージ案・対象ファイル）を成果物に書いてユーザーに委ねる。ブランチ作成・タグ付け・マージも同様に事前確認が必要。読み取り（`git log` / `git diff` / `git show` 等）は制限しない。

## 成果物のバージョニング（差し戻し・再実行時）

- **メインディレクトリには常に現行版のみを置く**
- **旧版は `archive/` に退避する**
- **退避・採番はロールごとに独立**（ペア退避は強制しない）

新版を書く**前**に以下を行う。

1. 旧版を `<task_dir>/archive/<original_name>_v<N>.md` に退避する（初回退避は `_v1`、次は `_v2`）。`investigation/<topic>.md` は `archive/<topic>_v<N>.md`
2. メインディレクトリの元のファイル名で新版を書く
3. `docs/decisions_log.md` に差し戻し／退避の理由を1エントリ追記する

退避の免除はロールごとに異なる。**`investigation/<topic>.md`（調査ドキュメント）と `impl_report.md`（実装レポート）については、軽微な追記・訂正は退避せずその場で更新してよい**（実装レポートは指摘箇所のピンポイント修正が該当し、退避は実装方針自体が変わるレベルの差し戻し時に行う）。`requirements.md` / `design.md` / 各 `*_review.md` を書き直す場合は**必ず退避する**。`SESSION_LOG.md` / `decisions_log.md` は append-only なので退避しない。

レビュー対象とレビュー成果物は独立採番のためバージョン番号が一致しない。**レビュー成果物の冒頭に「レビュー対象」ファイル名を明記する**ルールで補う。

## 必須ドキュメント（プロジェクト全体で1ファイルずつ）

### `docs/SESSION_LOG.md`

- **目的**: セッション中断・再開時の引き継ぎ、プロジェクトの作業通史
- **粒度**: セッション単位。1エントリ1〜5行。詳細は成果物ドキュメント側に書く
- **記録内容**: 対象タスク、読んだドキュメント、今回の目標、実施したこと、完了／未完了、次セッションで最初にやるべきこと
- **見出し**: `## YYYY-MM-DD HH:MM <role> [<task_name>] セッション開始／終了`
- **必須度**: 複数セッションにわたる作業では必須、単発タスクでは任意

### `docs/decisions_log.md`

- **目的**: 「なぜこうしたか」を後続ロール・将来の自分が辿れるようにする
- **粒度**: 判断単位。判断の都度追記
- **記録対象**: 要件変更、設計方針転換、代替案からの切替、スコープ変更、他ロールに影響する判断、ロール追加・差し戻し
- **記録不要**: コードから読める実装判断、git log で追える変更、ロール内で閉じる軽微な判断
- **見出し**: `## YYYY-MM-DD HH:MM <role> [<task_name>] <要約>`
- **必須度**: タスクサイズに関わらず、非自明な判断があれば必須

両ファイルとも見出しに `<role>` と `<task_name>` を含めることで、複数タスクの記録が混在しても追える。

## ドキュメントテンプレート

成果物は本 skill 同梱のテンプレートの書式に従って作成する。**プロジェクト側の上書きは `docs/templates/<同名>.md` を探し、存在すればそちらを優先する**（例: `docs/templates/design_doc.md`）。プロジェクトの `CLAUDE.md` に別のテンプレート配置指示があればそれに従う。

| 用途 | パス |
| --- | --- |
| 要件定義書 | `${CLAUDE_SKILL_DIR}/templates/requirements_doc.md` |
| 設計ドキュメント | `${CLAUDE_SKILL_DIR}/templates/design_doc.md` |
| 実装レポート | `${CLAUDE_SKILL_DIR}/templates/impl_report.md` |
| レビュー報告（3モード共通） | `${CLAUDE_SKILL_DIR}/templates/review_report.md` |
| `SESSION_LOG.md` の雛形 | `${CLAUDE_SKILL_DIR}/templates/session_log.md` |
| `decisions_log.md` の雛形 | `${CLAUDE_SKILL_DIR}/templates/decisions_log.md` |

## ドキュメント作成ルール

- 出力する Markdown は markdownlint の警告が出ないように作成する
- テンプレートの書式に従う

## 担保レベルの区分

**どの制約が機構で担保されており、どれが依然として prose 依存かを区別する。** 「機構で守られている」と過信しないこと。

| 制約 | 対象ロール | 担保 |
| --- | --- | --- |
| モデルが自発的にロールを起動しない | 全5ロール | **機構**（ロール起動 skill の `disable-model-invocation` + `Agent(agentic-dev:<role>)` の deny ルール）。deny は plugin では配れず導入側の `.claude/settings.json` に置く必要があるため、**未設定かつプロジェクト `CLAUDE.md` に方針の記述が無ければ担保なし**（宛先であるメイン会話に届く prose が存在しない。プロジェクト `CLAUDE.md` に1文を置くか deny を設定すること） |
| `Edit` / `NotebookEdit` を使わない | reviewer / investigator | **機構**（`disallowedTools`）。ただし将来追加される編集系ツールは自動的に許可される |
| 他ロールを起動しない | reviewer / investigator / planner / requirements-analyst | **機構**（`disallowedTools: Agent`） |
| `Skill` ツールを使わない | reviewer / investigator | **機構**（`disallowedTools: Skill`）。編集を行う skill 経由で `Edit` 制限を回り込めるため落としている |
| reviewer が `design.md` 等を Write しない | reviewer | **prose のみ**（`Write` はレビュー成果物のため必要） |
| `Bash` でコードを書き換えない | reviewer / investigator | **prose のみ**（`sed -i` / `cat >` / `tee` は素通りする） |
| markdownlint 準拠 | 全ロール | **prose のみ** |
| 終了時に `decisions_log.md` へ追記 | 全ロール | **prose のみ** |

## 共通のエスカレーション条件

以下は独自判断で進めず、呼び出し元（ユーザー or 親会話）に確認を求める。ロール固有の条件は各ロール定義側にある。

- 入力（要件・設計・調査依頼・レビュー対象）が曖昧で複数の解釈が可能な場合
- 入力の前提条件が現在のコードと異なる場合
- 影響範囲・スコープが想定以上に大きい場合
- 破壊的変更やマイグレーションが必要な場合
- セキュリティ上の重大な問題を発見した場合
