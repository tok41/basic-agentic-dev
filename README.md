# Basic Agentic Dev

Claude Code のロール分担開発ワークフローを **plugin `agentic-dev`** として配布するリポジトリ。

`/agentic-dev:design` のようにユーザーが skill を叩くと、対応するロール（subagent）が起動する。5ロールは共通の運用規約（`workflow-conventions` skill）とドキュメントテンプレートを共有しており、更新は plugin の version を上げるだけで全プロジェクトに配れる。

本リポジトリは **plugin のソース**と**配布カタログ（marketplace `tok41-tools`）**を兼ねる。

- **利用者向け**（導入・使い方・移行）→ 「[利用者向けガイド](#利用者向けガイド)」
- **メンテナ向け**（このリポジトリを直す・テストする・配る）→ 「[メンテナ向けガイド](#メンテナ向けガイド)」

**検証済み Claude Code バージョン: v2.1.220。** この plugin は公式ドキュメントに明記のない挙動にいくつか依存している（`skills:` の preload、skill の `agent:` の名前解決など）。**Claude Code 本体を更新したら `./tests/smoke.sh --dynamic` を実行すること**（詳細はメンテナ向けガイド）。

---

## 利用者向けガイド

### 全体像

```text
[このリポジトリ = marketplace + plugin のソース]
  plugins/agentic-dev/
    agents/            ロール定義
    skills/            /agentic-dev:design 等 + 共通規約 + テンプレート同梱
    .claude-plugin/plugin.json     ← パッケージ定義（name: agentic-dev, version）
  .claude-plugin/marketplace.json  ← 配布カタログ（name: tok41-tools）
        │
        │ git push
        ▼
[利用側]  /plugin marketplace add tok41/basic-agentic-dev
          /plugin install agentic-dev@tok41-tools
          /reload-plugins
        │
        ▼
   そのマシンの全プロジェクトで /agentic-dev:design 等が使える
```

`marketplace.json` は「カタログ」、`plugin.json` は「パッケージ自身のメタデータ」。

### 導入（利用側で1回だけ・3コマンド）

**リポジトリを clone する必要はない。** Claude Code が自分で git から取得し `~/.claude/plugins/cache` にキャッシュする。

```text
/plugin marketplace add tok41/basic-agentic-dev
/plugin install agentic-dev@tok41-tools
/reload-plugins
```

インストール時にスコープを選ぶ。

| スコープ | 意味 |
| --- | --- |
| **User** | そのマシンの全プロジェクトで使える。個人利用の既定 |
| Project | `.claude/settings.json` に記録され、リポジトリの共同作業者に配られる |
| Local | 自分のみ・そのリポジトリのみ |

User スコープで入れた場合、**新しいプロジェクトを始めるときの作業はゼロ**。新しいマシンをセットアップするときだけ上記3コマンドを実行する。

### 導入したら、プロジェクトの `CLAUDE.md` に2行だけ置く（必須）

plugin を入れただけでは、**メイン Claude（ユーザーと直接対話している会話）にこのワークフローの運用方針が届かない。** ロール定義と `workflow-conventions` skill はロール（subagent）の起動コンテキストにしか載らないためである。抑止したい当事者はメイン Claude 側なので、**その方針はプロジェクトの `CLAUDE.md` に置く**（`CLAUDE.md` 階層はメイン会話のコンテキストに常時ロードされ、かつ subagent にも届く唯一の配置先である）。

各プロジェクトの `CLAUDE.md` に以下をコピペする。

```text
## ロール分担開発ワークフロー（plugin `agentic-dev`）

- **ロールの起動はユーザーが明示指定する。** メイン Claude 側から勝手にロール（subagent）を
  起動・追加しない。提案はしてよいが、実行はユーザー承認後
- ロール（subagent）の会話ログはコンテキストに取り込まず、成果物ドキュメント
  （`requirements.md` / `design.md` / `impl_report.md` / `*_review.md` 等）のみを参照する
```

運用規約の本体（ロール一覧・組み合わせの目安・記録ルール・バージョニング）は plugin 側にあるので、**これ以外をプロジェクト `CLAUDE.md` に書き写す必要はない。**

> **この2行を省略しないこと。** ロール起動 skill の `disable-model-invocation: true` が閉じるのは skill 経路だけで、メイン Claude が `Agent` ツールで直接ロールを spawn する経路は開いている。後述の deny ルールを設定すればその経路も閉じられるが、deny は plugin では配れない任意設定である。**deny 未設定で、かつこの2行も無いプロジェクトでは、ロール起動をユーザーに委ねる担保が機構も prose も存在しない。**

### ロール一覧と呼び出し名

plugin skill は plugin 名で namespace される（`/agentic-dev:design`）。**subagent 側は namespace 付き名前でのみ参照可能。** 他の skill と衝突しなければ素の `/design` でも呼べる（公式の仕様だが本リポジトリでは未実測なので、名前が衝突していないか各自の環境で確かめること）。

| ロール | 起動 skill | 役割 | 主な成果物 |
| --- | --- | --- | --- |
| RequirementsAnalyst | `/agentic-dev:requirements <task_name>` | 要件の整理・明確化（WHAT） | `requirements.md` |
| Investigator | `/agentic-dev:investigate <task_name> <topic> [focus]` | 既存コードの事実調査 | `investigation/<topic>.md` |
| Planner | `/agentic-dev:design <task_name> [focus]` | 設計・実装方針の立案（HOW） | `design.md` |
| Implementer | `/agentic-dev:implement <task_name> [step]` | TDD による実装 | `impl_report.md` |
| Reviewer（要件） | `/agentic-dev:review-requirements <task_name> [focus] [output]` | 要件レビュー | `requirements_review.md` |
| Reviewer（設計） | `/agentic-dev:review-design <task_name> [focus] [output]` | 設計レビュー | `design_review.md` |
| Reviewer（実装） | `/agentic-dev:review-impl <task_name> [diff_range] [focus] [output]` | 実装レビュー | `impl_review.md` |

準備用に `/agentic-dev:task-start <task_name>` がある（タスクディレクトリの作成と `SESSION_LOG.md` への開始エントリ追記。ロールは起動しない）。

**引数は空白区切りで、複数語をひとつの引数として渡すには引用符で囲む**（`/agentic-dev:design my-task "認証まわりに絞る"`）。宣言数を超えた語は黙って捨てられる。

> **引数は位置指定なので、途中を飛ばせない。** 出力ファイル名だけを変えたい場合も手前の引数を空文字で埋める必要がある（`/agentic-dev:review-design my-task "" design_review_security.md`）。埋めずに `/agentic-dev:review-design my-task design_review_security.md` と叩くと**ファイル名が `focus` に入り、出力は既定名になる**（＝他の Reviewer の成果物を上書きしうる）。レビュー3本の skill 側には「`focus` がファイル名らしい1語だけなら指定ミスを疑って確認する」というガードを入れてあるが、**引数順どおりに渡すのが正しい使い方**である。

### 基本的な開発フロー

タスクごとに `docs/tasks/<task_name>/` を切り、必要なロールを**ユーザーが選択して**順に起動する。

```text
       task-start                →  docs/tasks/<task_name>/ と SESSION_LOG 開始エントリ
            ↓
(任意) RequirementsAnalyst        →  requirements.md
            ↓ （任意）Reviewer（要件レビュー） → requirements_review.md
(任意) Investigator               →  investigation/<topic>.md
            ↓
       Planner                    →  design.md
            ↓
(任意) Reviewer（設計レビュー）    →  design_review.md
            ↓
       ユーザー: 設計の承認 or 差し戻し（差し戻し時は旧版を archive/ へ退避して改訂）
            ↓
       Implementer                →  impl_report.md
            ↓
(任意) Reviewer（実装レビュー）    →  impl_review.md
            ↓
       ユーザー: 最終確認・マージ
```

起動順序はユーザー裁量で変更してよい（例: Investigator を先に走らせてから RequirementsAnalyst を起動）。

**ロール選択制**: タスクの規模・リスクに応じて起動ロールをユーザーが決める。軽微な変更なら Implementer のみ、大きな機能なら全ロール。目安・省略時の責務委譲・記録ルール・成果物のバージョニング規約は `workflow-conventions` skill（`plugins/agentic-dev/skills/workflow-conventions/SKILL.md`）に一元化されている。

プロジェクト全体で `docs/SESSION_LOG.md`（セッション通史）と `docs/decisions_log.md`（判断記録）を共有し、セッションをまたいで作業を引き継ぐ。

### ドキュメントの git 管理方針

記録は3層に分かれ、**層ごとに置き場と git 管理の要否が決まっている**（規約の本体は `workflow-conventions` skill にあり、ロール自身も読んでいる）。

| 層 | 記録するもの | 置き場 | git 管理 |
| --- | --- | --- | --- |
| ① | 何を作った・直したか | コード + コミットメッセージ | 当然に対象 |
| ②-a | 現在の仕様と、消す・動かすと壊れる理由 | 該当箇所（既存文書・コード）へインライン | 当然に対象 |
| ②-b | 検討の経緯・却下した代替案・検証結果・失敗モード | `docs/summaries/<task_name>.md`（決定サマリ） | **対象に残す** |
| ③ | 未解決事項・後続への前提条件 | `docs/HANDOVER.md`（申し送り） | **対象に残す** |

プロセス層（`docs/SESSION_LOG.md` / `docs/decisions_log.md` / `docs/tasks/`）を git 管理するかは**プロジェクトごとに任意**である（通常のプロダクト開発では git 管理を推奨。本リポジトリ自身は gitignore している）。一方 **②-b と ③ は除外しないこと** — これらを落とすと「なぜそうしたか」がリポジトリのどこにも残らない。

プロセス層だけを除外する場合の `.gitignore` は次の3行で足りる（`docs/HANDOVER.md` と `docs/summaries/` は `docs/` 直下・`docs/tasks/` の外なので、この設定では**除外されず追跡される**）。

```gitignore
docs/SESSION_LOG.md
docs/decisions_log.md
docs/tasks/
```

> **注意: `docs/tasks/` を除外した状態で `!docs/tasks/*/SUMMARY.md` は効かない。** git は**親ディレクトリが除外されたファイルを否定パターンで再包含できない**（ディレクトリの走査自体が打ち切られるため）。`docs/tasks/` の否定を機能させるには `docs/tasks/**` と `!docs/tasks/*/` を組み合わせる書き方が必要で、無言で失敗しやすい。**決定サマリを `docs/tasks/` の外（`docs/summaries/`）に置いているのはこのためである。**

### タスク完了時にやること（キュレーション）

**宛先はユーザーとメイン Claude である**（ロールは自分の担当の終了しか知らないため、タスク全体の整理を判定できない）。プロジェクトの `CLAUDE.md` に貼る2行を増やす必要はない。

1. `docs/summaries/<task_name>.md` を全体を見て要約し、ロールが分散して書いた重複を削除する
2. **機密情報（資格情報・個人情報・社内限定情報）が混入していないか確認する** — 両ファイルは git 管理対象＝共有・公開されうる。機構的なフィルタは無い
3. `docs/HANDOVER.md` の解決済みエントリを整理する（解決の根拠が git 管理対象の記録から辿れることが削除条件）
4. コミットする。**メッセージは git 管理対象外の文書だけで定義された ID に依存させず**、内容が一文で分かる形にする

整理を飛ばしても決定サマリは append 型なので**記録は正しい**（密度が下がるだけである）。

### 更新

メンテナ側が `plugin.json` の `version` を上げて push すると新版になる。利用側は次のいずれかで取得する。

```text
/plugin marketplace update tok41-tools
```

auto-update を有効にしておけばセッション開始後に自動更新される。

**Claude Code 本体を更新したときは、ワークフローが無言で壊れていないか確認するのが望ましい**（メンテナ向けガイドの `tests/smoke.sh` を参照）。

### チームへ配る場合

プロジェクトの `.claude/settings.json` に以下をコミットしておくと、メンバーがそのフォルダを信頼した時点でインストールを促すプロンプトが出る。スクリプトによる展開は不要で、この JSON だけで済む。

```json
{
  "extraKnownMarketplaces": {
    "tok41-tools": {
      "source": { "source": "github", "repo": "tok41/basic-agentic-dev" }
    }
  },
  "enabledPlugins": ["agentic-dev@tok41-tools"]
}
```

#### （任意）ロール起動をユーザー明示指定のみに閉じる deny ルール

ロール起動 skill には `disable-model-invocation: true` が付いており、**モデルが skill 経由で勝手にロールを起動することはできない**。ただしメイン Claude は `Agent` ツールで `agentic-dev:<role>` を直接 spawn できる。この経路も閉じたい場合は、同じ `.claude/settings.json` に deny ルールを加える。**plugin では `permissions.deny` を配れないため、導入側に置く必要がある。**

```json
{
  "permissions": {
    "deny": [
      "Agent(agentic-dev:requirements-analyst)",
      "Agent(agentic-dev:investigator)",
      "Agent(agentic-dev:planner)",
      "Agent(agentic-dev:implementer)",
      "Agent(agentic-dev:reviewer)"
    ]
  }
}
```

deny は skill の `context: fork` 経路を壊さないので、ユーザーが skill を叩く経路だけが残る（実測済み）。

> **トレードオフ**: これを入れると**観点別の並列レビューができなくなる**。`context: fork` の skill は同一 skill の多重起動時に**直列化される**ため、真の並列レビュー（メイン Claude が reviewer を2体同時に spawn する運用）は `Agent` ツール経路でしか実現できない。並列レビューを重視するなら `Agent(agentic-dev:reviewer)` を deny から除外する。deny は**任意の強化策**であって必須ではない。

### 既存プロジェクトからの移行手順

旧方式（本リポジトリの `scripts/` 配下にあったシェルスクリプトで、ロール定義を `~/.claude/agents/` へコピーし、`CLAUDE.md` とテンプレート一式を各プロジェクトへ複製する方式。**スクリプトは廃止済み**）から移行する場合。

1. 上記「導入」の3コマンドを実行する（User スコープ推奨）
2. **（任意）`~/.claude/agents/` の旧定義を退避する。** plugin agent は namespace 付きの識別子（`agentic-dev:planner`）を持つため**同名の user-level 定義と衝突せず、退避しなくても plugin 版が正しく解決される**（実測済み）。残した場合の唯一のリスクは「素の名前 `planner` で `Agent` ツールを呼ぶと旧定義が使われる」という混乱であり、データ損失や機能不全ではない。旧定義が徐々に古くなるため整理は推奨するが必須ではない。実施するときは**削除ではなく退避**する

   ```bash
   mv ~/.claude/agents ~/.claude/agents.bak-$(date +%Y%m%d)
   ```

   戻すときは `mv ~/.claude/agents.bak-YYYYMMDD ~/.claude/agents`。

3. プロジェクトの `CLAUDE.md` からワークフロー運用節（ロール一覧・ロール組み合わせの目安・タスクディレクトリ構成・記録ルール・バージョニング・テンプレート一覧）を削除する。これらは `workflow-conventions` skill 側に移った。**プロジェクト固有のルール（TDD 規約、コーディング規約、レビューの diff スコープなど）だけを残す**

   **ただし「ロール起動はユーザーが明示指定する」「ロールの会話ログを取り込まない」の2行は削除せず残す**（無ければ上記「[導入したら、プロジェクトの `CLAUDE.md` に2行だけ置く](#導入したらプロジェクトの-claudemd-に2行だけ置く必須)」のブロックを貼って追記する）。この2行の宛先は**メイン Claude** であり、plugin 側（ロール定義・`workflow-conventions`）はロールの起動コンテキストにしか載らないため、`CLAUDE.md` から消すと届く先が無くなる
4. プロジェクトの `docs/` 配下に複製されていたテンプレート集（`docs/templates/` ディレクトリ）を削除する。テンプレートは plugin 同梱に切り替わり、`${CLAUDE_SKILL_DIR}/templates/` から参照される。**プロジェクト独自の書式を使いたい場合は残してよい。** 各ロールは `docs/templates/<同名>.md`（例: `docs/templates/design_doc.md`）を探し、存在すれば plugin 同梱版よりそちらを優先する（上書きに使えるのはこのパスだけである）
5. `docs/tasks/` / `docs/SESSION_LOG.md` / `docs/decisions_log.md` の既存成果物は**そのまま維持する**。運用ルールの意味は変わっていないため形式互換

### プロジェクト固有の振る舞いを上書きしたい場合

**第一案: プロジェクトの `CLAUDE.md` に追記する。** subagent の起動コンテキストには `CLAUDE.md` 階層が読み込まれるため、**プロジェクト `CLAUDE.md` に書いたルールは plugin 由来のロールにも届く**（`Agent` ツール経路・skill の fork 経路の両方で実測済み）。「このプロジェクトでは設計時に必ず DB マイグレーション方針を書く」「タスクディレクトリは `docs/work/` に置く」といった調整はこれで足りる。

**ロールのシステムプロンプト自体を差し替えたい場合**（例: Planner の作業フェーズ定義を書き換える）は、project-level の `.claude/agents/<name>.md` を置くだけでは効かない。project-level の定義は**素の名前**の解決順（project > user）にしか効かず、`agentic-dev:planner` を上書きできない。plugin 版とは別のエージェントとして併存する。

したがって次の2点セットで行う。

1. `.claude/agents/planner.md` — 素の名前で上書き版のロール定義を置く
2. `.claude/skills/design-local/SKILL.md` — `agent: planner`（素の名前）を指す起動 skill を置く

> **注意: コマンド名を plugin 側と衝突させないこと。** plugin の skill は他と衝突しなければ素の `/design` でも呼べるため、project 側の skill を `design` という名前にすると `/design` の意味がプロジェクトによって変わり混乱する。`design-local` のように**別名**にする。`.claude/agents/agentic-dev:planner.md` のようなファイル名で狙い撃ちすることはできない（エージェント名に `:` は使えず、そうしたファイルはロードされない）。

### 機構で担保されている制約と、prose 依存の制約

「機構で守られている」と過信しないための区分。**同じ表が `workflow-conventions` skill にもあり、ロール自身も読んでいる。**

| 制約 | 対象ロール | 担保 |
| --- | --- | --- |
| モデルが自発的にロールを起動しない | 全5ロール | **機構**（skill の `disable-model-invocation` + `Agent(agentic-dev:<role>)` の deny）。deny は plugin では配れず導入側の設定なので、**未設定かつプロジェクト `CLAUDE.md` に方針の記述が無ければ担保なし**（メイン会話に届く prose が存在しない）。プロジェクト `CLAUDE.md` に上記2行を置くか deny を設定すること |
| `Edit` / `NotebookEdit` を使わない | reviewer / investigator | **機構**（`disallowedTools`）。ただし将来追加される編集系ツールは自動的に許可される |
| 他ロールを起動しない | reviewer / investigator / planner / requirements-analyst | **機構**（`disallowedTools: Agent`） |
| `Skill` ツールを使わない | reviewer / investigator | **機構**（`disallowedTools: Skill`。編集を行う skill 経由で `Edit` 制限を回り込めるため） |
| reviewer が `design.md` 等を Write しない / `Bash` でコードを書き換えない | reviewer / investigator | **prose のみ**（`Write` はレビュー成果物のため必要。`sed -i` / `cat >` / `tee` も素通りする） |
| markdownlint 準拠 / 終了時の `decisions_log.md` / 決定サマリ / `HANDOVER.md` 追記 | 全ロール（ただし決定サマリ・`HANDOVER.md` への追記は**成果物を書く4ロール**。Reviewer は書かない） | **prose のみ** |
| 決定サマリ・`HANDOVER.md` に機密情報を書かない | 全ロール | **prose のみ**（git 管理対象＝公開されうるが、機構的なフィルタは無い） |

**read-only ロールの担保を hook で強化する作業は後続タスク `toolkit-hardening`（C群）に分離してある。** 現時点で「Reviewer はコードを書き換えられない」と言い切れるのは `Edit` / `NotebookEdit` / `Skill` の経路までであり、`Bash` 経由は prose（システムプロンプトの指示）に依存する。この区別を持たないまま「機構で守られている」と考えるのが最も危険な状態なので明記しておく。

---

## メンテナ向けガイド

### 開発ループ

**インストールも marketplace 登録も不要。**

```bash
cd ~/projects/basic-agentic-dev
claude --plugin-dir ./plugins/agentic-dev
```

- ロール定義や skill を直したら `plugins/agentic-dev/` を編集し、`/reload-plugins` で再読み込みする（セッション再起動は不要）
- `claude plugin validate ./plugins/agentic-dev` で構造を検証する
- **`~/.claude/agents/` を書き換えてロールを試してはいけない**（`--plugin-dir` が正規経路であり、本番の定義を触らずに済む）

> **v2.1.220 で実測済み**: 「同名の plugin がインストール済みでも `--plugin-dir` のローカルコピーが優先される」ことを確認した（install 済み版には無いマーカーをローカルコピーにだけ入れ、`--plugin-dir` 指定で起動したロールがそのマーカーを返すことで判定）。したがって**本番運用しながら開発版を試せる**。ただし未文書挙動なので、**Claude Code 本体を更新したら同じ方法（一意トークンを埋めて確認）で再確認すること。** 再検証は `~/.claude` への install / uninstall を伴うため `tests/smoke.sh` には組み込んでいない（SKIP 行として理由を出力する）。

### テスト（`tests/smoke.sh`）

```bash
./tests/smoke.sh                 # 静的検査のみ（既定・API キー不要・数秒。CI 用）
./tests/smoke.sh --dynamic       # 静的 + 動的（claude -p を使う。時間とトークンを消費する）
./tests/smoke.sh --dynamic-only  # 動的のみ
./tests/smoke.sh -v              # 各検査項目を1行ずつ表示
```

終了コード: `0` = 全通過 / `1` = 静的に失敗 / `2` = 動的に失敗 / `3` = 両方。`~/.claude/` は変更せず、動的検査の作業ディレクトリは `$TMPDIR` 配下に作って削除する。

- **Claude Code 本体を更新したら `./tests/smoke.sh --dynamic` を実行する。** この plugin は未文書挙動に依存しており、バージョン更新で**無言で**壊れうる
- **CI では引数なし**（静的のみ）。`claude plugin validate` はローカル検証で認証不要なので API キーが要らない
- 静的の失敗は「直すべき」だが「実行時に壊れている」とは限らない。逆も同様。だから両フェーズは集計も exit コードも分けてある

#### `claude plugin validate` の守備範囲（重要）

**`validate` は frontmatter の YAML 構文は見るが、`agent:` の参照先解決は見ない。**

skill の `agent:` に素の名前（`planner`）を書くと、エラーも警告もなく `general-purpose` にフォールバックし、**ロールの責務・ツール制限・規約の preload がすべて無効になる**。skill 本体は正常に動き引数も展開されるため、出力を見ても気づけない。それでも `validate` は `Validation passed` を返す。

**この種の欠陥は `tests/smoke.sh` の静的検査でしか検出できない。** 実測として、plugin を19通りに壊して比較したところ **`validate` が捕まえたのは3件（YAML 構文エラーのみ）で、残り16件は素通りした**（namespace 省略、行数超過、`disable-model-invocation` の欠落、`disallowedTools` の弱化、`skills:` preload の消失、`agent:` の参照先不在など）。`tests/smoke.sh` は `validate` の代替ではなく**必須の追加防護**である。

なお逆方向のずれもある。`description` に引用符なしの colon+space を書くと `validate` は失敗するが、Claude Code の実行時パーサは寛容でこれを解釈できる（実行時には壊れていない）。**それでも `validate` が通る書き方に揃える**（実行時パーサの寛容さに依存してはならない）。

#### Claude Code 更新時に追加で確認すること

- **新規の編集系ツールが追加されていないか。** reviewer / investigator の read-only は allowlist ではなく **denylist（`disallowedTools`）**で実現しているため、**新しく追加された編集系ツールは自動的に許可される**。リリースノートを見て、必要なら `plugins/agentic-dev/agents/{reviewer,investigator}.md` の `disallowedTools` と `tests/smoke.sh` の `DISALLOWED` 定数に追記する
- `--dynamic` の SKIP 行に目を通す。判定不能な項目（`WebFetch` 系の流入、`effort` / `color` の実効、`/context` 内訳など）は理由付きで出力される。**SKIP は「検査の欠落」ではなく「判定手段が無いことの表明」**として維持している

### 利用側へ配る（version bump）

`plugins/agentic-dev/.claude-plugin/plugin.json` の `version` を上げて push する。

- **`version` を省略してはいけない。** 省略すると git の commit SHA が版として使われ、**1コミットごとに新版扱いになる**
- `version` は `.claude-plugin/marketplace.json` のエントリにも書いてある。**両者の一致は `tests/smoke.sh` の静的検査で強制している**（ドリフト防止）
- 検証済み Claude Code バージョンは `plugin.json` の `description` 末尾に注記してある。本 README の記載と併せて更新する

### リポジトリ構成

```text
.
├── README.md                       # 本ドキュメント（利用者向け + メンテナ向け）
├── CLAUDE.md                       # 本リポジトリ自身の運用ガイド（配布物ではない）
├── .claude-plugin/
│   └── marketplace.json            # 配布カタログ（name: tok41-tools）
├── plugins/
│   └── agentic-dev/                # ← plugin root（これが配布物）
│       ├── .claude-plugin/plugin.json
│       ├── agents/                 # ロール定義5本
│       └── skills/
│           ├── workflow-conventions/   # 全ロールが preload する共通規約
│           │   └── templates/          # ドキュメントテンプレート8本（同梱）
│           ├── task-start/             # 準備用（ロールを起動しない）
│           └── {requirements,investigate,design,
│                review-requirements,review-design,review-impl,implement}/
├── tests/
│   └── smoke.sh                    # 再実行可能なスモークテスト
└── docs/                           # （gitignore）本リポジトリ自身の作業成果物
```

`plugins/` 配下が配布物。**テスト専用の skill やプローブを混ぜないこと**（動的検査は `$TMPDIR` の plugin コピー側に足す）。

`docs/tasks/` / `docs/SESSION_LOG.md` / `docs/decisions_log.md` は gitignore している（本リポジトリはワークフロー定義の置き場であり、個別タスクの実績を蓄える場所ではないため）。**その結果として成果物の旧版は git から復元できないので、改訂時は `docs/tasks/<task_name>/archive/<name>_v<N>.md` へ手動退避する**（`docs/tasks/` を gitignore しているため、規約の2段判定では**退避必須側**になる。詳細は [`CLAUDE.md`](./CLAUDE.md)）。

### 後続タスク: `toolkit-hardening`（C群）

本リポジトリの現行版は「配置と単一ソース化」までを済ませた状態で、**運用ルールの意味は旧方式と同じ**である。機構による強制は意図的に後回しにしてある。C群として分離した内容は次のとおり。

- read-only 担保の hook 設計（reviewer / investigator の Write パス制限、`Bash` 経由の編集検出）。前提として「`PreToolUse` の入力から呼び出し元 subagent を識別できるか」の検証が必要
- markdownlint hook / `SubagentStop` による成果物・ログ追記の検査
- 記録機構の運用変更（`archive/` の扱い、`decisions_log.md` 読み込みの絞り込み、`memory:` の活用）
- 実装レビューの組み込み委譲（`/code-review` `/security-review` の結果を `impl_review.md` に統合する機構）
- ロール起動の deny ルールを既定として推奨するか（並列レビューとのトレードオフ）

**中途半端な hook を入れて「機構で守られている」と誤解する状態が最悪の着地**という判断で分離した。現時点の担保範囲は上記「機構で担保されている制約と、prose 依存の制約」を参照。
