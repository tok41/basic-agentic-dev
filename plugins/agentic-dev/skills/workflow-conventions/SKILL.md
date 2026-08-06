---
name: workflow-conventions
description: Shared operating conventions for the agentic-dev role workflow — role selection policy, task directory layout, session/decision logging rules, artifact versioning, the three-layer record policy (which records stay under git — decision summaries and the handover file), bundled document templates, and which constraints are mechanically enforced versus prose-only. Preloaded by all five agentic-dev roles.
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

- **ロール指定はユーザー主導で、ロール起動はユーザーが明示指定する**: タスク開始時にユーザーが起動するロールを決め（指定方式は自由記述でよい）、メイン Claude 側から勝手にロールを起動・追加しない。「Reviewer を入れた方が良い」等の提案はしてよいが、実行はユーザー承認後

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
    ├── HANDOVER.md            # 申し送り（git 管理対象・起動時に必読）
    ├── summaries/<task_name>.md   # 決定サマリ（git 管理対象）
    └── tasks/<task_name>/     # タスクごとの作業ディレクトリ
        ├── archive/           # 旧版の退避先（gitignore 下では必須。後述）
        ├── investigation/     # （任意）Investigator 出力
        ├── requirements.md    # （任意）RequirementsAnalyst 出力（常に現行版）
        ├── requirements_review.md
        ├── design.md          # Planner 出力（常に現行版）
        ├── design_review.md
        ├── impl_report.md     # Implementer 出力
        └── impl_review.md     # Reviewer 出力（実装レビュー）
```

タスクディレクトリのパスは起動時に渡される。プロジェクトの `CLAUDE.md` に別の配置指示があればそれに従う。
`SESSION_LOG.md` / `decisions_log.md` / `HANDOVER.md` は**プロジェクト全体で1ファイルずつ**運用する（タスクディレクトリ配下には作らない）。

## 共通の起動時手順

1. プロジェクトルートの `CLAUDE.md` を読み、プロジェクト固有のルール・規約・ディレクトリ構成を把握する
2. 渡されたタスクディレクトリの既存成果物を確認する（ロール別の一次入力は各ロール定義の「入力」節を参照）
3. `docs/HANDOVER.md`（申し送り）**全体**と `docs/SESSION_LOG.md` の末尾エントリを読む
4. `docs/decisions_log.md` は**全体ではなく**、`<task_name>` で grep した該当エントリ + 直近10エントリ程度を読む（ここで落ちた恒久的な内容は `HANDOVER.md` から決定サマリ `docs/summaries/<task_name>.md` へ辿る）
5. 上記が不在の場合、**読むだけなら不在のまま進めてよい**。**追記する責務のあるロールが**、追記が必要になった時点で `${CLAUDE_SKILL_DIR}/templates/` の雛形から新規作成する（`docs/HANDOVER.md` の作成は `/agentic-dev:task-start` も行う）
6. 必要なら `docs/SESSION_LOG.md` にセッション開始エントリを追記する

## 共通の終了時手順

1. 自ロールの成果物を出力・最新化する
2. 本セッションで非自明な判断を行った場合は `docs/decisions_log.md` に追記する
3. **成果物を書く4ロールは、恒久的な価値を持つ判断・検証結果を `docs/summaries/<task_name>.md` の該当見出しへ、未解決事項を `docs/HANDOVER.md` へ追記し、自分が解決した申し送りを削除する**（後述「記録の3層と git 管理方針」を参照）
4. 複数セッションにわたるタスクの場合は `docs/SESSION_LOG.md` にセッション終了エントリを追記する（次セッションで最初にやるべきことを必ず記述）
5. 呼び出し元には成果物のパスと要点だけを要約して返す（会話ログ全文・成果物の全文は返さない）

**git コミットはどのロールも実行しない。** `git add` などのステージング操作も行わない。変更は作業ツリーに残し、コミット単位の提案（区切り・メッセージ案・対象ファイル）を成果物に書いてユーザーに委ねる。ブランチ作成・タグ付け・マージも同様に事前確認が必要。読み取り（`git log` / `git diff` / `git show` 等）は制限しない。**メッセージ案は git 管理対象外の文書だけで定義された ID に依存させず、内容が一文で分かる形にする**（ID を使う場合は決定サマリに定義を置く）。実際に打たれるコミットへの強制力は無い。

## 成果物のバージョニング（差し戻し・再実行時）

- **メインディレクトリには常に現行版のみを置く**
- **既定は退避する。省けるのは「旧版が既に git 履歴にある」場合だけである。** 判定は2段 — (1) `git check-ignore -q <task_dir>`（渡されたタスクディレクトリ。既定では `docs/tasks/<task_name>/`）が **exit 0（gitignore されている）なら退避必須**、**exit 128 等（git リポジトリでない・判定不能）も必須側に倒す** (2) exit 1（追跡されている）の場合のみ `git log -1 -- <旧版のパス>` を実行し、**出力が空（＝未コミット）なら退避必須**、出力があれば退避を省いてよい。**判定できなければ退避する**
- **退避・採番はロールごとに独立**（ペア退避は強制しない）

**退避する場合は**新版を書く**前**に以下を行う。

1. 旧版を `<task_dir>/archive/<original_name>_v<N>.md` に退避する（初回退避は `_v1`、次は `_v2`）。`investigation/<topic>.md` は `archive/<topic>_v<N>.md`
2. メインディレクトリの元のファイル名で新版を書く
3. `docs/decisions_log.md` に差し戻し／退避の理由を1エントリ追記する（退避しない場合も差し戻しの理由と退避を省いた根拠を追記する）

退避の免除はロールごとに異なる。**`investigation/<topic>.md`（調査ドキュメント）と `impl_report.md`（実装レポート）については、軽微な追記・訂正は退避せずその場で更新してよい**（実装レポートは指摘箇所のピンポイント修正が該当し、退避は実装方針自体が変わるレベルの差し戻し時に行う）。**退避が必須の環境では**、`requirements.md` / `design.md` / 各 `*_review.md` を書き直す場合は**必ず退避する**。`SESSION_LOG.md` / `decisions_log.md` は append-only なので退避しない。

旧版を参照する側は、`archive/` に無ければ git 履歴（`git show <rev>:<path>`）から取得する。**どちらからも取得できない場合は突き合わせを省略した旨と代替に使った資料を成果物に明記する**（黙って省略しない）。

レビュー対象とレビュー成果物は独立採番のためバージョン番号が一致しない。**レビュー成果物の冒頭に「レビュー対象」ファイル名を明記する**ルールで補う。

## 必須ドキュメント（プロジェクト全体で1ファイルずつ）

### `docs/SESSION_LOG.md`

- **目的**: セッション中断・再開時の引き継ぎ、プロジェクトの作業通史
- **粒度**: セッション単位。1エントリ1〜5行。詳細は成果物ドキュメント側に書く
- **記録内容**: 対象タスク、読んだドキュメント、今回の目標、実施したこと、完了／未完了、次セッションで最初にやるべきこと
- **見出し**: `## YYYY-MM-DD HH:MM <role> [<task_name>] セッション開始／終了`
- **必須度**: 複数セッションにわたる作業では必須、単発タスクでは任意

### `docs/decisions_log.md`

- **目的**: 「なぜこうしたか」を後続ロール・将来の自分が辿れるようにする。**タスク進行中の作業ログであり**、完了後も残す価値がある分は決定サマリ（`docs/summaries/<task_name>.md`）に要点を置く
- **粒度**: 判断単位。判断の都度追記
- **記録対象**: 要件変更、設計方針転換、代替案からの切替、スコープ変更、他ロールに影響する判断、ロール追加・差し戻し
- **記録不要**: コードから読める実装判断、git log で追える変更、ロール内で閉じる軽微な判断
- **見出し**: `## YYYY-MM-DD HH:MM <role> [<task_name>] <要約>`
- **必須度**: タスクサイズに関わらず、非自明な判断があれば必須

両ファイルとも見出しに `<role>` と `<task_name>` を含めることで、複数タスクの記録が混在しても追える。

## 記録の3層と git 管理方針

**恒久的な価値を持つ記録は git 管理対象に残す。** 層ごとに置き場が決まる。

| 層 | 記録するもの | 置き場 | 形式 |
| --- | --- | --- | --- |
| ① | 何を作った・直したか | コード + コミットメッセージ | — |
| ②-a | 現在の仕様と、**消す・動かすと壊れる理由** | 該当箇所（既存文書・コード）へ**インライン** | 編集時に目に入る |
| ②-b | 検討の経緯・却下した代替案・検証結果・発見した失敗モード | `docs/summaries/<task_name>.md`（決定サマリ） | append・**主題別** |
| ③ | 未解決事項・後続への前提条件 | `docs/HANDOVER.md`（申し送り） | キュレーション |

- **②-a / ②-b の判定**: その記述が無いと将来の人が壊すもの → **②-a**、知っていると判断が速くなるもの → **②-b**。②-a は該当箇所を編集したロールが理由を併記し、不足は Reviewer が実装レビューで指摘する
- **別に仕様書を立てない。** 現在の仕様の唯一の正は既存文書（`README.md` / `CLAUDE.md` / 本 skill）とコードである。担保が prose のみの環境で「更新されないと嘘になる」形式は仕様書だけであり（インライン・append 型は古くても嘘にならない）、内容は既存文書の言い換えとコードとの二重管理になる
- **②-b と ③ は git 管理対象に残す**（`docs/tasks/` と2ログを gitignore するプロジェクトでも除外しない。推奨設定は README にある）。**決定サマリを `docs/tasks/` の外に置いているのはこのためで、中へ動かすと成果物を gitignore するプロジェクトで追跡されなくなる**
- 両ファイルは git 管理対象＝**共有・公開されうる**。資格情報・個人情報・社内限定情報を書かない
- 記載項目・見出しの粒度・量の目安は雛形に従う（`${CLAUDE_SKILL_DIR}/templates/task_summary.md` / `${CLAUDE_SKILL_DIR}/templates/handover.md`）

| ファイル | 誰が書くか | いつ | 誰が消せるか |
| --- | --- | --- | --- |
| `docs/summaries/<task_name>.md` | 成果物を書く4ロールが担当分を該当見出しに追記／全体の要約・重複削除はユーザー起点のメイン Claude（README の手順） | ロール = 終了時手順／メイン Claude = タスク完了時 | 削除しない（append 型。要約時の重複削除のみ） |
| `docs/HANDOVER.md` | 同4ロールが追記／棚卸しはメイン Claude | 同上 | 解決したエントリを同4ロール（条件は下記）／メイン Claude はタスク完了時 |

- **執筆を2段に分ける理由**: ロールは自分の担当の終了しか知らず、タスク全体の完了を判定できないためキュレーションが原理的に成立しない。一方メイン Claude には plugin から指示が届かないため、要約はユーザー起点になる（README の手順）。**整理を飛ばしても append 型なので記録は正しく、密度が下がるだけである**
- **`HANDOVER.md` の各エントリには、根拠となる決定サマリのパスを併記する。** 必読でない記録には、必読の記録からの入口を用意しなければ prose 担保では参照されない。この併記が必読の `HANDOVER.md` を ②-b への索引にする
- **決定サマリは起動時の必読対象にしない。** 固定パスと固定見出しにより `grep` で必要な分だけ引く（生きている項目の入口は `HANDOVER.md`。**解決済みの経緯は `docs/summaries/` を主題見出しやキーワードで直接 `grep` する**）
- **解決した申し送りの削除条件**: 解決の根拠が **git 管理対象の記録**（決定サマリ・コミット・既存文書）から辿れること。git 管理下なので削除は可逆であり、削除できなければキュレーション型は成立せず append-only ログと同じ破綻に至る
- **Reviewer は両ファイルを書かない**（書き込み先は自分のレビュー成果物と2ログのみ）。レビュー指摘に由来する申し送りは、その指摘に対応するロールが `HANDOVER.md` へ移す。**対応ロールを起動しないまま終わったタスクでは指摘が git に出ない**（最後の受け皿は完了時のキュレーション）
- **`decisions_log.md` との分担**: 進行中に発生した判断は**まず `decisions_log.md` に通常どおり追記し**、決定サマリには主題別見出しの下に**要点と日時見出しへの参照だけ**を置く。**両方に全文を書かない**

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
| 決定サマリ（`docs/summaries/<task_name>.md`）の雛形 | `${CLAUDE_SKILL_DIR}/templates/task_summary.md` |
| 申し送り（`docs/HANDOVER.md`）の雛形 | `${CLAUDE_SKILL_DIR}/templates/handover.md` |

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
| reviewer が `design.md` 等を Write しない / `Bash` でコードを書き換えない | reviewer / investigator | **prose のみ**（`Write` はレビュー成果物のため必要。`sed -i` / `cat >` / `tee` も素通りする） |
| markdownlint 準拠 | 全ロール | **prose のみ** |
| 終了時に `decisions_log.md` へ追記 / 決定サマリ・`HANDOVER.md` へ追記 | 全ロール / **成果物を書く4ロール**（Reviewer は書かない） | **prose のみ** |
| 決定サマリ・`HANDOVER.md` に機密情報を書かない | 全ロール | **prose のみ**（git 管理対象＝公開されうるが、機構的なフィルタは無い） |

## 共通のエスカレーション条件

以下は独自判断で進めず、呼び出し元（ユーザー or 親会話）に確認を求める。ロール固有の条件は各ロール定義側にある。

- 入力（要件・設計・調査依頼・レビュー対象）が曖昧で複数の解釈が可能な場合
- 入力の前提条件が現在のコードと異なる場合
- 影響範囲・スコープが想定以上に大きい場合
- 破壊的変更やマイグレーションが必要な場合
- セキュリティ上の重大な問題を発見した場合
