package httpapi

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/authctx"
)

var adminTargetID = uuid.MustParse("7d1c2b3a-4e5f-4a6b-8c7d-9e0f1a2b3c4d")

func (f *fakeAuth) ListAdmins(_ context.Context, page, size int) (auth.AdminPage, error) {
	return auth.AdminPage{Total: 21, Items: []auth.Admin{
		{ID: adminTargetID, Username: "花子", Email: "hanako@example.com", GrantedAt: testNow, HasPasskey: true},
		{ID: adminUserID, GrantedAt: testNow},
	}}, f.record("ListAdmins(%d,%d)", page, size)
}

func (f *fakeAuth) SearchAdminCandidates(_ context.Context, query string) ([]auth.AdminCandidate, error) {
	return []auth.AdminCandidate{{
		ID: adminTargetID, Username: "花子", Email: "hanako@example.com", CreatedAt: testNow, HasPasskey: true, HasVerifiedEmail: true,
	}, {ID: adminUserID, CreatedAt: testNow, IsAdmin: true}}, f.record("SearchAdminCandidates(%s)", query)
}

func (f *fakeAuth) StartAdminGrant(_ context.Context, actorID, targetID uuid.UUID, email string) (auth.PasskeyOptions, error) {
	return f.passkey.options, f.record("StartAdminGrant(%s,%s,%s)", actorID, targetID, email)
}

func (f *fakeAuth) CompleteAdminGrant(_ context.Context, actorID, targetID uuid.UUID, ceremony string, credential []byte) (bool, error) {
	return f.passkey.mailSent, f.record("CompleteAdminGrant(%s,%s,%s,%s)", actorID, targetID, ceremony, credential)
}

func (f *fakeAuth) StartAdminRevoke(_ context.Context, actorID, targetID uuid.UUID) (auth.PasskeyOptions, error) {
	return f.passkey.options, f.record("StartAdminRevoke(%s,%s)", actorID, targetID)
}

func (f *fakeAuth) CompleteAdminRevoke(_ context.Context, actorID, targetID uuid.UUID, ceremony string, credential []byte) (bool, error) {
	return f.passkey.mailSent, f.record("CompleteAdminRevoke(%s,%s,%s,%s)", actorID, targetID, ceremony, credential)
}

func (f *fakeAuth) ListAdminRoleChanges(_ context.Context, page, size int) (auth.AdminRoleChangePage, error) {
	return auth.AdminRoleChangePage{Total: 1, Items: []auth.AdminRoleChange{{
		ID: adminTargetID, Type: auth.AdminChangeGrantCommand, ChangedAt: testNow,
		Actor:  auth.AdminChangePerson{Kind: auth.AdminChangeCommand},
		Target: auth.AdminChangePerson{Kind: auth.AdminChangeUser, Username: "花子", Email: "hanako@example.com"},
	}}}, f.record("ListAdminRoleChanges(%d,%d)", page, size)
}

func adminRoleServer(f *fakeAuth, roles ...string) http.Handler {
	return New(Options{
		Logger: slog.New(slog.DiscardHandler),
		Identify: func(next http.Handler) http.Handler {
			return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				next.ServeHTTP(w, r.WithContext(authctx.With(r.Context(), adminUserID, roles)))
			})
		},
		Auth:         auth.RequireLogin(),
		AuthHandlers: f,
	})
}

func sendAdminRole(handler http.Handler, method, target, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, target, strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Cookie", "XSRF-TOKEN="+testCSRF+"; passkeyCeremony=ceremony-0")
	req.Header.Set("X-XSRF-TOKEN", testCSRF)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	return rec
}

type adminRoleOperation struct {
	method, target, body string
	call, want           string
	// cookie は、応答の Set-Cookie が始まる文字である。空のときは、Set-Cookie を付けない。
	cookie string
}

func adminRoleOperations() []adminRoleOperation {
	const at = "2026-11-11T12:04:05+09:00"
	actor, target := adminUserID.String(), adminTargetID.String()
	base := "/api/admin/admins"
	one := base + "/" + target
	pair := actor + "," + target
	return []adminRoleOperation{
		{
			http.MethodGet, base + "?page=1&size=2", "", "ListAdmins(1,2)",
			`{"items":[{"id":"` + target + `","username":"花子","email":"hanako@example.com","grantedAt":"` + at + `","hasPasskey":true},` +
				`{"id":"` + actor + `","username":"","email":"","grantedAt":"` + at + `","hasPasskey":false}],"total":21}`, "",
		},
		{
			http.MethodGet, "/api/admin/admin-candidates?query=hana", "", "SearchAdminCandidates(hana)",
			`{"items":[{"id":"` + target + `","username":"花子","email":"hanako@example.com","createdAt":"` + at +
				`","hasPasskey":true,"hasVerifiedEmail":true,"isAdmin":false},` +
				`{"id":"` + actor + `","username":"","email":"","createdAt":"` + at + `","hasPasskey":false,"hasVerifiedEmail":false,"isAdmin":true}]}`, "",
		},
		{
			http.MethodGet, "/api/admin/admin-role-changes", "", "ListAdminRoleChanges(0,20)",
			`{"items":[{"id":"` + target + `","type":"grant_command","changedAt":"` + at + `","actor":{"kind":"command","username":"","email":""},` +
				`"target":{"kind":"user","username":"花子","email":"hanako@example.com"}}],"total":1}`, "",
		},
		{
			http.MethodPost, one + "/grant/options", `{"email":"hanako@example.com"}`, "StartAdminGrant(" + pair + ",hanako@example.com)",
			`{"challenge":"abc"}`, "passkeyCeremony=ceremony-1;",
		},
		{
			http.MethodPost, one + "/grant", testWebAuthnReply, "CompleteAdminGrant(" + pair + ",ceremony-0," + testWebAuthnReply + ")",
			`{"mailSent":true}`, "passkeyCeremony=;",
		},
		{
			http.MethodPost, one + "/revoke/options", "", "StartAdminRevoke(" + pair + ")",
			`{"challenge":"abc"}`, "passkeyCeremony=ceremony-1;",
		},
		{
			http.MethodPost, one + "/revoke", testWebAuthnReply, "CompleteAdminRevoke(" + pair + ",ceremony-0," + testWebAuthnReply + ")",
			`{"mailSent":true}`, "passkeyCeremony=;",
		},
	}
}

// 7つの操作の経路と引数と応答の本文と Cookie を確かめる。
func TestAdminRoleRoutes(t *testing.T) {
	for _, op := range adminRoleOperations() {
		t.Run(op.method+" "+op.target, func(t *testing.T) {
			f := sessionFake()
			f.passkey.mailSent = true
			rec := sendAdminRole(adminRoleServer(f, "USER", "ADMIN"), op.method, op.target, op.body)
			assertAdminBody(t, rec, http.StatusOK, op.want)
			checkCalls(t, op.target, f, op.call)
			cookies := rec.Header().Values("Set-Cookie")
			if (op.cookie == "") != (len(cookies) == 0) || (op.cookie != "" && !strings.HasPrefix(cookies[0], op.cookie)) {
				t.Errorf("Set-Cookie = %q, want %q で始まる1つ", cookies, op.cookie)
			}
		})
	}
}

// 管理者でない利用者には、7つの操作のどれも 403 で断り、処理を呼ばないことを確かめる。
func TestAdminRoleRoutes_ForbidNonAdmins(t *testing.T) {
	for _, op := range adminRoleOperations() {
		f := sessionFake()
		rec := sendAdminRole(adminRoleServer(f, "USER"), op.method, op.target, op.body)
		if rec.Code != http.StatusForbidden {
			t.Errorf("%s %s = %d, want 403", op.method, op.target, rec.Code)
		}
		checkCalls(t, op.target, f)
	}
}

func TestAdminRoleRoutes_InvalidInput(t *testing.T) {
	const base = "/api/admin/admins"
	one := base + "/" + adminTargetID.String()
	for _, tt := range []struct{ method, target, body string }{
		{http.MethodGet, base + "?page=-1", ""},
		{http.MethodGet, base + "?size=0", ""},
		{http.MethodGet, base + "?size=101", ""},
		{http.MethodGet, base + "?page=x", ""},
		{http.MethodGet, "/api/admin/admin-role-changes?page=-1", ""},
		{http.MethodGet, "/api/admin/admin-role-changes?size=0", ""},
		{http.MethodPost, base + "/x/grant/options", `{"email":"a@example.com"}`},
		{http.MethodPost, base + "/x/revoke/options", ""},
		{http.MethodPost, base + "/x/revoke", testWebAuthnReply},
		{http.MethodPost, one + "/grant/options", `{`},
		{http.MethodPost, one + "/grant", ""},
		{http.MethodPost, one + "/revoke", ""},
	} {
		f := sessionFake()
		rec := sendAdminRole(adminRoleServer(f, "ADMIN"), tt.method, tt.target, tt.body)
		if rec.Code != http.StatusBadRequest {
			t.Errorf("%s %s = %d %s, want 400", tt.method, tt.target, rec.Code, rec.Body)
		}
		checkCalls(t, tt.target, f)
	}
}

// 処理が断ったときは断りの文言を、壊れたときは決まった文言の 500 を答えることを確かめる。
func TestAdminRoleRoutes_ServiceErrors(t *testing.T) {
	for _, tt := range []struct {
		err    error
		status int
		body   string
	}{
		{
			&auth.Error{Status: 400, Message: auth.MessageInvalidInput, Errors: map[string][]string{"email": {auth.MessageAdminEmailMismatch}}},
			400, `{"message":"入力エラーがあります。","errors":{"email":["メールアドレスが一致しません"]}}`,
		},
		{&auth.Error{Status: 403, Message: auth.MessageForbidden}, 403, `{"message":"アクセス権限がありません。","errors":{}}`},
		{&auth.Error{Status: 404, Message: auth.MessageAdminTargetNotFound}, 404, `{"message":"対象のユーザーが見つかりません。","errors":{}}`},
		{errors.New("データベースにつながらない"), 500, `{"message":"予期せぬエラーが発生しました。","errors":{}}`},
	} {
		for _, op := range adminRoleOperations() {
			f := sessionFake()
			f.err = tt.err
			rec := sendAdminRole(adminRoleServer(f, "ADMIN"), op.method, op.target, op.body)
			if rec.Code != tt.status || strings.TrimSpace(rec.Body.String()) != tt.body {
				t.Errorf("%s %s = %d %s, want %d %s", op.method, op.target, rec.Code, rec.Body, tt.status, tt.body)
			}
		}
	}
}

func TestAdminRoleHandlers_MissingContext(t *testing.T) {
	ctx := context.Background()
	f := sessionFake()
	h := newTestAuthHandlers(f, false)
	for name, call := range map[string]func() (any, error){
		"StartAdminGrant":  func() (any, error) { return h.StartAdminGrant(ctx, gen.StartAdminGrantRequestObject{}) },
		"GrantAdmin":       func() (any, error) { return h.GrantAdmin(ctx, gen.GrantAdminRequestObject{}) },
		"StartAdminRevoke": func() (any, error) { return h.StartAdminRevoke(ctx, gen.StartAdminRevokeRequestObject{}) },
		"RevokeAdmin":      func() (any, error) { return h.RevokeAdmin(ctx, gen.RevokeAdminRequestObject{}) },
	} {
		if _, err := call(); !errors.Is(err, errNoLoginUser) {
			t.Errorf("%s のログインした利用者の無い context の誤り = %v, want %v", name, err, errNoLoginUser)
		}
	}
	checkCalls(t, "ログインした利用者の無い context", f)
}

func TestAdminRoleRoutes_MailFailure(t *testing.T) {
	for _, operation := range []string{"grant", "revoke"} {
		t.Run(operation, func(t *testing.T) {
			target := "/api/admin/admins/" + adminTargetID.String() + "/" + operation
			rec := sendAdminRole(adminRoleServer(sessionFake(), "USER", "ADMIN"), http.MethodPost, target, testWebAuthnReply)
			assertAdminBody(t, rec, http.StatusOK, `{"mailSent":false}`)
		})
	}
}
