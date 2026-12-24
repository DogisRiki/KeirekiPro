package auth

import (
	"context"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// ほかのテストが足した管理者が残ると、管理者の数で決まる結果が変わるので、先に全員の管理者権限を外す。
func newAdminService(t *testing.T) (*Service, *fakeSES) {
	t.Helper()
	execSQL(t, `DELETE FROM user_roles WHERE role_id = (SELECT id FROM roles WHERE name = 'ADMIN')`)
	execSQL(t, `DELETE FROM admin_role_changes`)
	s, _, mailer := newLoginService(t)
	return s, mailer
}

type adminTestUser struct {
	id    uuid.UUID
	email string
	key   *softKey
}

func insertNamedUser(t *testing.T, s *Service, username string, roles ...string) adminTestUser {
	t.Helper()
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, verified: true, roles: roles, version: 0})
	execSQL(t, `UPDATE users SET username = $2 WHERE id = $1::uuid`, id.String(), username)
	return adminTestUser{id: id, email: email, key: addSoftKey(t, s, id)}
}

func grantBy(t *testing.T, s *Service, actor, target adminTestUser) (bool, error) {
	t.Helper()
	o, err := s.StartAdminGrant(t.Context(), actor.id, target.id, target.email)
	if err != nil {
		return false, err
	}
	return s.CompleteAdminGrant(t.Context(), actor.id, target.id, o.Ceremony, actor.key.sign(t, o.PublicKey))
}

func revokeBy(t *testing.T, s *Service, actor, target adminTestUser) (bool, error) {
	t.Helper()
	o, err := s.StartAdminRevoke(t.Context(), actor.id, target.id)
	if err != nil {
		return false, err
	}
	return s.CompleteAdminRevoke(t.Context(), actor.id, target.id, o.Ceremony, actor.key.sign(t, o.PublicKey))
}

func adminChanges(t *testing.T, s *Service) []AdminRoleChange {
	t.Helper()
	page, err := s.ListAdminRoleChanges(t.Context(), 0, 100)
	if err != nil {
		t.Fatalf("ListAdminRoleChanges: %v", err)
	}
	if page.Total != len(page.Items) {
		t.Errorf("変更の数 = %d, want %d", page.Total, len(page.Items))
	}
	return page.Items
}

func wantRoles(t *testing.T, id uuid.UUID, want ...string) {
	t.Helper()
	if roles := rolesOf(t, id); !slices.Equal(roles, want) {
		t.Errorf("役割 = %v, want %v", roles, want)
	}
}

func wantAdminError(t *testing.T, err error, status int, message string) {
	t.Helper()
	var e *Error
	if !errors.As(err, &e) || e.Status != status || e.Message != message {
		t.Errorf("誤り = %v, want %d と文言 %q", err, status, message)
	}
}

func (u adminTestUser) person(username string) AdminChangePerson {
	return AdminChangePerson{Kind: AdminChangeUser, Username: username, Email: u.email}
}

func recentJapanTime(t *testing.T, at time.Time) {
	t.Helper()
	if d := time.Since(at); d < -time.Minute || d > time.Minute {
		t.Errorf("日時 = %s, want いまの日本時間", at)
	}
}

// 管理者が別の利用者に権限を付けると、相手が管理者になり、相手の前のログインが使えなくなり、パスキーで管理者として
// ログインでき、相手にメールが届き、変更履歴に残ることを確かめる。
func TestCompleteAdminGrant_GrantsAndNotifies(t *testing.T) {
	s, mailer := newAdminService(t)
	actor := insertNamedUser(t, s, "操作 太郎", "USER", "ADMIN")
	target := insertNamedUser(t, s, "対象 花子", "USER")
	actorSession, before := mustSession(t, s, actor.id, 0), mustSession(t, s, target.id, 0)

	o, err := s.StartAdminGrant(t.Context(), actor.id, target.id, " "+target.email+"\n")
	if err != nil {
		t.Fatalf("StartAdminGrant: %v", err)
	}
	wantRoles(t, target.id, "USER")
	credential := actor.key.sign(t, o.PublicKey)
	sent, err := s.CompleteAdminGrant(t.Context(), actor.id, target.id, o.Ceremony, credential)
	if err != nil || !sent {
		t.Fatalf("CompleteAdminGrant = %v, %v, want メールを送れた", sent, err)
	}
	wantRoles(t, target.id, "ADMIN", "USER")
	wantLoggedOut(t, s, before)
	if _, err := s.VerifyAccessToken(t.Context(), actorSession.AccessToken); err != nil {
		t.Errorf("操作した管理者のログイン = %v, want 続く", err)
	}
	tokens, err := passkeyLogin(t, s, target.key)
	if err != nil {
		t.Fatalf("付けたあとのパスキーのログイン: %v", err)
	}
	wantSession(t, s, tokens, target.id, []string{"USER", "ADMIN"}, 1)

	wantMailTo(t, mailer, 0, target.email, "管理者権限付与のお知らせ")
	if body := deref(mailer.got[0].Message.Body.Text.Data); !strings.HasPrefix(body, "対象 花子 様\n") {
		t.Errorf("本文 = %q, want 相手の名前で始まる", body)
	}
	changes := adminChanges(t, s)
	if len(changes) != 1 || changes[0].Type != AdminChangeGrant ||
		changes[0].Actor != actor.person("操作 太郎") || changes[0].Target != target.person("対象 花子") {
		t.Fatalf("変更履歴 = %+v, want 付与の1行", changes)
	}
	recentJapanTime(t, changes[0].ChangedAt)

	_, err = s.CompleteAdminGrant(t.Context(), actor.id, target.id, o.Ceremony, credential)
	wantBusinessError(t, err, MessageReauthenticationFailed)
	if n := len(adminChanges(t, s)); n != 1 || len(mailer.got) != 1 {
		t.Errorf("同じ本人確認の2回目のあと = 変更 %d 行とメール %d 通, want 増えない", n, len(mailer.got))
	}
}

// 解除すると、相手のログインとパスキーを残したまま管理者でなくなり、相手にメールが届き、変更履歴に残ることを確かめる。
func TestCompleteAdminRevoke_KeepsLoginAndPasskeys(t *testing.T) {
	s, mailer := newAdminService(t)
	actor := insertNamedUser(t, s, "操作 太郎", "ADMIN")
	target := insertNamedUser(t, s, "対象 花子", "USER", "ADMIN")
	session, err := s.issueSession(t.Context(), target.id, []string{"USER", "ADMIN"}, 0)
	if err != nil {
		t.Fatal(err)
	}

	sent, err := revokeBy(t, s, actor, target)
	if err != nil || !sent {
		t.Fatalf("解除 = %v, %v, want メールを送れた", sent, err)
	}
	wantRoles(t, target.id, "USER")
	p, err := s.VerifyAccessToken(t.Context(), session.AccessToken)
	if err != nil || !slices.Equal(p.Roles, []string{"USER"}) {
		t.Errorf("前のログインの値 = %+v, %v, want USER だけで続く", p, err)
	}
	if _, err := passkeyLogin(t, s, target.key); err != nil {
		t.Errorf("解除のあとのパスキーのログイン: %v", err)
	}
	wantMailTo(t, mailer, 0, target.email, "管理者権限解除のお知らせ")
	changes := adminChanges(t, s)
	if len(changes) != 1 || changes[0].Type != AdminChangeRevoke ||
		changes[0].Actor != actor.person("操作 太郎") || changes[0].Target != target.person("対象 花子") {
		t.Errorf("変更履歴 = %+v, want 解除の1行", changes)
	}
}

// 断る条件のどれでも、本人確認を始めず、権限も変更履歴も変えないことを確かめる。
func TestStartAdminGrant_Refuses(t *testing.T) {
	s, _ := newAdminService(t)
	actor := insertNamedUser(t, s, "操作 太郎", "ADMIN")
	target := insertNamedUser(t, s, "対象 花子", "USER")
	admin := insertNamedUser(t, s, "既に 管理者", "ADMIN")
	unverified := insertNamedUser(t, s, "未確認", "USER")
	execSQL(t, `UPDATE users SET email_verified_at = NULL WHERE id = $1::uuid`, unverified.id.String())
	noKeyEmail := uniqueEmail()
	noKey := insertAccount(t, testAccount{email: noKeyEmail, verified: true, roles: []string{"USER"}, version: 0})
	noMail := insertNamedUser(t, s, "メール無し", "USER")
	execSQL(t, `UPDATE users SET email = NULL, email_verified_at = NULL WHERE id = $1::uuid`, noMail.id.String())

	for _, tt := range []struct {
		name    string
		target  uuid.UUID
		email   string
		status  int
		message string
	}{
		{"居ない利用者", uuid.New(), target.email, 404, MessageAdminTargetNotFound},
		{"既に管理者", admin.id, admin.email, 400, MessageAdminAlready},
		{"パスキーが無い", noKey, noKeyEmail, 400, MessageAdminNeedsWebAuthn},
		{"メールアドレスが未確認", unverified.id, unverified.email, 400, MessageAdminNeedsVerifiedEmail},
		{"メールアドレスが無い", noMail.id, "", 400, MessageAdminNeedsVerifiedEmail},
	} {
		t.Run(tt.name, func(t *testing.T) {
			o, err := s.StartAdminGrant(t.Context(), actor.id, tt.target, tt.email)
			wantAdminError(t, err, tt.status, tt.message)
			if o.Ceremony != "" {
				t.Error("断ったのに、本人確認を始めた")
			}
		})
	}
	for _, email := range []string{"", actor.email, strings.ToUpper(target.email), target.email[1:]} {
		o, err := s.StartAdminGrant(t.Context(), actor.id, target.id, email)
		var e *Error
		if !errors.As(err, &e) || e.Status != 400 || !reflect.DeepEqual(e.Errors, map[string][]string{"email": {MessageAdminEmailMismatch}}) || o.Ceremony != "" {
			t.Errorf("違うメールアドレス %q の誤り = %+v, want 項目 email の文言", email, err)
		}
	}
	wantRoles(t, target.id, "USER")
	if changes := adminChanges(t, s); len(changes) != 0 {
		t.Errorf("断ったあとの変更履歴 = %+v, want 無し", changes)
	}
}

func TestStartAdminRevoke_Refuses(t *testing.T) {
	s, _ := newAdminService(t)
	actor := insertNamedUser(t, s, "操作 太郎", "ADMIN")
	user := insertNamedUser(t, s, "一般", "USER")
	for _, tt := range []struct {
		name          string
		actor, target uuid.UUID
		status        int
		message       string
	}{
		{"自分", actor.id, actor.id, 400, MessageAdminSelfRevoke},
		{"管理者でない", actor.id, user.id, 400, MessageAdminNotAdmin},
		{"居ない利用者", actor.id, uuid.New(), 404, MessageAdminTargetNotFound},
		{"最後の1人", user.id, actor.id, 400, MessageAdminLastRevoke},
	} {
		t.Run(tt.name, func(t *testing.T) {
			o, err := s.StartAdminRevoke(t.Context(), tt.actor, tt.target)
			wantAdminError(t, err, tt.status, tt.message)
			if o.Ceremony != "" {
				t.Error("断ったのに、本人確認を始めた")
			}
		})
	}
	wantRoles(t, actor.id, "ADMIN")
}

// 本人確認が、始めた管理者と相手と操作の組だけに使えることを確かめる。
func TestAdminPasskeyCheck_BoundToOperation(t *testing.T) {
	s, mailer := newAdminService(t)
	actor := insertNamedUser(t, s, "操作 太郎", "ADMIN")
	otherAdmin := insertNamedUser(t, s, "別の 管理者", "ADMIN")
	target := insertNamedUser(t, s, "対象 花子", "USER")
	other := insertNamedUser(t, s, "別の 相手", "USER")
	start := func(t *testing.T) PasskeyOptions {
		t.Helper()
		o, err := s.StartAdminGrant(t.Context(), actor.id, target.id, target.email)
		if err != nil {
			t.Fatalf("StartAdminGrant: %v", err)
		}
		return o
	}
	ctx := t.Context()
	for _, tt := range []struct {
		name string
		do   func(t *testing.T) error
	}{
		{"別の相手への付与", func(t *testing.T) error {
			o := start(t)
			_, err := s.CompleteAdminGrant(ctx, actor.id, other.id, o.Ceremony, actor.key.sign(t, o.PublicKey))
			return err
		}},
		{"付与の本人確認での解除", func(t *testing.T) error {
			o := start(t)
			_, err := s.CompleteAdminRevoke(ctx, actor.id, target.id, o.Ceremony, actor.key.sign(t, o.PublicKey))
			return err
		}},
		{"解除の本人確認での付与", func(t *testing.T) error {
			o, err := s.StartAdminRevoke(ctx, actor.id, otherAdmin.id)
			if err != nil {
				t.Fatal(err)
			}
			_, err = s.CompleteAdminGrant(ctx, actor.id, otherAdmin.id, o.Ceremony, actor.key.sign(t, o.PublicKey))
			return err
		}},
		{"別の管理者の操作", func(t *testing.T) error {
			o := start(t)
			_, err := s.CompleteAdminGrant(ctx, otherAdmin.id, target.id, o.Ceremony, otherAdmin.key.sign(t, o.PublicKey))
			return err
		}},
		{"別の管理者のパスキー", func(t *testing.T) error {
			o := start(t)
			_, err := s.CompleteAdminGrant(ctx, actor.id, target.id, o.Ceremony, otherAdmin.key.sign(t, o.PublicKey))
			return err
		}},
		{"ユーザー設定の本人確認", func(t *testing.T) error {
			o, err := s.StartPasskeyReauthentication(ctx, actor.id)
			if err != nil {
				t.Fatal(err)
			}
			_, err = s.CompleteAdminGrant(ctx, actor.id, target.id, o.Ceremony, actor.key.sign(t, o.PublicKey))
			return err
		}},
		{"付与の本人確認でのユーザー設定の本人確認", func(t *testing.T) error {
			o := start(t)
			_, err := s.ReauthenticateWithPasskey(ctx, actor.id, o.Ceremony, actor.key.sign(t, o.PublicKey))
			return err
		}},
		{"本人確認無し", func(*testing.T) error {
			_, err := s.CompleteAdminGrant(ctx, actor.id, target.id, "", []byte(`{}`))
			return err
		}},
	} {
		t.Run(tt.name, func(t *testing.T) { wantBusinessError(t, tt.do(t), MessageReauthenticationFailed) })
	}
	wantRoles(t, target.id, "USER")
	wantRoles(t, other.id, "USER")
	wantRoles(t, otherAdmin.id, "ADMIN")
	if changes := adminChanges(t, s); len(changes) != 0 || len(mailer.got) != 0 {
		t.Errorf("断ったあと = 変更履歴 %+v とメール %d 通, want 無し", changes, len(mailer.got))
	}
}

// 本人確認を始めてから終えるまでに状態が変わったとき、終わりの時点の状態で断ることを確かめる。
func TestCompleteAdminOperation_ChecksAgain(t *testing.T) {
	const dropAdmin = `DELETE FROM user_roles WHERE user_id = $1::uuid AND role_id = (SELECT id FROM roles WHERE name = 'ADMIN')`
	for _, tt := range []struct {
		name    string
		revoke  bool
		change  func(t *testing.T, actor, target adminTestUser)
		status  int
		message string
	}{
		{"付与の前に操作者が管理者でなくなる", false, func(t *testing.T, actor, _ adminTestUser) { execSQL(t, dropAdmin, actor.id.String()) }, 403, MessageForbidden},
		{"付与の前に相手がパスキーを消す", false, func(t *testing.T, _, target adminTestUser) {
			execSQL(t, `DELETE FROM user_passkeys WHERE user_id = $1::uuid`, target.id.String())
		}, 400, MessageAdminNeedsWebAuthn},
		{"付与の前に相手が退会する", false, func(t *testing.T, _, target adminTestUser) { removeUser(t, target.id) }, 404, MessageAdminTargetNotFound},
		{"解除の前に相手が管理者でなくなる", true, func(t *testing.T, _, target adminTestUser) { execSQL(t, dropAdmin, target.id.String()) }, 400, MessageAdminNotAdmin},
		{"解除の前に操作者が管理者でなくなり、相手が最後の1人になる", true, func(t *testing.T, actor, _ adminTestUser) { execSQL(t, dropAdmin, actor.id.String()) }, 400, MessageAdminLastRevoke},
	} {
		t.Run(tt.name, func(t *testing.T) {
			s, mailer := newAdminService(t)
			actor := insertNamedUser(t, s, "操作 太郎", "ADMIN")
			var err error
			if tt.revoke {
				target := insertNamedUser(t, s, "対象 花子", "ADMIN")
				o, startErr := s.StartAdminRevoke(t.Context(), actor.id, target.id)
				if startErr != nil {
					t.Fatal(startErr)
				}
				tt.change(t, actor, target)
				_, err = s.CompleteAdminRevoke(t.Context(), actor.id, target.id, o.Ceremony, actor.key.sign(t, o.PublicKey))
			} else {
				target := insertNamedUser(t, s, "対象 花子", "USER")
				o, startErr := s.StartAdminGrant(t.Context(), actor.id, target.id, target.email)
				if startErr != nil {
					t.Fatal(startErr)
				}
				tt.change(t, actor, target)
				_, err = s.CompleteAdminGrant(t.Context(), actor.id, target.id, o.Ceremony, actor.key.sign(t, o.PublicKey))
			}
			wantAdminError(t, err, tt.status, tt.message)
			if changes := adminChanges(t, s); len(changes) != 0 || len(mailer.got) != 0 {
				t.Errorf("断ったあと = 変更履歴 %+v とメール %d 通, want 無し", changes, len(mailer.got))
			}
		})
	}

	t.Run("解除の前に操作者だけが管理者でなくなる", func(t *testing.T) {
		s, _ := newAdminService(t)
		actor := insertNamedUser(t, s, "操作 太郎", "ADMIN")
		target := insertNamedUser(t, s, "対象 花子", "ADMIN")
		insertNamedUser(t, s, "残る 管理者", "ADMIN")
		o, err := s.StartAdminRevoke(t.Context(), actor.id, target.id)
		if err != nil {
			t.Fatal(err)
		}
		execSQL(t, dropAdmin, actor.id.String())
		_, err = s.CompleteAdminRevoke(t.Context(), actor.id, target.id, o.Ceremony, actor.key.sign(t, o.PublicKey))
		wantAdminError(t, err, 403, MessageForbidden)
		wantRoles(t, target.id, "ADMIN")
	})
}

// 2人の管理者が互いの権限を同時に解除しても、1人は管理者のまま残ることを確かめる。
func TestCompleteAdminRevoke_ConcurrentKeepsOneAdmin(t *testing.T) {
	s, _ := newAdminService(t)
	for range 5 {
		execSQL(t, `DELETE FROM user_roles WHERE role_id = (SELECT id FROM roles WHERE name = 'ADMIN')`)
		pair := [2]adminTestUser{insertNamedUser(t, s, "甲", "ADMIN"), insertNamedUser(t, s, "乙", "ADMIN")}
		var operations [2]func() error
		for i, actor := range pair {
			target := pair[1-i]
			o, err := s.StartAdminRevoke(t.Context(), actor.id, target.id)
			if err != nil {
				t.Fatal(err)
			}
			credential := actor.key.sign(t, o.PublicKey)
			operations[i] = func() error {
				_, err := s.CompleteAdminRevoke(t.Context(), actor.id, target.id, o.Ceremony, credential)
				return err
			}
		}
		results := make(chan error, len(operations))
		for _, operation := range operations {
			go func() { results <- operation() }()
		}
		var refused []error
		for range operations {
			if err := <-results; err != nil {
				refused = append(refused, err)
			}
		}
		if len(refused) != 1 {
			t.Fatalf("断られた操作 = %v, want 1つ", refused)
		}
		wantAdminError(t, refused[0], 400, MessageAdminLastRevoke)
		if page, err := s.ListAdmins(t.Context(), 0, 20); err != nil || page.Total != 1 {
			t.Fatalf("残った管理者 = %+v, %v, want 1人", page, err)
		}
	}
}

// メールを送れなくても、付与と解除が成立し、送れなかったことを返し、メールアドレスを書かずにログに残すことを確かめる。
func TestAdminOperation_MailFailure(t *testing.T) {
	s, mailer := newAdminService(t)
	log := captureLog(s)
	actor := insertNamedUser(t, s, "操作 太郎", "ADMIN")
	target := insertNamedUser(t, s, "対象 花子", "USER")
	mailer.err = errors.New("SES が断った")
	wantLogged := func(t *testing.T, reason string) {
		t.Helper()
		text := log.String()
		if !strings.Contains(text, `"admin_mail_failed"`) || !strings.Contains(text, target.id.String()) ||
			!strings.Contains(text, reason) || strings.Contains(text, target.email) {
			t.Errorf("ログ = %s, want %s を含み、メールアドレスを含まない", text, reason)
		}
		log.Reset()
	}

	if sent, err := grantBy(t, s, actor, target); err != nil || sent {
		t.Fatalf("付与 = %v, %v, want 送れなかったが成立", sent, err)
	}
	wantRoles(t, target.id, "ADMIN", "USER")
	wantLogged(t, "SES が断った")
	if sent, err := revokeBy(t, s, actor, target); err != nil || sent {
		t.Fatalf("解除 = %v, %v, want 送れなかったが成立", sent, err)
	}
	wantRoles(t, target.id, "USER")
	wantLogged(t, "SES が断った")
	if n := len(adminChanges(t, s)); n != 2 {
		t.Errorf("変更履歴 = %d 行, want 2行", n)
	}

	mailer.err, mailer.got = nil, nil
	unverified := insertNamedUser(t, s, "未確認の 管理者", "ADMIN")
	execSQL(t, `UPDATE users SET email_verified_at = NULL WHERE id = $1::uuid`, unverified.id.String())
	if sent, err := revokeBy(t, s, actor, unverified); err != nil || sent || len(mailer.got) != 0 {
		t.Errorf("確認済みのメールアドレスが無い人の解除 = %v, %v, メール %d 通, want 送らずに成立", sent, err, len(mailer.got))
	}
}

// 操作の途中でブラウザが閉じられても、本人へのメールを送り終えることを確かめる。
func TestSendAdminMail_SurvivesCanceledRequest(t *testing.T) {
	s, mailer := newAdminService(t)
	target := insertNamedUser(t, s, "対象 花子", "USER")
	u, err := loadStoredUser(t.Context(), sqlcgen.New(testPool), target.id)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	var got error
	s.deps.SES = contextSES{fakeSES: mailer, err: &got}
	if !s.sendAdminMail(ctx, u.Row, adminGrantedMail(s.deps.App, "対象 花子", time.Now())) || got != nil {
		t.Errorf("送るときの context の誤り = %v, want 無し", got)
	}
}

// 本番に出す前からの管理者も含めて、付与の古い順に、パスキーの有無と日本時間の付与日時を返し、ページで分けることを確かめる。
func TestListAdmins(t *testing.T) {
	s, _ := newAdminService(t)
	later := insertNamedUser(t, s, "後の 管理者", "USER", "ADMIN")
	first := insertNamedUser(t, s, "先の 管理者", "ADMIN")
	insertNamedUser(t, s, "一般", "USER")
	noName := uniqueEmail()
	noNameID := insertAccount(t, testAccount{email: noName, roles: []string{"ADMIN"}, version: -1})
	for id, at := range map[uuid.UUID]string{first.id: "2026-10-01 09:30:00", later.id: "2026-11-02 10:00:00", noNameID: "2026-12-03 11:00:00"} {
		execSQL(t, `UPDATE user_roles SET created_at = $2::text::timestamp WHERE user_id = $1::uuid`, id.String(), at)
	}
	jst := func(month time.Month, day, hour, minute int) time.Time {
		return time.Date(2026, month, day, hour, minute, 0, 0, japanZone)
	}
	want := []Admin{
		{ID: first.id, Username: "先の 管理者", Email: first.email, GrantedAt: jst(10, 1, 9, 30), HasPasskey: true},
		{ID: later.id, Username: "後の 管理者", Email: later.email, GrantedAt: jst(11, 2, 10, 0), HasPasskey: true},
		{ID: noNameID, Email: noName, GrantedAt: jst(12, 3, 11, 0)},
	}
	for _, tt := range []struct {
		page, size int
		want       []Admin
	}{{0, 20, want}, {0, 2, want[:2]}, {1, 2, want[2:]}, {2, 2, []Admin{}}} {
		got, err := s.ListAdmins(t.Context(), tt.page, tt.size)
		if err != nil || got.Total != 3 || !reflect.DeepEqual(got.Items, tt.want) {
			t.Errorf("ListAdmins(%d,%d) = %+v, %v, want %+v と3人", tt.page, tt.size, got, err, tt.want)
		}
	}
}

// 利用者の行を保存し直しても、管理者になった日時が変わらず、外した役割の行だけが消えることを確かめる。
func TestSaveUser_KeepsGrantedAt(t *testing.T) {
	s, _ := newAdminService(t)
	admin := insertNamedUser(t, s, "管理者", "USER", "ADMIN")
	execSQL(t, `UPDATE user_roles SET created_at = '2026-10-01 09:30:00' WHERE user_id = $1::uuid`, admin.id.String())
	q := sqlcgen.New(testPool)
	u, err := loadStoredUser(t.Context(), q, admin.id)
	if err != nil {
		t.Fatal(err)
	}
	u.Row.Username = someText("新しい名前")
	if err := saveUser(t.Context(), q, u); err != nil {
		t.Fatal(err)
	}
	got, err := s.ListAdmins(t.Context(), 0, 20)
	if want := time.Date(2026, 10, 1, 9, 30, 0, 0, japanZone); err != nil || len(got.Items) != 1 ||
		got.Items[0].Username != "新しい名前" || !got.Items[0].GrantedAt.Equal(want) {
		t.Errorf("保存のあとの一覧 = %+v, %v, want 名前だけが変わり、日時は %s", got, err, want)
	}
	u.Roles = []string{"ADMIN"}
	if err := saveUser(t.Context(), q, u); err != nil {
		t.Fatal(err)
	}
	wantRoles(t, admin.id, "ADMIN")
	u.Roles = nil
	if err := saveUser(t.Context(), q, u); err != nil {
		t.Fatal(err)
	}
	wantRoles(t, admin.id)
}

func TestSearchAdminCandidates(t *testing.T) {
	s, _ := newAdminService(t)
	mark := strings.ReplaceAll(uuid.NewString(), "-", "")
	target := insertNamedUser(t, s, "Yamada_"+mark, "USER")
	admin := insertNamedUser(t, s, "yamadaX"+mark, "ADMIN")
	bareEmail := "bare-" + mark + "@example.com"
	bare := insertAccount(t, testAccount{email: bareEmail, version: -1})
	execSQL(t, `UPDATE users SET created_at = '2026-10-01 09:30:00' WHERE id = ANY($1::text[]::uuid[])`, []string{target.id.String(), admin.id.String(), bare.String()})
	at := time.Date(2026, 10, 1, 9, 30, 0, 0, japanZone)
	targetRow := AdminCandidate{ID: target.id, Username: "Yamada_" + mark, Email: target.email, CreatedAt: at, HasPasskey: true, HasVerifiedEmail: true}
	adminRow := AdminCandidate{ID: admin.id, Username: "yamadaX" + mark, Email: admin.email, CreatedAt: at, HasPasskey: true, HasVerifiedEmail: true, IsAdmin: true}
	bareRow := AdminCandidate{ID: bare, Email: bareEmail, CreatedAt: at}

	for _, tt := range []struct {
		name, query string
		want        []AdminCandidate
	}{
		{"名前の一部を大文字と小文字を区別せずに", "  YAMADA_" + mark + " ", []AdminCandidate{targetRow}},
		{"メールアドレスの一部", target.email[:len(target.email)-4], []AdminCandidate{targetRow}},
		{"管理者も返す", "yamadax" + mark, []AdminCandidate{adminRow}},
		{"名前の無い利用者", bareEmail, []AdminCandidate{bareRow}},
		{"% を文字として探す", "%" + mark, []AdminCandidate{}},
		{`\ を文字として探す`, `\` + mark, []AdminCandidate{}},
	} {
		t.Run(tt.name, func(t *testing.T) {
			got, err := s.SearchAdminCandidates(t.Context(), tt.query)
			if err != nil || !reflect.DeepEqual(got, tt.want) {
				t.Errorf("SearchAdminCandidates(%q) = %+v, %v, want %+v", tt.query, got, err, tt.want)
			}
		})
	}
	_, err := s.SearchAdminCandidates(t.Context(), " \n")
	var e *Error
	if !errors.As(err, &e) || e.Status != 400 || !reflect.DeepEqual(e.Errors, map[string][]string{"query": {MessageAdminQueryRequired}}) {
		t.Errorf("空の検索の誤り = %v, want 項目 query の文言", err)
	}
}

func TestSearchAdminCandidates_Limit(t *testing.T) {
	s, _ := newAdminService(t)
	mark := uuid.NewString()
	execSQL(t, `INSERT INTO users (id, email, username, two_factor_auth_enabled, created_at, updated_at)
		SELECT gen_random_uuid(), $1::text || n || '@example.com', $1::text || lpad(n::text, 2, '0'), false, now(), now() FROM generate_series(1, 51) n`, mark)
	got, err := s.SearchAdminCandidates(t.Context(), mark)
	if err != nil || len(got) != 50 || got[0].Username != mark+"01" || got[49].Username != mark+"50" {
		t.Errorf("SearchAdminCandidates = %d 件, %v, want 名前の順の先頭50件", len(got), err)
	}
}

// 退会した人とコマンドを見分け、新しい順にページで分けて返すことを確かめる。
func TestListAdminRoleChanges(t *testing.T) {
	s, _ := newAdminService(t)
	actor := insertNamedUser(t, s, "操作 太郎", "ADMIN")
	target := insertNamedUser(t, s, "対象 花子", "USER")
	if _, err := s.GrantAdmin(t.Context(), target.email); err != nil {
		t.Fatal(err)
	}
	if _, err := revokeBy(t, s, actor, target); err != nil {
		t.Fatal(err)
	}
	if _, err := grantBy(t, s, actor, target); err != nil {
		t.Fatal(err)
	}
	if _, err := s.RevokeAdmin(t.Context(), actor.email); err != nil {
		t.Fatal(err)
	}
	removeUser(t, actor.id)

	hanako, gone, command := target.person("対象 花子"), AdminChangePerson{Kind: AdminChangeWithdrawn}, AdminChangePerson{Kind: AdminChangeCommand}
	type row struct {
		Type          AdminChangeType
		Actor, Target AdminChangePerson
	}
	want := []row{
		{AdminChangeRevokeCommand, command, gone},
		{AdminChangeGrant, gone, hanako},
		{AdminChangeRevoke, gone, hanako},
		{AdminChangeGrantCommand, command, hanako},
	}
	var got []row
	for page := range 3 {
		p, err := s.ListAdminRoleChanges(t.Context(), page, 3)
		if err != nil || p.Total != 4 {
			t.Fatalf("ListAdminRoleChanges(%d) = %+v, %v, want 全部で4件", page, p, err)
		}
		for _, c := range p.Items {
			got = append(got, row{c.Type, c.Actor, c.Target})
		}
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("変更履歴 = %+v\nwant %+v", got, want)
	}
}

// データベースを使えないときは、どの操作も、画面に見せる断りの文言でない誤りを返すことを確かめる。
func TestAdminManagement_DatabaseError(t *testing.T) {
	s, _ := newAdminService(t)
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	q := sqlcgen.New(testPool)
	id := uuid.New()
	for name, operation := range map[string]func() error{
		"一覧":     func() error { _, err := s.ListAdmins(ctx, 0, 20); return err },
		"検索":     func() error { _, err := s.SearchAdminCandidates(ctx, "a"); return err },
		"変更履歴":   func() error { _, err := s.ListAdminRoleChanges(ctx, 0, 20); return err },
		"付与の始まり": func() error { _, err := s.StartAdminGrant(ctx, id, id, "a"); return err },
		"解除の始まり": func() error { _, err := s.StartAdminRevoke(ctx, id, uuid.New()); return err },
		"退会の確かめ": func() error { return CheckAdminWithdrawal(ctx, q, StoredUser{Roles: []string{"ADMIN"}}) },
		"操作者":    func() error { return checkActorIsAdmin(ctx, q, id) },
		"ほかの管理者": func() error { return checkOtherAdmin(ctx, q, StoredUser{}.Row.ID, "") },
	} {
		err := operation()
		var e *Error
		if err == nil || errors.As(err, &e) {
			t.Errorf("%s の誤り = %v, want *Error でない誤り", name, err)
		}
	}
}
