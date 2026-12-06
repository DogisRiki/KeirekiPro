#!/bin/bash
# フックの共通の部品: Claude Code がフックに渡す入力の JSON を、読み込んだときに標準入力から読み、値を取り出す関数を置く。
# 読み込み方: フックの始めに「# shellcheck source=.claude/hooks/hook-json.sh」と「. "$(dirname "$0")/hook-json.sh"」を書く。
# extract <欄> [<その下の欄> ...]: 値が文字列か数のときだけ、UTF-8 の文字で出す。欄が無いときと JSON を読めないときは何も出さない。
# extract_bool <欄> [<その下の欄> ...]: extract と同じに出し、値が真偽値のときは true か false を出す。
# 前提: bash と perl(JSON::PP)。jqには依存しない。
hook_json_payload=$(cat)

extract() { hook_json_get 0 "$@"; }
extract_bool() { hook_json_get 1 "$@"; }

hook_json_get() {
    printf '%s' "$hook_json_payload" | perl -MJSON::PP -e '
        local $/; my $d = eval { JSON::PP::decode_json(<STDIN>) };
        exit 0 unless ref $d;
        my ($bool, @keys) = @ARGV; my $v = $d;
        for my $k (@keys) { $v = eval { $v->{$k} }; last unless defined $v; }
        if (defined $v && !ref $v) { binmode STDOUT, ":encoding(UTF-8)"; print $v }
        elsif ($bool && defined $v && JSON::PP::is_bool($v)) { print $v ? "true" : "false" }
    ' -- "$@" 2>/dev/null
}
