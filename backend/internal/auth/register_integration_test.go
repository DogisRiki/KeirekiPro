package auth

import (
	"errors"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"
)

const registerPhrase = "Passw0rd!Register"

func releaseRate(t *testing.T, client redis.UniversalClient, email string) {
	t.Helper()
	if err := client.Del(t.Context(), emailVerificationRateKeyPrefix+email).Err(); err != nil {
		t.Fatal(err)
	}
}

func wantInputError(t *testing.T, err error, message string) {
	t.Helper()
	var e *Error
	if !errors.As(err, &e) {
		t.Fatalf("誤り = %v, want 入力の誤り", err)
	}
	want := &Error{Status: 400, Message: MessageInvalidInput, Errors: map[string][]string{"email": {message}}}
	if !reflect.DeepEqual(e, want) {
		t.Errorf("誤り = %+v, want %+v", e, want)
	}
}

var registerCases = []struct {
	name string
	// account が nil なら、利用者が居ない
	account *testAccount
	purpose emailVerificationPurpose
}{
	{name: "利用者が居ない", purpose: purposeRegistration},
	{name: "確認の済んだ利用者が居る", account: &testAccount{verified: true, version: -1}},
	{name: "確認がまだの利用者が居る", account: &testAccount{version: -1}, purpose: purposePasswordReset},
}

// TestRegister_MailByAccount は、登録を求めると、利用者の有無によらず誤りを返さず、アカウントを作らずに、利用者に合うメールを
// 1通だけ送ることを確かめる。送り直せる間隔の中でもう一度求めると、同じく誤りを返さずに、メールを送らず、今のリンクを残す。
func TestRegister_MailByAccount(t *testing.T) {
	for _, tc := range registerCases {
		t.Run(tc.name, func(t *testing.T) {
			s, client, mailer := newEmailVerificationService(t, completionNow, nil)
			email := uniqueEmail()
			var before storedRows
			var id uuid.UUID
			if tc.account != nil {
				a := *tc.account
				a.email, a.hash = email, hashOf(t, registerPhrase)
				id = insertAccount(t, a)
				before = readStoredRows(t, id)
			}
			if err := s.Register(t.Context(), email, nil); err != nil {
				t.Fatalf("Register = %v, want nil", err)
			}
			if len(mailer.got) != 1 || !slices.Equal(mailer.got[0].Destination.ToAddresses, []string{email}) {
				t.Fatalf("送ったメール = %d 通, want 登録を求めたメールアドレスへ1通", len(mailer.got))
			}
			assertTTL(t, client, "email-verification:rate:"+email, 60*time.Second)
			if tc.account == nil {
				wantNoAccount(t, s, email)
			} else {
				wantRows(t, id, before)
				if keyExists(t, client, "registration-request:"+email) {
					t.Error("利用者が居るのに、登録の途中の記録を置いた")
				}
			}

			var link emailVerificationClaims
			if tc.purpose == "" {
				m := accountExistsMail(s.deps.App)
				body, err := renderMail(s.deps.MailTemplates, m)
				if err != nil {
					t.Fatal(err)
				}
				if deref(mailer.got[0].Message.Subject.Data) != m.subject || mailedBody(t, mailer, 0) != body {
					t.Errorf("メール = %q %q, want アカウントがすでにあることを知らせるメール", deref(mailer.got[0].Message.Subject.Data), mailedBody(t, mailer, 0))
				}
			} else {
				var ok bool
				link, ok = s.readEmailVerificationToken(mailedToken(t, mailer, 0))
				if !ok || link.Purpose != tc.purpose || link.Email != email || (tc.account != nil && link.SubjectID != id) {
					t.Errorf("リンクの項目 = %+v, %v, want 目的 %s", link, ok, tc.purpose)
				}
			}

			if err := s.Register(t.Context(), email, nil); err != nil {
				t.Fatalf("送り直せる間隔の中の Register = %v, want nil", err)
			}
			if len(mailer.got) != 1 {
				t.Errorf("送ったメール = %d 通, want 1通のまま", len(mailer.got))
			}
			if tc.purpose != "" {
				if got, err := s.classifyEmailVerificationLink(t.Context(), link); err != nil || got != linkUsable {
					t.Errorf("届いているリンクの分類 = %q, %v, want %q", got, err, linkUsable)
				}
			}
		})
	}
}

// TestRegister_Rejections は、保存できない形のメールアドレスを、利用者が居ても居なくても同じ入力の誤りで断り、記録を置かず、
// メールを送らないことを確かめる。
func TestRegister_Rejections(t *testing.T) {
	for _, domain := range []string{"@example.invalidtld", "@localhost"} {
		for _, existing := range []bool{false, true} {
			s, client, mailer := newEmailVerificationService(t, completionNow, nil)
			email := "new-" + uuid.NewString() + domain
			if existing {
				insertAccount(t, testAccount{email: email, hash: hashOf(t, registerPhrase), verified: true, version: -1})
			}
			wantInputError(t, s.Register(t.Context(), email, nil), "メールアドレスの形式が不正です。")
			for _, key := range []string{"registration-request:" + email, "email-verification:rate:" + email} {
				if keyExists(t, client, key) {
					t.Errorf("%s が置かれた", key)
				}
			}
			if len(mailer.got) != 0 {
				t.Errorf("送ったメール = %d 通, want 0通", len(mailer.got))
			}
		}
	}
}

// TestRegister_MailFailure は、メールを送れなければ、利用者の有無によらずメールの誤りを返し、置いた記録を消して、
// すぐにもう一度求められることを確かめる。
func TestRegister_MailFailure(t *testing.T) {
	for _, tc := range registerCases {
		t.Run(tc.name, func(t *testing.T) {
			s, client, mailer := newEmailVerificationService(t, completionNow, nil)
			email := uniqueEmail()
			if tc.account != nil {
				a := *tc.account
				a.email = email
				insertAccount(t, a)
			}
			mailErr := errors.New("SES が断った")
			mailer.err = mailErr
			if err := s.Register(t.Context(), email, nil); !errors.Is(err, mailErr) {
				t.Fatalf("Register = %v, want メールの誤り", err)
			}
			for _, key := range []string{"registration-request:" + email, "email-verification:rate:" + email} {
				if keyExists(t, client, key) {
					t.Errorf("%s が残った", key)
				}
			}
			mailer.err = nil
			if err := s.Register(t.Context(), email, nil); err != nil || len(mailer.got) != 2 {
				t.Errorf("もう一度の Register = %v, SendEmail の呼び出し %d 回, want nil と2回", err, len(mailer.got))
			}
		})
	}
}

// TestVerifyEmail_InvalidToken は、読めないリンクの値は、誤りでなく INVALID になることを確かめる。
func TestVerifyEmail_InvalidToken(t *testing.T) {
	s, _, _ := newEmailVerificationService(t, completionNow, nil)
	for _, token := range []string{"", "not-a-token", "a.b.c"} {
		got, err := s.VerifyEmail(t.Context(), token)
		if err != nil || got != (VerifyEmailResult{Result: "INVALID"}) {
			t.Errorf("VerifyEmail(%q) = %+v, %v, want INVALID", token, got, err)
		}
	}
}

// TestVerifyEmail_PasswordResetReady は、目的が PASSWORD_RESET のリンクを使うと、メールアドレスを確認済みにし、
// リンクの残りの時間だけ再設定の値を置き、結果 PASSWORD_RESET_READY と再設定の値を返すことを確かめる。
func TestVerifyEmail_PasswordResetReady(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, hash: hashOf(t, registerPhrase), version: -1})
	mustSend(t, s, email, id, purposePasswordReset)
	token := mailedToken(t, mailer, 0)

	// 送ってから4分たって使う。残りは6分である
	later, _, _ := newEmailVerificationService(t, completionNow.Add(4*time.Minute), fixedRandom(make([]byte, 32)))
	got, err := later.VerifyEmail(t.Context(), token)
	resetToken, _ := randomToken(fixedRandom(make([]byte, 32)))
	if err != nil || got != (VerifyEmailResult{Result: "PASSWORD_RESET_READY", PasswordResetToken: resetToken}) {
		t.Fatalf("VerifyEmail = %+v, %v, want PASSWORD_RESET_READY と再設定の値 %s", got, err, resetToken)
	}
	userID, found, err := s.findPasswordResetUserID(t.Context(), resetToken)
	if err != nil || !found || userID != id {
		t.Errorf("再設定の値の利用者 = %v, %v, %v, want %s", userID, found, err, id)
	}
	assertTTL(t, client, passwordResetKeyPrefix+resetToken, 6*time.Minute)
	if a, _, err := s.findAccountByEmail(t.Context(), email); err != nil || !a.EmailVerified {
		t.Errorf("利用者 = %+v, %v, want 確認済み", a, err)
	}
	_ = client.Del(t.Context(), passwordResetKeyPrefix+resetToken)

	got, err = later.VerifyEmail(t.Context(), token)
	if err != nil || got != (VerifyEmailResult{Result: "ALREADY_VERIFIED"}) {
		t.Errorf("2回目の VerifyEmail = %+v, %v, want ALREADY_VERIFIED", got, err)
	}
}

// リンクの残りの時間をミリ秒に切り捨てるので、残りが1ミリ秒より短いとき、再設定の値を置かずに誤りを返す。
// その誤りは 500 の答えになる。
func TestVerifyEmail_PasswordResetUnderOneMillisecond(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, hash: hashOf(t, registerPhrase), version: -1})
	mustSend(t, s, email, id, purposePasswordReset)
	token := mailedToken(t, mailer, 0)
	claims, _ := s.readEmailVerificationToken(token)

	last, _, _ := newEmailVerificationService(t, claims.LinkExpiresAt.Add(-999*time.Microsecond), fixedRandom(make([]byte, 32)))
	got, err := last.VerifyEmail(t.Context(), token)
	if err == nil {
		t.Fatalf("VerifyEmail = %+v, nil, want 誤り", got)
	}
	resetToken, _ := randomToken(fixedRandom(make([]byte, 32)))
	if keyExists(t, client, passwordResetKeyPrefix+resetToken) {
		t.Error("再設定の値が置かれた")
	}
}

// TestResend_OldLinkInvalid は、送り直すと、前のリンクは EXPIRED になって使えず、新しいリンクで確認できることを
// 確かめる。
func TestResend_OldLinkInvalid(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	email := uniqueEmail()
	insertAccount(t, testAccount{email: email, hash: hashOf(t, registerPhrase), version: -1})
	for range 2 {
		if err := s.ResendEmailVerificationForLogin(t.Context(), email, registerPhrase); err != nil {
			t.Fatalf("ResendEmailVerificationForLogin: %v", err)
		}
		releaseRate(t, client, email)
	}

	got, err := s.VerifyEmail(t.Context(), mailedToken(t, mailer, 0))
	if err != nil || got != (VerifyEmailResult{Result: "EXPIRED"}) {
		t.Errorf("前のリンクの VerifyEmail = %+v, %v, want EXPIRED", got, err)
	}
	if a, _, err := s.findAccountByEmail(t.Context(), email); err != nil || a.EmailVerified {
		t.Errorf("利用者 = %+v, %v, want 確認前のまま", a, err)
	}
	got, err = s.VerifyEmail(t.Context(), mailedToken(t, mailer, 1))
	if err != nil || got != (VerifyEmailResult{Result: "VERIFIED"}) {
		t.Errorf("新しいリンクの VerifyEmail = %+v, %v, want VERIFIED", got, err)
	}
}

// TestResend_RateLimited は、送り直せる間隔の中では、リンクからの送り直しも、ログインの画面からの送り直しも、
// 400 の MessageResendRateLimited で断り、メールを送らないことを確かめる。
func TestResend_RateLimited(t *testing.T) {
	s, _, mailer := newEmailVerificationService(t, completionNow, nil)
	_, token := requestRegistration(t, s, mailer)
	later, _, laterMailer := newEmailVerificationService(t, completionNow.Add(25*time.Hour), nil)
	wantStatusError(t, later.ResendEmailVerification(t.Context(), token), 400, MessageResendRateLimited, "")

	accountEmail := uniqueEmail()
	insertAccount(t, testAccount{email: accountEmail, hash: hashOf(t, registerPhrase), version: -1})
	if err := s.ResendEmailVerificationForLogin(t.Context(), accountEmail, registerPhrase); err != nil {
		t.Fatalf("1回目の送り直し: %v", err)
	}
	wantStatusError(t, s.ResendEmailVerificationForLogin(t.Context(), accountEmail, registerPhrase), 400, MessageResendRateLimited, "")
	if len(mailer.got) != 2 || len(laterMailer.got) != 0 {
		t.Errorf("送ったメール = %d 通と %d 通, want 2通と0通", len(mailer.got), len(laterMailer.got))
	}
}

// TestResend_ExpiredLink は、期限の切れたリンクから送り直すと、リンクと同じ宛先と目的で送り、目的が REGISTRATION なら
// 登録の途中の記録を24時間に延ばし、ほかの目的なら延ばさないことを確かめる。
func TestResend_ExpiredLink(t *testing.T) {
	t.Run("REGISTRATION", func(t *testing.T) {
		s, client, mailer := newEmailVerificationService(t, completionNow, nil)
		email, token := requestRegistration(t, s, mailer)
		old, _ := s.readEmailVerificationToken(token)
		releaseRate(t, client, email)
		if err := client.Expire(t.Context(), registrationRequestKeyPrefix+email, time.Hour).Err(); err != nil {
			t.Fatal(err)
		}
		later, _, laterMailer := newEmailVerificationService(t, completionNow.Add(25*time.Hour), nil)
		if err := later.ResendEmailVerification(t.Context(), token); err != nil {
			t.Fatalf("ResendEmailVerification: %v", err)
		}
		newToken := mailedToken(t, laterMailer, 0)
		claims, ok := later.readEmailVerificationToken(newToken)
		if !ok || claims.SubjectID != old.SubjectID || claims.Purpose != purposeRegistration || claims.Email != email {
			t.Errorf("送り直したリンクの項目 = %+v, %v", claims, ok)
		}
		assertTTL(t, client, registrationRequestKeyPrefix+email, 24*time.Hour)
		completeRegistration(t, later, newToken, resultVerified)
	})
	t.Run("ACCOUNT_EMAIL", func(t *testing.T) {
		s, client, mailer := newEmailVerificationService(t, completionNow, nil)
		email := uniqueEmail()
		id := insertAccount(t, testAccount{email: email, hash: hashOf(t, registerPhrase), version: -1})
		mustSend(t, s, email, id, purposeAccountEmail)
		token := mailedToken(t, mailer, 0)
		releaseRate(t, client, email)
		later, _, laterMailer := newEmailVerificationService(t, completionNow.Add(25*time.Hour), nil)
		if err := later.ResendEmailVerification(t.Context(), token); err != nil {
			t.Fatalf("ResendEmailVerification: %v", err)
		}
		claims, ok := later.readEmailVerificationToken(mailedToken(t, laterMailer, 0))
		if !ok || claims.SubjectID != id || claims.Purpose != purposeAccountEmail || claims.Email != email {
			t.Errorf("送り直したリンクの項目 = %+v, %v", claims, ok)
		}
		if keyExists(t, client, registrationRequestKeyPrefix+email) {
			t.Error("登録の途中の記録が置かれた")
		}
	})
}

// TestResend_ExpiredPendingLinkInUse は、設定待ちのメールアドレスをほかの利用者が使い始めたあとは、期限の切れたリンクから
// 送り直しても、確認のリンクを送らず、設定できないことを知らせるメールを送ることを確かめる。
func TestResend_ExpiredPendingLinkInUse(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	id, email := uuid.New(), uniqueEmail()
	u, providers := pendingEmailUser(email)
	insertStoredUser(t, id, u, []string{"USER"}, providers, 2)
	mustSend(t, s, email, id, purposePendingEmail)
	token := mailedToken(t, mailer, 0)
	releaseRate(t, client, email)
	insertAccount(t, testAccount{email: email, verified: true, version: -1})

	later, _, laterMailer := newEmailVerificationService(t, completionNow.Add(25*time.Hour), nil)
	if err := later.ResendEmailVerification(t.Context(), token); err != nil {
		t.Fatalf("ResendEmailVerification: %v", err)
	}
	if len(laterMailer.got) != 1 {
		t.Fatalf("送ったメール = %d 通, want 1 通", len(laterMailer.got))
	}
	if got, want := deref(laterMailer.got[0].Message.Subject.Data), emailNotSettableMail(later.deps.App).subject; got != want {
		t.Errorf("件名 = %q, want %q", got, want)
	}
}

// TestResend_NotResendable は、読めないリンクと、期限の切れていない今のリンクと、確認の済んだリンクと、
// 登録の途中の記録が無くなったリンクからは送り直さず、400 の MessageNotResendable で断ることを確かめる。
func TestResend_NotResendable(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	email, usable := requestRegistration(t, s, mailer)
	releaseRate(t, client, email)

	verifiedEmail, verified := requestRegistration(t, s, mailer)
	completeRegistration(t, s, verified, resultVerified)
	releaseRate(t, client, verifiedEmail)

	goneEmail, goneToken := requestRegistration(t, s, mailer)
	if err := s.deleteKey(t.Context(), registrationRequestKeyPrefix+goneEmail); err != nil {
		t.Fatal(err)
	}
	releaseRate(t, client, goneEmail)

	// 記録が無くなったリンクは、期限が切れたあとに送り直しを求める(期限の前は今のリンクとして使える分類になる)
	later, _, laterMailer := newEmailVerificationService(t, completionNow.Add(25*time.Hour), nil)
	before := len(mailer.got)
	cases := []struct {
		name  string
		s     *Service
		token string
	}{
		{"読めない", s, "not-a-token"},
		{"今のリンク", s, usable},
		{"確認済み", s, verified},
		{"記録が無い", later, goneToken},
	}
	for _, c := range cases {
		wantStatusError(t, c.s.ResendEmailVerification(t.Context(), c.token), 400, MessageNotResendable, "")
		if len(mailer.got) != before || len(laterMailer.got) != 0 {
			t.Errorf("%s のリンクでメールを送った", c.name)
		}
	}
	completeRegistration(t, s, usable, resultVerified)
}

// TestResend_MailFailure は、送り直しでメールを送れなければメールの誤りを返し、リンクからの送り直しは、同じリンクから
// すぐにもう一度求められることを確かめる。
func TestResend_MailFailure(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	email, token := requestRegistration(t, s, mailer)
	releaseRate(t, client, email)
	later, _, laterMailer := newEmailVerificationService(t, completionNow.Add(25*time.Hour), nil)
	mailErr := errors.New("SES が断った")
	laterMailer.err = mailErr
	if err := later.ResendEmailVerification(t.Context(), token); !errors.Is(err, mailErr) {
		t.Fatalf("ResendEmailVerification = %v, want メールの誤り", err)
	}
	laterMailer.err = nil
	if err := later.ResendEmailVerification(t.Context(), token); err != nil {
		t.Fatalf("もう一度の ResendEmailVerification = %v, want nil", err)
	}
	completeRegistration(t, later, mailedToken(t, laterMailer, 1), resultVerified)

	accountEmail := uniqueEmail()
	insertAccount(t, testAccount{email: accountEmail, hash: hashOf(t, registerPhrase), version: -1})
	mailer.err = mailErr
	if err := s.ResendEmailVerificationForLogin(t.Context(), accountEmail, registerPhrase); !errors.Is(err, mailErr) {
		t.Fatalf("ResendEmailVerificationForLogin = %v, want メールの誤り", err)
	}
}

// TestResend_ForLoginAccount は、ログインの画面からの送り直しで、利用者が居れば、パスワードが合い、確認が済んでいない
// ときだけ、目的 ACCOUNT_EMAIL のリンクを送り、ほかは「メールアドレスまたはパスワードが正しくありません。」で断ることを
// 確かめる。
func TestResend_ForLoginAccount(t *testing.T) {
	s, _, mailer := newEmailVerificationService(t, completionNow, nil)

	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, hash: hashOf(t, registerPhrase), version: -1})
	if err := s.ResendEmailVerificationForLogin(t.Context(), email, registerPhrase); err != nil {
		t.Fatalf("ResendEmailVerificationForLogin: %v", err)
	}
	claims, ok := s.readEmailVerificationToken(mailedToken(t, mailer, 0))
	if !ok || claims.SubjectID != id || claims.Purpose != purposeAccountEmail || claims.Email != email {
		t.Errorf("リンクの項目 = %+v, %v, want 利用者 %s の ACCOUNT_EMAIL", claims, ok, id)
	}

	rejected := []struct {
		name    string
		account testAccount
		phrase  string
	}{
		{"パスワードが違う", testAccount{hash: hashOf(t, registerPhrase)}, "Wrong0Pass!"},
		{"確認済み", testAccount{hash: hashOf(t, registerPhrase), verified: true}, registerPhrase},
		{"パスワードが無い", testAccount{}, registerPhrase},
	}
	for _, c := range rejected {
		t.Run(c.name, func(t *testing.T) {
			c.account.email = uniqueEmail()
			c.account.version = -1
			insertAccount(t, c.account)
			before := len(mailer.got)
			wantStatusError(t, s.ResendEmailVerificationForLogin(t.Context(), c.account.email, c.phrase), 400, MessageLoginFailed, "")
			if len(mailer.got) != before {
				t.Error("メールを送った")
			}
		})
	}
}

// TestResend_ForLoginWithoutAccount は、ログインの画面からの送り直しで、利用者が居なければ、登録を終えていないときも、
// 「メールアドレスまたはパスワードが正しくありません。」で断り、メールを送らないことを確かめる。
func TestResend_ForLoginWithoutAccount(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	requested, _ := requestRegistration(t, s, mailer)
	releaseRate(t, client, requested)
	previous := uniqueEmail()
	putPreviousRegistration(t, s, client, previous)
	for _, email := range []string{requested, previous, uniqueEmail()} {
		wantStatusError(t, s.ResendEmailVerificationForLogin(t.Context(), email, javaSamplePhrase), 400, MessageLoginFailed, "")
	}
	if len(mailer.got) != 1 {
		t.Errorf("送ったメール = %d 通, want 登録を求めたときの1通だけ", len(mailer.got))
	}
}
