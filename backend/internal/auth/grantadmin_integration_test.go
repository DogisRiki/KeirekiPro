package auth

import (
	"context"
	"errors"
	"slices"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

func rolesOf(t *testing.T, id uuid.UUID) []string {
	t.Helper()
	rows, err := testPool.Query(t.Context(),
		`SELECT r.name FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE ur.user_id = $1::uuid ORDER BY r.name`, id.String())
	if err != nil {
		t.Fatalf("役割を読めない: %v", err)
	}
	names, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatalf("役割を読めない: %v", err)
	}
	return names
}

// パスキーを登録した利用者に ADMIN を付け、同じメールアドレスでもう一度呼ぶと、二重に付けずに成功することを確かめる。
// 付けたあとは、その利用者が管理者としてログインできることも確かめる。
func TestGrantAdmin_GrantsOnceToPasskeyUser(t *testing.T) {
	email := "grant-" + uuid.NewString() + "@example.com"
	s, _, _ := newLoginService(t)
	id := insertAccount(t, testAccount{email: email, verified: true, roles: []string{"USER"}, version: 0})
	addSoftKey(t, s, id)

	got, err := GrantAdmin(t.Context(), testPool, email)
	if err != nil {
		t.Fatalf("GrantAdmin: %v", err)
	}
	if want := (GrantAdminResult{UserID: id, Granted: true}); got != want {
		t.Errorf("GrantAdmin = %+v, want %+v", got, want)
	}
	if roles, want := rolesOf(t, id), []string{"ADMIN", "USER"}; !slices.Equal(roles, want) {
		t.Errorf("役割 = %v, want %v", roles, want)
	}
	account, found, err := loadAccountByEmail(t.Context(), sqlcgen.New(testPool), email)
	if err != nil || !found || !slices.Contains(account.Roles, "ADMIN") {
		t.Errorf("付けたあとの利用者 = %+v, %v, %v, want ADMIN を持ちログインを断られない利用者", account, found, err)
	}

	got, err = GrantAdmin(t.Context(), testPool, email)
	if err != nil {
		t.Fatalf("2回目の GrantAdmin: %v", err)
	}
	if want := (GrantAdminResult{UserID: id, Granted: false}); got != want {
		t.Errorf("2回目の GrantAdmin = %+v, want %+v", got, want)
	}
	if roles, want := rolesOf(t, id), []string{"ADMIN", "USER"}; !slices.Equal(roles, want) {
		t.Errorf("2回目のあとの役割 = %v, want %v", roles, want)
	}
}

// すでに ADMIN を持つ利用者は、パスキーの有無を見ずに、何も変えずに成功することを確かめる。
func TestGrantAdmin_AlreadyAdminIsUnchanged(t *testing.T) {
	email := "admin-" + uuid.NewString() + "@example.com"
	id := insertAccount(t, testAccount{email: email, roles: []string{"ADMIN"}, version: -1})

	got, err := GrantAdmin(t.Context(), testPool, email)
	if err != nil {
		t.Fatalf("GrantAdmin: %v", err)
	}
	if want := (GrantAdminResult{UserID: id, Granted: false}); got != want {
		t.Errorf("GrantAdmin = %+v, want %+v", got, want)
	}
	if roles, want := rolesOf(t, id), []string{"ADMIN"}; !slices.Equal(roles, want) {
		t.Errorf("役割 = %v, want %v", roles, want)
	}
}

// 管理者にできない利用者では、決まった誤りを返し、役割を変えず、誤りの文にメールアドレスを書かないことを確かめる。
func TestGrantAdmin_RefusesWithoutChange(t *testing.T) {
	noPasskey := "off-" + uuid.NewString() + "@example.com"
	offID := insertAccount(t, testAccount{email: noPasskey, hash: hashOf(t, javaSamplePhrase), twoFactor: true, verified: true, roles: []string{"USER"}, version: -1})
	upper := "Case-" + uuid.NewString() + "@example.com"
	upperID := insertAccount(t, testAccount{email: upper, twoFactor: true, roles: []string{"USER"}, version: -1})

	tests := []struct {
		name  string
		email string
		want  error
	}{
		{"パスキーが無い", noPasskey, ErrGrantAdminNeedsPasskey},
		{"登録されていない", "missing-" + uuid.NewString() + "@example.com", ErrGrantAdminUserNotFound},
		{"大文字と小文字が違う", strings.ToLower(upper), ErrGrantAdminUserNotFound},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := GrantAdmin(t.Context(), testPool, tt.email)
			if !errors.Is(err, tt.want) || got != (GrantAdminResult{}) {
				t.Errorf("GrantAdmin = %+v, %v, want 空の結果と %v", got, err, tt.want)
			}
			if err != nil && strings.Contains(err.Error(), tt.email) {
				t.Errorf("誤りの文にメールアドレスを書いています: %v", err)
			}
		})
	}
	for id, want := range map[uuid.UUID][]string{offID: {"USER"}, upperID: {"USER"}} {
		if roles := rolesOf(t, id); !slices.Equal(roles, want) {
			t.Errorf("断ったあとの役割 = %v, want %v", roles, want)
		}
	}
}

// データベースを使えないときは、誤りを返し、役割を付けたことにしないことを確かめる。
func TestGrantAdmin_DatabaseError(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	got, err := GrantAdmin(ctx, testPool, "any@example.com")
	if err == nil || got != (GrantAdminResult{}) {
		t.Errorf("GrantAdmin = %+v, %v, want 空の結果と誤り", got, err)
	}
}

// 管理者から ADMIN とパスキーを外すと、ほかの役割が残り、前のログインの状態が使えなくなり、本人がメールのリンクから
// 登録し直して、もう一度 ADMIN を付けられることを確かめる。2回目の RevokeAdmin は、何も変えない。
func TestRevokeAdmin_ThenRecover(t *testing.T) {
	ctx := t.Context()
	s, _, mailer := newLoginService(t)
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, verified: true, roles: []string{"USER", "ADMIN"}, version: 3})
	lost := addSoftKey(t, s, id)
	insertPasskeyRow(t, id)
	session, err := s.issueSession(ctx, id, []string{"ADMIN", "USER"}, 3)
	if err != nil {
		t.Fatal(err)
	}

	got, err := RevokeAdmin(ctx, testPool, email)
	if want := (RevokeAdminResult{UserID: id, Revoked: true}); err != nil || got != want {
		t.Fatalf("RevokeAdmin = %+v, %v, want %+v", got, err, want)
	}
	if roles, want := rolesOf(t, id), []string{"USER"}; !slices.Equal(roles, want) {
		t.Errorf("役割 = %v, want %v", roles, want)
	}
	if n := len(passkeysOf(t, id)); n != 0 {
		t.Errorf("パスキー = %d 個, want 0 個", n)
	}
	wantLoggedOut(t, s, session)
	_, err = passkeyLogin(t, s, lost)
	wantBusinessError(t, err, MessageWebAuthnLoginFailed)

	before := readStoredRows(t, id)
	got, err = RevokeAdmin(ctx, testPool, email)
	if want := (RevokeAdminResult{UserID: id}); err != nil || got != want {
		t.Errorf("2回目の RevokeAdmin = %+v, %v, want %+v", got, err, want)
	}
	wantRows(t, id, before)

	if err := s.RequestPasskeyEnrollment(ctx, email); err != nil {
		t.Fatal(err)
	}
	s.Wait()
	if _, err := enroll(t, s, mailedEnrollmentToken(t, mailer, 0), newSoftKey(t)); err != nil {
		t.Fatalf("登録し直し: %v", err)
	}
	if got, err := GrantAdmin(ctx, testPool, email); err != nil || !got.Granted {
		t.Errorf("登録し直したあとの GrantAdmin = %+v, %v, want 付けた", got, err)
	}
}

func TestRevokeAdmin_Errors(t *testing.T) {
	missing := uniqueEmail()
	got, err := RevokeAdmin(t.Context(), testPool, missing)
	if !errors.Is(err, ErrGrantAdminUserNotFound) || got != (RevokeAdminResult{}) || strings.Contains(err.Error(), missing) {
		t.Errorf("居ない利用者の RevokeAdmin = %+v, %v, want メールアドレスを含まない %v", got, err, ErrGrantAdminUserNotFound)
	}
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if got, err := RevokeAdmin(ctx, testPool, missing); err == nil || got != (RevokeAdminResult{}) {
		t.Errorf("データベースを使えない RevokeAdmin = %+v, %v, want 空の結果と誤り", got, err)
	}
}
