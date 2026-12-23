package auth

import (
	"context"
	"errors"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/aws/aws-sdk-go-v2/service/ses"
	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

func startRegistration(t *testing.T, s *Service, id uuid.UUID, reauth string) (string, []byte) {
	t.Helper()
	options, err := s.StartPasskeyRegistration(t.Context(), id, reauth)
	if err != nil {
		t.Fatalf("StartPasskeyRegistration: %v", err)
	}
	return options.Ceremony, newSoftKey(t).create(t, options.PublicKey)
}

func mustSession(t *testing.T, s *Service, id uuid.UUID, version int64) SessionTokens {
	t.Helper()
	tokens, err := s.issueSession(t.Context(), id, []string{"USER"}, version)
	if err != nil {
		t.Fatalf("issueSession: %v", err)
	}
	return tokens
}

func wantLoggedOut(t *testing.T, s *Service, tokens SessionTokens) {
	t.Helper()
	if _, err := s.VerifyAccessToken(t.Context(), tokens.AccessToken); !errors.Is(err, ErrInvalidToken) {
		t.Errorf("前のログインの状態の値の確かめ = %v, want %v", err, ErrInvalidToken)
	}
	if _, err := s.Refresh(t.Context(), tokens.RefreshToken); err == nil {
		t.Error("前のログインを続けるための値が使えた")
	}
}

func wantMailTo(t *testing.T, mailer *fakeSES, i int, email, subject string) {
	t.Helper()
	if len(mailer.got) != i+1 {
		t.Fatalf("メールの送り出し = %d 回, want %d 回", len(mailer.got), i+1)
	}
	in := mailer.got[i]
	if to := strings.Join(in.Destination.ToAddresses, ","); to != email || !strings.Contains(deref(in.Message.Subject.Data), subject) {
		t.Errorf("メール = 宛先 %q 件名 %q, want 宛先 %q と %q を含む件名", to, deref(in.Message.Subject.Data), email, subject)
	}
}

func passkeyIDs(t *testing.T, id uuid.UUID) []uuid.UUID {
	t.Helper()
	ids := []uuid.UUID{}
	for _, r := range passkeysOf(t, id) {
		ids = append(ids, r.ID.Bytes)
	}
	return ids
}

// TestRegisterPasskey_ReplacesPassword は、パスワードでログインした直後の利用者がパスキーを登録すると、パスワードと2段階認証が
// 消え、ほかの端末がログアウトし、このブラウザだけがログインを続け、登録したことがメールで届くことを確かめる。
func TestRegisterPasskey_ReplacesPassword(t *testing.T) {
	ctx := t.Context()
	s, _, mailer := newLoginService(t)
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, hash: hashOf(t, javaSamplePhrase), verified: true, roles: []string{"USER"}, version: 3})
	login, err := s.Login(ctx, email, javaSamplePhrase)
	if err != nil {
		t.Fatal(err)
	}
	execSQL(t, `UPDATE users SET two_factor_auth_enabled = true WHERE id = $1::uuid`, id.String())
	other := mustSession(t, s, id, 3)

	options, err := s.StartPasskeyRegistration(ctx, id, login.Reauthentication)
	if err != nil {
		t.Fatalf("StartPasskeyRegistration: %v", err)
	}
	k := newSoftKey(t)
	tokens, err := s.RegisterPasskey(ctx, id, login.Reauthentication, options.Ceremony, k.create(t, options.PublicKey), chromeOnWindows)
	if err != nil {
		t.Fatalf("RegisterPasskey: %v", err)
	}
	wantSession(t, s, tokens, id, []string{"USER"}, 4)
	wantLoggedOut(t, s, other)
	wantLoggedOut(t, s, login.Session)
	if u := readStoredRows(t, id).User; u.Password.Valid || u.TwoFactor {
		t.Errorf("パスワード = %v, 2段階認証 = %v, want どちらも無い", u.Password.Valid, u.TwoFactor)
	}
	_, err = s.Login(ctx, email, javaSamplePhrase)
	wantStatusError(t, err, 400, MessageLoginFailed, "")
	wantMailTo(t, mailer, 0, email, "パスキー")
	if body := mailedBody(t, mailer, 0); !strings.Contains(body, "Windows の Chrome") {
		t.Errorf("本文 = %q, want パスキーの名前を含む", body)
	}
	if got, err := passkeyLogin(t, s, k); err != nil || got == (SessionTokens{}) {
		t.Errorf("登録したパスキーのログイン = %v, want 成功", err)
	}
	_, err = s.StartPasskeyRegistration(ctx, id, login.Reauthentication)
	wantReauthenticationRequired(t, err)
}

// TestRegisterPasskey_WithoutPassword は、消すパスワードが無い利用者の登録が、ほかの端末をログアウトさせず、
// ログインの状態の値を作り直さず、確かめ直した記録を使い切ることを確かめる。
func TestRegisterPasskey_WithoutPassword(t *testing.T) {
	for name, insert := range map[string]func(t *testing.T, s *Service) (uuid.UUID, int){
		"2つ目のパスキー": func(t *testing.T, s *Service) (uuid.UUID, int) {
			id, _ := insertPasskeyAccount(t, s, "USER")
			return id, 2
		},
		"Google だけの利用者": func(t *testing.T, _ *Service) (uuid.UUID, int) {
			return insertGoogleUser(t, uuid.NewString(), "USER"), 1
		},
	} {
		t.Run(name, func(t *testing.T) {
			s, _, mailer := newLoginService(t)
			id, want := insert(t, s)
			other := mustSession(t, s, id, 3)
			reauth := mustReauthenticate(t, s, id, 3, scopeFull)
			ceremony, credential := startRegistration(t, s, id, reauth)
			tokens, err := s.RegisterPasskey(t.Context(), id, reauth, ceremony, credential, "")
			if err != nil || tokens != (SessionTokens{}) {
				t.Fatalf("RegisterPasskey = %+v, %v, want 空と nil", tokens, err)
			}
			rows := passkeysOf(t, id)
			if len(rows) != want || rows[len(rows)-1].Name != defaultDeviceName {
				t.Errorf("パスキーの行 = %+v, want %d 行で最後の名前が %q", rows, want, defaultDeviceName)
			}
			wantSession(t, s, other, id, []string{"USER"}, 3)
			wantMailTo(t, mailer, 0, readStoredRows(t, id).User.Email.String, "パスキー")
			wantReauthenticationRequired(t, s.CheckReauthentication(t.Context(), sqlcgen.New(testPool), reauth, id))
		})
	}
}

// TestRegisterPasskey_NamedAfterProvider は、パソコンの画面から iPhone に保存したパスキーの名前が、一覧でもメールでも保存先の名前になることを確かめる。
func TestRegisterPasskey_NamedAfterProvider(t *testing.T) {
	s, _, mailer := newLoginService(t)
	id := insertGoogleUser(t, uuid.NewString(), "USER")
	reauth := mustReauthenticate(t, s, id, 3, scopeFull)
	options, err := s.StartPasskeyRegistration(t.Context(), id, reauth)
	if err != nil {
		t.Fatalf("StartPasskeyRegistration: %v", err)
	}
	k := newSoftKey(t)
	k.aaguid = uuid.MustParse("fbfc3007-154e-4ecc-8c0b-6e020557d7bd")
	if _, err := s.RegisterPasskey(t.Context(), id, reauth, options.Ceremony, k.create(t, options.PublicKey), chromeOnWindows); err != nil {
		t.Fatalf("RegisterPasskey: %v", err)
	}
	if rows := passkeysOf(t, id); len(rows) != 1 || rows[0].Name != "iCloud キーチェーン" {
		t.Errorf("パスキーの行 = %+v, want iCloud キーチェーンの1つ", rows)
	}
	if body := mailedBody(t, mailer, 0); !strings.Contains(body, "iCloud キーチェーン") || strings.Contains(body, "Windows の Chrome") {
		t.Errorf("本文 = %q, want 保存先の名前だけを含む", body)
	}
}

// TestRegisterPasskey_NeedsReauthentication は、本人を確かめ直していない登録を、始まりと終わりのどちらでも断ることを確かめる。
// パスワードでログインした直後の記録は、パスワードを持つ利用者の最初のパスキーにだけ使える。
func TestRegisterPasskey_NeedsReauthentication(t *testing.T) {
	s, client, _ := newLoginService(t)
	withPassword := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, javaSamplePhrase), verified: true, roles: []string{"USER"}, version: 3})
	withPasskey, _ := insertPasskeyAccount(t, s, "USER")
	google := insertGoogleUser(t, uuid.NewString(), "USER")
	for _, tc := range []struct {
		name   string
		id     uuid.UUID
		reauth string
	}{
		{"記録が無い", withPassword, ""},
		{"別の利用者の記録", withPassword, mustReauthenticate(t, s, google, 3, scopeFull)},
		{"前のログインの状態の記録", withPassword, mustReauthenticate(t, s, withPassword, 2, scopeLogin)},
		{"パスキーを持つ利用者の、ログインした直後の記録", withPasskey, mustReauthenticate(t, s, withPasskey, 3, scopeLogin)},
		{"パスワードの無い利用者の、ログインした直後の記録", google, mustReauthenticate(t, s, google, 3, scopeLogin)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			before := len(passkeysOf(t, tc.id))
			_, err := s.StartPasskeyRegistration(t.Context(), tc.id, tc.reauth)
			wantReauthenticationRequired(t, err)

			ceremony, credential := startRegistration(t, s, tc.id, mustReauthenticate(t, s, tc.id, 3, scopeFull))
			_, err = s.RegisterPasskey(t.Context(), tc.id, tc.reauth, ceremony, credential, "")
			wantReauthenticationRequired(t, err)
			if !keyExists(t, client, "passkey-ceremony:"+ceremony) {
				t.Error("断ったのに、始まりの記録を使い切った")
			}
			if after := len(passkeysOf(t, tc.id)); after != before {
				t.Errorf("パスキー = %d 個, want %d 個のまま", after, before)
			}
		})
	}
	t.Run("退会した利用者", func(t *testing.T) {
		_, err := s.StartPasskeyRegistration(t.Context(), uuid.New(), "x")
		wantClearSessionError(t, err, MessageInvalidAccess)
	})
}

// TestRegisterPasskey_Refuses は、確かめに通らない応答で、何も変えないことを確かめる。
func TestRegisterPasskey_Refuses(t *testing.T) {
	s, _, mailer := newLoginService(t)
	id := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, javaSamplePhrase), verified: true, roles: []string{"USER"}, version: 3})
	other, otherKey := insertPasskeyAccount(t, s, "USER")
	reauth := mustReauthenticate(t, s, id, 3, scopeFull)
	before := readStoredRows(t, id)
	for _, tc := range []struct {
		name   string
		answer func(t *testing.T) (string, []byte)
	}{
		{"始まりの記録が無い", func(t *testing.T) (string, []byte) {
			_, credential := startRegistration(t, s, id, reauth)
			return uuid.NewString(), credential
		}},
		{"別の利用者の始まりの記録", func(t *testing.T) (string, []byte) {
			return startRegistration(t, s, other, mustReauthenticate(t, s, other, 3, scopeFull))
		}},
		{"登録し直しのために始めた記録", func(t *testing.T) (string, []byte) {
			options, err := s.StartPasskeyEnrollment(t.Context(), mustEnroll(t, s, id, 3, enrollmentRecovery))
			if err != nil {
				t.Fatal(err)
			}
			return options.Ceremony, newSoftKey(t).create(t, options.PublicKey)
		}},
		{"端末が本人を確かめていない", func(t *testing.T) (string, []byte) {
			options, err := s.StartPasskeyRegistration(t.Context(), id, reauth)
			if err != nil {
				t.Fatal(err)
			}
			k := newSoftKey(t)
			k.unverified = true
			return options.Ceremony, k.create(t, options.PublicKey)
		}},
		{"別のサイトで作ったパスキー", func(t *testing.T) (string, []byte) {
			options, err := s.StartPasskeyRegistration(t.Context(), id, reauth)
			if err != nil {
				t.Fatal(err)
			}
			k := newSoftKey(t)
			k.origin = "https://keirekipro.example"
			return options.Ceremony, k.create(t, options.PublicKey)
		}},
		{"ほかの利用者が登録したパスキー", func(t *testing.T) (string, []byte) {
			options, err := s.StartPasskeyRegistration(t.Context(), id, reauth)
			if err != nil {
				t.Fatal(err)
			}
			k := newSoftKey(t)
			k.id = otherKey.id
			return options.Ceremony, k.create(t, options.PublicKey)
		}},
		{"応答が JSON でない", func(t *testing.T) (string, []byte) {
			ceremony, _ := startRegistration(t, s, id, reauth)
			return ceremony, []byte("{")
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ceremony, credential := tc.answer(t)
			_, err := s.RegisterPasskey(t.Context(), id, reauth, ceremony, credential, "")
			wantBusinessError(t, err, MessageWebAuthnRegistrationFailed)
			wantRows(t, id, before)
			if n := len(passkeysOf(t, id)); n != 0 {
				t.Errorf("パスキー = %d 個, want 0 個", n)
			}
		})
	}
	if len(mailer.got) != 0 {
		t.Errorf("メールの送り出し = %d 回, want 0 回", len(mailer.got))
	}
	wantReauthenticated(t, s, reauth, id)
}

// TestRegisterPasskey_MailFailure は、登録したことを知らせるメールを送れないときに、パスワードを残し、パスキーを足さないことを確かめる。
func TestRegisterPasskey_MailFailure(t *testing.T) {
	s, _, mailer := newLoginService(t)
	id := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, javaSamplePhrase), verified: true, roles: []string{"USER"}, version: 3})
	reauth := mustReauthenticate(t, s, id, 3, scopeFull)
	before := readStoredRows(t, id)
	ceremony, credential := startRegistration(t, s, id, reauth)
	mailer.err = errors.New("SES が断った")
	if _, err := s.RegisterPasskey(t.Context(), id, reauth, ceremony, credential, ""); !errors.Is(err, mailer.err) {
		t.Errorf("RegisterPasskey = %v, want %v", err, mailer.err)
	}
	wantRows(t, id, before)
	if n := len(passkeysOf(t, id)); n != 0 {
		t.Errorf("パスキー = %d 個, want 0 個", n)
	}
	wantReauthenticated(t, s, reauth, id)
}

// TestPasskeyMail_OnlyToVerifiedAddress は、確認の済んでいないメールアドレスに、登録と削除の知らせを送らないことを確かめる。
func TestPasskeyMail_OnlyToVerifiedAddress(t *testing.T) {
	s, _, mailer := newLoginService(t)
	id := insertGoogleUser(t, uuid.NewString(), "USER")
	execSQL(t, `UPDATE users SET email_verified_at = NULL WHERE id = $1::uuid`, id.String())
	reauth := mustReauthenticate(t, s, id, 3, scopeFull)
	ceremony, credential := startRegistration(t, s, id, reauth)
	if _, err := s.RegisterPasskey(t.Context(), id, reauth, ceremony, credential, ""); err != nil {
		t.Fatalf("RegisterPasskey: %v", err)
	}
	if _, err := s.DeletePasskey(t.Context(), id, mustReauthenticate(t, s, id, 3, scopeFull), passkeyIDs(t, id)[0]); err != nil {
		t.Fatalf("DeletePasskey: %v", err)
	}
	if len(mailer.got) != 0 {
		t.Errorf("メールの送り出し = %d 回, want 0 回", len(mailer.got))
	}
}

// TestRegisterPasskey_Limit は、10個ある利用者の登録を始まりで断り、9個のときに同時に届いた2つの登録を1つだけ通すことを確かめる。
func TestRegisterPasskey_Limit(t *testing.T) {
	s, _, _ := newLoginService(t)
	id := insertGoogleUser(t, uuid.NewString(), "USER")
	// 同時に動く2つの登録が、テストの送り出しの記録に同時に書かないように、知らせのメールを送らせない。
	execSQL(t, `UPDATE users SET email_verified_at = NULL WHERE id = $1::uuid`, id.String())
	for range 9 {
		insertPasskeyRow(t, id)
	}
	errs := make([]error, 2)
	var wg sync.WaitGroup
	runs := make([]func(), len(errs))
	for i := range errs {
		reauth := mustReauthenticate(t, s, id, 3, scopeFull)
		ceremony, credential := startRegistration(t, s, id, reauth)
		runs[i] = func() { _, errs[i] = s.RegisterPasskey(t.Context(), id, reauth, ceremony, credential, "") }
	}
	for _, run := range runs {
		wg.Go(run)
	}
	wg.Wait()
	refused := slices.IndexFunc(errs, func(err error) bool { return err != nil })
	if refused < 0 || errs[1-refused] != nil {
		t.Fatalf("同時の登録 = %v, want 片方だけ成功", errs)
	}
	wantBusinessError(t, errs[refused], MessageWebAuthnLimit)
	if n := len(passkeysOf(t, id)); n != 10 {
		t.Errorf("パスキー = %d 個, want 10 個", n)
	}
	_, err := s.StartPasskeyRegistration(t.Context(), id, mustReauthenticate(t, s, id, 3, scopeFull))
	wantBusinessError(t, err, MessageWebAuthnLimit)
}

// TestDeletePasskey_Success は、消したパスキーでログインできなくなり、ほかの端末がログアウトし、消したことがメールで届くことを確かめる。
func TestDeletePasskey_Success(t *testing.T) {
	ctx := t.Context()
	s, _, mailer := newLoginService(t)
	id, removed := insertPasskeyAccount(t, s, "USER")
	kept := addSoftKey(t, s, id)
	target := passkeysOf(t, id)[0]
	if string(target.CredentialID) != string(removed.id) {
		target = passkeysOf(t, id)[1]
	}
	other := mustSession(t, s, id, 3)
	reauth := mustReauthenticate(t, s, id, 3, scopeFull)

	tokens, err := s.DeletePasskey(ctx, id, reauth, target.ID.Bytes)
	if err != nil {
		t.Fatalf("DeletePasskey: %v", err)
	}
	wantSession(t, s, tokens, id, []string{"USER"}, 4)
	wantLoggedOut(t, s, other)
	wantMailTo(t, mailer, 0, readStoredRows(t, id).User.Email.String, "パスキー")
	if body := mailedBody(t, mailer, 0); !strings.Contains(body, "パスキーを削除しました。") || !strings.Contains(body, "パスキー："+target.Name+"\n") {
		t.Errorf("本文 = %q, want %q の削除の知らせ", body, target.Name)
	}
	_, err = passkeyLogin(t, s, removed)
	wantBusinessError(t, err, MessageWebAuthnLoginFailed)
	if _, err := passkeyLogin(t, s, kept); err != nil {
		t.Errorf("残したパスキーのログイン = %v, want nil", err)
	}
	_, err = s.DeletePasskey(ctx, id, reauth, passkeyIDs(t, id)[0])
	wantReauthenticationRequired(t, err)
}

// TestDeletePasskey_Rules は、断る削除で何も消えないことと、Google とつないだ一般の利用者だけが最後の1つを消せることを確かめる。
func TestDeletePasskey_Rules(t *testing.T) {
	s, _, mailer := newLoginService(t)
	withPasskeys := func(t *testing.T, id uuid.UUID, n int) uuid.UUID {
		t.Helper()
		for range n {
			insertPasskeyRow(t, id)
		}
		return id
	}
	mailUser := func(t *testing.T, roles ...string) uuid.UUID {
		t.Helper()
		return insertAccount(t, testAccount{email: uniqueEmail(), verified: true, roles: roles, version: 3})
	}
	for _, tc := range []struct {
		name  string
		id    uuid.UUID
		scope reauthenticationScope
		check func(t *testing.T, err error)
	}{
		{
			"ほかにログインする方法の無い利用者の最後の1つ", withPasskeys(t, mailUser(t, "USER"), 1), scopeFull,
			func(t *testing.T, err error) { t.Helper(); wantBusinessError(t, err, MessageLastWebAuthn) },
		},
		{
			"Google とつないだ管理者の最後の1つ", withPasskeys(t, insertGoogleUser(t, uuid.NewString(), "ADMIN", "USER"), 1), scopeFull,
			func(t *testing.T, err error) { t.Helper(); wantBusinessError(t, err, MessageAdminLastWebAuthn) },
		},
		{"ログインした直後の記録", withPasskeys(t, mailUser(t, "USER"), 2), scopeLogin, wantReauthenticationRequired},
	} {
		t.Run(tc.name, func(t *testing.T) {
			before := passkeyIDs(t, tc.id)
			_, err := s.DeletePasskey(t.Context(), tc.id, mustReauthenticate(t, s, tc.id, 3, tc.scope), before[0])
			tc.check(t, err)
			if after := passkeyIDs(t, tc.id); !slices.Equal(after, before) {
				t.Errorf("パスキー = %v, want %v のまま", after, before)
			}
		})
	}
	t.Run("別の利用者のパスキー", func(t *testing.T) {
		owner, id := withPasskeys(t, mailUser(t, "USER"), 2), withPasskeys(t, mailUser(t, "USER"), 2)
		_, err := s.DeletePasskey(t.Context(), id, mustReauthenticate(t, s, id, 3, scopeFull), passkeyIDs(t, owner)[0])
		wantBusinessError(t, err, MessageWebAuthnNotFound)
		if n := len(passkeysOf(t, owner)); n != 2 {
			t.Errorf("持ち主のパスキー = %d 個, want 2 個", n)
		}
	})
	if len(mailer.got) != 0 {
		t.Errorf("断った削除のメールの送り出し = %d 回, want 0 回", len(mailer.got))
	}
	for name, id := range map[string]uuid.UUID{
		"管理者の2つのうちの1つ":          withPasskeys(t, mailUser(t, "ADMIN"), 2),
		"Google とつないだ利用者の最後の1つ": withPasskeys(t, insertGoogleUser(t, uuid.NewString(), "USER"), 1),
	} {
		t.Run(name, func(t *testing.T) {
			before := passkeyIDs(t, id)
			if _, err := s.DeletePasskey(t.Context(), id, mustReauthenticate(t, s, id, 3, scopeFull), before[0]); err != nil {
				t.Fatalf("DeletePasskey: %v", err)
			}
			if after := passkeyIDs(t, id); !slices.Equal(after, before[1:]) {
				t.Errorf("パスキー = %v, want %v", after, before[1:])
			}
		})
	}
	t.Run("居ない利用者", func(t *testing.T) {
		gone := uuid.New()
		_, err := s.DeletePasskey(t.Context(), gone, mustReauthenticate(t, s, gone, 0, scopeFull), uuid.New())
		wantClearSessionError(t, err, MessageInvalidAccess)
	})
}

// meetingSES は、2通目の送り出しが来るまで、1通目の送り出しを待たせる。2つの処理が同時にここまで進めることを見つけるためである。
// 順番に進む処理では2通目が来ないので、300ミリ秒であきらめる。
type meetingSES struct{ arrived chan struct{} }

func (m *meetingSES) SendEmail(context.Context, *ses.SendEmailInput, ...func(*ses.Options)) (*ses.SendEmailOutput, error) {
	select {
	case m.arrived <- struct{}{}:
	case <-m.arrived:
	case <-time.After(300 * time.Millisecond):
	}
	return &ses.SendEmailOutput{}, nil
}

// TestDeletePasskey_Concurrent は、2台の端末から2つのパスキーを同時に消しても、1つが残ることを確かめる。
func TestDeletePasskey_Concurrent(t *testing.T) {
	s, _, _ := newLoginService(t)
	s.deps.SES = &meetingSES{arrived: make(chan struct{})}
	id := insertAccount(t, testAccount{email: uniqueEmail(), verified: true, roles: []string{"USER"}, version: 3})
	insertPasskeyRow(t, id)
	insertPasskeyRow(t, id)
	errs := make([]error, 2)
	var wg sync.WaitGroup
	for i, passkey := range passkeyIDs(t, id) {
		reauth := mustReauthenticate(t, s, id, 3, scopeFull)
		wg.Go(func() { _, errs[i] = s.DeletePasskey(t.Context(), id, reauth, passkey) })
	}
	wg.Wait()
	if (errs[0] == nil) == (errs[1] == nil) {
		t.Errorf("同時の削除 = %v, want 片方だけ成功", errs)
	}
	if n := len(passkeysOf(t, id)); n != 1 {
		t.Errorf("パスキー = %d 個, want 1 個", n)
	}
}

// TestDeletePasskey_RollsBack は、知らせのメールを送れないか、ログインを続けるための値を消せないときに、パスキーを残すことを確かめる。
func TestDeletePasskey_RollsBack(t *testing.T) {
	for _, tc := range []struct {
		name   string
		breaks func(t *testing.T, client redis.UniversalClient, mailer *fakeSES, id uuid.UUID)
	}{
		{"メール", func(_ *testing.T, _ redis.UniversalClient, mailer *fakeSES, _ uuid.UUID) {
			mailer.err = errors.New("SES が断った")
		}},
		{"ログインを続けるための値", func(t *testing.T, client redis.UniversalClient, _ *fakeSES, id uuid.UUID) {
			// 集合のはずのキーに文字列を置くと、値の一覧を読めない
			if err := client.Set(t.Context(), userRefreshKeyPrefix+id.String(), "x", refreshValidity).Err(); err != nil {
				t.Fatal(err)
			}
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s, client, mailer := newLoginService(t)
			id, _ := insertPasskeyAccount(t, s, "USER")
			insertPasskeyRow(t, id)
			reauth := mustReauthenticate(t, s, id, 3, scopeFull)
			before := passkeyIDs(t, id)
			tc.breaks(t, client, mailer, id)
			if _, err := s.DeletePasskey(t.Context(), id, reauth, before[0]); err == nil {
				t.Error("DeletePasskey = nil, want 誤り")
			}
			if after := passkeyIDs(t, id); !slices.Equal(after, before) {
				t.Errorf("パスキー = %v, want %v のまま", after, before)
			}
			if v := readStoredRows(t, id).Version; v != 3 {
				t.Errorf("世代の番号 = %d, want 3 のまま", v)
			}
			wantReauthenticated(t, s, reauth, id)
		})
	}
}
