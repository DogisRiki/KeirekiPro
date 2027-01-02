#!/usr/bin/env bash
# =====================================================================
# CI で AI を1回実行し、結果を、AI の製品によらない形の JSON に書く
#
# AI の CLI を起動するコマンドは、このスクリプトだけに書く。現在の AI は Claude Code である。
# 別の AI に切り替えるときは、次の箇所を変更する。
#   - このスクリプトの、鍵の環境変数、CLI の起動、CLI の出力の読み取り(READ_OUTPUT)
#   - CLI をインストールする共通の手順 .github/actions/verified-claude と、ワークフローが渡す鍵
#   - vuln-review-ci.sh の、モデルの名前(REVIEW_MODEL)と、審査役の文書(REVIEWER)
#   - claude-auto-fix-run-claude.sh の、差分に鍵が混ざっていないかを調べる文字列(sk-ant-)
#
# 使い方: run-ai.sh --mode <read|edit> --dir <作業フォルダ> --work <一時フォルダ> --input <指示の文のファイル>
#                   --output <結果のファイル> --timeout <時間> --max-turns <往復の数> [--model <モデル>]
#   --mode       read: 作業フォルダのファイルを読むことだけを許す。edit: 読むことと書き換えることを許す。
#                どちらも、コマンドの実行、Web の閲覧、作業フォルダの外の読み書きを許さない
#   --work       空の HOME と設定のファイルを置くフォルダ。RUNNER_TEMP の下に呼び出し側が作り、使い終わったら消す
#   --timeout    実行を打ち切るまでの時間(timeout コマンドの書き方)
#
# 環境変数:
#   CLAUDE_CODE_OAUTH_TOKEN  Claude の鍵。CLI には、この鍵と PATH と HOME と設定のフォルダのほかの環境変数を渡さない。
#                            GitHub のトークンと署名の鍵を、AI に渡さないためである
#   RUNNER_TEMP              ジョブの一時フォルダ(必須)
#
# 結果の JSON:
#   status  ok           最後まで実行した
#           no-key       鍵が空だった
#           no-cli       CLI が無いか、署名を確かめられなかった。理由を detail に書く
#           auth-failed  鍵が使えなかった
#           usage-limit  使用量の上限に届いた
#           timeout      --timeout の時間で打ち切った
#           unreadable   CLI の出力を読めなかった
#           max-turns    --max-turns の往復で終えられなかった
#           error        そのほかの失敗
#   text    AI の最後の返答。打ち切ったときも、返答が出力されていれば入れる
#   models  応答したモデルの名前の配列(read だけ)
#   reads   AI がファイルを読んだ記録の配列(read だけ)。要素は {path, offset, limit} で、offset は読み始めの行、
#           limit は行の数である。範囲を絞らずに読んだときは、offset と limit が null になる
#
# AI の会話と返答は、標準出力にも標準エラーにも出さない。公開のログから読めるためである。
# AI を実行できなかったときも、status に書いて 0 で終わる。引数と環境の誤りは 2、このスクリプトの中の失敗は 1 で終わる。
#
# テスト: .github/scripts/tests/test-run-ai.sh
# =====================================================================
set -euo pipefail

usage() {
    echo "::error::run-ai: $1" >&2
    exit 2
}
fail() {
    echo "::error::run-ai: $1" >&2
    exit 1
}

# Claude Code の出力のファイルを読み、結果の JSON を出す perl の文。引数: <mode> <timeout の終了コード> <出力のファイル>
# CLI の終了コードは見分けに使わない。鍵が誤っていても出力は読めて、終了コードはほかの失敗と同じ 1 になるためである
read -r -d '' READ_OUTPUT <<'EOF' || true
    use strict;
    use warnings;
    my ($mode, $rc, $file) = @ARGV;
    my $json = JSON::PP->new->utf8->canonical;
    my ($result, %models, @reads);
    open my $in, "<:raw", $file or exit 2;
    my $raw = do { local $/; <$in> } // "";
    # edit の出力は JSON が1つ、read の出力は1行に1つの JSON である
    for my $text ($mode eq "edit" ? ($raw) : split /\n/, $raw) {
        next unless $text =~ /\S/;
        my $o = eval { $json->decode($text) };
        next unless ref $o eq "HASH";
        my $type = $o->{type} // "";
        $result = $o if $type eq "result";
        next unless $type eq "assistant" && ref $o->{message} eq "HASH";
        my $m = $o->{message};
        $models{ $m->{model} // "" } = 1;
        for my $c (@{ ref $m->{content} eq "ARRAY" ? $m->{content} : [] }) {
            next unless ref $c eq "HASH" && ($c->{type} // "") eq "tool_use" && ($c->{name} // "") eq "Read";
            my $args = ref $c->{input} eq "HASH" ? $c->{input} : {};
            push @reads, { path => $args->{file_path} // "", offset => $args->{offset}, limit => $args->{limit} };
        }
    }
    # <synthetic> は、Claude Code が自分で書いた応答である
    delete @models{ "", "<synthetic>" };
    my $text = ref $result eq "HASH" && !ref $result->{result} ? ($result->{result} // "") : "";
    my $api = ref $result eq "HASH" ? ($result->{api_error_status} // "") : "";
    my $subtype = ref $result eq "HASH" ? ($result->{subtype} // "") : "";
    # timeout は、打ち切ると 124 で、TERM で止まらずに KILL したときは 137 で終わる
    my $status =
          $rc == 124 || $rc == 137 ? "timeout"
        : ref $result ne "HASH" ? "unreadable"
        : $text =~ /\AFailed to authenticate/ || $api eq "401" ? "auth-failed"
        : $text =~ /\AYou've hit your/ || $api eq "429" ? "usage-limit"
        : $subtype eq "error_max_turns" ? "max-turns"
        : $subtype eq "success" && !$result->{is_error} ? "ok"
        : "error";
    print $json->encode({ status => $status, text => $text, models => [sort keys %models], reads => \@reads });
EOF

# 使い方: stop <status> [<detail>]   AI を実行しないで、理由だけの結果を書いて終わる
stop() {
    perl -MJSON::PP -e '
        my ($status, $detail) = @ARGV;
        utf8::decode($detail);
        print JSON::PP->new->utf8->canonical->encode({ status => $status, detail => $detail, text => "", models => [], reads => [] });
    ' "$1" "${2:-}" >"$OUTPUT" || fail "結果のファイルを書けません: $OUTPUT"
    exit 0
}

MODE="" DIR="" STATE="" INPUT="" OUTPUT="" LIMIT="" TURNS="" MODEL=""
while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || usage "$1 の値がありません"
    case "$1" in
    --mode) MODE="$2" ;;
    --dir) DIR="$2" ;;
    --work) STATE="$2" ;;
    --input) INPUT="$2" ;;
    --output) OUTPUT="$2" ;;
    --timeout) LIMIT="$2" ;;
    --max-turns) TURNS="$2" ;;
    --model) MODEL="$2" ;;
    *) usage "知らない引数です: $1" ;;
    esac
    shift 2
done
case "$MODE" in
read) TOOLS=Read,Grep,Glob ;;
edit) TOOLS=Read,Edit,Write,Glob,Grep ;;
*) usage "--mode は read か edit です: $MODE" ;;
esac
[ -d "$DIR" ] || usage "作業フォルダがありません: $DIR"
[ -d "$STATE" ] || usage "一時フォルダがありません: $STATE"
[ -f "$INPUT" ] && [ -r "$INPUT" ] || usage "指示の文のファイルを読めません: $INPUT"
[ -n "$OUTPUT" ] || usage "結果のファイルの場所がありません"
[ -n "$LIMIT" ] || usage "--timeout がありません"
[[ "$TURNS" =~ ^[1-9][0-9]*$ ]] || usage "--max-turns が数ではありません: $TURNS"
[ -n "${RUNNER_TEMP:-}" ] && [ -d "$RUNNER_TEMP" ] || usage "RUNNER_TEMP のフォルダがありません"
DIR=$(cd "$DIR" && pwd)
STATE=$(cd "$STATE" && pwd)
RT=$(cd "$RUNNER_TEMP" && pwd)

KEY="${CLAUDE_CODE_OAUTH_TOKEN:-}"
[ -n "$KEY" ] || stop no-key
# PATH に別の claude があっても、署名を確かめていないものは使わない
if [ -e "$RT/verified-claude-failed" ]; then
    stop no-cli "Claude の CLI を入れられませんでした: $(tail -n 1 "$RT/verified-claude-failed" | sed 's/^::error:://')"
fi
BIN=$(command -v claude) || stop no-cli "Claude の CLI が PATH にありません"

mkdir -p "$STATE/home" "$STATE/config" || fail "AI の設定のフォルダを作れません"
# 作業フォルダが RUNNER_TEMP の下にあるときに RUNNER_TEMP の全体を断ると、作業フォルダも読めなくなる
case "$DIR/" in
"$RT"/*) HIDDEN=("$STATE/home" "$STATE/config") ;;
*) HIDDEN=("$RT") ;;
esac
# deny は念のための重ねである。--tools に Bash を入れないので、AI はコマンドを実行できない
perl -MJSON::PP -e '
    my ($mode, @hidden) = @ARGV;
    print JSON::PP->new->canonical->encode({
        disableAllHooks => JSON::PP::true,
        permissions => {
            blockReadsOutsideWorkingDirectories => JSON::PP::true,
            blockWritesOutsideWorkingDirectories => JSON::PP::true,
            deny => ["Bash", ($mode eq "read" ? ("Edit", "Write") : ()), "WebFetch", "WebSearch",
                "Read(//proc/**)", "Read(//sys/**)", map { "Read(/$_/**)" } @hidden],
        },
    });
' "$MODE" "${HIDDEN[@]}" >"$STATE/settings.json" || fail "AI の設定のファイルを書けません"

ARGS=(-p)
[ -z "$MODEL" ] || ARGS+=(--model "$MODEL")
# read では、どのファイルを読んだかを調べるために、途中の記録も出力させる
case "$MODE" in
read) ARGS+=(--output-format stream-json --verbose --tools "$TOOLS" --strict-mcp-config) ;;
edit) ARGS+=(--output-format json --tools "$TOOLS" --strict-mcp-config --permission-mode acceptEdits) ;;
esac
ARGS+=(--max-turns "$TURNS" --setting-sources user --settings "$STATE/settings.json")

trap 'rm -f -- "$STATE/raw.json" "$STATE/stderr.txt"' EXIT
rc=0
(
    cd "$DIR"
    exec timeout --kill-after=1m "$LIMIT" env -i \
        PATH="$(dirname "$BIN"):/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
        HOME="$STATE/home" CLAUDE_CONFIG_DIR="$STATE/config" CLAUDE_CODE_OAUTH_TOKEN="$KEY" \
        "$BIN" "${ARGS[@]}" <"$INPUT" >"$STATE/raw.json" 2>"$STATE/stderr.txt"
) || rc=$?

perl -MJSON::PP -e "$READ_OUTPUT" "$MODE" "$rc" "$STATE/raw.json" >"$OUTPUT" || fail "AI の出力を読めません"
