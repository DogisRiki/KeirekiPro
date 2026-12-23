package httpapi

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
)

type wantResponse struct {
	status      int
	cookies     []string
	location    string
	contentType string
	body        string
}

func recordResponse(t *testing.T, visit func(http.ResponseWriter) error) wantResponse {
	t.Helper()
	rec := httptest.NewRecorder()
	if err := visit(rec); err != nil {
		t.Fatalf("応答を書けない: %v", err)
	}
	res := rec.Result()
	t.Cleanup(func() { _ = res.Body.Close() })
	return wantResponse{
		status:      res.StatusCode,
		cookies:     res.Header.Values("Set-Cookie"),
		location:    res.Header.Get("Location"),
		contentType: res.Header.Get("Content-Type"),
		body:        rec.Body.String(),
	}
}

func checkResponse(t *testing.T, name string, got, want wantResponse) {
	t.Helper()
	if !reflect.DeepEqual(got, want) {
		t.Errorf("%s の応答 = %+v, want %+v", name, got, want)
	}
}

func visitors(r authResponse) map[string]func(http.ResponseWriter) error {
	return map[string]func(http.ResponseWriter) error{
		"VerifyTwoFactorAuth":             r.VisitVerifyTwoFactorAuthResponse,
		"ResendEmailVerification":         r.VisitResendEmailVerificationResponse,
		"ResendEmailVerificationForLogin": r.VisitResendEmailVerificationForLoginResponse,
		"VerifyEmail":                     r.VisitVerifyEmailResponse,
		"Login":                           r.VisitLoginResponse,
		"Logout":                          r.VisitLogoutResponse,
		"StartOidcAuthorization":          r.VisitStartOidcAuthorizationResponse,
		"HandleOidcCallback":              r.VisitHandleOidcCallbackResponse,
		"ResetPassword":                   r.VisitResetPasswordResponse,
		"RequestPasswordReset":            r.VisitRequestPasswordResetResponse,
		"VerifyPasswordResetToken":        r.VisitVerifyPasswordResetTokenResponse,
		"RegisterUser":                    r.VisitRegisterUserResponse,
		"CompleteUserRegistration":        r.VisitCompleteUserRegistrationResponse,
		"RefreshToken":                    r.VisitRefreshTokenResponse,
		"StartRegistrationPasskey":        r.VisitStartRegistrationPasskeyResponse,
		"StartPasskeyLogin":               r.VisitStartPasskeyLoginResponse,
		"LoginWithPasskey":                r.VisitLoginWithPasskeyResponse,
		"RequestPasskeyEnrollment":        r.VisitRequestPasskeyEnrollmentResponse,
		"VerifyPasskeyEnrollment":         r.VisitVerifyPasskeyEnrollmentResponse,
		"StartPasskeyEnrollment":          r.VisitStartPasskeyEnrollmentResponse,
		"CompletePasskeyEnrollment":       r.VisitCompletePasskeyEnrollmentResponse,
		"StartPasskeyRegistration":        r.VisitStartPasskeyRegistrationResponse,
		"RegisterPasskey":                 r.VisitRegisterPasskeyResponse,
		"DeletePasskey":                   r.VisitDeletePasskeyResponse,
		"StartPasskeyReauthentication":    r.VisitStartPasskeyReauthenticationResponse,
		"ReauthenticateWithPasskey":       r.VisitReauthenticateWithPasskeyResponse,
		"ReauthenticateWithPassword":      r.VisitReauthenticateWithPasswordResponse,
		"ReauthenticateWithTwoFactorCode": r.VisitReauthenticateWithTwoFactorCodeResponse,
		"StartOidcReauthentication":       r.VisitStartOidcReauthenticationResponse,
	}
}

// 生成した応答の型は Set-Cookie を1つしか書けないので、authResponse を使う。
func TestAuthResponses_StatusBodyCookies(t *testing.T) {
	access := auth.SessionCookie("accessToken", "a.b.c", false)
	refresh := auth.SessionCookie("refreshToken", "r", false)
	deleteChallenge := auth.DeleteCookie(auth.ChallengeCookieName, auth.ChallengeCookiePath, false)
	token := "reset-value"
	cases := []struct {
		name string
		r    authResponse
		want wantResponse
	}{
		{
			name: "本文の無い 200 と Cookie 3つ",
			r:    authNoBody(http.StatusOK, access, refresh, deleteChallenge),
			want: wantResponse{status: 200, cookies: []string{access, refresh, deleteChallenge}, body: ""},
		},
		{
			name: "本文も Cookie も無い 204",
			r:    authNoBody(http.StatusNoContent),
			want: wantResponse{status: 204, body: ""},
		},
		{
			name: "本文の無い 202",
			r:    authNoBody(http.StatusAccepted),
			want: wantResponse{status: 202, body: ""},
		},
		{
			name: "JSON の本文の null",
			r:    authJSON(http.StatusOK, verifyEmailBody{Result: "EMAIL_VERIFIED"}),
			want: wantResponse{status: 200, contentType: "application/json", body: `{"result":"EMAIL_VERIFIED","passwordResetToken":null,"passkeyRegistrationToken":null}`},
		},
		{
			name: "JSON の本文の値",
			r:    authJSON(http.StatusOK, verifyEmailBody{Result: "PASSWORD_RESET_READY", PasswordResetToken: &token}),
			want: wantResponse{status: 200, contentType: "application/json", body: `{"result":"PASSWORD_RESET_READY","passwordResetToken":"reset-value","passkeyRegistrationToken":null}`},
		},
		{
			name: "文字の本文",
			r:    authText("https://accounts.example.com/o?a=1&b=<2>"),
			want: wantResponse{status: 200, contentType: "text/plain; charset=utf-8", body: "https://accounts.example.com/o?a=1&b=<2>"},
		},
		{
			name: "移る先と Cookie 2つ",
			r:    authRedirect("http://localhost:5173/resume/list", access, refresh),
			want: wantResponse{status: 302, cookies: []string{access, refresh}, location: "http://localhost:5173/resume/list", body: ""},
		},
		{
			name: "移る先だけ",
			r:    authRedirect("http://localhost:5173/login?error=x"),
			want: wantResponse{status: 302, location: "http://localhost:5173/login?error=x", body: ""},
		},
	}
	for _, c := range cases {
		for op, visit := range visitors(c.r) {
			checkResponse(t, c.name+" を "+op+" で書いた", recordResponse(t, visit), c.want)
		}
	}
}

// TestAuthResponses_ContentDisposition は、出力の2つの操作の応答が、Content-Disposition の欄の値を Content-Disposition の
// ヘッダに書き、状態の番号と Content-Type と本文も書くことを確かめる。欄が空の応答は、このヘッダを書かない。
func TestAuthResponses_ContentDisposition(t *testing.T) {
	const disposition = `attachment; filename="____.pdf"; filename*=UTF-8''%E8%81%B7%E5%8B%99.pdf`
	r := authResponse{status: http.StatusOK, contentType: "application/pdf", contentDisposition: disposition, body: []byte("%PDF-1.7")}
	for op, visit := range map[string]func(http.ResponseWriter) error{
		"ExportResume":             r.VisitExportResumeResponse,
		"ExportResumeWithSettings": r.VisitExportResumeWithSettingsResponse,
	} {
		rec := httptest.NewRecorder()
		if err := visit(rec); err != nil {
			t.Fatalf("%s の応答を書けない: %v", op, err)
		}
		res := rec.Result()
		_ = res.Body.Close()
		if got := res.Header.Values("Content-Disposition"); !reflect.DeepEqual(got, []string{disposition}) {
			t.Errorf("%s の Content-Disposition = %q, want %q", op, got, disposition)
		}
		if res.StatusCode != http.StatusOK || res.Header.Get("Content-Type") != "application/pdf" || rec.Body.String() != "%PDF-1.7" {
			t.Errorf("%s の応答 = %d %q %q", op, res.StatusCode, res.Header.Get("Content-Type"), rec.Body.String())
		}
	}

	rec := httptest.NewRecorder()
	if err := authJSON(http.StatusBadRequest, map[string]string{"message": "x"}).VisitExportResumeResponse(rec); err != nil {
		t.Fatal(err)
	}
	if _, ok := rec.Result().Header["Content-Disposition"]; ok {
		t.Errorf("欄が空の応答が Content-Disposition を書いた: %q", rec.Result().Header.Values("Content-Disposition"))
	}
}

// TestAuthResponses_ErrorBodies は、*auth.Error を、画面が読む状態の番号と本文と Cookie に
// 変えることを確かめる。本文は {message, errors} か、409 のときだけ {message, errors, kind} の順で書き、
// json.Marshal のとおりに書く。操作の相手の利用者が居ない 401 だけ、accessToken と refreshToken を消す Cookie を
// この順に書く。*auth.Error でない誤りは変えない。
func TestAuthResponses_ErrorBodies(t *testing.T) {
	empty := map[string][]string{}
	cases := []struct {
		name   string
		err    error
		secure bool
		want   wantResponse
	}{
		{
			name: "業務の決まりの 400",
			err:  &auth.Error{Status: 400, Message: auth.MessageLoginFailed, Errors: empty},
			want: wantResponse{status: 400, contentType: "application/json", body: `{"message":"メールアドレスまたはパスワードが正しくありません。","errors":{}}`},
		},
		{
			name: "errors が nil",
			err:  &auth.Error{Status: 400, Message: auth.MessageInvalidAccess},
			want: wantResponse{status: 400, contentType: "application/json", body: `{"message":"不正なアクセスです。","errors":{}}`},
		},
		{
			name: "包んだ誤り",
			err:  fmt.Errorf("包む: %w", &auth.Error{Status: 400, Message: auth.MessageInvalidAccess, Errors: empty}),
			want: wantResponse{status: 400, contentType: "application/json", body: `{"message":"不正なアクセスです。","errors":{}}`},
		},
		{
			name:   "409 の UNVERIFIED_ACCOUNT_EMAIL",
			err:    &auth.Error{Status: 409, Message: auth.MessageEmailNotVerified, Errors: empty, Kind: auth.KindUnverifiedAccountEmail},
			secure: true,
			want:   wantResponse{status: 409, contentType: "application/json", body: `{"message":"メールアドレスの確認が済んでいません。","errors":{},"kind":"UNVERIFIED_ACCOUNT_EMAIL"}`},
		},
		{
			name: "入力の誤りの 400",
			err: &auth.Error{Status: 400, Message: auth.MessageInvalidInput, Errors: map[string][]string{
				"password": {"パスワードは8文字以上で入力してください。", "<&>"}, "email": {"メールアドレスは入力必須です。"},
			}},
			want: wantResponse{status: 400, contentType: "application/json", body: `{"message":"入力エラーがあります。","errors":{"email":["メールアドレスは入力必須です。"],"password":["パスワードは8文字以上で入力してください。","\u003c\u0026\u003e"]}}`},
		},
		{
			name:   "ログインを続けるための値が無効な 401",
			err:    &auth.Error{Status: 401, Message: auth.MessageUnauthenticated, Errors: empty},
			secure: true,
			want:   wantResponse{status: 401, contentType: "application/json", body: `{"message":"認証に失敗しました。","errors":{}}`},
		},
		{
			name: "利用者が居ない 401",
			err:  &auth.Error{Status: 401, Message: auth.MessageUserInfoUnavailable, Errors: empty, ClearSession: true},
			want: wantResponse{status: 401, contentType: "application/json", body: `{"message":"ユーザー情報の取得に失敗しました。","errors":{}}`, cookies: []string{
				"accessToken=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; HttpOnly; SameSite=Lax",
				"refreshToken=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; HttpOnly; SameSite=Lax",
			}},
		},
		{
			name:   "利用者が居ない 401 で Secure",
			err:    &auth.Error{Status: 401, Message: auth.MessageUserInfoUnavailable, Errors: empty, ClearSession: true},
			secure: true,
			want: wantResponse{status: 401, contentType: "application/json", body: `{"message":"ユーザー情報の取得に失敗しました。","errors":{}}`, cookies: []string{
				"accessToken=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Secure; HttpOnly; SameSite=Lax",
				"refreshToken=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Secure; HttpOnly; SameSite=Lax",
			}},
		},
	}
	for _, c := range cases {
		r, ok := authErrorResponse(c.err, c.secure)
		if !ok {
			t.Errorf("%s: *auth.Error として扱わなかった", c.name)
			continue
		}
		for op, visit := range visitors(r) {
			checkResponse(t, c.name+" を "+op+" で書いた", recordResponse(t, visit), c.want)
		}
	}
	for _, err := range []error{errors.New("ほかの誤り"), nil} {
		if _, ok := authErrorResponse(err, false); ok {
			t.Errorf("authErrorResponse(%v) を *auth.Error として扱った", err)
		}
	}
}

var testNow = time.Date(2026, 11, 11, 3, 4, 5, 0, time.UTC)

// errTestBoom は、*auth.Error でない、データベースなどの誤りの代わりである。
var errTestBoom = errors.New("データベースの誤りの代わり")

type fakeAuth struct {
	calls     []string
	login     auth.LoginResult
	verified  auth.LoginResult
	access    string
	passkey   fakePasskeyResults
	verify    auth.VerifyEmailResult
	completed string
	oidcStart auth.OIDCStart
	callback  auth.OIDCCallbackResult
	err       error
}

func (f *fakeAuth) record(format string, args ...any) error {
	f.calls = append(f.calls, fmt.Sprintf(format, args...))
	return f.err
}

func (f *fakeAuth) Login(_ context.Context, email, password string) (auth.LoginResult, error) {
	return f.login, f.record("Login(%s,%s)", email, password)
}

func (f *fakeAuth) VerifyTwoFactor(_ context.Context, challenge, code string) (auth.LoginResult, error) {
	return f.verified, f.record("VerifyTwoFactor(%s,%s)", challenge, code)
}

func (f *fakeAuth) Refresh(_ context.Context, refreshToken string) (string, error) {
	return f.access, f.record("Refresh(%s)", refreshToken)
}

func (f *fakeAuth) Logout(_ context.Context, refreshToken, accessToken string) error {
	return f.record("Logout(%s,%s)", refreshToken, accessToken)
}

func (f *fakeAuth) Register(_ context.Context, email string, adminMailOptIn *bool) error {
	return f.record("Register(%s,%s)", email, optInText(adminMailOptIn))
}

func optInText(p *bool) string {
	if p == nil {
		return "省略"
	}
	return strconv.FormatBool(*p)
}

func (f *fakeAuth) CompleteRegistration(_ context.Context, in auth.CompleteRegistrationInput) (string, error) {
	return f.completed, f.record("CompleteRegistration(%s,%s,%s,%s,%s)", in.Token, in.Username, in.Ceremony, in.Credential, in.UserAgent)
}

func (f *fakeAuth) VerifyEmail(_ context.Context, token string) (auth.VerifyEmailResult, error) {
	return f.verify, f.record("VerifyEmail(%s)", token)
}

func (f *fakeAuth) ResendEmailVerification(_ context.Context, token string) error {
	return f.record("ResendEmailVerification(%s)", token)
}

func (f *fakeAuth) ResendEmailVerificationForLogin(_ context.Context, email, password string) error {
	return f.record("ResendEmailVerificationForLogin(%s,%s)", email, password)
}

func (f *fakeAuth) RequestPasswordReset(_ context.Context, email string) error {
	return f.record("RequestPasswordReset(%s)", email)
}

func (f *fakeAuth) VerifyPasswordResetToken(_ context.Context, token string) error {
	return f.record("VerifyPasswordResetToken(%s)", token)
}

func (f *fakeAuth) ResetPassword(_ context.Context, token, newPassword string) (string, error) {
	return f.passkey.enrollment, f.record("ResetPassword(%s,%s)", token, newPassword)
}

func newTestAuthHandlers(svc AuthService, secure bool) *authHandlers {
	return newAuthHandlers(svc, slog.New(slog.NewTextHandler(io.Discard, nil)), secure, "", func() time.Time { return testNow })
}

func handled(t *testing.T, resp any, err error) wantResponse {
	t.Helper()
	if err != nil {
		t.Fatalf("受け口が誤りを返した: %v", err)
	}
	r, ok := resp.(authResponse)
	if !ok {
		t.Fatalf("受け口の答えの型 = %T, want authResponse", resp)
	}
	return recordResponse(t, r.write)
}

func errorWant(t *testing.T, err error, secure bool) wantResponse {
	t.Helper()
	r, ok := authErrorResponse(err, secure)
	if !ok {
		t.Fatalf("%v は *auth.Error でない", err)
	}
	return recordResponse(t, r.write)
}

func checkCalls(t *testing.T, name string, f *fakeAuth, want ...string) {
	t.Helper()
	if len(f.calls) == 0 && len(want) == 0 {
		return
	}
	if !reflect.DeepEqual(f.calls, want) {
		t.Errorf("%s の処理の呼び出し = %q, want %q", name, f.calls, want)
	}
}

func ptr(s string) *string { return &s }

// ログインは2段階認証が無効な利用者の結果を返す。
func sessionFake() *fakeAuth {
	return &fakeAuth{
		login: auth.LoginResult{
			Session: auth.SessionTokens{AccessToken: "login.access", RefreshToken: "login-refresh"}, Reauthentication: "login-reauth",
		},
		verified: auth.LoginResult{
			Session: auth.SessionTokens{AccessToken: "verified.access", RefreshToken: "verified-refresh"}, Reauthentication: "verified-reauth",
		},
		access: "refreshed.access",
		passkey: fakePasskeyResults{
			options:    auth.PasskeyOptions{PublicKey: []byte(`{"challenge":"abc"}`), Ceremony: "ceremony-1"},
			session:    auth.SessionTokens{AccessToken: "passkey.access", RefreshToken: "passkey-refresh"},
			enrollment: "enroll-1",
			reauth:     "reauth-1",
		},
		verify:    auth.VerifyEmailResult{Result: "VERIFIED"},
		completed: "VERIFIED",
	}
}

// call は、ok が真なら検査を通る値で、偽なら検査を通らない値で受け口を呼ぶ。invalid は検査を通らない値の誤りで、
// 要求を検査しない操作では nil である。calls は検査を通る値で呼んだときの処理の呼び出しで、want は sessionFake の
// 結果で処理が成功したときの応答である。
type authOp struct {
	name    string
	call    func(h *authHandlers, ok bool) (any, error)
	invalid *auth.Error
	calls   string
	want    func(secure bool) wantResponse
}

func authOps() []authOp {
	ctx := context.Background()
	const email, user, valid8 = "user@example.com", "taro", "Passw0rd1"
	pick := func(ok bool, s string) string {
		if ok {
			return s
		}
		return ""
	}
	return []authOp{
		{
			name: "Login",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.Login(ctx, gen.LoginRequestObject{Body: &gen.LoginRequest{Email: pick(ok, email), Password: pick(ok, valid8)}})
			},
			invalid: auth.ValidateLogin("", ""),
			calls:   "Login(user@example.com,Passw0rd1)",
			want: func(secure bool) wantResponse {
				return wantResponse{status: 200, cookies: []string{
					auth.SessionCookie("accessToken", "login.access", secure),
					auth.SessionCookie("refreshToken", "login-refresh", secure),
					auth.ReauthenticationCookie("login-reauth", secure, testNow),
				}}
			},
		},
		{
			name: "VerifyTwoFactorAuth",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.VerifyTwoFactorAuth(ctx, gen.VerifyTwoFactorAuthRequestObject{
					Params: gen.VerifyTwoFactorAuthParams{TwoFactorChallenge: ptr("challenge-1")},
					Body:   &gen.TwoFactorAuthRequest{Code: pick(ok, "123456")},
				})
			},
			invalid: auth.ValidateTwoFactor(""),
			calls:   "VerifyTwoFactor(challenge-1,123456)",
			want: func(secure bool) wantResponse {
				return wantResponse{status: 200, cookies: []string{
					auth.SessionCookie("accessToken", "verified.access", secure),
					auth.SessionCookie("refreshToken", "verified-refresh", secure),
					auth.ReauthenticationCookie("verified-reauth", secure, testNow),
					auth.DeleteCookie(auth.ChallengeCookieName, auth.ChallengeCookiePath, secure),
				}}
			},
		},
		{
			name: "RefreshToken",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.RefreshToken(ctx, gen.RefreshTokenRequestObject{Params: gen.RefreshTokenParams{RefreshToken: ptr("refresh-1")}})
			},
			calls: "Refresh(refresh-1)",
			want: func(secure bool) wantResponse {
				return wantResponse{status: 200, cookies: []string{auth.SessionCookie("accessToken", "refreshed.access", secure)}}
			},
		},
		{
			name: "Logout",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.Logout(ctx, gen.LogoutRequestObject{
					Params: gen.LogoutParams{RefreshToken: ptr("refresh-1"), AccessToken: ptr("access-1")},
				})
			},
			calls: "Logout(refresh-1,access-1)",
			want: func(secure bool) wantResponse {
				return wantResponse{status: 204, cookies: []string{
					auth.DeleteCookie("accessToken", "/", secure),
					auth.DeleteCookie("refreshToken", "/", secure),
				}}
			},
		},
		{
			name: "RegisterUser",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.RegisterUser(ctx, gen.RegisterUserRequestObject{Body: &gen.UserRegistrationRequest{Email: pick(ok, email)}})
			},
			invalid: auth.ValidateRegister(""),
			calls:   "Register(user@example.com,省略)",
			want:    func(bool) wantResponse { return wantResponse{status: 202} },
		},
		{
			name: "CompleteUserRegistration",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.CompleteUserRegistration(withUserAgent(ctx), gen.CompleteUserRegistrationRequestObject{
					Params: gen.CompleteUserRegistrationParams{PasskeyCeremony: ptr("ceremony-0")},
					Body: &gen.CompleteUserRegistrationRequest{
						Token: pick(ok, "verify-1"), Username: pick(ok, user), Credential: []byte(`{"id":"c"}`),
					},
				})
			},
			invalid: auth.ValidateCompleteRegistration("", ""),
			calls:   `CompleteRegistration(verify-1,taro,ceremony-0,{"id":"c"},ua-1)`,
			want: func(bool) wantResponse {
				return wantResponse{status: 200, contentType: "application/json", body: verifiedBody}
			},
		},
		{
			name: "VerifyEmail",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.VerifyEmail(ctx, gen.VerifyEmailRequestObject{Body: &gen.EmailVerificationTokenRequest{Token: pick(ok, "verify-1")}})
			},
			invalid: auth.ValidateEmailVerificationToken(""),
			calls:   "VerifyEmail(verify-1)",
			want: func(bool) wantResponse {
				return wantResponse{status: 200, contentType: "application/json", body: verifiedBody}
			},
		},
		{
			name: "ResendEmailVerification",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.ResendEmailVerification(ctx, gen.ResendEmailVerificationRequestObject{
					Body: &gen.EmailVerificationTokenRequest{Token: pick(ok, "verify-1")},
				})
			},
			invalid: auth.ValidateEmailVerificationToken(""),
			calls:   "ResendEmailVerification(verify-1)",
			want:    func(bool) wantResponse { return wantResponse{status: 204} },
		},
		{
			name: "ResendEmailVerificationForLogin",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.ResendEmailVerificationForLogin(ctx, gen.ResendEmailVerificationForLoginRequestObject{
					Body: &gen.ResendEmailVerificationForLoginRequest{Email: pick(ok, email), Password: pick(ok, valid8)},
				})
			},
			invalid: auth.ValidateResendEmailVerificationForLogin("", ""),
			calls:   "ResendEmailVerificationForLogin(user@example.com,Passw0rd1)",
			want:    func(bool) wantResponse { return wantResponse{status: 204} },
		},
		{
			name: "RequestPasswordReset",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.RequestPasswordReset(ctx, gen.RequestPasswordResetRequestObject{
					Body: &gen.RequestPasswordResetRequest{Email: pick(ok, email)},
				})
			},
			invalid: auth.ValidatePasswordResetRequest(""),
			calls:   "RequestPasswordReset(user@example.com)",
			want:    func(bool) wantResponse { return wantResponse{status: 204} },
		},
		{
			name: "VerifyPasswordResetToken",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.VerifyPasswordResetToken(ctx, gen.VerifyPasswordResetTokenRequestObject{
					Body: &gen.RequestPasswordResetVerifyRequest{Token: ptr("reset-1")},
				})
			},
			calls: "VerifyPasswordResetToken(reset-1)",
			want:  func(bool) wantResponse { return wantResponse{status: 204} },
		},
		{
			name: "ResetPassword",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.ResetPassword(ctx, gen.ResetPasswordRequestObject{Body: &gen.ResetPasswordRequest{
					Token: ptr("reset-1"), Password: pick(ok, valid8), ConfirmPassword: pick(ok, valid8),
				}})
			},
			invalid: auth.ValidateResetPassword("", ""),
			calls:   "ResetPassword(reset-1,Passw0rd1)",
			want: func(bool) wantResponse {
				return wantResponse{status: 200, contentType: "application/json", body: `{"passkeyRegistrationToken":"enroll-1"}`}
			},
		},
	}
}

const verifiedBody = `{"result":"VERIFIED","passwordResetToken":null,"passkeyRegistrationToken":null}`

// TestAuthHandlers_Operations は、パスキーの操作も含めた27の操作の受け口が、要求の値を処理に渡し、成功したら
// 操作ごとの状態の番号と Cookie と本文で答えることを確かめる。検査を通らない要求では処理を呼ばずに
// 入力の誤りで答え、処理の *auth.Error は Error の部品の節の形で答え、ほかの誤りはそのまま返す。
func TestAuthHandlers_Operations(t *testing.T) {
	ops := append(authOps(), passkeyOps()...)
	if len(ops) != 27 {
		t.Fatalf("操作の数 = %d, want 27", len(ops))
	}
	denied := &auth.Error{Status: 401, Message: auth.MessageUserInfoUnavailable, Errors: map[string][]string{}, ClearSession: true}
	for _, op := range ops {
		for _, secure := range []bool{false, true} {
			name := fmt.Sprintf("%s(secure=%v)", op.name, secure)
			f := sessionFake()
			resp, err := op.call(newTestAuthHandlers(f, secure), true)
			checkResponse(t, name+" の成功", handled(t, resp, err), op.want(secure))
			checkCalls(t, name+" の成功", f, op.calls)

			if op.invalid != nil {
				f = sessionFake()
				resp, err = op.call(newTestAuthHandlers(f, secure), false)
				checkResponse(t, name+" の検査の誤り", handled(t, resp, err), errorWant(t, op.invalid, secure))
				checkCalls(t, name+" の検査の誤り", f)
			}

			f = sessionFake()
			f.err = denied
			resp, err = op.call(newTestAuthHandlers(f, secure), true)
			checkResponse(t, name+" の処理の *auth.Error", handled(t, resp, err), errorWant(t, denied, secure))
			checkCalls(t, name+" の処理の *auth.Error", f, op.calls)

			f = sessionFake()
			f.err = fmt.Errorf("包む: %w", errTestBoom)
			if _, err = op.call(newTestAuthHandlers(f, secure), true); !errors.Is(err, errTestBoom) {
				t.Errorf("%s のほかの誤り = %v, want %v を包んだ誤り", name, err, errTestBoom)
			}
		}
	}
}

// 処理は、空の値を、Cookie が無いときや null と同じに扱う。
func TestAuthHandlers_MissingValues(t *testing.T) {
	ctx := context.Background()
	f := sessionFake()
	h := newTestAuthHandlers(f, false)
	_, _ = h.VerifyTwoFactorAuth(ctx, gen.VerifyTwoFactorAuthRequestObject{Body: &gen.TwoFactorAuthRequest{Code: "123456"}})
	_, _ = h.RefreshToken(ctx, gen.RefreshTokenRequestObject{})
	_, _ = h.Logout(ctx, gen.LogoutRequestObject{})
	_, _ = h.Logout(ctx, gen.LogoutRequestObject{Params: gen.LogoutParams{AccessToken: ptr("access-1")}})
	_, _ = h.VerifyPasswordResetToken(ctx, gen.VerifyPasswordResetTokenRequestObject{Body: &gen.RequestPasswordResetVerifyRequest{}})
	_, _ = h.ResetPassword(ctx, gen.ResetPasswordRequestObject{
		Body: &gen.ResetPasswordRequest{Password: "Passw0rd1", ConfirmPassword: "Passw0rd1"},
	})
	checkCalls(t, "値の無い要求", f,
		"VerifyTwoFactor(,123456)", "Refresh()", "Logout(,)", "Logout(,access-1)", "VerifyPasswordResetToken()", "ResetPassword(,Passw0rd1)")
}

// TestAuthHandlers_RegisterAdminMailOptIn は、新規の登録の受け口が、本文の adminMailOptIn を、省いたときは nil のまま、
// 真と偽はその値のまま、登録の処理に渡すことを確かめる。
func TestAuthHandlers_RegisterAdminMailOptIn(t *testing.T) {
	ctx := context.Background()
	f := sessionFake()
	h := newTestAuthHandlers(f, false)
	for _, optIn := range []*bool{nil, new(true), new(false)} {
		body := &gen.UserRegistrationRequest{Email: "user@example.com", AdminMailOptIn: optIn}
		if _, err := h.RegisterUser(ctx, gen.RegisterUserRequestObject{Body: body}); err != nil {
			t.Fatalf("RegisterUser(%s): %v", optInText(optIn), err)
		}
	}
	checkCalls(t, "受信の設定を変えた要求", f,
		"Register(user@example.com,省略)", "Register(user@example.com,true)", "Register(user@example.com,false)")
}

// twoFactorChallenge の Expires は、受けた時刻の600秒あとである。
func TestAuthHandlers_LoginNoBody(t *testing.T) {
	ctx := context.Background()
	body := &gen.LoginRequest{Email: "user@example.com", Password: "Passw0rd1"}
	for _, secure := range []bool{false, true} {
		f := &fakeAuth{login: auth.LoginResult{
			Session: auth.SessionTokens{AccessToken: "a.b.c", RefreshToken: "r-1"}, Reauthentication: "p-1",
		}}
		resp, err := newTestAuthHandlers(f, secure).Login(ctx, gen.LoginRequestObject{Body: body})
		checkResponse(t, fmt.Sprintf("2段階認証が無効(secure=%v)", secure), handled(t, resp, err), wantResponse{status: 200, cookies: []string{
			auth.SessionCookie("accessToken", "a.b.c", secure),
			auth.SessionCookie("refreshToken", "r-1", secure),
			auth.ReauthenticationCookie("p-1", secure, testNow),
		}})

		f = &fakeAuth{login: auth.LoginResult{TwoFactorChallenge: "challenge-1"}}
		resp, err = newTestAuthHandlers(f, secure).Login(ctx, gen.LoginRequestObject{Body: body})
		want := wantResponse{status: 202, cookies: []string{auth.ChallengeCookie("challenge-1", secure, testNow)}}
		checkResponse(t, fmt.Sprintf("2段階認証が有効(secure=%v)", secure), handled(t, resp, err), want)
		if !strings.Contains(want.cookies[0], "Expires=Wed, 11 Nov 2026 03:14:05 GMT") {
			t.Errorf("twoFactorChallenge の Cookie = %q, want 受けた時刻の600秒あとの Expires", want.cookies[0])
		}
	}
}

// TestAuthHandlers_VerifyTwoFactorCookieOrder は、2段階認証の受け口が、
// Cookie twoFactorChallenge の値を処理に渡し、200 と、accessToken、refreshToken、reauthentication、twoFactorChallenge を消す
// Cookie をこの順に書くことを確かめる。パスキーをまだ登録していない管理者には、ログインの状態の Cookie を書かずに、
// 202 と登録用のトークンで答える。
func TestAuthHandlers_VerifyTwoFactorCookieOrder(t *testing.T) {
	for _, secure := range []bool{false, true} {
		req := gen.VerifyTwoFactorAuthRequestObject{
			Params: gen.VerifyTwoFactorAuthParams{TwoFactorChallenge: ptr("challenge-2")},
			Body:   &gen.TwoFactorAuthRequest{Code: "654321"},
		}
		used := auth.DeleteCookie("twoFactorChallenge", "/api/auth/2fa", secure)
		f := &fakeAuth{verified: auth.LoginResult{
			Session: auth.SessionTokens{AccessToken: "x.y.z", RefreshToken: "r-2"}, Reauthentication: "p-2",
		}}
		resp, err := newTestAuthHandlers(f, secure).VerifyTwoFactorAuth(context.Background(), req)
		name := fmt.Sprintf("2段階認証(secure=%v)", secure)
		checkResponse(t, name, handled(t, resp, err), wantResponse{status: 200, cookies: []string{
			auth.SessionCookie("accessToken", "x.y.z", secure),
			auth.SessionCookie("refreshToken", "r-2", secure),
			auth.ReauthenticationCookie("p-2", secure, testNow),
			used,
		}})
		checkCalls(t, name, f, "VerifyTwoFactor(challenge-2,654321)")

		f = &fakeAuth{verified: auth.LoginResult{PasskeyRegistrationToken: "enroll-2"}}
		resp, err = newTestAuthHandlers(f, secure).VerifyTwoFactorAuth(context.Background(), req)
		checkResponse(t, "パスキーの無い管理者の"+name, handled(t, resp, err), wantResponse{
			status: 202, cookies: []string{used}, contentType: "application/json", body: `{"passkeyRegistrationToken":"enroll-2"}`,
		})
	}
}

// 本物の認証の処理を使う。この断り方は、Redis とデータベースを読む前に決まる。
func TestAuthHandlers_VerifyTwoFactorNoChallenge400(t *testing.T) {
	h := newTestAuthHandlers(auth.New(auth.Deps{}), false)
	ctx := context.Background()
	session := &auth.Error{Status: 400, Message: auth.MessageInvalidTwoFactorSession, Errors: map[string][]string{}}
	cases := []struct {
		name      string
		challenge *string
		code      string
		want      error
	}{
		{
			name: "Cookie が無い",
			code: "123456",
			want: session,
		},
		{
			name:      "Cookie が空",
			challenge: ptr(""),
			code:      "123456",
			want:      session,
		},
		{
			name: "Cookie が無く確認のコードも無い",
			code: "",
			want: auth.ValidateTwoFactor(""),
		},
	}
	for _, c := range cases {
		resp, err := h.VerifyTwoFactorAuth(ctx, gen.VerifyTwoFactorAuthRequestObject{
			Params: gen.VerifyTwoFactorAuthParams{TwoFactorChallenge: c.challenge},
			Body:   &gen.TwoFactorAuthRequest{Code: c.code},
		})
		checkResponse(t, c.name, handled(t, resp, err), errorWant(t, c.want, false))
	}
}

// TestAuthHandlers_VerifyEmailNullToken は、メールアドレスの確認の受け口が、
// トークンの無い結果では2つのトークンを null と書き、ある結果では値を書くことを確かめる。
func TestAuthHandlers_VerifyEmailNullToken(t *testing.T) {
	cases := []struct {
		result auth.VerifyEmailResult
		body   string
	}{
		{
			result: auth.VerifyEmailResult{Result: "VERIFIED"},
			body:   verifiedBody,
		},
		{
			result: auth.VerifyEmailResult{Result: "EXPIRED"},
			body:   `{"result":"EXPIRED","passwordResetToken":null,"passkeyRegistrationToken":null}`,
		},
		{
			result: auth.VerifyEmailResult{Result: "PASSWORD_RESET_READY", PasswordResetToken: "reset-9"},
			body:   `{"result":"PASSWORD_RESET_READY","passwordResetToken":"reset-9","passkeyRegistrationToken":null}`,
		},
		{
			result: auth.VerifyEmailResult{Result: "PASSKEY_ENROLLMENT_READY", PasskeyRegistrationToken: "enroll-9"},
			body:   `{"result":"PASSKEY_ENROLLMENT_READY","passwordResetToken":null,"passkeyRegistrationToken":"enroll-9"}`,
		},
	}
	for _, c := range cases {
		f := &fakeAuth{verify: c.result}
		resp, err := newTestAuthHandlers(f, false).VerifyEmail(context.Background(), gen.VerifyEmailRequestObject{
			Body: &gen.EmailVerificationTokenRequest{Token: "verify-9"},
		})
		checkResponse(t, c.result.Result, handled(t, resp, err), wantResponse{status: 200, contentType: "application/json", body: c.body})
	}
}

func (f *fakeAuth) StartOIDC(_ context.Context, provider, redirectURI string) (auth.OIDCStart, error) {
	if err := f.record("StartOIDC(%s,%s)", provider, redirectURI); err != nil {
		return auth.OIDCStart{}, err
	}
	return f.oidcStart, nil
}

func (f *fakeAuth) HandleOIDCCallback(
	_ context.Context, code, state, errParam *string, browserValue, redirectURI string,
) auth.OIDCCallbackResult {
	_ = f.record("HandleOIDCCallback(%s,%s,%s,%s,%s)", show(code), show(state), show(errParam), browserValue, redirectURI)
	return f.callback
}

func show(p *string) string {
	if p == nil {
		return "<nil>"
	}
	return *p
}

type oidcTestServer struct {
	gen.StrictServerInterface
	h *authHandlers
}

func (s oidcTestServer) StartOidcAuthorization(
	ctx context.Context, req gen.StartOidcAuthorizationRequestObject,
) (gen.StartOidcAuthorizationResponseObject, error) {
	return s.h.StartOidcAuthorization(ctx, req)
}

func (s oidcTestServer) HandleOidcCallback(
	ctx context.Context, req gen.HandleOidcCallbackRequestObject,
) (gen.HandleOidcCallbackResponseObject, error) {
	return s.h.HandleOidcCallback(ctx, req)
}

func oidcServer(h *authHandlers) gen.ServerInterface {
	return gen.NewStrictHandlerWithOptions(oidcTestServer{h: h}, []gen.StrictMiddlewareFunc{authRequestMiddleware},
		gen.StrictHTTPServerOptions{
			ResponseErrorHandlerFunc: func(w http.ResponseWriter, _ *http.Request, err error) {
				http.Error(w, err.Error(), http.StatusInternalServerError)
			},
		})
}

// accept が nil なら Accept を付けない。
func startOIDC(h *authHandlers, provider, host string, accept []string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(http.MethodGet, "/api/auth/oidc/authorize?provider="+provider, http.NoBody)
	r.Host = host
	for _, a := range accept {
		r.Header.Add("Accept", a)
	}
	w := httptest.NewRecorder()
	oidcServer(h).StartOidcAuthorization(w, r, gen.StartOidcAuthorizationParams{Provider: provider})
	return w
}

// 画面は Accept を付けないか、axios の既定の Accept を付けて送り、どちらでも本文を文字のまま読む。
func TestAuthOIDCHandlers_TextPlainForAnyAccept(t *testing.T) {
	cases := []struct {
		name   string
		accept []string
	}{
		{name: "Accept が無い", accept: nil},
		{name: "axios の既定", accept: []string{"application/json, text/plain, */*"}},
		{name: "application/json", accept: []string{"application/json"}},
		{name: "ブラウザの既定", accept: []string{"text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"}},
		{name: "具体的な型が無い", accept: []string{"image/*"}},
		{name: "型でない", accept: []string{"foo"}},
		{name: "知らない charset", accept: []string{"text/plain;charset=x-unknown"}},
		{name: "51の型", accept: []string{strings.TrimSuffix(strings.Repeat("*/*,", 51), ",")}},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			f := &fakeAuth{oidcStart: auth.OIDCStart{URL: "https://accounts.example/auth?x=1&y=2"}}
			w := startOIDC(newTestAuthHandlers(f, false), "google", "localhost:8080", c.accept)
			if w.Code != http.StatusOK || w.Header().Get("Content-Type") != "text/plain; charset=utf-8" || w.Body.String() != f.oidcStart.URL {
				t.Errorf("答え = %d %q %q、期待 = 200 %q %q", w.Code, w.Header().Get("Content-Type"), w.Body.String(),
					"text/plain; charset=utf-8", f.oidcStart.URL)
			}
			checkCalls(t, c.name, f, "StartOIDC(google,http://localhost:8080/api/auth/oidc/callback)")
		})
	}
}

// TestAuthOIDCHandlers_StartError は、ログインの開始の処理の誤りを答えることを確かめる。知らない provider は 400 と
// 誤りの本文で答え、ほかの誤りは生成したコードの誤りの処理に渡して 500 にする。
func TestAuthOIDCHandlers_StartError(t *testing.T) {
	w := startOIDC(newTestAuthHandlers(auth.New(auth.Deps{}), false), "nope", "localhost:8080", []string{"foo"})
	if w.Code != http.StatusBadRequest || w.Body.String() != `{"message":"入力エラーがあります。","errors":{}}` {
		t.Errorf("答え = %d %q、期待 = 400 と入力の誤りの本文", w.Code, w.Body.String())
	}

	f := &fakeAuth{err: errTestBoom}
	w = startOIDC(newTestAuthHandlers(f, false), "google", "localhost:8080", nil)
	if w.Code != http.StatusInternalServerError || !strings.Contains(w.Body.String(), errTestBoom.Error()) {
		t.Errorf("答え = %d %q、期待 = 誤りを返して 500", w.Code, w.Body.String())
	}
}

// TestAuthOIDCHandlers_RedirectURIFromHost は、戻り先の URL を、要求の Host をそのまま使って作り、本番では設定
// App.APIBaseURL から作ることを確かめる。
func TestAuthOIDCHandlers_RedirectURIFromHost(t *testing.T) {
	const path = "/api/auth/oidc/callback"
	cases := []struct {
		name, base, host, want string
	}{
		{name: "ポートが無い", host: "localhost", want: "http://localhost" + path},
		{name: "検査の Host", host: "compat.test", want: "http://compat.test" + path},
		{name: "ポート8080", host: "localhost:8080", want: "http://localhost:8080" + path},
		{name: "ポート80", host: "localhost:80", want: "http://localhost:80" + path},
		{name: "IPv6", host: "[::1]:8080", want: "http://[::1]:8080" + path},
		{name: "本番", base: "https://app.keirekipro.click", host: "localhost:80", want: "https://app.keirekipro.click" + path},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			f := &fakeAuth{oidcStart: auth.OIDCStart{URL: "https://accounts.example/auth"}}
			h := newTestAuthHandlers(f, false)
			h.apiBaseURL = c.base
			startOIDC(h, "github", c.host, nil)
			w := callbackOIDC(h, c.host, gen.HandleOidcCallbackParams{})
			if w.Code != http.StatusFound {
				t.Fatalf("戻り先の答え = %d、期待 = 302", w.Code)
			}
			checkCalls(t, c.name, f, "StartOIDC(github,"+c.want+")", "HandleOIDCCallback(<nil>,<nil>,<nil>,,"+c.want+")")
		})
	}
}

// 設定を付けない出力は、Accept の行で形式を選ぶ。設定を付けた出力は Accept の行を見ないので、値を入れない。
// パスキーを登録する3つの操作は、User-Agent でパスキーの名前を付ける。
func TestAuthRequestMiddleware_Operations(t *testing.T) {
	r := httptest.NewRequest(http.MethodGet, "/", http.NoBody)
	r.Host = "compat.test"
	r.Header.Add("Accept", "text/plain")
	r.Header.Add("Accept", "application/json")
	r.Header.Set("Cookie", "oidcLogin_s1=bv1")
	r.Header.Set("User-Agent", "ua-1")
	all := authRequestInfo{
		host: "compat.test", accept: []string{"text/plain", "application/json"}, cookies: r.Cookies(), userAgent: "ua-1",
	}
	for op, want := range map[string]authRequestInfo{
		"StartOidcAuthorization":    all,
		"HandleOidcCallback":        all,
		"StartOidcReauthentication": all,
		"ExportResume":              all,
		"CompleteUserRegistration":  all,
		"CompletePasskeyEnrollment": all,
		"RegisterPasskey":           all,
		"ExportResumeWithSettings":  {},
		"Login":                     {},
	} {
		var got authRequestInfo
		next := func(ctx context.Context, _ http.ResponseWriter, _ *http.Request, _ any) (any, error) {
			got = requestInfo(ctx)
			return nil, nil
		}
		if _, err := authRequestMiddleware(next, op)(context.Background(), httptest.NewRecorder(), r, nil); err != nil {
			t.Fatal(err)
		}
		if !reflect.DeepEqual(got, want) {
			t.Errorf("%s の context の値 = %+v、期待 = %+v", op, got, want)
		}
	}
}

func callbackOIDC(h *authHandlers, host string, p gen.HandleOidcCallbackParams, cookies ...string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(http.MethodGet, "/api/auth/oidc/callback", http.NoBody)
	r.Host = host
	if len(cookies) != 0 {
		r.Header.Set("Cookie", strings.Join(cookies, "; "))
	}
	w := httptest.NewRecorder()
	oidcServer(h).HandleOidcCallback(w, r, p)
	return w
}

// TestAuthOIDCHandlers_CallbackFailure302NoBody は、戻り先の要求に、
// 成功なら 302 と Cookie accessToken と refreshToken で、失敗なら 302 だけで、どちらも本文を書かずに答えることを
// 確かめる。失敗の元の誤りはログに書く。
func TestAuthOIDCHandlers_CallbackFailure302NoBody(t *testing.T) {
	const front = "http://localhost:5174"
	session := auth.SessionTokens{AccessToken: "a.b.c", RefreshToken: "d.e.f"}
	cases := []struct {
		name     string
		secure   bool
		result   auth.OIDCCallbackResult
		cookies  []string
		logWants []string
	}{
		{
			name:   "成功",
			result: auth.OIDCCallbackResult{Location: front + "/resume/list", Session: session},
			cookies: []string{
				auth.SessionCookie("accessToken", "a.b.c", false), auth.SessionCookie("refreshToken", "d.e.f", false),
			},
		},
		{
			name:   "Secure の成功",
			secure: true,
			result: auth.OIDCCallbackResult{Location: front + "/resume/list", Session: session},
			cookies: []string{
				auth.SessionCookie("accessToken", "a.b.c", true), auth.SessionCookie("refreshToken", "d.e.f", true),
			},
		},
		{
			name:    "本人の確かめ直しの成功",
			result:  auth.OIDCCallbackResult{Location: front + "/user", Reauthentication: "p-1"},
			cookies: []string{auth.ReauthenticationCookie("p-1", false, testNow)},
		},
		{
			name:     "失敗",
			result:   auth.OIDCCallbackResult{Location: front + "/login?error=x", Cause: errTestBoom},
			logWants: []string{`"msg":"oidc_callback_error"`, `"level":"ERROR"`, errTestBoom.Error()},
		},
		{
			name:   "元の誤りの無い失敗",
			result: auth.OIDCCallbackResult{Location: front + "/login?error=unverified_email"},
		},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			var logs strings.Builder
			f := &fakeAuth{callback: c.result}
			h := newTestAuthHandlers(f, c.secure)
			h.logger = slog.New(slog.NewJSONHandler(&logs, nil))
			code, state, denied := "c1", "s1", "access_denied"
			w := callbackOIDC(h, "localhost:8080", gen.HandleOidcCallbackParams{Code: &code, State: &state, Error: &denied})
			checkCalls(t, c.name, f, "HandleOIDCCallback(c1,s1,access_denied,,http://localhost:8080/api/auth/oidc/callback)")
			if w.Code != http.StatusFound || w.Header().Get("Location") != c.result.Location {
				t.Errorf("答え = %d %q、期待 = 302 %q", w.Code, w.Header().Get("Location"), c.result.Location)
			}
			if got := w.Header().Values("Set-Cookie"); !reflect.DeepEqual(got, c.cookies) {
				t.Errorf("Set-Cookie = %q、期待 = %q", got, c.cookies)
			}
			if w.Body.Len() != 0 || w.Header().Get("Content-Type") != "" {
				t.Errorf("本文 = %q、Content-Type = %q、期待 = どちらも無い", w.Body.String(), w.Header().Get("Content-Type"))
			}
			for _, s := range c.logWants {
				if !strings.Contains(logs.String(), s) {
					t.Errorf("ログ = %q、期待 = %q を含む", logs.String(), s)
				}
			}
			if c.logWants == nil && logs.Len() != 0 {
				t.Errorf("ログ = %q、期待 = 書かない", logs.String())
			}
		})
	}
}

// TestAuthOIDCHandlers_BrowserCookie は、ログインの開始の応答が、始めたブラウザの Cookie を置き、戻り先の受け口が、要求の
// state に当たる Cookie の値だけを処理に渡して、結果によらずその Cookie だけを消すことを確かめる。state に当たる Cookie が
// 無ければ、値を空にして渡し、Cookie を消す値を書かない。
func TestAuthOIDCHandlers_BrowserCookie(t *testing.T) {
	const uri = "http://localhost:8080/api/auth/oidc/callback"
	start := auth.OIDCStart{URL: "https://accounts.example/auth", State: "s1", BrowserValue: "bv1"}
	w := startOIDC(newTestAuthHandlers(&fakeAuth{oidcStart: start}, true), "google", "localhost:8080", nil)
	if got, want := w.Header().Values("Set-Cookie"), []string{auth.OIDCCookie(start, true, testNow)}; !reflect.DeepEqual(got, want) {
		t.Errorf("開始の Set-Cookie = %q、期待 = %q", got, want)
	}

	session := auth.SessionTokens{AccessToken: "a.b.c", RefreshToken: "d.e.f"}
	tabs := []string{"oidcLogin_s1=bv1", "oidcLogin_s2=bv2"}
	cases := []struct {
		name, state, value string
		session            auth.SessionTokens
		cookies            []string
	}{
		{
			name: "2つのタブの後のほうの成功", state: "s2", value: "bv2", session: session,
			cookies: []string{
				auth.SessionCookie("accessToken", "a.b.c", true), auth.SessionCookie("refreshToken", "d.e.f", true),
				auth.DeleteCookie("oidcLogin_s2", "/api/auth/oidc/callback", true),
			},
		},
		{
			name: "失敗", state: "s1", value: "bv1",
			cookies: []string{auth.DeleteCookie("oidcLogin_s1", "/api/auth/oidc/callback", true)},
		},
		{name: "state に当たる Cookie が無い", state: "s3; Path=/"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			f := &fakeAuth{callback: auth.OIDCCallbackResult{Location: "http://localhost:5174/", Session: c.session}}
			code := "c1"
			w := callbackOIDC(newTestAuthHandlers(f, true), "localhost:8080",
				gen.HandleOidcCallbackParams{Code: &code, State: &c.state}, tabs...)
			checkCalls(t, c.name, f, "HandleOIDCCallback(c1,"+c.state+",<nil>,"+c.value+","+uri+")")
			if got := w.Header().Values("Set-Cookie"); !reflect.DeepEqual(got, c.cookies) {
				t.Errorf("Set-Cookie = %q、期待 = %q", got, c.cookies)
			}
		})
	}
}

// ログインの状態を読む段とログインを求める段の代わりに使う。
func passThrough(next http.Handler) http.Handler { return next }

// TestNew_PassesAuthOptions は、New が、Cookie の Secure と本番の戻り先の URL の基底を認証の受け口に渡し、
// 要求の Host と Accept を context に入れる中間処理を生成したコードに渡すことを確かめる。
func TestNew_PassesAuthOptions(t *testing.T) {
	newServer := func(f *fakeAuth, secure bool, base string) http.Handler {
		return New(Options{
			Logger:       slog.New(slog.NewTextHandler(io.Discard, nil)),
			Identify:     passThrough,
			Auth:         passThrough,
			AuthHandlers: f,
			CookieSecure: secure,
			APIBaseURL:   base,
		})
	}
	login := func(handler http.Handler) []string {
		r := httptest.NewRequest(http.MethodPost, "/api/auth/login",
			strings.NewReader(`{"email":"user@example.com","password":"Passw0rd1"}`))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		if w.Code != http.StatusOK {
			t.Fatalf("ログインの応答 = %d %s, want 200", w.Code, w.Body.String())
		}
		return w.Header().Values("Set-Cookie")
	}
	for _, secure := range []bool{true, false} {
		for _, c := range login(newServer(sessionFake(), secure, "")) {
			if strings.HasPrefix(c, "XSRF-TOKEN=") {
				continue
			}
			if got := strings.Contains(c, "; Secure"); got != secure {
				t.Errorf("CookieSecure が %v のときの Cookie %q, want Secure の有無 %v", secure, c, secure)
			}
		}
	}

	// 受け口が今の時刻を読めることを、Cookie twoFactorChallenge の Expires が今から数分の先であることで確かめる
	twoFactor := &fakeAuth{login: auth.LoginResult{TwoFactorChallenge: "challenge"}}
	r := httptest.NewRequest(http.MethodPost, "/api/auth/login",
		strings.NewReader(`{"email":"user@example.com","password":"Passw0rd1"}`))
	r.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	before := time.Now()
	newServer(twoFactor, false, "").ServeHTTP(w, r)
	var expires time.Time
	for _, line := range w.Header().Values("Set-Cookie") {
		if c, err := http.ParseSetCookie(line); err == nil && c.Name == auth.ChallengeCookieName {
			expires = c.Expires
		}
	}
	if w.Code != http.StatusAccepted || expires.Before(before) || expires.After(before.Add(time.Hour)) {
		t.Errorf("2段階認証の途中の応答 = %d, Expires %s, want 202 と今から1時間以内の先", w.Code, expires)
	}

	const path = "/api/auth/oidc/callback"
	cases := []struct{ name, base, host, accept, wantURI, wantType string }{
		{
			name: "要求の Host と Accept", host: "localhost:8080", accept: "application/json",
			wantURI: "http://localhost:8080" + path, wantType: "text/plain; charset=utf-8",
		},
		{
			name: "本番の基底", base: "https://app.keirekipro.click", host: "localhost:8080", accept: "text/plain",
			wantURI: "https://app.keirekipro.click" + path, wantType: "text/plain; charset=utf-8",
		},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			f := &fakeAuth{oidcStart: auth.OIDCStart{URL: "https://accounts.example/auth"}}
			r := httptest.NewRequest(http.MethodGet, "/api/auth/oidc/authorize?provider=google", http.NoBody)
			r.Host = c.host
			r.Header.Set("Accept", c.accept)
			w := httptest.NewRecorder()
			newServer(f, false, c.base).ServeHTTP(w, r)
			if w.Code != http.StatusOK || w.Header().Get("Content-Type") != c.wantType {
				t.Errorf("応答 = %d %q, want 200 %q", w.Code, w.Header().Get("Content-Type"), c.wantType)
			}
			checkCalls(t, c.name, f, "StartOIDC(google,"+c.wantURI+")")
		})
	}
}
