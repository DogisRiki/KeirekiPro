package auth

import (
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
)

func mustEnroll(t *testing.T, s *Service, id uuid.UUID, version int64, kind passkeyEnrollmentKind) string {
	t.Helper()
	token, err := s.issuePasskeyEnrollment(t.Context(), id, version, kind)
	if err != nil {
		t.Fatalf("issuePasskeyEnrollment: %v", err)
	}
	return token
}

func enroll(t *testing.T, s *Service, token string, k *softKey) (SessionTokens, error) {
	t.Helper()
	options, err := s.StartPasskeyEnrollment(t.Context(), token)
	if err != nil {
		t.Fatalf("StartPasskeyEnrollment: %v", err)
	}
	return s.CompletePasskeyEnrollment(t.Context(), token, options.Ceremony, k.create(t, options.PublicKey), chromeOnWindows)
}

func mailedEnrollmentToken(t *testing.T, mailer *fakeSES, i int) string {
	t.Helper()
	_, rest, ok := strings.Cut(mailedBody(t, mailer, i), "http://localhost:5173/passkey/reset/")
	if !ok {
		t.Fatalf("本文 %q に登録のリンクが無い", mailedBody(t, mailer, i))
	}
	token, _, _ := strings.Cut(rest, "\n")
	return strings.TrimSpace(token)
}

func wantEnrollmentRefused(t *testing.T, s *Service, token string) {
	t.Helper()
	ctx := t.Context()
	wantBusinessError(t, s.VerifyPasskeyEnrollment(ctx, token), MessageInvalidEnrollmentLink)
	_, err := s.StartPasskeyEnrollment(ctx, token)
	wantBusinessError(t, err, MessageInvalidEnrollmentLink)
	tokens, err := s.CompletePasskeyEnrollment(ctx, token, "x", nil, "")
	wantBusinessError(t, err, MessageInvalidEnrollmentLink)
	if tokens != (SessionTokens{}) {
		t.Errorf("ログインの状態の値 = %+v, want 空", tokens)
	}
}

// TestPasskeyRecovery は、パスキーを失った利用者が、メールのリンクから登録し直すと、前のパスキーが使えなくなり、すべての端末が
// ログアウトし、新しいパスキーでログインでき、リンクは1回しか使えないことを確かめる。
func TestPasskeyRecovery(t *testing.T) {
	ctx := t.Context()
	s, client, mailer := newLoginService(t)
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, verified: true, roles: []string{"USER"}, version: 3})
	lost := addSoftKey(t, s, id)
	insertPasskeyRow(t, id)
	lostRows := passkeysOf(t, id)
	other := mustSession(t, s, id, 3)

	if err := s.RequestPasskeyEnrollment(ctx, email); err != nil {
		t.Fatalf("RequestPasskeyEnrollment: %v", err)
	}
	s.Wait()
	wantMailTo(t, mailer, 0, email, "パスキー")
	token := mailedEnrollmentToken(t, mailer, 0)
	assertTTL(t, client, "passkey-enrollment:"+token, 10*time.Minute)
	if err := s.VerifyPasskeyEnrollment(ctx, token); err != nil {
		t.Fatalf("VerifyPasskeyEnrollment: %v", err)
	}
	k := newSoftKey(t)
	tokens, err := enroll(t, s, token, k)
	if err != nil {
		t.Fatalf("CompletePasskeyEnrollment: %v", err)
	}
	if tokens != (SessionTokens{}) {
		t.Errorf("ログインの状態の値 = %+v, want 空", tokens)
	}
	rows := passkeysOf(t, id)
	if len(rows) != 1 || !slices.Equal(rows[0].CredentialID, k.id) {
		t.Errorf("パスキーの行 = %+v, want 新しい1つだけ", rows)
	}
	wantLoggedOut(t, s, other)
	_, err = passkeyLogin(t, s, lost)
	wantBusinessError(t, err, MessageWebAuthnLoginFailed)
	got, err := passkeyLogin(t, s, k)
	if err != nil {
		t.Fatalf("新しいパスキーのログイン: %v", err)
	}
	wantSession(t, s, got, id, []string{"USER"}, 4)
	if len(mailer.got) != 3 {
		t.Fatalf("メールの送り出し = %d 回, want リンクと登録と削除の3回", len(mailer.got))
	}
	for i, want := range []string{"パスキー登録", "パスキー削除"} {
		if in := mailer.got[i+1]; in.Destination.ToAddresses[0] != email || !strings.Contains(deref(in.Message.Subject.Data), want) {
			t.Errorf("%d通目 = 宛先 %v 件名 %q, want %s 宛ての %s を含む件名", i+2, in.Destination.ToAddresses, deref(in.Message.Subject.Data), email, want)
		}
	}
	if body, want := deref(mailer.got[2].Message.Body.Text.Data), lostRows[0].Name+"、"+lostRows[1].Name; !strings.Contains(body, want) {
		t.Errorf("削除のお知らせ = %q, want 消したパスキー %q を含む本文", body, want)
	}
	if keyExists(t, client, "passkey-enrollment:"+token) {
		t.Error("使ったトークンの記録が残った")
	}
	wantEnrollmentRefused(t, s, token)
}

// TestPasskeyRecovery_RemovesPassword は、パスワードを持つ利用者が登録し直すと、パスワードと2段階認証も消えることを確かめる。
func TestPasskeyRecovery_RemovesPassword(t *testing.T) {
	s, _, _ := newLoginService(t)
	id := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, javaSamplePhrase), twoFactor: true, verified: true, roles: []string{"USER"}, version: 3})
	if _, err := enroll(t, s, mustEnroll(t, s, id, 3, enrollmentRecovery), newSoftKey(t)); err != nil {
		t.Fatalf("CompletePasskeyEnrollment: %v", err)
	}
	if u := readStoredRows(t, id).User; u.Password.Valid || u.TwoFactor {
		t.Errorf("パスワード = %v, 2段階認証 = %v, want どちらも無い", u.Password.Valid, u.TwoFactor)
	}
}

// TestRequestPasskeyEnrollment_SendsNothing は、登録し直せない申し込みでも、同じ結果を返し、メールを送らないことを確かめる。
func TestRequestPasskeyEnrollment_SendsNothing(t *testing.T) {
	s, _, mailer := newLoginService(t)
	account := func(verified bool, roles ...string) string {
		email := uniqueEmail()
		insertPasskeyRow(t, insertAccount(t, testAccount{email: email, verified: verified, roles: roles, version: 0}))
		return email
	}
	for name, email := range map[string]string{
		"登録の無いメールアドレス":     uniqueEmail(),
		"管理者":              account(true, "ADMIN", "USER"),
		"確認の済んでいないメールアドレス": account(false, "USER"),
	} {
		t.Run(name, func(t *testing.T) {
			if err := s.RequestPasskeyEnrollment(t.Context(), email); err != nil {
				t.Errorf("RequestPasskeyEnrollment = %v, want nil", err)
			}
			s.Wait()
			if len(mailer.got) != 0 {
				t.Errorf("メールの送り出し = %d 回, want 0 回", len(mailer.got))
			}
		})
	}
}

// TestRequestPasskeyEnrollment_MailFailure は、メールを送れないときに、申し込みを成功させ、メールアドレスを書かない ERROR のログを残すことを確かめる。
func TestRequestPasskeyEnrollment_MailFailure(t *testing.T) {
	s, _, mailer := newLoginService(t)
	log := captureLog(s)
	email := uniqueEmail()
	insertAccount(t, testAccount{email: email, verified: true, roles: []string{"USER"}, version: 0})
	mailer.err = errors.New("SES が断った")
	if err := s.RequestPasskeyEnrollment(t.Context(), email); err != nil {
		t.Fatalf("RequestPasskeyEnrollment = %v, want nil", err)
	}
	s.Wait()
	if got := log.String(); !strings.Contains(got, `"level":"ERROR","msg":"passkey_enrollment_mail_failed"`) || strings.Contains(got, email) {
		t.Errorf("ログ = %s, want メールアドレスを含まない passkey_enrollment_mail_failed", got)
	}
}

// TestPasswordReset_WithoutPassword は、パスワードの無い利用者が再設定を申し込むと、パスキーの登録のリンクが届き、
// 前に出した再設定の値ではパスワードを作れないことを確かめる。
func TestPasswordReset_WithoutPassword(t *testing.T) {
	ctx := t.Context()
	s, _, mailer := newLoginService(t)
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, verified: true, roles: []string{"USER"}, version: 0})
	insertPasskeyRow(t, id)
	if err := s.RequestPasswordReset(ctx, email); err != nil {
		t.Fatal(err)
	}
	s.Wait()
	wantMailTo(t, mailer, 0, email, "パスキー")
	if err := s.VerifyPasskeyEnrollment(ctx, mailedEnrollmentToken(t, mailer, 0)); err != nil {
		t.Errorf("届いたリンクの確かめ = %v, want nil", err)
	}
	reset := uuid.NewString()
	if err := s.storePasswordResetToken(ctx, reset, id, time.Minute); err != nil {
		t.Fatal(err)
	}
	_, err := s.ResetPassword(ctx, reset, "Reset-Phrase-2")
	wantBusinessError(t, err, MessageInvalidResetLink)
	if readStoredRows(t, id).User.Password.Valid {
		t.Error("パスワードを作った")
	}
}

// TestPasswordReset_OffersPasskey は、再設定を終えた一般の利用者が、受け取ったトークンでそのままパスキーを登録できることを確かめる。
func TestPasswordReset_OffersPasskey(t *testing.T) {
	ctx := t.Context()
	s, _, _ := newLoginService(t)
	id := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, javaSamplePhrase), verified: true, roles: []string{"USER"}, version: 3})
	reset := uuid.NewString()
	if err := s.storePasswordResetToken(ctx, reset, id, time.Minute); err != nil {
		t.Fatal(err)
	}
	enrollment, err := s.ResetPassword(ctx, reset, "Reset-Phrase-2")
	if err != nil {
		t.Fatalf("ResetPassword: %v", err)
	}
	k := newSoftKey(t)
	tokens, err := enroll(t, s, enrollment, k)
	if err != nil || tokens != (SessionTokens{}) {
		t.Fatalf("CompletePasskeyEnrollment = %+v, %v, want 空と nil", tokens, err)
	}
	if _, err := passkeyLogin(t, s, k); err != nil {
		t.Errorf("登録したパスキーのログイン = %v, want nil", err)
	}
}

// TestPasswordReset_AdminRefused は、パスキーをまだ登録していない管理者が再設定を申し込んでもメールを送らず、
// 前に出した再設定の値でも、管理者のパスワードを変えられないことを確かめる。
func TestPasswordReset_AdminRefused(t *testing.T) {
	ctx := t.Context()
	s, _, mailer := newLoginService(t)
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, hash: hashOf(t, javaSamplePhrase), twoFactor: true, verified: true, roles: []string{"ADMIN"}, version: 3})
	before := readStoredRows(t, id)
	if err := s.RequestPasswordReset(ctx, email); err != nil {
		t.Errorf("RequestPasswordReset = %v, want nil", err)
	}
	s.Wait()
	if len(mailer.got) != 0 {
		t.Errorf("メールの送り出し = %d 回, want 0 回", len(mailer.got))
	}
	reset := uuid.NewString()
	if err := s.storePasswordResetToken(ctx, reset, id, time.Minute); err != nil {
		t.Fatal(err)
	}
	_, err := s.ResetPassword(ctx, reset, "Reset-Phrase-2")
	wantBusinessError(t, err, MessageInvalidResetLink)
	wantRows(t, id, before)
}

// TestPasskeyEnrollment_Refuses は、使えない登録用のトークンを、確かめと始まりと終わりのどれでも同じ文言で断ることを確かめる。
func TestPasskeyEnrollment_Refuses(t *testing.T) {
	s, client, _ := newLoginService(t)
	user, _ := insertPasskeyAccount(t, s, "USER")
	admin := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, javaSamplePhrase), twoFactor: true, verified: true, roles: []string{"ADMIN"}, version: 3})
	registered, _ := insertPasskeyAccount(t, s, "ADMIN")
	broken := uuid.NewString()
	if err := client.Set(t.Context(), "passkey-enrollment:"+broken, "{", time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	for name, token := range map[string]string{
		"記録が無い": uuid.NewString(), "記録を読めない": broken,
		"前のログインの状態":        mustEnroll(t, s, user, 2, enrollmentRecovery),
		"居ない利用者":           mustEnroll(t, s, uuid.New(), 0, enrollmentRecovery),
		"管理者になる前のメールのリンク":  mustEnroll(t, s, admin, 3, enrollmentRecovery),
		"管理者になる前の再設定":      mustEnroll(t, s, admin, 3, enrollmentReset),
		"登録を終えた管理者":        mustEnroll(t, s, registered, 3, enrollmentAdmin),
		"管理者でなくなった人の必須の登録": mustEnroll(t, s, user, 3, enrollmentAdmin),
	} {
		t.Run(name, func(t *testing.T) { wantEnrollmentRefused(t, s, token) })
	}
}

// TestCompletePasskeyEnrollment_RefusesResponse は、通してはいけない応答で、前のパスキーを消さないことを確かめる。
func TestCompletePasskeyEnrollment_RefusesResponse(t *testing.T) {
	ctx := t.Context()
	s, _, mailer := newLoginService(t)
	id, k := insertPasskeyAccount(t, s, "USER")
	_, other := insertPasskeyAccount(t, s, "USER")
	token := mustEnroll(t, s, id, 3, enrollmentRecovery)
	start := func(t *testing.T, token string) PasskeyOptions {
		t.Helper()
		options, err := s.StartPasskeyEnrollment(ctx, token)
		if err != nil {
			t.Fatal(err)
		}
		return options
	}
	check := func(t *testing.T, ceremony string, credential []byte, message string) {
		t.Helper()
		_, err := s.CompletePasskeyEnrollment(ctx, token, ceremony, credential, "")
		if message != "" {
			wantBusinessError(t, err, message)
		} else if !errors.Is(err, mailer.err) {
			t.Errorf("CompletePasskeyEnrollment = %v, want %v", err, mailer.err)
		}
		if rows := passkeysOf(t, id); len(rows) != 1 || !slices.Equal(rows[0].CredentialID, k.id) {
			t.Errorf("パスキーの行 = %+v, want 前の1つのまま", rows)
		}
		if err := s.VerifyPasskeyEnrollment(ctx, token); err != nil {
			t.Errorf("断ったあとのトークンの確かめ = %v, want nil", err)
		}
	}
	t.Run("別のトークンで始めた記録", func(t *testing.T) {
		o := start(t, mustEnroll(t, s, id, 3, enrollmentRecovery))
		check(t, o.Ceremony, newSoftKey(t).create(t, o.PublicKey), MessageWebAuthnRegistrationFailed)
	})
	t.Run("ログイン中の追加のために始めた記録", func(t *testing.T) {
		ceremony, credential := startRegistration(t, s, id, mustReauthenticate(t, s, id, 3, scopeFull))
		check(t, ceremony, credential, MessageWebAuthnRegistrationFailed)
	})
	t.Run("ほかの利用者が登録したパスキー", func(t *testing.T) {
		o := start(t, token)
		stolen := newSoftKey(t)
		stolen.id = other.id
		check(t, o.Ceremony, stolen.create(t, o.PublicKey), MessageWebAuthnRegistrationFailed)
	})
	t.Run("知らせのメールを送れない", func(t *testing.T) {
		o := start(t, token)
		mailer.err = errors.New("SES が断った")
		check(t, o.Ceremony, newSoftKey(t).create(t, o.PublicKey), "")
	})
}

// TestAdminMustRegisterPasskey は、パスキーをまだ登録していない管理者が、パスワードと確認のコードのあとに、ログインの状態の値ではなく
// 登録用のトークンだけを受け取り、登録を終えるとログインし、そのあとはパスワードでログインできないことを確かめる。
func TestAdminMustRegisterPasskey(t *testing.T) {
	ctx := t.Context()
	s, _, _ := newLoginService(t)
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, hash: hashOf(t, javaSamplePhrase), twoFactor: true, verified: true, roles: []string{"ADMIN", "USER"}, version: 3})
	login, err := s.Login(ctx, email, javaSamplePhrase)
	if err != nil {
		t.Fatal(err)
	}
	got, err := s.VerifyTwoFactor(ctx, login.TwoFactorChallenge, twoFactorTestCode)
	if err != nil {
		t.Fatalf("VerifyTwoFactor: %v", err)
	}
	if want := (LoginResult{PasskeyRegistrationToken: got.PasskeyRegistrationToken}); got != want || got.PasskeyRegistrationToken == "" {
		t.Fatalf("VerifyTwoFactor = %+v, want 登録用のトークンだけ", got)
	}
	k := newSoftKey(t)
	tokens, err := enroll(t, s, got.PasskeyRegistrationToken, k)
	if err != nil {
		t.Fatalf("CompletePasskeyEnrollment: %v", err)
	}
	wantSession(t, s, tokens, id, []string{"USER", "ADMIN"}, 4)
	if _, err := passkeyLogin(t, s, k); err != nil {
		t.Errorf("登録したパスキーのログイン = %v, want nil", err)
	}
	_, err = s.Login(ctx, email, javaSamplePhrase)
	wantStatusError(t, err, 400, MessageLoginFailed, "")
}

// TestAdminWithoutPasskey_SessionRefused は、パスキーを登録していない管理者が前から持つログインの状態の値を、どちらも断り、
// ログインを続けるための値を消すことを確かめる。
func TestAdminWithoutPasskey_SessionRefused(t *testing.T) {
	ctx := t.Context()
	s, client, _ := newLoginService(t)
	id := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, javaSamplePhrase), twoFactor: true, verified: true, roles: []string{"ADMIN"}, version: 3})
	tokens, err := s.issueSession(ctx, id, []string{"ADMIN"}, 3)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s.VerifyAccessToken(ctx, tokens.AccessToken); !errors.Is(err, ErrInvalidToken) {
		t.Errorf("VerifyAccessToken = %v, want %v", err, ErrInvalidToken)
	}
	if _, err := s.Refresh(ctx, tokens.RefreshToken); err == nil {
		t.Error("Refresh = nil, want 誤り")
	}
	if keyExists(t, client, refreshTokenKeyPrefix+tokens.RefreshToken) {
		t.Error("断ったログインを続けるための値が残った")
	}
}

// TestOIDCCallback_AdminRefused は、管理者が、パスキーを登録していてもいなくても、Google ではログインできず、
// まだつないでいないアカウントがつながりもしないことを確かめる。
func TestOIDCCallback_AdminRefused(t *testing.T) {
	for _, linked := range []bool{true, false} {
		for _, registered := range []bool{true, false} {
			name := map[bool]string{true: "つないだ", false: "つないでいない"}[linked] + "/" + map[bool]string{true: "登録済み", false: "未登録"}[registered]
			t.Run(name, func(t *testing.T) {
				random, _, _ := oidcLoginRandom()
				s, _, mailer, f := newOIDCCallbackService(t, random)
				id, email, sub := uuid.New(), uniqueEmail(), uuid.NewString()
				u := providerUserRow(email)
				if !registered {
					u.Password, u.TwoFactor = someText(*hashOf(t, javaSamplePhrase)), true
				}
				providers := []providerRow{}
				if linked {
					providers = append(providers, providerRow{ID: uuid.New(), Name: "google", ProviderUserID: sub, CreatedAt: oldStamp, UpdatedAt: oldStamp})
				}
				insertStoredUser(t, id, u, []string{"ADMIN", "USER"}, providers, 3)
				if registered {
					insertPasskeyRow(t, id)
				}
				before := readStoredRows(t, id)
				f.reply("/google/token", jsonReply(oidcGrantReply))
				f.reply("/google/userinfo", jsonReply(googleUserInfo(sub, email)))
				got := callback(t, s, putOIDCSession(t, s, "google"))
				wantFailure(t, got, s.deps.App.FrontendBaseURL+"/login?error="+
					"%E7%AE%A1%E7%90%86%E8%80%85%E3%81%AF%E3%80%81%E3%83%91%E3%82%B9%E3%82%AD%E3%83%BC%E3%81%A7%E3%83%AD%E3%82%B0%E3%82%A4%E3%83%B3%E3%81%97%E3%81%A6%E3%81%8F%E3%81%A0%E3%81%95%E3%81%84%E3%80%82")
				wantRows(t, id, before)
				if len(mailer.got) != 0 {
					t.Errorf("メールの送り出し = %d 回, want 0 回", len(mailer.got))
				}
			})
		}
	}
}

// TestVerifyEmail_WithoutPassword は、パスワードの無い利用者が再設定の目的の確認のリンクを使うと、再設定の値ではなく、
// パスキーを登録するトークンを受け取ることを確かめる。
func TestVerifyEmail_WithoutPassword(t *testing.T) {
	s, _, mailer := newEmailVerificationService(t, completionNow, nil)
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, roles: []string{"USER"}, version: 3})
	mustSend(t, s, email, id, purposePasswordReset)
	got, err := s.VerifyEmail(t.Context(), mailedToken(t, mailer, 0))
	want := VerifyEmailResult{Result: "PASSKEY_ENROLLMENT_READY", PasskeyRegistrationToken: got.PasskeyRegistrationToken}
	if err != nil || got != want {
		t.Fatalf("VerifyEmail = %+v, %v, want PASSKEY_ENROLLMENT_READY と登録用のトークンだけ", got, err)
	}
	if err := s.VerifyPasskeyEnrollment(t.Context(), got.PasskeyRegistrationToken); err != nil {
		t.Errorf("登録用のトークンの確かめ = %v, want nil", err)
	}
}
