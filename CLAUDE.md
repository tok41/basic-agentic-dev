# プロジェクト運用ガイド

このプロジェクトでは Claude Code のネイティブ subagent 機能を使ったロール分担で開発を進める。
ロール定義の**ソース・オブ・トゥルース**はこのリポジトリの `agents/` 配下にあり、`~/.claude/agents/<name>.md` には同じ内容を**コピー**して配置することで Claude Code から user-level subagent として有効化される。
本ドキュメントは**このプロジェクトでの運用方針（いつ起動するか・どう連携するか）**のみを扱う。

## ディレクトリ構成

```text
<project>/
├── CLAUDE.md              # 本ドキュメント
├── README.md
├── agents/                # subagent 定義の実体（git 管理対象）
│   ├── planner.md
│   ├── implementer.md
│   ├── reviewer.md
│   ├── investigator.md
│   └── requirements-analyst.md
├── docs/
│   ├── templates/         # ドキュメントテンプレート（git 管理対象）
│   ├── SESSION_LOG.md     # プロジェクト通史（gitignore）
│   ├── decisions_log.md   # プロジェクト通史（gitignore）
│   └── tasks/             # タスクごとの作業ディレクトリ（gitignore）
│       └── <task_name>/
│           ├── design.md
│           ├── design_review.md
│           ├── impl_report.md
│           ├── impl_review.md
│           ├── investigation/
│           └── archive/
└── .gitignore
```

`agents/` と `docs/templates/` はワークフローを構成する**ツールキット**として git 管理する。
`docs/SESSION_LOG.md`, `docs/decisions_log.md`, `docs/tasks/` はプロジェクト固有の作業実績なので gitignore する（このリポジトリ自身はワークフロー定義の置き場であり、個別タスクの実績を蓄える場所ではないため）。

> このワークフローを**他のプロジェクトに採用する**場合は、`docs/tasks/` を git 管理する運用も自然（ADR のように設計判断を残す価値が大きい）。プロジェクトごとに方針を決めてよい。

## ロール一覧

| ロール | subagent 名 | 責務 |
| --- | --- | --- |
| RequirementsAnalyst（要件定義者） | `requirements-analyst` | 要件の整理・明確化（WHAT を定義） |
| Investigator（調査者） | `investigator` | 既存コード・データ構造・処理フローの事実調査 |
| Planner（設計者） | `planner` | 方針立案・実装提案（必要なら自分でも調査する） |
| Implementer（実装者） | `implementer` | 設計に基づく TDD 実装 |
| Reviewer（レビュワー） | `reviewer` | 要件・設計・実装のレビュー（Read-only） |

各 subagent の詳細な責務・入出力・判断基準は `~/.claude/agents/<name>.md` のシステムプロンプトに記述されている。本ファイルでは重複させない。

## ロール選択制

本プロジェクトのワークフローは「**必要なロールのみを選択的に使用する**」**ロール選択制**で運用する。
タスクの規模・複雑度・リスクに応じて、起動するロールをユーザーが決める。

### 基本方針

- **ロール指定はユーザー主導**: タスク開始時にユーザーが起動するロールを決め、Claude に伝える
- **指定方式は自由記述**: 「軽く実装だけで」「Planner と Implementer で」など自然文で構わない
- **ロール起動はユーザーが明示指定**: メイン Claude 側から勝手にロール（subagent）を起動・追加しない
- **メイン Claude からの提案は許容**: 作業中に「Reviewer を入れた方が良い」等の提案はしてよいが、実行はユーザー承認後

### 参考: ロール組み合わせの目安

| 目安 | 起動ロール | 想定タスク |
| --- | --- | --- |
| 軽量 | Implementer のみ | 自明なバグ修正、typo 修正、1ファイル内の軽微な変更 |
| 標準 | Planner + Implementer | 通常の機能追加、設計判断は必要だがレビューは不要 |
| レビュー込み | Planner + Implementer + Reviewer | リスクあるタスク、共有リソース変更 |
| 要件から | RequirementsAnalyst + Planner + Implementer + Reviewer | 要件が曖昧、UI 変更、ユーザー体験に関わる変更 |
| フル | RequirementsAnalyst + Investigator + Planner + Reviewer + Implementer + Reviewer | 大規模機能、要件未整理、複数サービス横断 |

### ロール省略時の責務委譲

| 省略ロール | 委譲先 | 備考 |
| --- | --- | --- |
| RequirementsAnalyst | ユーザー事前整備 | タスク依頼時点で要件が明確な前提。曖昧な場合は後から起動を提案可 |
| Investigator | Planner（または省略） | Planner が直接調査、または調査自体を省略 |
| Planner | Implementer | Implementer が実装しながら暗黙的に設計判断。重要な判断は `decisions_log.md` に記録 |
| Reviewer | セルフレビュー | 成果物は不要。明らかな問題を発見したら `decisions_log.md` に記録 |

## ワークフロー（フルセット時）

```text
0a. (任意) RequirementsAnalyst: 要件の整理・明確化 → requirements.md
        ↓
0b. (任意) Investigator: 既存コード調査 → investigation/<topic>.md
        ↓ （必要なら 0a へ戻り要件を改訂）
1. Planner: 要件・調査結果を参照 → 方針立案 → design.md
       ↓
2. Reviewer（設計レビュー）: design.md の妥当性検証 → design_review.md
       ↓
3. ユーザー: 設計承認 or 差し戻し
       ↓
4. Implementer: TDD で実装 → impl_report.md
       ↓
5. Reviewer（実装レビュー）: コード品質・設計整合性検証 → impl_review.md
       ↓
6. ユーザー: 最終確認・マージ
```

要件定義が行われた場合、Planner への切替前に Reviewer（要件レビューモード）による要件レビューを挟むことがある。起動順序はユーザー裁量で変更可能（例: Investigator を先に走らせてから RequirementsAnalyst を起動）。

## subagent の起動方法

メイン Claude（このプロジェクトでユーザーと対話している会話）が、`Agent` ツール経由で subagent（`requirements-analyst` / `planner` / `implementer` / `reviewer` / `investigator`）を起動する。

- subagent の会話ログはコンテキストに取り込まず、出力ドキュメント（`requirements.md`, `design.md`, `impl_report.md`, `*_review.md`, `investigation/<topic>.md` 等）のみを参照する
- 起動時は subagent に**タスクディレクトリのパス**と、必要に応じて以下を渡す:
  - 要件ヒアリングの背景・既知の制約（RequirementsAnalyst）
  - 調査観点（Investigator）
  - 設計／実装ステップの指定（Planner / Implementer）
  - レビュー範囲・対象 diff 範囲（Reviewer）
- subagent が複数必要な場合は、観点を分けて並行または連続で起動してよい（例: セキュリティ観点と UX 観点で Reviewer を 2 並列）。出力先ファイル名は重複しないよう事前に指示する（例: `design_review_security.md`, `design_review_performance.md`）

### Investigator のユーザー直接起動

Investigator は要件定義・設計に閉じない事実情報の蓄積目的で、ユーザーが直接（メイン Claude 経由ではなく）起動してもよい。成果物は `investigation/<topic>.md` として残るので、後続のロールから参照可能。

## タスクディレクトリ構成

各タスクの**成果物**は `docs/tasks/<task_name>/` 配下にまとめる。

```text
docs/tasks/<task_name>/
├── archive/              # 差し戻しで超過した旧版を退避
│   ├── design_v1.md
│   ├── design_review_v1.md
│   └── ...
├── investigation/        # （任意）Investigator 出力
│   ├── <topic_a>.md
│   └── <topic_b>.md
├── requirements.md       # （任意）RequirementsAnalyst 出力（常に現行版）
├── requirements_review.md # （任意）Reviewer 出力（要件レビュー）
├── design.md             # Planner 出力（常に現行版）
├── design_review.md      # Reviewer 出力（設計レビュー）
├── impl_report.md        # Implementer 出力
└── impl_review.md        # Reviewer 出力（実装レビュー）
```

`SESSION_LOG.md` と `decisions_log.md` は**プロジェクト全体で1ファイルずつ**運用するため、各タスクディレクトリには含めない（次節参照）。

## 必須ドキュメント（プロジェクト全体）

### `docs/SESSION_LOG.md`

- **配置**: プロジェクト共有（全タスクで同じ1ファイル）
- **目的**: セッション中断・再開時の引き継ぎ、プロジェクトの作業通史
- **粒度**: セッション単位。1エントリ1〜5行
- **更新タイミング**: セッション開始時と終了時に作業ロールが追記
- **記録内容**: 対象タスク、読んだドキュメント、今回の目標、実施したこと、完了／未完了、次セッションで最初にやるべきこと
- **エントリ見出し**: `## YYYY-MM-DD HH:MM <role> [<task_name>] セッション開始／終了`
- **必須度**: 複数セッションにわたる作業では必須、単発タスクでは任意

### `docs/decisions_log.md`

- **配置**: プロジェクト共有（全タスクで同じ1ファイル）
- **目的**: 「なぜこうしたか」を後続ロール・将来の自分が辿れるようにする
- **粒度**: 判断単位。判断の都度追記
- **更新タイミング**: 非自明な判断が発生した時点で、判断を行ったロールが追記
- **記録対象**: 要件変更、設計方針転換、代替案からの切替、スコープ変更、他ロールに影響する判断、ロール追加・差し戻し
- **記録不要**: コードから読める実装判断、git log で追える変更、ロール内で閉じる軽微な判断
- **エントリ見出し**: `## YYYY-MM-DD HH:MM <role> [<task_name>] <要約>`
- **必須度**: タスクサイズに関わらず、非自明な判断があれば必須

両ファイルともエントリ見出しに `<role>` と `<task_name>` を含めることで、複数タスクの記録が混在しても視覚的に追える。

## 差し戻し／再レビューのバージョニングルール

旧版の混在を防ぐため、以下のルールで運用する。

- **メインディレクトリには常に現行版のみ**
- **旧版は `archive/` に退避**
- **退避・採番はロールごとに独立**（ペア退避は強制しない）

退避手順:

1. 新版を書く**前**に旧版を `archive/<original_name>_v<N>.md` に退避（初回退避は `_v1`、次は `_v2`）
2. 退避後、メインディレクトリの元ファイル名で新版を書く
3. `decisions_log.md` に差し戻し／退避のエントリを追記

各成果物の退避責務（誰が退避するか）は対応する subagent のシステムプロンプトに記述されている。`SESSION_LOG.md` / `decisions_log.md` は append-only なので退避しない。

### レビュー番号の整合性

`design.md` と `design_review.md` は独立採番のためバージョン番号が一致しない。
**レビュー成果物には冒頭で「レビュー対象」ファイル名を明記する**ルールで補う（詳細は `reviewer` subagent のシステムプロンプト参照）。

## 要件と設計のスコープ境界

`requirements.md` と `design.md` の役割分担を明確にするため、以下の原則で振り分ける。

### 原則

- **要件 = ユーザー／ステークホルダーから見える WHAT**（外から見た挙動・制約）
- **設計 = 開発者の関心事である HOW**（内部構造・実装方針）
- 判断に迷ったら「ユーザーと合意すべき内容」= 要件、「開発チーム内で決める内容」= 設計

### 振り分け指針

`requirements.md` に含めるもの:

- 機能要件 / 非機能要件 / 制約条件 / 受け入れ基準
- ユーザーシナリオ・ユースケース
- 外部から見える画面仕様、公開 API の I/F 契約
- ビジネスロジック上のデータ項目（概念レベル）

`design.md` に含めるもの:

- アーキテクチャ・コンポーネント構成 / 内部 API・関数設計
- DB スキーマ・データモデル（実装レベル）/ 画面コンポーネントの実装設計
- 処理フロー・状態遷移（実装レベル）/ エラーハンドリング戦略
- 使用ライブラリ選定 / パフォーマンス最適化方針

### グレーゾーンの例

| 項目 | 振り分け | 理由 |
| --- | --- | --- |
| 画面レイアウト（ワイヤーフレーム） | 要件 | ユーザー体験の要件 |
| UI コンポーネントの分解 | 設計 | 実装詳細 |
| ステータスの状態遷移図（業務上） | 要件 | 業務ルール |
| 実装上のステート管理設計 | 設計 | 内部実装 |
| 公開 REST API の I/F | 要件 | 外部契約 |
| 内部サービス間通信の I/F | 設計 | 実装詳細 |
| レスポンスタイムの SLA | 要件 | 非機能要件 |
| DB インデックス設計 | 設計 | 実装手段 |

両方に関わる内容は、要件側に「〜が可能であること」と要求として書き、設計側に「どう実現するか」を書く。

## ドキュメントテンプレート

ドキュメント作成時は `docs/templates/` の書式に従う:

- `requirements_doc.md` — RequirementsAnalyst 用
- `design_doc.md` — Planner 用
- `impl_report.md` — Implementer 用
- `review_report.md` — Reviewer 用（要件／設計／実装の3モード共通）
- `session_log.md` — `docs/SESSION_LOG.md` の雛形
- `decisions_log.md` — `docs/decisions_log.md` の雛形

## ドキュメント作成ルール

- 出力する Markdown ドキュメントは markdownlint の警告が出ないように作成する
- テンプレートの書式に従う

## ロール定義の編集と他環境への展開

ロール定義のソースは本リポジトリの `agents/<name>.md`。`~/.claude/agents/<name>.md` には同じ内容のコピーを置く運用とする。

**編集の手順**:

1. 本リポジトリの `agents/<name>.md` を編集する（ソースを直す）
2. `~/.claude/agents/` に反映する:

   ```bash
   ./scripts/sync-agents.sh
   ```

   このスクリプトは `agents/*.md` を `~/.claude/agents/` にコピーする。差分のあるファイルだけ表示するので、何が更新されたか見える。
3. リポジトリの変更を git にコミットする

> **注意**: `~/.claude/agents/<name>.md` を直接編集してはいけない（ソースとずれて運用が崩れる）。修正は必ずリポジトリ側 → `sync-agents.sh` の順に行う。

**他のマシン／環境への初期展開**もリポジトリを clone した上で同じスクリプトを実行するだけ:

```bash
git clone <this-repo> && cd <this-repo>
./scripts/sync-agents.sh
```

`CLAUDE_AGENTS_DIR` 環境変数で配置先を上書きできる（例: project-level `.claude/agents/` に置きたい場合）。

```bash
CLAUDE_AGENTS_DIR=./.claude/agents ./scripts/sync-agents.sh
```

## プロジェクト固有の振る舞いを上書きしたい場合

特定プロジェクトでだけロール挙動を変えたい場合は、そのプロジェクトの `.claude/agents/<name>.md` に上書き版を置く（シンボリックリンクではなく実体ファイル）。Claude Code は project-level の subagent を user-level よりも優先して読み込むため、user-level（このリポジトリ由来）の定義が無効化される。
