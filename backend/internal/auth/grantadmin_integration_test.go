package auth

import (
	"context"
	"errors"
	"slices"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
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

func wantCommandChanges(t *testing.T, id uuid.UUID, want ...string) {
	t.Helper()
	rows, err := testPool.Query(t.Context(),
		`SELECT change_type FROM admin_role_changes WHERE target_id = $1::uuid AND actor_id IS NULL ORDER BY changed_at`, id.String())
	if err != nil {
		t.Fatalf("変更履歴を読めない: %v", err)
	}
	got, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatalf("変更履歴を読めない: %v", err)
	}
	if !slices.Equal(got, want) {
		t.Errorf("変更履歴 = %v, want %v", got, want)
	}
}

// パスキーを登録した利用者に ADMIN を付け、同じメールアドレスでもう一度呼ぶと、二重に付けずに成功することを確かめる。
// 付けたあとは、付ける前のログインの状態が使えなくなり、パスキーで管理者としてログインでき、もう一度呼んでも
// そのログインの状態が続くことも確かめる。本人へのメールと変更履歴は、1回目だけ増える。
func TestGrantAdmin_GrantsOnceToPasskeyUser(t *testing.T) {
	email := "grant-" + uuid.NewString() + "@example.com"
	s, _, mailer := newLoginService(t)
	id := insertAccount(t, testAccount{email: email, verified: true, roles: []string{"USER"}, version: 0})
	k := addSoftKey(t, s, id)
	before := mustSession(t, s, id, 0)

	got, err := s.GrantAdmin(t.Context(), email)
	if err != nil {
		t.Fatalf("GrantAdmin: %v", err)
	}
	if want := (GrantAdminResult{UserID: id, Granted: true, MailSent: true}); got != want {
		t.Errorf("GrantAdmin = %+v, want %+v", got, want)
	}
	if roles, want := rolesOf(t, id), []string{"ADMIN", "USER"}; !slices.Equal(roles, want) {
		t.Errorf("役割 = %v, want %v", roles, want)
	}
	wantLoggedOut(t, s, before)
	wantMailTo(t, mailer, 0, email, "管理者権限付与のお知らせ")
	wantCommandChanges(t, id, "grant_command")
	tokens, err := passkeyLogin(t, s, k)
	if err != nil {
		t.Fatalf("付けたあとのパスキーのログイン: %v", err)
	}

	got, err = s.GrantAdmin(t.Context(), email)
	if err != nil {
		t.Fatalf("2回目の GrantAdmin: %v", err)
	}
	if want := (GrantAdminResult{UserID: id, Granted: false}); got != want {
		t.Errorf("2回目の GrantAdmin = %+v, want %+v", got, want)
	}
	if roles, want := rolesOf(t, id), []string{"ADMIN", "USER"}; !slices.Equal(roles, want) {
		t.Errorf("2回目のあとの役割 = %v, want %v", roles, want)
	}
	wantSession(t, s, tokens, id, []string{"USER", "ADMIN"}, 1)
	if len(mailer.got) != 1 {
		t.Errorf("2回目のあとのメール = %d 通, want 1通のまま", len(mailer.got))
	}
	wantCommandChanges(t, id, "grant_command")
}

// すでに ADMIN を持つ利用者は、パスキーの有無を見ずに、何も変えずに成功することを確かめる。
func TestGrantAdmin_AlreadyAdminIsUnchanged(t *testing.T) {
	s, _, mailer := newLoginService(t)
	email := "admin-" + uuid.NewString() + "@example.com"
	id := insertAccount(t, testAccount{email: email, roles: []string{"ADMIN"}, version: -1})

	got, err := s.GrantAdmin(t.Context(), email)
	if err != nil {
		t.Fatalf("GrantAdmin: %v", err)
	}
	if want := (GrantAdminResult{UserID: id, Granted: false}); got != want {
		t.Errorf("GrantAdmin = %+v, want %+v", got, want)
	}
	if roles, want := rolesOf(t, id), []string{"ADMIN"}; !slices.Equal(roles, want) {
		t.Errorf("役割 = %v, want %v", roles, want)
	}
	if len(mailer.got) != 0 {
		t.Errorf("メール = %d 通, want 送らない", len(mailer.got))
	}
	wantCommandChanges(t, id)
}

// 管理者にできない利用者では、決まった誤りを返し、役割を変えず、誤りの文にメールアドレスを書かないことを確かめる。
func TestGrantAdmin_RefusesWithoutChange(t *testing.T) {
	s, _, mailer := newLoginService(t)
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
			got, err := s.GrantAdmin(t.Context(), tt.email)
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
		wantCommandChanges(t, id)
	}
	if len(mailer.got) != 0 {
		t.Errorf("断ったあとのメール = %d 通, want 送らない", len(mailer.got))
	}
}

// データベースを使えないときは、誤りを返し、役割を付けたことにしないことを確かめる。
func TestGrantAdmin_DatabaseError(t *testing.T) {
	s, _, _ := newLoginService(t)
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	got, err := s.GrantAdmin(ctx, "any@example.com")
	if err == nil || got != (GrantAdminResult{}) {
		t.Errorf("GrantAdmin = %+v, %v, want 空の結果と誤り", got, err)
	}
}

// 管理者から ADMIN とパスキーを外すと、ほかの役割が残り、前のログインの状態が使えなくなり、本人がメールのリンクから
// 登録し直して、もう一度 ADMIN を付けられることを確かめる。消したパスキーは本人にメールで知らせる。2回目の RevokeAdmin は、
// 何も変えず、メールも送らない。
func TestRevokeAdmin_ThenRecover(t *testing.T) {
	ctx := t.Context()
	s, _, mailer := newLoginService(t)
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, verified: true, roles: []string{"USER", "ADMIN"}, version: 3})
	lost := addSoftKey(t, s, id)
	insertPasskeyRow(t, id)
	lostRows := passkeysOf(t, id)
	session, err := s.issueSession(ctx, id, []string{"ADMIN", "USER"}, 3)
	if err != nil {
		t.Fatal(err)
	}

	got, err := s.RevokeAdmin(ctx, email)
	if want := (RevokeAdminResult{UserID: id, Revoked: true, MailSent: true}); err != nil || got != want {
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

	wantMailTo(t, mailer, 1, email, "パスキー削除")
	if subject := deref(mailer.got[0].Message.Subject.Data); !strings.Contains(subject, "管理者権限解除のお知らせ") {
		t.Errorf("1通目の件名 = %q, want 解除のお知らせ", subject)
	}
	wantCommandChanges(t, id, "revoke_command")
	if body, want := deref(mailer.got[1].Message.Body.Text.Data), lostRows[0].Name+"、"+lostRows[1].Name; !strings.Contains(body, want) {
		t.Errorf("削除のお知らせ = %q, want 消したパスキー %q を含む本文", body, want)
	}

	before := readStoredRows(t, id)
	got, err = s.RevokeAdmin(ctx, email)
	if want := (RevokeAdminResult{UserID: id}); err != nil || got != want {
		t.Errorf("2回目の RevokeAdmin = %+v, %v, want %+v", got, err, want)
	}
	wantRows(t, id, before)
	wantCommandChanges(t, id, "revoke_command")

	if err := s.RequestPasskeyEnrollment(ctx, email); err != nil {
		t.Fatal(err)
	}
	s.Wait()
	if _, err := enroll(t, s, mailedEnrollmentToken(t, mailer, 2), newSoftKey(t)); err != nil {
		t.Fatalf("登録し直し: %v", err)
	}
	if got, err := s.GrantAdmin(ctx, email); err != nil || !got.Granted {
		t.Errorf("登録し直したあとの GrantAdmin = %+v, %v, want 付けた", got, err)
	}
}

// 最後の1人の管理者からも外せることと、メールを送れなくても外し、メールアドレスを書かずにログに残すことを確かめる。
func TestRevokeAdmin_LastAdminAndMailFailure(t *testing.T) {
	s, mailer := newAdminService(t)
	log := captureLog(s)
	admin := insertNamedUser(t, s, "最後の 管理者", "USER", "ADMIN")
	mailer.err = errors.New("SES が断った")
	got, err := s.RevokeAdmin(t.Context(), admin.email)
	if want := (RevokeAdminResult{UserID: admin.id, Revoked: true}); err != nil || got != want {
		t.Errorf("RevokeAdmin = %+v, %v, want %+v", got, err, want)
	}
	wantRoles(t, admin.id, "USER")
	if n := len(passkeysOf(t, admin.id)); n != 0 {
		t.Errorf("パスキー = %d 個, want 0 個", n)
	}
	wantCommandChanges(t, admin.id, "revoke_command")
	if n := strings.Count(log.String(), `"admin_mail_failed"`); n != 2 || strings.Contains(log.String(), admin.email) {
		t.Errorf("ログ = %s, want 2通の失敗を書き、メールアドレスを書かない", log)
	}
}

// 付けたことを知らせるメールを送れなくても、役割を付けたままにすることを確かめる。
func TestGrantAdmin_MailFailure(t *testing.T) {
	s, mailer := newAdminService(t)
	log := captureLog(s)
	user := insertNamedUser(t, s, "対象 花子", "USER")
	mailer.err = errors.New("SES が断った")
	got, err := s.GrantAdmin(t.Context(), user.email)
	if want := (GrantAdminResult{UserID: user.id, Granted: true}); err != nil || got != want {
		t.Errorf("GrantAdmin = %+v, %v, want %+v", got, err, want)
	}
	wantRoles(t, user.id, "ADMIN", "USER")
	if text := log.String(); !strings.Contains(text, "SES が断った") || strings.Contains(text, user.email) {
		t.Errorf("ログ = %s, want 送れない理由を書き、メールアドレスを書かない", text)
	}
}

func TestRevokeAdmin_Errors(t *testing.T) {
	s, _, _ := newLoginService(t)
	missing := uniqueEmail()
	got, err := s.RevokeAdmin(t.Context(), missing)
	if !errors.Is(err, ErrGrantAdminUserNotFound) || got != (RevokeAdminResult{}) || strings.Contains(err.Error(), missing) {
		t.Errorf("居ない利用者の RevokeAdmin = %+v, %v, want メールアドレスを含まない %v", got, err, ErrGrantAdminUserNotFound)
	}
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if got, err := s.RevokeAdmin(ctx, missing); err == nil || got != (RevokeAdminResult{}) {
		t.Errorf("データベースを使えない RevokeAdmin = %+v, %v, want 空の結果と誤り", got, err)
	}
}
