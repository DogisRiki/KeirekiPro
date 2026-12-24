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
	"strings"
	"testing"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/authctx"
)

var testPasskeyID = uuid.MustParse("0b9f7c52-3d6e-4a81-9c2f-5e7d8a1b2c3d")

const testWebAuthnReply = `{"id":"c"}`

type fakePasskeyResults struct {
	options    auth.PasskeyOptions
	session    auth.SessionTokens
	enrollment string
	reauth     string
	mailSent   bool
	password   auth.ReauthenticationResult
}

func (f *fakeAuth) StartRegistrationPasskey(_ context.Context, token, username string) (auth.PasskeyOptions, string, error) {
	return f.passkey.options, f.completed, f.record("StartRegistrationPasskey(%s,%s)", token, username)
}

func (f *fakeAuth) StartPasskeyLogin(context.Context) (auth.PasskeyOptions, error) {
	return f.passkey.options, f.record("StartPasskeyLogin()")
}

func (f *fakeAuth) LoginWithPasskey(_ context.Context, ceremony string, credential []byte) (auth.SessionTokens, error) {
	return f.passkey.session, f.record("LoginWithPasskey(%s,%s)", ceremony, credential)
}

func (f *fakeAuth) RequestPasskeyEnrollment(_ context.Context, email string) error {
	return f.record("RequestPasskeyEnrollment(%s)", email)
}

func (f *fakeAuth) VerifyPasskeyEnrollment(_ context.Context, token string) error {
	return f.record("VerifyPasskeyEnrollment(%s)", token)
}

func (f *fakeAuth) StartPasskeyEnrollment(_ context.Context, token string) (auth.PasskeyOptions, error) {
	return f.passkey.options, f.record("StartPasskeyEnrollment(%s)", token)
}

func (f *fakeAuth) CompletePasskeyEnrollment(
	_ context.Context, token, ceremony string, credential []byte, userAgent string,
) (auth.SessionTokens, error) {
	return f.passkey.session, f.record("CompletePasskeyEnrollment(%s,%s,%s,%s)", token, ceremony, credential, userAgent)
}

func (f *fakeAuth) StartPasskeyRegistration(_ context.Context, userID uuid.UUID, reauth string) (auth.PasskeyOptions, error) {
	return f.passkey.options, f.record("StartPasskeyRegistration(%s,%s)", userID, reauth)
}

func (f *fakeAuth) RegisterPasskey(
	_ context.Context, userID uuid.UUID, reauth, ceremony string, credential []byte, userAgent string,
) (auth.SessionTokens, error) {
	return f.passkey.session, f.record("RegisterPasskey(%s,%s,%s,%s,%s)", userID, reauth, ceremony, credential, userAgent)
}

func (f *fakeAuth) DeletePasskey(_ context.Context, userID uuid.UUID, reauth string, passkeyID uuid.UUID) (auth.SessionTokens, error) {
	return f.passkey.session, f.record("DeletePasskey(%s,%s,%s)", userID, reauth, passkeyID)
}

func (f *fakeAuth) StartPasskeyReauthentication(_ context.Context, userID uuid.UUID) (auth.PasskeyOptions, error) {
	return f.passkey.options, f.record("StartPasskeyReauthentication(%s)", userID)
}

func (f *fakeAuth) ReauthenticateWithPasskey(_ context.Context, userID uuid.UUID, ceremony string, credential []byte) (string, error) {
	return f.passkey.reauth, f.record("ReauthenticateWithPasskey(%s,%s,%s)", userID, ceremony, credential)
}

func (f *fakeAuth) ReauthenticateWithPassword(_ context.Context, userID uuid.UUID, password string) (auth.ReauthenticationResult, error) {
	res := f.passkey.password
	if res == (auth.ReauthenticationResult{}) {
		res.Reauthentication = f.passkey.reauth
	}
	return res, f.record("ReauthenticateWithPassword(%s,%s)", userID, password)
}

func (f *fakeAuth) ReauthenticateWithTwoFactorCode(_ context.Context, userID uuid.UUID, challenge, code string) (string, error) {
	return f.passkey.reauth, f.record("ReauthenticateWithTwoFactorCode(%s,%s,%s)", userID, challenge, code)
}

func (f *fakeAuth) StartOIDCReauthentication(
	_ context.Context, userID uuid.UUID, provider string, purpose auth.OIDCReauthenticationPurpose, redirectURI string,
) (auth.OIDCStart, error) {
	return auth.OIDCStart{URL: "https://accounts.example/auth?a=1&b=2", State: "s1", BrowserValue: "bv1"},
		f.record("StartOIDCReauthentication(%s,%s,%s,%s)", userID, provider, purpose, redirectURI)
}

func withUserAgent(ctx context.Context) context.Context {
	return context.WithValue(ctx, authRequestKey{}, authRequestInfo{host: "localhost:8080", userAgent: "ua-1"})
}

func passkeyOps() []authOp {
	public := context.Background()
	ctx := withUserAgent(loggedIn())
	id := handlerUserID.String()
	credential := gen.PasskeyRegistrationCredential(testWebAuthnReply)
	pick := func(ok bool, s string) string {
		if ok {
			return s
		}
		return ""
	}
	noContent := func(bool) wantResponse { return wantResponse{status: 204} }
	options := func(secure bool) wantResponse {
		return wantResponse{
			status: 200, contentType: "application/json", body: `{"challenge":"abc"}`,
			cookies: []string{auth.PasskeyCeremonyCookie("ceremony-1", secure, testNow)},
		}
	}
	session := func(secure bool) []string {
		return []string{
			auth.SessionCookie("accessToken", "passkey.access", secure), auth.SessionCookie("refreshToken", "passkey-refresh", secure),
		}
	}
	usedCeremony := func(secure bool) string { return auth.DeleteCookie("passkeyCeremony", "/api", secure) }
	usedReauth := func(secure bool) string { return auth.DeleteCookie("reauthentication", "/api/users/me", secure) }
	reauth := func(secure bool) string { return auth.ReauthenticationCookie("reauth-1", secure, testNow) }
	return []authOp{
		{
			name: "StartRegistrationPasskey",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.StartRegistrationPasskey(public, gen.StartRegistrationPasskeyRequestObject{
					Body: &gen.StartRegistrationPasskeyRequest{Token: pick(ok, "verify-1"), Username: pick(ok, "taro")},
				})
			},
			invalid: auth.ValidateCompleteRegistration("", ""),
			calls:   "StartRegistrationPasskey(verify-1,taro)",
			want: func(secure bool) wantResponse {
				w := options(secure)
				w.body = `{"result":"VERIFIED","publicKey":{"challenge":"abc"}}`
				return w
			},
		},
		{
			name: "StartPasskeyLogin",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.StartPasskeyLogin(public, gen.StartPasskeyLoginRequestObject{})
			},
			calls: "StartPasskeyLogin()",
			want:  options,
		},
		{
			name: "LoginWithPasskey",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.LoginWithPasskey(public, gen.LoginWithPasskeyRequestObject{
					Params: gen.LoginWithPasskeyParams{PasskeyCeremony: ptr("ceremony-0")}, Body: &credential,
				})
			},
			calls: "LoginWithPasskey(ceremony-0," + testWebAuthnReply + ")",
			want: func(secure bool) wantResponse {
				return wantResponse{status: 200, cookies: append(session(secure), usedCeremony(secure))}
			},
		},
		{
			name: "RequestPasskeyEnrollment",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.RequestPasskeyEnrollment(public, gen.RequestPasskeyEnrollmentRequestObject{
					Body: &gen.RequestPasskeyEnrollmentRequest{Email: pick(ok, "user@example.com")},
				})
			},
			invalid: auth.ValidatePasswordResetRequest(""),
			calls:   "RequestPasskeyEnrollment(user@example.com)",
			want:    noContent,
		},
		{
			name: "VerifyPasskeyEnrollment",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.VerifyPasskeyEnrollment(public, gen.VerifyPasskeyEnrollmentRequestObject{
					Body: &gen.PasskeyEnrollmentTokenRequest{Token: "enroll-0"},
				})
			},
			calls: "VerifyPasskeyEnrollment(enroll-0)",
			want:  noContent,
		},
		{
			name: "StartPasskeyEnrollment",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.StartPasskeyEnrollment(public, gen.StartPasskeyEnrollmentRequestObject{
					Body: &gen.PasskeyEnrollmentTokenRequest{Token: "enroll-0"},
				})
			},
			calls: "StartPasskeyEnrollment(enroll-0)",
			want:  options,
		},
		{
			name: "CompletePasskeyEnrollment",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.CompletePasskeyEnrollment(withUserAgent(public), gen.CompletePasskeyEnrollmentRequestObject{
					Params: gen.CompletePasskeyEnrollmentParams{PasskeyCeremony: ptr("ceremony-0")},
					Body:   &gen.CompletePasskeyEnrollmentRequest{Token: "enroll-0", Credential: credential},
				})
			},
			calls: "CompletePasskeyEnrollment(enroll-0,ceremony-0," + testWebAuthnReply + ",ua-1)",
			want: func(secure bool) wantResponse {
				return wantResponse{status: 204, cookies: append(session(secure), usedCeremony(secure))}
			},
		},
		{
			name: "StartPasskeyRegistration",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.StartPasskeyRegistration(ctx, gen.StartPasskeyRegistrationRequestObject{
					Params: gen.StartPasskeyRegistrationParams{Reauthentication: ptr("reauth-0")},
				})
			},
			calls: "StartPasskeyRegistration(" + id + ",reauth-0)",
			want:  options,
		},
		{
			name: "RegisterPasskey",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.RegisterPasskey(ctx, gen.RegisterPasskeyRequestObject{
					Params: gen.RegisterPasskeyParams{Reauthentication: ptr("reauth-0"), PasskeyCeremony: ptr("ceremony-0")},
					Body:   &credential,
				})
			},
			calls: "RegisterPasskey(" + id + ",reauth-0,ceremony-0," + testWebAuthnReply + ",ua-1)",
			want: func(secure bool) wantResponse {
				return wantResponse{status: 204, cookies: append(session(secure), usedCeremony(secure), usedReauth(secure))}
			},
		},
		{
			name: "DeletePasskey",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.DeletePasskey(ctx, gen.DeletePasskeyRequestObject{
					PasskeyId: testPasskeyID, Params: gen.DeletePasskeyParams{Reauthentication: ptr("reauth-0")},
				})
			},
			calls: "DeletePasskey(" + id + ",reauth-0," + testPasskeyID.String() + ")",
			want: func(secure bool) wantResponse {
				return wantResponse{status: 204, cookies: append(session(secure), usedReauth(secure))}
			},
		},
		{
			name: "StartPasskeyReauthentication",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.StartPasskeyReauthentication(ctx, gen.StartPasskeyReauthenticationRequestObject{})
			},
			calls: "StartPasskeyReauthentication(" + id + ")",
			want:  options,
		},
		{
			name: "ReauthenticateWithPasskey",
			call: func(h *authHandlers, _ bool) (any, error) {
				return h.ReauthenticateWithPasskey(ctx, gen.ReauthenticateWithPasskeyRequestObject{
					Params: gen.ReauthenticateWithPasskeyParams{PasskeyCeremony: ptr("ceremony-0")}, Body: &credential,
				})
			},
			calls: "ReauthenticateWithPasskey(" + id + ",ceremony-0," + testWebAuthnReply + ")",
			want: func(secure bool) wantResponse {
				return wantResponse{status: 204, cookies: []string{reauth(secure), usedCeremony(secure)}}
			},
		},
		{
			name: "ReauthenticateWithPassword",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.ReauthenticateWithPassword(ctx, gen.ReauthenticateWithPasswordRequestObject{
					Body: &gen.ReauthenticateWithPasswordRequest{Password: pick(ok, "Passw0rd1")},
				})
			},
			invalid: auth.ValidateReauthenticationPassword(""),
			calls:   "ReauthenticateWithPassword(" + id + ",Passw0rd1)",
			want: func(secure bool) wantResponse {
				return wantResponse{status: 204, cookies: []string{reauth(secure)}}
			},
		},
		{
			name: "ReauthenticateWithTwoFactorCode",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.ReauthenticateWithTwoFactorCode(ctx, gen.ReauthenticateWithTwoFactorCodeRequestObject{
					Params: gen.ReauthenticateWithTwoFactorCodeParams{ReauthenticationChallenge: ptr("challenge-0")},
					Body:   &gen.TwoFactorAuthRequest{Code: pick(ok, "123456")},
				})
			},
			invalid: auth.ValidateTwoFactor(""),
			calls:   "ReauthenticateWithTwoFactorCode(" + id + ",challenge-0,123456)",
			want: func(secure bool) wantResponse {
				return wantResponse{status: 204, cookies: []string{
					reauth(secure), auth.DeleteCookie("reauthenticationChallenge", "/api/users/me/reauthentication", secure),
				}}
			},
		},
		{
			name: "StartOidcReauthentication",
			call: func(h *authHandlers, ok bool) (any, error) {
				return h.StartOidcReauthentication(ctx, gen.StartOidcReauthenticationRequestObject{
					Body: &gen.StartOidcReauthenticationRequest{
						Provider: "google", Purpose: gen.StartOidcReauthenticationRequestPurpose(pick(ok, "email")),
					},
				})
			},
			invalid: &auth.Error{Status: 400, Message: auth.MessageInvalidInput},
			calls:   "StartOIDCReauthentication(" + id + ",google,email,http://localhost:8080/api/auth/oidc/callback)",
			want: func(secure bool) wantResponse {
				start := auth.OIDCStart{State: "s1", BrowserValue: "bv1"}
				return wantResponse{
					status: 200, contentType: "application/json",
					body:    `{"authorizationUrl":"https://accounts.example/auth?a=1\u0026b=2"}`,
					cookies: []string{auth.OIDCCookie(start, secure, testNow)},
				}
			},
		},
	}
}

// TestPasskeyHandlers_AlternativeResults は、処理の結果によって答えの形が変わる操作の、もう一方の答えを確かめる。
func TestPasskeyHandlers_AlternativeResults(t *testing.T) {
	ops := map[string]authOp{}
	for _, op := range append(authOps(), passkeyOps()...) {
		ops[op.name] = op
	}
	for _, tc := range []struct {
		name, op string
		change   func(f *fakeAuth)
		want     wantResponse
	}{
		{
			"使えないリンクでの新規の登録の始まり", "StartRegistrationPasskey",
			func(f *fakeAuth) { f.passkey.options, f.completed = auth.PasskeyOptions{}, "EXPIRED" },
			wantResponse{status: 200, contentType: "application/json", body: `{"result":"EXPIRED","publicKey":null}`},
		},
		{
			"ログインの状態を作らない再登録", "CompletePasskeyEnrollment",
			func(f *fakeAuth) { f.passkey.session = auth.SessionTokens{} },
			wantResponse{status: 204, cookies: []string{auth.DeleteCookie("passkeyCeremony", "/api", false)}},
		},
		{
			"パスワードの無い利用者の登録", "RegisterPasskey",
			func(f *fakeAuth) { f.passkey.session = auth.SessionTokens{} },
			wantResponse{status: 204, cookies: []string{
				auth.DeleteCookie("passkeyCeremony", "/api", false), auth.DeleteCookie("reauthentication", "/api/users/me", false),
			}},
		},
		{
			"2段階認証が有効な利用者のパスワードでの確かめ直し", "ReauthenticateWithPassword",
			func(f *fakeAuth) { f.passkey.password.TwoFactorChallenge = "challenge-1" },
			wantResponse{status: 202, cookies: []string{auth.ReauthenticationChallengeCookie("challenge-1", false, testNow)}},
		},
		{
			"管理者のパスワードの再設定", "ResetPassword",
			func(f *fakeAuth) { f.passkey.enrollment = "" },
			wantResponse{status: 200, contentType: "application/json", body: `{"passkeyRegistrationToken":null}`},
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := sessionFake()
			tc.change(f)
			resp, err := ops[tc.op].call(newTestAuthHandlers(f, false), true)
			checkResponse(t, tc.name, handled(t, resp, err), tc.want)
		})
	}
}

// ログインした利用者の ID が context に無いのは、認可の中間処理が組み立ての誤りで抜けたときだけなので、
// 生成したコードの誤りの処理が 500 にする。
func TestPasskeyHandlers_MissingContext(t *testing.T) {
	ctx := context.Background()
	f := sessionFake()
	h := newTestAuthHandlers(f, false)
	calls := map[string]func() (any, error){
		"StartPasskeyRegistration": func() (any, error) {
			return h.StartPasskeyRegistration(ctx, gen.StartPasskeyRegistrationRequestObject{})
		},
		"RegisterPasskey": func() (any, error) { return h.RegisterPasskey(ctx, gen.RegisterPasskeyRequestObject{}) },
		"DeletePasskey":   func() (any, error) { return h.DeletePasskey(ctx, gen.DeletePasskeyRequestObject{}) },
		"StartPasskeyReauthentication": func() (any, error) {
			return h.StartPasskeyReauthentication(ctx, gen.StartPasskeyReauthenticationRequestObject{})
		},
		"ReauthenticateWithPasskey": func() (any, error) {
			return h.ReauthenticateWithPasskey(ctx, gen.ReauthenticateWithPasskeyRequestObject{})
		},
		"ReauthenticateWithPassword": func() (any, error) {
			return h.ReauthenticateWithPassword(ctx, gen.ReauthenticateWithPasswordRequestObject{})
		},
		"ReauthenticateWithTwoFactorCode": func() (any, error) {
			return h.ReauthenticateWithTwoFactorCode(ctx, gen.ReauthenticateWithTwoFactorCodeRequestObject{})
		},
		"StartOidcReauthentication": func() (any, error) {
			return h.StartOidcReauthentication(ctx, gen.StartOidcReauthenticationRequestObject{})
		},
	}
	for name, call := range calls {
		if _, err := call(); !errors.Is(err, errNoLoginUser) {
			t.Errorf("%s のログインした利用者の無い context の誤り = %v, want %v", name, err, errNoLoginUser)
		}
	}
	checkCalls(t, "ログインした利用者の無い context", f)
}

// TestPasskeyRoutes は、New が組み立てた受け口で、パスキーの操作の経路と Cookie と User-Agent が処理に届くことと、
// ログインの要る操作だけがログインの無い要求を断ることを確かめる。
func TestPasskeyRoutes(t *testing.T) {
	id := handlerUserID.String()
	const csrf = "11111111-2222-4333-8444-555555555555"
	for _, tc := range []struct {
		method, path, body string
		public             bool
		calls              string
	}{
		{"POST", "/api/auth/register/options", `{"token":"t","username":"taro"}`, true, "StartRegistrationPasskey(t,taro)"},
		{
			"POST", "/api/auth/register/complete", `{"token":"t","username":"taro","credential":{"id":"c"}}`, true,
			"CompleteRegistration(t,taro,ceremony-0," + testWebAuthnReply + ",ua-1)",
		},
		{"POST", "/api/auth/passkey/login/options", "", true, "StartPasskeyLogin()"},
		{"POST", "/api/auth/passkey/login", testWebAuthnReply, true, "LoginWithPasskey(ceremony-0," + testWebAuthnReply + ")"},
		{"POST", "/api/auth/passkey/enrollment/request", `{"email":"user@example.com"}`, true, "RequestPasskeyEnrollment(user@example.com)"},
		{"POST", "/api/auth/passkey/enrollment/verify", `{"token":"t"}`, true, "VerifyPasskeyEnrollment(t)"},
		{"POST", "/api/auth/passkey/enrollment/options", `{"token":"t"}`, true, "StartPasskeyEnrollment(t)"},
		{
			"POST", "/api/auth/passkey/enrollment/complete", `{"token":"t","credential":{"id":"c"}}`, true,
			"CompletePasskeyEnrollment(t,ceremony-0," + testWebAuthnReply + ",ua-1)",
		},
		{"POST", "/api/users/me/passkeys/options", "", false, "StartPasskeyRegistration(" + id + ",reauth-0)"},
		{"POST", "/api/users/me/passkeys", testWebAuthnReply, false, "RegisterPasskey(" + id + ",reauth-0,ceremony-0," + testWebAuthnReply + ",ua-1)"},
		{"DELETE", "/api/users/me/passkeys/" + testPasskeyID.String(), "", false, "DeletePasskey(" + id + ",reauth-0," + testPasskeyID.String() + ")"},
		{"POST", "/api/users/me/reauthentication/passkey/options", "", false, "StartPasskeyReauthentication(" + id + ")"},
		{"POST", "/api/users/me/reauthentication/passkey", testWebAuthnReply, false, "ReauthenticateWithPasskey(" + id + ",ceremony-0," + testWebAuthnReply + ")"},
		{"POST", "/api/users/me/reauthentication/password", `{"password":"Passw0rd1"}`, false, "ReauthenticateWithPassword(" + id + ",Passw0rd1)"},
		{"POST", "/api/users/me/reauthentication/2fa", `{"code":"123456"}`, false, "ReauthenticateWithTwoFactorCode(" + id + ",challenge-0,123456)"},
		{
			"POST", "/api/users/me/reauthentication/oidc", `{"provider":"google","purpose":"passkey"}`, false,
			"StartOIDCReauthentication(" + id + ",google,passkey,http://localhost:8080/api/auth/oidc/callback)",
		},
	} {
		t.Run(tc.method+" "+tc.path, func(t *testing.T) {
			for _, login := range []bool{true, false} {
				f := sessionFake()
				identify := passThrough
				if login {
					identify = func(next http.Handler) http.Handler {
						return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
							next.ServeHTTP(w, r.WithContext(authctx.With(r.Context(), handlerUserID, []string{"USER"})))
						})
					}
				}
				handler := New(Options{
					Logger: slog.New(slog.NewTextHandler(io.Discard, nil)), Identify: identify, Auth: auth.RequireLogin(), AuthHandlers: f,
				})
				r := httptest.NewRequest(tc.method, tc.path, strings.NewReader(tc.body))
				r.Host = "localhost:8080"
				r.Header.Set("Content-Type", "application/json")
				r.Header.Set("User-Agent", "ua-1")
				r.Header.Set("X-XSRF-TOKEN", csrf)
				r.Header.Set("Cookie", fmt.Sprintf(
					"XSRF-TOKEN=%s; passkeyCeremony=ceremony-0; reauthentication=reauth-0; reauthenticationChallenge=challenge-0", csrf))
				w := httptest.NewRecorder()
				handler.ServeHTTP(w, r)
				if !login && !tc.public {
					if w.Code != http.StatusUnauthorized || len(f.calls) != 0 {
						t.Errorf("ログインの無い要求の応答 = %d、処理の呼び出し = %q、期待 = 401 で呼び出し無し", w.Code, f.calls)
					}
					continue
				}
				if w.Code >= 300 || !reflect.DeepEqual(f.calls, []string{tc.calls}) {
					t.Errorf("応答 = %d %s、処理の呼び出し = %q、期待 = %q", w.Code, w.Body.String(), f.calls, tc.calls)
				}
			}
		})
	}
}
