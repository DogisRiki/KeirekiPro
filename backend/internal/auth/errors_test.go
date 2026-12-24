package auth

import (
	"errors"
	"fmt"
	"reflect"
	"testing"
)

// TestError_Messages は、文言の定数が変わっていないことを確かめる。画面は、この文言をそのまま利用者に見せる。
// 500 と 403 の文言は、土台(internal/httpapi/middleware の MessageUnexpected と
// MessageForbidden)と同じでなければならない。internal/auth は依存の向きの決まりで
// internal/httpapi/middleware を読めないので、土台と同じ文字列をここに書いて比べる。
func TestError_Messages(t *testing.T) {
	tests := []struct {
		name string
		got  string
		want string
	}{
		{"MessageInvalidInput", MessageInvalidInput, "入力エラーがあります。"},
		{"MessageUnauthenticated", MessageUnauthenticated, "認証に失敗しました。"},
		{"MessageEmailNotVerified", MessageEmailNotVerified, "メールアドレスの確認が済んでいません。"},
		{"MessageUnexpected", MessageUnexpected, "予期せぬエラーが発生しました。"},
		{"MessageForbidden", MessageForbidden, "アクセス権限がありません。"},
		{"MessageLoginFailed", MessageLoginFailed, "メールアドレスまたはパスワードが正しくありません。"},
		{"MessageResendRateLimited", MessageResendRateLimited, "確認のメールは1分に1回まで送れます。少し待ってからもう一度お試しください。"},
		{"MessageMailAddressLimited", MessageMailAddressLimited, "同じ宛先には1時間に5通までメールを送れます。少し待ってからもう一度お試しください。"},
		{"MessageMailBusy", MessageMailBusy, "ただいま混み合っています。時間を置いてからもう一度お試しください。"},
		{"MessageNotResendable", MessageNotResendable, "このリンクでは確認のメールを送り直せません。"},
		{"MessageInvalidVerificationLink", MessageInvalidVerificationLink, "確認のリンクが無効です。"},
		{"MessageInvalidResetLink", MessageInvalidResetLink, "リセットリンクが無効または期限切れです。もう一度最初からお試しください。"},
		{"MessageInvalidAccess", MessageInvalidAccess, "不正なアクセスです。"},
		{"MessageInvalidTwoFactorSession", MessageInvalidTwoFactorSession, "認証セッションが無効または期限切れです。もう一度最初からお試しください。"},
		{"MessageInvalidTwoFactorCode", MessageInvalidTwoFactorCode, "認証コードが無効または期限切れです。もう一度最初からお試しください。"},
		{"MessageTwoFactorAttemptsExceeded", MessageTwoFactorAttemptsExceeded, "試行回数の上限に達しました。もう一度最初からお試しください。"},
		{"MessageTwoFactorLocked", MessageTwoFactorLocked, "確認コードの誤りが上限に達したため、ログインできません。24時間たってからログインするか、パスワードを再設定してください。"},
		{"MessageWebAuthnLoginFailed", MessageWebAuthnLoginFailed, "パスキーでログインできませんでした。もう一度お試しください。"},
		{"MessageWebAuthnRegistrationFailed", MessageWebAuthnRegistrationFailed, "パスキーを登録できませんでした。もう一度お試しください。"},
		{"MessageWebAuthnLimit", MessageWebAuthnLimit, "登録できるパスキーは10個までです。"},
		{"MessageWebAuthnNotFound", MessageWebAuthnNotFound, "パスキーが見つかりません。画面を読み込み直してください。"},
		{"MessageLastWebAuthn", MessageLastWebAuthn, "ほかのログイン方法がないため、最後のパスキーは削除できません。"},
		{"MessageAdminLastWebAuthn", MessageAdminLastWebAuthn, "管理者は、最後のパスキーを削除できません。"},
		{"MessageInvalidEnrollmentLink", MessageInvalidEnrollmentLink, "再登録リンクが無効または期限切れです。もう一度最初からお試しください。"},
		{"MessageAdminNeedsWebAuthnLogin", MessageAdminNeedsWebAuthnLogin, "管理者は、パスキーでログインしてください。"},
		{"MessageReauthenticationRequired", MessageReauthenticationRequired, "もう一度本人確認をしてください。"},
		{"MessageReauthenticationFailed", MessageReauthenticationFailed, "本人確認ができませんでした。もう一度お試しください。"},
		{"MessageReauthenticationUnavailable", MessageReauthenticationUnavailable, "この方法では本人確認ができません。"},
		{"MessageReauthenticationLocked", MessageReauthenticationLocked, "確認コードの誤りが上限に達しました。24時間たってからもう一度お試しください。"},
		{"MessageUserInfoUnavailable", MessageUserInfoUnavailable, "ユーザー情報の取得に失敗しました。"},
		{"MessageTwoFactorPrerequisiteMissing", MessageTwoFactorPrerequisiteMissing, "メールアドレスとパスワードが未設定の場合は二段階認証を有効にできません。"},
		{"MessageAdminNeedsTwoFactor", MessageAdminNeedsTwoFactor, "管理者の場合は二段階認証が必須です。"},
		{"MessageAdminTargetNotFound", MessageAdminTargetNotFound, "対象のユーザーが見つかりません。"},
		{"MessageAdminAlready", MessageAdminAlready, "対象のユーザーは既に管理者です。"},
		{"MessageAdminNeedsWebAuthn", MessageAdminNeedsWebAuthn, "管理者権限の付与には、パスキーの登録が必要です。"},
		{"MessageAdminNeedsVerifiedEmail", MessageAdminNeedsVerifiedEmail, "管理者権限の付与には、確認済みのメールアドレスが必要です。"},
		{"MessageAdminEmailMismatch", MessageAdminEmailMismatch, "メールアドレスが一致しません"},
		{"MessageAdminNotAdmin", MessageAdminNotAdmin, "対象のユーザーは管理者ではありません。"},
		{"MessageAdminSelfRevoke", MessageAdminSelfRevoke, "自分の管理者権限は解除できません。"},
		{"MessageAdminLastRevoke", MessageAdminLastRevoke, "管理者が0人になるため、管理者権限を解除できません。"},
		{"MessageAdminLastWithdraw", MessageAdminLastWithdraw, "他に管理者がいないため、退会できません。先に他のユーザーへ管理者権限を付与してください。"},
		{"MessageAdminQueryRequired", MessageAdminQueryRequired, "ユーザー名かメールアドレスを入力してください。"},
		{"MessageOIDCUnverifiedAccount", MessageOIDCUnverifiedAccount, "メールアドレスの確認が済んでいないアカウントには外部連携を結び付けられません。"},
		{"MessageOIDCUserInfoFailed", MessageOIDCUserInfoFailed, "ユーザー情報の取得に失敗しました。しばらく時間を置いてから再度お試しください。"},
		{"MessageOIDCFailed", MessageOIDCFailed, "認証に失敗しました。しばらく時間を置いてから再度お試しください。"},
		{"KindUnverifiedAccountEmail", string(KindUnverifiedAccountEmail), "UNVERIFIED_ACCOUNT_EMAIL"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if tt.got != tt.want {
				t.Errorf("%s = %q, want %q", tt.name, tt.got, tt.want)
			}
		})
	}
}

// TestError_LoginFailureMessageIsSingle は、アカウントが無いときとパスワードが違うときに、
// ログインの操作が返す誤りが、状態の番号も文言も同じ1つの形であることを確かめる。
func TestError_LoginFailureMessageIsSingle(t *testing.T) {
	noAccount := errInvalidCredentials()
	wrongPassword := errInvalidCredentials()
	if !reflect.DeepEqual(noAccount, wrongPassword) {
		t.Fatalf("errInvalidCredentials() が呼ぶたびに違う: %+v と %+v", noAccount, wrongPassword)
	}
	want := &Error{Status: 400, Message: "メールアドレスまたはパスワードが正しくありません。", Errors: map[string][]string{}}
	if !reflect.DeepEqual(noAccount, want) {
		t.Errorf("errInvalidCredentials() = %+v, want %+v", noAccount, want)
	}
}

// TestError_Shapes は、5つの答えの形を、Error の項目で表せることを確かめる。
func TestError_Shapes(t *testing.T) {
	tests := []struct {
		name string
		got  *Error
		want *Error
	}{
		{
			name: "業務の決まりで断る",
			got:  errBusiness("確認のリンクが無効です。"),
			want: &Error{Status: 400, Message: "確認のリンクが無効です。", Errors: map[string][]string{}},
		},
		{
			name: "確認の済んでいないメールアドレス",
			got:  errEmailNotVerified(KindUnverifiedAccountEmail),
			want: &Error{Status: 409, Message: "メールアドレスの確認が済んでいません。", Errors: map[string][]string{}, Kind: KindUnverifiedAccountEmail},
		},
		{
			name: "入力の誤り",
			got:  errInvalidInput(map[string][]string{"email": {"メールアドレスは入力必須です。"}}),
			want: &Error{Status: 400, Message: "入力エラーがあります。", Errors: map[string][]string{"email": {"メールアドレスは入力必須です。"}}},
		},
		{
			name: "ログインを続けるための値が無いか無効",
			got:  errUnauthenticated(),
			want: &Error{Status: 401, Message: "認証に失敗しました。", Errors: map[string][]string{}},
		},
		{
			name: "操作の相手の利用者が居ない",
			got:  errCredentialsNotFound("不正なアクセスです。"),
			want: &Error{Status: 401, Message: "不正なアクセスです。", Errors: map[string][]string{}, ClearSession: true},
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if !reflect.DeepEqual(tt.got, tt.want) {
				t.Errorf("got %+v, want %+v", tt.got, tt.want)
			}
		})
	}
}

// 認証の受け口は、この取り出し方で本文を書く。
func TestError_UnwrapsWithErrorsAs(t *testing.T) {
	wrapped := fmt.Errorf("ログイン: %w", errInvalidCredentials())
	var e *Error
	if !errors.As(wrapped, &e) {
		t.Fatalf("errors.As が *Error を取り出せない: %v", wrapped)
	}
	if e.Error() != MessageLoginFailed {
		t.Errorf("Error() = %q, want %q", e.Error(), MessageLoginFailed)
	}
}
