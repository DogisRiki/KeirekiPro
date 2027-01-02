#!/bin/bash
# =====================================================================
# 初めて参加する人の PC をセットアップするスクリプト(setup.sh)
#
# 使い方: bash .claude/scripts/setup/setup.sh <サブコマンド>
#   status        設定済みの項目と、次の設定項目のコマンドを表示する。Claude が /setup のスキルから実行する
#   github        bot の PAT を受け取り、コミット、push、PR を bot のアカウントで行う設定と、Git のフックを有効にする設定をする
#   context7      Context7 の API キーを受け取り、Windows ではユーザー環境変数に、ほかの OS では Claude Code の設定に書く
#   localstack    LocalStack の認証トークンを受け取り、docker/localstack/.env.local に書く
#   google        Google のクライアントIDとクライアントシークレットを受け取り、同じファイルに書く
#   github-login  GitHub のクライアントIDとクライアントシークレットを受け取り、同じファイルに書く
#
# status のほかは、参加する人が自分のターミナルで実行する。入力した値は、画面に表示せず、コマンドの引数にも
# 書かない(ほかのプログラムから引数が見えるため)。Claude は .env.local を読まないので、完了した設定項目の名前だけを
# 共通の git のフォルダの keirekipro-setup/done に書き、status はそれを読む。
#
# 終了コード: 0(成功)、1(失敗。理由を標準エラーに出力する)、64(使い方の誤り)
#
# macOS の bash 3.2 でも動く書き方にする。前提: bash・perl(JSON::PP)・git。github は gh も使う
# テスト: .claude/scripts/setup/tests/test-setup.sh
# =====================================================================
set -u
# Windows の Git Bash が、git と gh に渡す引数をパスとして書き換えるのを止める
export MSYS2_ARG_CONV_EXCL='*' MSYS_NO_PATHCONV=1

BOT="DogisRiki-bot"
REPO_URL="https://github.com/DogisRiki/KeirekiPro.git"
STEPS="guard github context7 localstack google github-login"
SELF=".claude/scripts/setup/setup.sh"
ENV_REL="docker/localstack/.env.local"
HOOKS=".github/git-hooks"

die() {
    printf '%s\n' "$@" >&2
    exit 1
}

usage() {
    echo "使い方: bash $SELF status | github | context7 | localstack | google | github-login" >&2
    exit 64
}

is_windows() {
    case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) return 0 ;; *) return 1 ;; esac
}

HERE=$(cd "$(dirname "$0")" && git rev-parse --show-toplevel 2>/dev/null) ||
    die "KeirekiPro のフォルダの中のスクリプトを実行してください。"
# worktree で開いたセッションからも、元のリポジトリのフォルダに書く。新しい worktree は、そこからコピーされる
MAIN=$(git -C "$HERE" worktree list --porcelain | sed -n '1s/^worktree //p' | tr -d '\r')
DONE_DIR="$(git -C "$HERE" rev-parse --path-format=absolute --git-common-dir)/keirekipro-setup"
BOT_DIR="$HOME/.gh-bot"
if is_windows; then
    BOT_DIR=$(cygpath -w "$BOT_DIR")
fi

mark_done() { # <設定項目の名前>
    mkdir -p "$DONE_DIR" || die "$DONE_DIR を作成できませんでした。"
    grep -qx "$1" "$DONE_DIR/done" 2>/dev/null || printf '%s\n' "$1" >>"$DONE_DIR/done"
}

is_marked() { # <設定項目の名前>
    grep -qx "$1" "$DONE_DIR/done" 2>/dev/null
}

bot_login() {
    GH_CONFIG_DIR="$BOT_DIR" gh api user --jq .login 2>/dev/null | tr -d '\r'
}

VALUE=""
# 値を1つ読み、VALUE に入れる。<今の値があるか> が 1 のときは、空の入力を「今の値を使う」と読み、VALUE を空にする
ask_value() { # <値の名前> <今の値があるか>
    local note=""
    [ "$2" = 1 ] && note="今の値を使うときは、何も入力せずに Enter を押してください。"
    while :; do
        printf '%s を貼り付けて Enter を押してください(%s入力した文字は表示されません): ' "$1" "$note"
        IFS= read -rs VALUE || {
            printf '\n'
            die "入力されなかったので、何も変更せずに終了します。"
        }
        printf '\n'
        # ターミナルによっては、貼り付けた文字の前後に貼り付けを表す制御文字が付く
        VALUE=${VALUE//$'\033[200~'/}
        VALUE=${VALUE//$'\033[201~'/}
        VALUE=$(printf '%s' "$VALUE" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
        case "$VALUE" in
            '')
                [ "$2" = 1 ] && return 0
                echo "何も入力されていません。もう一度貼り付けてください。"
                ;;
            # .env.local とシェルの設定ファイルで、別の意味に読まれる文字を断る
            *[!A-Za-z0-9._~+/=:-]*) echo "空白か、使用できない文字が含まれています。値だけをコピーして、もう一度貼り付けてください。" ;;
            *) return 0 ;;
        esac
    done
}

# 標準入力の値で、<ファイル> の <名前> の行を書き直す。同じ名前の行は1つにまとめ、無ければ最後に追加する
IFS= read -r -d '' SET_LINE <<'PERL' || true
use strict;
use warnings;
my ($file, $name, $before, $after) = @ARGV;
my $value = do { local $/; <STDIN> };
my @lines;
if (-e $file) {
    open my $in, '<:raw', $file or die "$file: $!\n";
    @lines = <$in>;
    close $in;
}
$lines[-1] .= "\n" if @lines && $lines[-1] !~ /\n\z/;
my $line = "$before$name=$after$value$after\n";
my (@out, $written);
for (@lines) {
    if (/\A\s*(?:export\s+)?\Q$name\E\s*=/) {
        push @out, $line unless $written++;
        next;
    }
    push @out, $_;
}
push @out, $line unless $written;
open my $fh, '>:raw', $file or die "$file: $!\n";
print {$fh} @out or die "$file: $!\n";
close $fh or die "$file: $!\n";
PERL

env_has_value() {
    grep -Eq "^[[:space:]]*(export[[:space:]]+)?$1[[:space:]]*=[[:space:]]*[^[:space:]]" "$MAIN/$ENV_REL" 2>/dev/null &&
        ! grep -Eq "^[[:space:]]*(export[[:space:]]+)?$1[[:space:]]*=[[:space:]]*[\"']?your-" "$MAIN/$ENV_REL"
}

save_env_value() { # <名前> <値の説明>
    local has=0
    env_has_value "$1" && has=1
    while :; do
        ask_value "$2" "$has"
        case "$1=$VALUE" in
            *_CLIENT_ID= | *_CLIENT_SECRET= | *_TOKEN=) return 0 ;;
            GOOGLE_CLIENT_ID=*.apps.googleusercontent.com) break ;;
            GOOGLE_CLIENT_ID=*) echo "クライアントIDは .apps.googleusercontent.com で終わります。クライアントIDをコピーして、もう一度貼り付けてください。" ;;
            GOOGLE_CLIENT_SECRET=*.apps.googleusercontent.com) echo "これはクライアントIDです。クライアントシークレットをコピーして、もう一度貼り付けてください。" ;;
            *) break ;;
        esac
    done
    printf '%s' "$VALUE" | perl -e "$SET_LINE" "$MAIN/$ENV_REL" "$1" "" "" || die "$MAIN/$ENV_REL に書き込めませんでした。"
}

save_env() { # <設定項目の名前> <名前> <値の説明> [<名前> <値の説明>]...
    local step="$1"
    shift
    if [ ! -f "$MAIN/$ENV_REL" ]; then
        { cp "$HERE/$ENV_REL.example" "$MAIN/$ENV_REL" && chmod 600 "$MAIN/$ENV_REL"; } || die "$MAIN/$ENV_REL を作成できませんでした。"
    fi
    while [ $# -gt 0 ]; do
        save_env_value "$1" "$2"
        shift 2
    done
    if [ "$HERE" != "$MAIN" ]; then
        cp "$MAIN/$ENV_REL" "$HERE/$ENV_REL" || die "$HERE/$ENV_REL に書き込めませんでした。"
    fi
    mark_done "$step"
    echo "保存しました。Claude に「完了しました」と入力してください。"
}

# ほかのアカウントが残っていると、ターミナルからの push と PR が、bot ではないアカウントで行われる
logout_default_gh() {
    local name answer
    while name=$(unset GH_CONFIG_DIR && gh config get user --host github.com 2>/dev/null | tr -d '\r') && [ -n "$name" ]; do
        printf 'この PC の gh は、%s でログインしています。このままだと、bot ではないアカウントで push されることがあります。\n' "$name"
        printf 'ログアウトする場合は y、中断する場合は n を入力して Enter を押してください: '
        IFS= read -r answer || answer=""
        case "$answer" in
            y | Y) (unset GH_CONFIG_DIR && gh auth logout --hostname github.com --user "$name") || die "ログアウトできませんでした。" ;;
            *) die "ログアウトしなかったため、設定は完了していません。ログアウトできる状態になったら、同じコマンドを再実行してください。" ;;
        esac
    done
}

login_bot() {
    local has=0 login
    mkdir -p "$HOME/.gh-bot" || die "$HOME/.gh-bot を作成できませんでした。"
    [ "$(bot_login)" = "$BOT" ] && has=1
    ask_value "bot の PAT" "$has"
    if [ -n "$VALUE" ]; then
        printf '%s\n' "$VALUE" | GH_CONFIG_DIR="$BOT_DIR" gh auth login --hostname github.com --git-protocol https --with-token ||
            die "ログインできませんでした。PAT をコピーし直して、同じコマンドを再実行してください。"
        VALUE=""
    fi
    login=$(bot_login)
    if [ "$login" != "$BOT" ]; then
        [ -z "$login" ] || GH_CONFIG_DIR="$BOT_DIR" gh auth logout --hostname github.com --user "$login" >/dev/null 2>&1
        die "$BOT の PAT ではありません(${login:-アカウントを確認できませんでした})。所有者から受け取った PAT を貼り付けてください。"
    fi
    # gh は、OS の資格情報の保存先を使えないと、PAT を平文でファイルに書く
    if grep -q oauth_token "$HOME/.gh-bot/hosts.yml" 2>/dev/null; then
        GH_CONFIG_DIR="$BOT_DIR" gh auth logout --hostname github.com --user "$BOT" >/dev/null 2>&1
        die "PAT を安全に保存できなかったので、ログアウトしました。" \
            "OS の資格情報の保存先を使えるようにして(Linux では gnome-keyring などを起動して)、同じコマンドを再実行してください。"
    fi
    echo "$BOT でログインしました。"
}

# 標準入力の値を、Claude Code の設定ファイルの env の <名前> に書く。ほかの設定は残す
IFS= read -r -d '' SET_JSON_ENV <<'PERL' || true
use strict;
use warnings;
my ($file, $name) = @ARGV;
my $value = do { local $/; <STDIN> };
utf8::decode($value);
my $json = {};
if (-s $file) {
    open my $in, '<:raw', $file or die "$file: $!\n";
    $json = JSON::PP->new->utf8->decode(do { local $/; <$in> });
    close $in;
}
$json->{env}{$name} = $value;
my $text = JSON::PP->new->utf8->canonical->pretty->indent_length(4)->encode($json);
open my $fh, '>:raw', $file or die "$file: $!\n";
print {$fh} $text or die "$file: $!\n";
close $fh or die "$file: $!\n";
PERL

set_git() {
    local email folder
    email=$(GH_CONFIG_DIR="$BOT_DIR" gh api user --jq '"\(.id)+\(.login)@users.noreply.github.com"' | tr -d '\r') && [ -n "$email" ] ||
        die "bot のメールアドレスを取得できませんでした。同じコマンドを再実行してください。"
    if ! {
        git -C "$MAIN" config user.name "$BOT" &&
            git -C "$MAIN" config user.email "$email" &&
            git -C "$MAIN" remote set-url origin "$REPO_URL" &&
            git -C "$MAIN" config core.hooksPath "$HOOKS" &&
            git -C "$MAIN" config --replace-all credential.https://github.com.helper "" &&
            git -C "$MAIN" config --add credential.https://github.com.helper '!gh auth git-credential'
    }; then
        die "git の設定を書き込めませんでした。"
    fi
    for folder in "$MAIN" "$HERE"; do
        mkdir -p "$folder/.claude"
        printf '%s' "$BOT_DIR" | perl -MJSON::PP -e "$SET_JSON_ENV" "$folder/.claude/settings.local.json" GH_CONFIG_DIR ||
            die "$folder/.claude/settings.local.json に書き込めませんでした。"
    done
    (unset GH_CONFIG_DIR && git -C "$MAIN" ls-remote origin HEAD >/dev/null) || die "GitHub のリポジトリを読み込めませんでした。"
    # --dry-run は、書き込む権限を GitHub に確認するだけで、何も送らない
    GH_CONFIG_DIR="$BOT_DIR" GIT_TERMINAL_PROMPT=0 git -C "$MAIN" push --dry-run --quiet origin HEAD:refs/heads/setup-check ||
        die "GitHub のリポジトリに書き込めません。所有者に、bot の PAT の scopes に repo と workflow があるかの確認を依頼してください。"
}

pwsh_bash() {
    pwsh -NoLogo -NonInteractive -Command '(Get-Command bash -ErrorAction SilentlyContinue).Definition' 2>/dev/null |
        tr -d '\r' | tail -n 1
}

# PowerShell には Git Bash の bash が登録されないので、手順書の「bash …」のコマンドが動かない
add_bash_alias() {
    local bash_exe
    is_windows && command -v pwsh >/dev/null 2>&1 || return 0
    bash_exe="$(cygpath -w /)bin\\bash.exe"
    [ "$(pwsh_bash)" != "$bash_exe" ] || return 0
    # 同じ名前の Set-Alias が前にあっても、最後の行が使われる
    # shellcheck disable=SC2016
    KP_BASH="$bash_exe" pwsh -NoProfile -Command '
        $ErrorActionPreference = "Stop"
        New-Item -ItemType Directory -Force (Split-Path $PROFILE) > $null
        Add-Content $PROFILE "`nSet-Alias bash `"$env:KP_BASH`""' ||
        die "PowerShell 7 で bash を使う設定を書き込めませんでした。"
    [ "$(pwsh_bash)" = "$bash_exe" ] ||
        die "PowerShell 7 の bash が $bash_exe になりません。表示された文を Claude に送ってください。"
}

cmd_github() {
    command -v gh >/dev/null 2>&1 || die "gh が見つかりません。参加者セットアップ手順の「2. ツールをインストールする」を行ってから、再実行してください。"
    unset GH_TOKEN GITHUB_TOKEN
    logout_default_gh
    login_bot
    set_git
    add_bash_alias
    echo "コミット、push、PR を bot のアカウントで行う設定が完了しました。Claude に「完了しました」と入力してください。"
}

cmd_context7() {
    local has=0 profile settings
    [ -n "${CONTEXT7_API_KEY:-}" ] && has=1
    ask_value "Context7 の API キー" "$has"
    if [ -n "$VALUE" ]; then
        if is_windows; then
            # shellcheck disable=SC2016
            printf '%s' "$VALUE" | powershell.exe -NoProfile -Command \
                '[Environment]::SetEnvironmentVariable("CONTEXT7_API_KEY", [Console]::In.ReadToEnd().Trim(), "User")' ||
                die "環境変数に書き込めませんでした。"
        else
            # Dock などから開いたアプリは、シェルの設定ファイルの環境変数を受け取らないことがあるので、Claude Code の設定に書く
            settings="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
            mkdir -p "$(dirname "$settings")" || die "$(dirname "$settings") を作成できませんでした。"
            [ -e "$settings" ] || (umask 077 && : >"$settings")
            printf '%s' "$VALUE" | perl -MJSON::PP -e "$SET_JSON_ENV" "$settings" CONTEXT7_API_KEY || die "$settings に書き込めませんでした。"
            # シェルで設定した値は Claude Code の設定より優先されるので、残っている古い値も書き直す
            for profile in "$HOME/.zshrc" "$HOME/.zprofile" "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"; do
                grep -q '^[[:space:]]*export[[:space:]]*CONTEXT7_API_KEY=' "$profile" 2>/dev/null || continue
                printf '%s' "$VALUE" | perl -e "$SET_LINE" "$profile" CONTEXT7_API_KEY "export " '"' || die "$profile に書き込めませんでした。"
            done
        fi
    fi
    mark_done context7
    echo "保存しました。Claude デスクトップアプリを終了して開き直し、もう一度 /setup と入力してください。"
}

github_ready() {
    [ "$(git -C "$MAIN" config user.name)" = "$BOT" ] &&
        [ "$(git -C "$MAIN" config remote.origin.url)" = "$REPO_URL" ] &&
        [ "$(git -C "$MAIN" config core.hooksPath)" = "$HOOKS" ] &&
        git -C "$MAIN" config --get-all credential.https://github.com.helper | grep -q 'gh auth git-credential' &&
        grep -q GH_CONFIG_DIR "$MAIN/.claude/settings.local.json" 2>/dev/null &&
        [ "$(bot_login)" = "$BOT" ]
}

step_ready() { # <設定項目の名前>
    case "$1" in
        guard) (cd "$HERE" && CLAUDE_PROJECT_DIR="$HERE" bash .claude/hooks/check-gate-launcher.sh </dev/null >/dev/null 2>&1) ;;
        github) github_ready ;;
        context7) [ -n "${CONTEXT7_API_KEY:-}" ] || is_marked context7 ;;
        *) [ -f "$MAIN/$ENV_REL" ] && is_marked "$1" ;;
    esac
}

cmd_status() {
    local step finished="" left="" next="" missing="" absent="" tool shell=bash
    for tool in git gh docker claude; do
        command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
    done
    if is_windows; then
        command -v pwsh >/dev/null 2>&1 || missing="$missing pwsh"
        shell="& \"$(cygpath -w /)bin\\bash.exe\""
    fi
    if [ -z "$missing" ] && ! docker info >/dev/null 2>&1; then
        missing=" docker(起動していない)"
    fi
    [ -z "$missing" ] || echo "不足しているツール:$missing"

    for step in $STEPS; do
        if step_ready "$step"; then
            finished="$finished $step"
        else
            left="$left $step"
            [ -n "$next" ] || next="$step"
        fi
    done
    echo "設定済み:${finished:- 無し}"
    echo "未完了:${left:- 無し}"

    # GH_CONFIG_DIR と CONTEXT7_API_KEY は、アプリを開き直すまでセッションに入らないことがある
    case "$next" in
        guard | github | context7) ;;
        *)
            [ -n "${GH_CONFIG_DIR:-}" ] || absent="$absent github"
            [ -n "${CONTEXT7_API_KEY:-}" ] || absent="$absent context7"
            if [ -n "$absent" ]; then
                echo "まだ反映されていない設定項目:$absent"
                echo "次: アプリを開き直す"
                return 0
            fi
            ;;
    esac
    case "$next" in
        '') echo "次: 最終確認" ;;
        guard) echo "次: guard" ;;
        *)
            echo "次: $next"
            echo "コマンド: $shell $SELF $next"
            ;;
    esac
}

[ $# -eq 1 ] || usage
case "$1" in
    status)
        cmd_status
        exit 0
        ;;
    github | context7 | localstack | google | github-login) ;;
    *) usage ;;
esac
# KP_SETUP_TEST は、テストが値を標準入力から渡すときだけ使う
[ -t 0 ] || [ -n "${KP_SETUP_TEST:-}" ] || die "このコマンドは、参加する人が自分のターミナルで実行してください。"
case "$1" in
    github) cmd_github ;;
    context7) cmd_context7 ;;
    localstack) save_env localstack LOCALSTACK_AUTH_TOKEN "LocalStack の認証トークン" ;;
    google) save_env google GOOGLE_CLIENT_ID "Google のクライアントID" GOOGLE_CLIENT_SECRET "Google のクライアントシークレット" ;;
    github-login) save_env github-login GITHUB_CLIENT_ID "GitHub の Client ID" GITHUB_CLIENT_SECRET "GitHub の Client secret" ;;
esac
