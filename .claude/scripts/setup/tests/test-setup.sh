#!/bin/bash
# =====================================================================
# .claude/scripts/setup/setup.sh(参加する人の PC をセットアップするスクリプト)のテスト
#
# HOME とリポジトリを一時フォルダに作り、PATH の先頭にダミーの gh と PowerShell を置く。この PC の設定と GitHub には触れない。
# 実行(どの OS でも同じ): bash .claude/scripts/setup/tests/test-setup.sh
# =====================================================================
set -u

WINDOWS=0
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) WINDOWS=1 ;; esac
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TMP_ROOT=$(mktemp -d) || exit 1
trap 'rm -r "${TMP_ROOT:?}"' EXIT
# git は、/tmp の形のパスを Windows のパスとして読めない
[ "$WINDOWS" = 0 ] || TMP_ROOT=$(cygpath -m "$TMP_ROOT")
unset CLAUDE_CONFIG_DIR GH_CONFIG_DIR GH_TOKEN GITHUB_TOKEN CONTEXT7_API_KEY
export KP_SETUP_TEST=1 GIT_CONFIG_GLOBAL="$TMP_ROOT/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name test
git config --global user.email test@example.com
git config --global url."$TMP_ROOT/origin.git".insteadOf https://github.com/DogisRiki/KeirekiPro.git

mkdir -p "$TMP_ROOT/bin"
cat >"$TMP_ROOT/bin/gh" <<'GH'
#!/bin/bash
d="${GH_CONFIG_DIR:-$HOME/.config/gh}"
printf '%s\n' "$*" >>"$FAKE_GH_CALLS"
case "$1 ${2:-}" in
    "auth login")
        IFS= read -r token
        case "$token" in good-*) user=DogisRiki-bot ;; other-*) user=someone ;; *) exit 1 ;; esac
        printf '%s' "$user" >"$d/user"
        [ -z "${FAKE_GH_PLAIN:-}" ] || printf 'oauth_token: %s\n' "$token" >"$d/hosts.yml"
        ;;
    "auth logout") rm -f "$d/user" "$d/hosts.yml" ;;
    "config get") [ -f "$d/user" ] && cat "$d/user" ;;
    "api user")
        [ -f "$d/user" ] || exit 1
        case "$*" in *noreply*) printf '1+%s@users.noreply.github.com\n' "$(cat "$d/user")" ;; *) cat "$d/user" ;; esac
        ;;
    *) exit 9 ;;
esac
GH
# プロファイルの Set-Alias の代わりに、bash の場所を $HOME/pwsh-bash に書くダミーの PowerShell 7
cat >"$TMP_ROOT/bin/pwsh" <<'PWSH'
#!/bin/bash
case "$*" in
    *Add-Content*) printf '%s\r\n' "$KP_BASH" >>"$HOME/pwsh-bash" ;;
    *Get-Command*) [ ! -f "$HOME/pwsh-bash" ] || tail -n 1 "$HOME/pwsh-bash" ;;
esac
PWSH
for tool in docker claude; do printf '#!/bin/sh\nexit 0\n' >"$TMP_ROOT/bin/$tool"; done
# 標準入力の API キーを、ユーザー環境変数の代わりにファイルに書く
# shellcheck disable=SC2016
printf '#!/bin/bash\ncat >"$HOME/user-env"\n' >"$TMP_ROOT/bin/powershell.exe"
chmod +x "$TMP_ROOT/bin/"*
PATH="$(cd "$TMP_ROOT/bin" && pwd):$PATH"
export PATH

pass=0
fail=0
check() { # <名前> <期待> <実際>
    if [ "$2" = "$3" ]; then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$1"
    else
        fail=$((fail + 1))
        printf 'NG: %s\n  期待: %s\n  実際: %s\n' "$1" "$2" "$3"
    fi
}
has() { # <名前> <出力に含むはずの文>
    case "$out" in *"$2"*) check "$1" 0 0 ;; *) check "$1" "$2" "$out" ;; esac
}
hasnt() { # <名前> <出力に含まないはずの文>
    case "$out" in *"$2"*) check "$1" "「$2」が無い" "$out" ;; *) check "$1" 0 0 ;; esac
}

new_pc() {
    PC=$(mktemp -d "$TMP_ROOT/pc.XXXXXX")
    WORK="$PC/work"
    ENV_FILE="$WORK/docker/localstack/.env.local"
    export HOME="$PC/home" FAKE_GH_CALLS="$PC/calls"
    mkdir -p "$HOME" "$WORK/.claude/hooks" "$WORK/.claude/scripts/setup" "$WORK/docker/localstack"
    : >"$FAKE_GH_CALLS"
    git -C "$WORK" init -q -b main
    cp "$ROOT/.claude/scripts/setup/setup.sh" "$WORK/.claude/scripts/setup/"
    cp "$ROOT/docker/localstack/.env.local.example" "$WORK/docker/localstack/"
    # shellcheck disable=SC2016
    printf 'exit "${FAKE_GUARD:-0}"\n' >"$WORK/.claude/hooks/check-gate-launcher.sh"
    printf '.env.local\n.claude/settings.local.json\n' >"$WORK/.gitignore"
    git -C "$WORK" add -A
    git -C "$WORK" commit -qm init
    git -C "$WORK" remote add origin git@example.com:old.git
    [ -d "$TMP_ROOT/origin.git" ] || git clone -q --bare "$WORK" "$TMP_ROOT/origin.git"
}
run() { # <入力> <サブコマンド> [<フォルダ>]
    out=$(printf '%b' "$1" | bash "${3:-$WORK}/.claude/scripts/setup/setup.sh" "$2" 2>&1)
    rc=$?
}
line() { grep "^$1=" "$ENV_FILE"; }

new_pc
run '' ''
check "サブコマンドが無ければ使い方を出す" 64 "$rc"
run '' wrong
check "知らないサブコマンドは使い方を出す" 64 "$rc"
out=$(KP_SETUP_TEST='' bash "$WORK/.claude/scripts/setup/setup.sh" localstack </dev/null 2>&1)
check "ターミナルでなければ値を受け取らない" 1 $?

export FAKE_GUARD=2
run '' status
has "何も終わっていなければ guard から始める" "次: guard"
export FAKE_GUARD=0
run '' status
has "guard の次は github" "次: github"
has "そのまま実行できるコマンドを出す" "bash$([ "$WINDOWS" = 0 ] || printf '.exe"') .claude/scripts/setup/setup.sh github"
has "残りを並べる" "未完了: github context7 localstack google github-login"
printf 'LOCALSTACK_AUTH_TOKEN=ls-real\n' >"$ENV_FILE"
run '' status
has ".env.local に値があっても、記録が無ければ残りに出す" "localstack google"
hasnt "status は値を出さない" "ls-real"

new_pc
printf 'C:\\Windows\\System32\\bash.exe\r\n' >"$HOME/pwsh-bash"
printf '{"permissions":{"allow":["Bash(ls)"]},"env":{"A":"日本"}}' >"$WORK/.claude/settings.local.json"
run 'bad\n' github
check "使えない PAT は失敗にする" 1 "$rc"
run 'other-1\n' github
check "別の人のトークンは失敗にする" 1 "$rc"
has "別の人のトークンだったことを出す" "DogisRiki-bot の PAT ではありません(someone)"
check "別の人のログインを残さない" no "$([ -f "$HOME/.gh-bot/user" ] && echo yes || echo no)"
export FAKE_GH_PLAIN=1
run 'good-1\n' github
check "平文で保存されたら失敗にする" 1 "$rc"
check "平文の PAT を残さない" no "$([ -f "$HOME/.gh-bot/hosts.yml" ] && echo yes || echo no)"
unset FAKE_GH_PLAIN
run '\n  good-1 \r\n' github
check "bot の PAT で設定が終わる" 0 "$rc"
has "ログインしたアカウントを出す" "DogisRiki-bot でログインしました。"
hasnt "PAT を画面に出さない" "good-1"
check "PAT を gh の引数に書かない" 0 "$(grep -c good-1 "$FAKE_GH_CALLS")"
check "コミットのアカウント" "DogisRiki-bot 1+DogisRiki-bot@users.noreply.github.com" \
    "$(git -C "$WORK" config --local user.name) $(git -C "$WORK" config --local user.email)"
check "リモートを HTTPS にする" https://github.com/DogisRiki/KeirekiPro.git "$(git -C "$WORK" config remote.origin.url)"
check "資格情報は gh だけから読む" ",!gh auth git-credential," \
    "$(git -C "$WORK" config --get-all credential.https://github.com.helper | tr '\n' ',')"
# shellcheck disable=SC2016
bot_dir="$HOME/.gh-bot"
[ "$WINDOWS" = 0 ] || bot_dir=$(cygpath -w "$bot_dir")
check "settings.local.json に足し、前の設定を残す" "$bot_dir 日本 Bash(ls)" \
    "$(perl -MJSON::PP -e 'local $/; my $j = decode_json(<STDIN>); binmode STDOUT, ":utf8"; print "$j->{env}{GH_CONFIG_DIR} $j->{env}{A} $j->{permissions}{allow}[0]"' <"$WORK/.claude/settings.local.json")"
if [ "$WINDOWS" = 1 ]; then
    check "PowerShell 7 の bash が別の場所を指していたら、Git Bash に変える" "$(cygpath -w /)bin\\bash.exe" "$(tail -n 1 "$HOME/pwsh-bash" | tr -d '\r')"
fi
check "Git のフックを有効にする" .github/git-hooks "$(git -C "$WORK" config core.hooksPath)"
run '\n' github
[ "$WINDOWS" = 0 ] || check "PowerShell 7 の設定を重ねない" 2 "$(wc -l <"$HOME/pwsh-bash" | tr -d ' ')"
check "もう一度実行し、何も貼らなければ今の PAT を使う" 0 "$rc"
check "資格情報の設定を重ねない" 2 "$(git -C "$WORK" config --get-all credential.https://github.com.helper | wc -l | tr -d ' ')"
run '' status
has "github が終われば context7 に進む" "次: context7"
git -C "$WORK" config --unset core.hooksPath
run '' status
has "Git のフックが有効でなければ github を未完了に出す" "次: github"
git -C "$WORK" config core.hooksPath .github/git-hooks

new_pc
mkdir -p "$HOME/.config/gh"
printf me >"$HOME/.config/gh/user"
run 'n\n' github
check "ほかのアカウントのログアウトを断られたら終える" 1 "$rc"
check "断られたらログアウトしない" me "$(cat "$HOME/.config/gh/user")"
run 'y\ngood-1\n' github
check "ほかのアカウントをログアウトして設定を終える" 0 "$rc"
check "ほかのアカウントのログインが残らない" no "$([ -f "$HOME/.config/gh/user" ] && echo yes || echo no)"

printf 'alias a=b' >"$HOME/.bashrc"
run 'ctx7sk-1\n' context7
has "アプリを開き直すよう頼む" "開き直し"
hasnt "API キーを画面に出さない" "ctx7sk-1"
if [ "$WINDOWS" = 1 ]; then
    check "API キーを標準入力で PowerShell に渡す" ctx7sk-1 "$(cat "$HOME/user-env")"
else
    claude_env() {
        perl -MJSON::PP -e 'local $/; my $j = decode_json(<STDIN>); print "$j->{env}{CONTEXT7_API_KEY} ", $j->{model} // "";' <"$HOME/.claude/settings.json"
    }
    check "API キーを Claude Code の設定に書く" "ctx7sk-1 " "$(claude_env)"
    check "新しい設定ファイルは、ほかのユーザーが読めない" yes "$([ -n "$(find "$HOME/.claude/settings.json" -perm 600)" ] && echo yes || echo no)"
    check "シェルの設定ファイルに API キーを追加しない" 'alias a=b' "$(cat "$HOME/.bashrc")"
    printf '{"model":"opus","env":{"CONTEXT7_API_KEY":"old"}}' >"$HOME/.claude/settings.json"
    printf '\nexport CONTEXT7_API_KEY=old\n' >>"$HOME/.bashrc"
    run 'ctx7sk-2\n' context7
    check "書き直しても、ほかの設定を残す" "ctx7sk-2 opus" "$(claude_env)"
    check "シェルの設定ファイルに残った古い API キーも書き直す" 'alias a=b
export CONTEXT7_API_KEY="ctx7sk-2"' "$(cat "$HOME/.bashrc")"
    printf 'broken' >"$HOME/.claude/settings.json"
    run 'ctx7sk-3\n' context7
    check "読めない設定ファイルは失敗にする" 1 "$rc"
    check "読めない設定ファイルを上書きしない" broken "$(cat "$HOME/.claude/settings.json")"
fi
run '' status
has "環境変数がセッションに入るまで、アプリを開き直すよう出す" "次: アプリを開き直す"
has "反映されていない設定項目の名前を出す" "まだ反映されていない設定項目: github context7"
export GH_CONFIG_DIR="$HOME/.gh-bot" CONTEXT7_API_KEY=ctx7sk-2
run '' status
has "開き直したあとは localstack に進む" "次: localstack"

run '' localstack
check "入力が途中で終わったら失敗にする" 1 "$rc"
# shellcheck disable=SC2016
run '\nls a\nls-$x\n\033[200~ls-1\033[201~\r\n' localstack
check "空と使えない文字を断り、貼り直した値を受け取る" 0 "$rc"
check "認証トークンを書く" LOCALSTACK_AUTH_TOKEN=ls-1 "$(line LOCALSTACK_AUTH_TOKEN)"
hasnt "認証トークンを画面に出さない" "ls-1"
[ "$WINDOWS" = 1 ] || check "新しい .env.local は、ほかのユーザーが読めない" yes "$([ -n "$(find "$ENV_FILE" -perm 600)" ] && echo yes || echo no)"
run '\n' google
check "例の値のままなら、空の入力を受け付けない" 1 "$rc"
run 'GOCSPX-1\n1.apps.googleusercontent.com\n1.apps.googleusercontent.com\nGOCSPX-1\n' google
check "ID とシークレットの貼り間違いを断る" 0 "$rc"
check "Google の値を書く" "GOOGLE_CLIENT_ID=1.apps.googleusercontent.com GOOGLE_CLIENT_SECRET=GOCSPX-1" \
    "$(line GOOGLE_CLIENT_ID) $(line GOOGLE_CLIENT_SECRET)"
run '' status
has "途中でやめても、続きから案内する" "次: github-login"
printf 'export GITHUB_CLIENT_ID="old"\r\n' >>"$ENV_FILE"
run 'Ov1\nsec1\n' github-login
check "同じ名前の行を1つにまとめる" 1 "$(grep -c GITHUB_CLIENT_ID "$ENV_FILE")"
run '\nsec2\n' github-login
check "空の入力は今の値を残し、貼った値だけを変える" "GITHUB_CLIENT_ID=Ov1 GITHUB_CLIENT_SECRET=sec2" \
    "$(line GITHUB_CLIENT_ID) $(line GITHUB_CLIENT_SECRET)"
check "ほかの値を変えない" LOCALSTACK_AUTH_TOKEN=ls-1 "$(line LOCALSTACK_AUTH_TOKEN)"
run '' status
has "すべて終わったら仕上げに進む" "未完了: 無し
次: 最終確認"

git -C "$WORK" worktree add -q "$PC/tree" -b tree
run '' status "$PC/tree"
has "worktree からも同じ記録を読む" "次: 最終確認"
run 'ls-2\n' localstack "$PC/tree"
check "worktree から実行しても、元のリポジトリのフォルダに書く" LOCALSTACK_AUTH_TOKEN=ls-2 "$(line LOCALSTACK_AUTH_TOKEN)"
cmp -s "$ENV_FILE" "$PC/tree/docker/localstack/.env.local"
check "worktree にも同じ中身を書く" 0 $?
rm "$ENV_FILE"
run '' status
has ".env.local を消したら、記録があっても残りに出す" "未完了: localstack google github-login"

printf '\n%d 件成功、%d 件失敗\n' "$pass" "$fail"
[ "$fail" = 0 ]
