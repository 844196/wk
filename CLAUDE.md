# wk

zsh向けのwhich-keyライクメニュー。Bun製CLI (`src/wk.ts`) と、それが吐き出すzshウィジェット (`src/widget.eta`) の2層構成。

## runとwidget の契約

`wk run` はTUIを `/dev/tty` に描き、選ばれた結果だけを標準出力に出す。それを `_wk_widget` が読んで `BUFFER` へ差し込む。この受け渡しは `src/run.ts` (出力の組み立ては `src/output.ts` の `formatOutput`) と `src/widget.eta` の間の契約で、片方だけ変えると壊れる。

- 出力形式: 先頭1文字が区切り文字、以降はその区切り文字で連結された `buffer` + `key:value` 列 (`eval:true`, `accept:true` など)。区切り文字はbindingの `delimiter`、無ければconfigの `outputDelimiter`。
- 終了コード: 0成功/3中断/4タイムアウト/5未定義キー/6キーパース失敗/7設定ファイル不正。`widget.eta` の `case` は 0 で `BUFFER` に差し込み、3・4 では黙って戻り、それ以外 (5〜7 を含む) は `zle -M` でエラー表示に回す。
- エラー種別を増やすときは `src/errors.ts`・`run.ts` のcatch・`widget.eta` の `case` をセットで見る。新しいコードは何もしなければ `zle -M` の枝に入るので、黙らせたいときだけ枝を足す。どちらでも `*)` のコメントにある番号の一覧は更新する。

## スキーマは `src/schema.ts` が SSoT

`key`/`desc`/`buffer` などのフィールドを増減させたら、定義を触るのは `src/schema.ts` だけで、あとは `README.md` の設定例と `src/schema.test.ts` を合わせる。型も既定値も別の場所には書かない。

- `src/schema.ts` — `zod/mini` のスキーマ。型 (`Binding`/`Command`/`Context`/`Color`) は `z.infer` で導出、既定値は `z._default`/`z.prefault` が持ち、`defaultContext` は `ContextSchema.parse({})`。手書きの型定義は無い。
- 設定ファイルはglobalの `$XDG_CONFIG_HOME/wk/config.ya?ml` とlocalの `$PWD/wk.ya?ml` の2つで、どちらも `FileSchema` (`config:` + `bindings:`、トップレベルはstrict) の同じ形。`.yaml` があれば `.yml` は読まない。読み込みと重ね合わせは `src/config.ts` の `loadConfig` で、localの `config:` は `mergeContext` でフィールド単位に重ね、既定値はマージの後で `resolveContext` が埋める — 各ファイルの段階で埋めるとlocalの既定値がglobalの値を消す。`wk run --config` (複数可) を渡すと既定の2枚は読まず、指定ファイルだけを同じ規則で左から重ねる。ファイルの選び方は `configFiles` にあり、明示したパスは拡張子を補わず、無ければ黙って飛ばさず exit 7。
- 配布用JSON Schemaはコミットしていない。`mise run generate:schemas` が両ファイル共通の `dist/schemas/config.json` を吐き、`mise run dist <name>` が `dist/wk` と一緒にリリースtarball (`<name>/{wk,LICENSE,schemas/}`) に詰める。生成は `io: 'input'` — ユーザーが書ける形を出す。
- `zod/mini` はロケールを積まないので、`error` を渡し忘れた検査は `Invalid input` になる。フィールドを足したら必ず `expected(...)` を渡し、既存の入力を一通り流して `Invalid input` が出ないことを見る。
- 設定エラーは `<ファイル>: <パス>: <期待>` の1行で exit 7。パスはzodのissueの `path` から `bindings[0].bindings[0].key` / `config.colors.prompt` の形に組む。
- `key` は文字列だが、YAMLがクォート無しの数字を数値にするため `0`〜`9` の整数も受けて `String()` で正規化する。クォートが要るのはYAMLのインジケータ文字だけ (null・空文字列になるか構文エラー) で、`.` のような大半の記号はそのまま通る。

## 検証

静的チェックは `mise run check` にまとまっている — `bun fmt --check` と、biomeのlint (warningも落とす) と、`bun check` (Bun内蔵の型チェッカー)。フォーマットの設定は `bunfig.toml` の `[fmt]` で、対象は `ignorePatterns` で `src/`・`scripts/`・`vitest.config.ts` に絞っている。biomeはlint専用 (`biome.json` のformatterは無効) で、`mise.toml` のtoolsから入る。`bun fmt` の出力と `bun check` のTypeScriptの版は `mise.toml` の `bun` の版で決まるので、`bun` を上げたら `mise run check` を流す。`widget.eta` は `with { type: 'text' }` で読み込み、`bun build --compile` が文字列として埋め込む (型チェック向けの型は `src/text-imports.d.ts`)。`--version` が出すバージョンとビルド日時は、`mise run build <target>` が `bun build --define` で `BUILD_VERSION` (環境変数 `$BUILD_VERSION`、無ければ `unknown`) と `BUILD_TIME` (ビルド時のUTC) に埋め込む。型宣言は `src/build-constants.d.ts` にあり、`--define` 無しの `bun src/wk.ts` では未定義なので `src/wk.ts` が `typeof` で確かめて `unknown` に倒す。`mise run build` は `--aot --trim` でビルドする。`--aot` はクロスコンパイルできず、`<target>` はホストと同じものしか通らないので、リリースとCIの `build` ジョブはターゲットごとにそのプラットフォームのランナーで動かし、`mise run smoke` (`scripts/smoke.sh`) で起動を確かめる — macOSではe2eが動かないので、darwinのバイナリを実際に動かすのはこれだけ。`--trim` はコードが名前を挙げないBun/Node.jsのAPIを削るので、eta が実行時に生成するコードからそれらに触れると実行時に落ちる。依存の挙動を単発スクリプトで確かめるときはリポジトリ内で `bun <file>`。依存を足す前に、Bun (`Bun.YAML`・`Bun.stringWidth`・`Bun.color` など) と `node:` の組み込みで足りないかを見る。YAMLのパース、色、表の描画、XDGのパスは組み込みと自前のコードで賄っている。依存はnpmにあるものはnpmから `bun add --exact`、cliffy のようにJSRにしか無いものは `bunx jsr add --bun` (`.npmrc` の `@jsr:registry` 経由、`bun add jsr:…` は動かない) で足す。npm.jsr.io が生成する `@cliffy/keypress` の型定義は `[Symbol.asyncIterator]` を落とすので、`src/tui.ts` に cast がある。CIは `bun install --frozen-lockfile` なので `bun.lock` も一緒にコミットする。`src/wk.ts` 末尾の `process.exit(0)` は、cliffy の keypress が `process.stdin` に残すリスナーでプロセスが終わらなくなるのを断つためのもの — 消すと widget の e2e が timeout する。`src/main.ts` はキー入力ループを `Dependencies` で注入する形になっていて、`src/main.test.ts` が偽の `keypress` を渡している。

e2eテストが `e2e/` にある。`mise run e2e` でバイナリをビルドしてから走らせ、`mise run e2e:only` は `dist/` の既存バイナリをそのまま使う (パスを渡せば1ファイルだけ — `mise run e2e:only e2e/tests/06_widget.bats`)。`exec format error` は `WK_E2E_TARGET` とバイナリのアーキ不一致。Docker (zsh/tmux/bats-core、ランタイムは入れない) の中でbats-coreを回し、対象バイナリは `WK_BIN` で受け取る黒箱テスト。ランタイムを替えても受け入れ仕様として使い回せるよう、テスト側からBunを参照しないこと。層は3つ — `script(1)` でptyを張ってCLIを直叩き (`helpers/common.bash` の `wk_run`)、TTY不要の `wk init`、tmuxで実zshウィジェットを動かす (`helpers/tmux.bash`)。

単体・統合テストはVitestで、対象モジュールの隣に `src/<module>.test.ts` として置く。`mise run test` (watchは `mise run test:watch`) で走り、CIでは `check`・`e2e` と別の `test` ジョブ。中身は `bun --bun vitest` — `--bun` 無しだとVitestがNodeで動き、`Bun.YAML` などで `Bun is not defined` になる。`widget.eta` の text import は `vitest.config.ts` の小さなプラグインが文字列にしている。純粋関数や一時ディレクトリで確かめられること (スキーマのエラー文言、設定ファイルの読み込み・マージ・並び順、出力形式、描画、キー入力ループ、偽の `Tty` を渡した `TUI`) はVitestに書き、e2eはプロセス境界の契約 (終了コード・stdoutの形式・設定ファイルの探索・TTY・zshウィジェット) の代表ケースだけを受け持つ。Vitestで確かめたことをe2eで繰り返さない — 新しい挙動はまずVitestに書き、e2eにはプロセス境界をまたいで初めて壊れうるものだけを足す。

実行しての確認は `.claude/skills/run-wk/` の run-wk スキルにまとめてある。`driver.sh` が使い捨ての `HOME`/`XDG_CONFIG_HOME`/`ZDOTDIR` の中で、`keys` (pty直叩き)・`screen` (tmuxで描画)・`widget` (実zsh) の3層を叩き分ける。手で組み直す必要は無いので、そちらを読む。`wk init` が埋め込むパスは `process.execPath` なので `bun run` 経由だとbun自身のパスが入る — ウィジェットを見るならビルドしたバイナリで。

## コミット

Conventional Commits (convcoがcommit-msgフックと、CIの `commit-message` ジョブがPRのコミットを検証)。`git log` の大半は旧来のgitmoji形式なので真似しない。

typeは `.versionrc` の一覧、scopeは `deps` と `ci` のみ許可。
コーディングエージェント関係の Markdown (e.g. `CLAUDE.md`, `SKILL.md`) の追加・変更・削除は wk を使うユーザーには関係がないため `chore` として扱うこと。

actionは `.github/workflows/actions.lock` で固定する。`uses:` はフルバージョンのタグで書き、変えたら `mise run gha:lock` で作り直して一緒にコミットする (手で編集しない)。pre-commitの `gha:lint` がlockfileに無い `uses:` を弾き、CIの `gha:verify` がPRと週1回のscheduleで上流との一致を確かめる。

- 同じリポジトリのactionは `$/` で参照する。`./` だとlockfileが中の依存を追えず、`gha:lock` がエラーになる。
- `.github/actions` の中で新しいactionを使うときは `.ghalint.yaml` の除外にも足す。ghalintはaction file内の参照をlockfileがあってもSHA固定で検査する。
