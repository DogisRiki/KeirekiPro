package auth

import (
	"context"
	"errors"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/aws/aws-sdk-go-v2/service/ses"
	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

// uniqueEmail は、テストごとに違うメールアドレスを返す。
func uniqueEmail() string {
	return "pending-" + uuid.NewString() + "@example.com"
}

// requestRegistration は、新しいメールアドレスで登録を求め、そのメールアドレスと、mailer が受けた登録のリンクの値を返す。
func requestRegistration(t *testing.T, s *Service, mailer *fakeSES) (string, string) {
	t.Helper()
	email := uniqueEmail()
	before := len(mailer.got)
	if err := s.Register(t.Context(), email, nil); err != nil {
		t.Fatalf("Register: %v", err)
	}
	return email, mailedToken(t, mailer, before)
}

// putPreviousRegistration は、前の版が置いた形の、登録の途中の記録と今のリンクの記録を置き、前の版が送ったリンクの項目を返す。
func putPreviousRegistration(t *testing.T, s *Service, client redis.UniversalClient, email string) emailVerificationClaims {
	t.Helper()
	ctx := t.Context()
	id := uuid.New()
	value := `{"id":"` + id.String() + `","email":"` + email + `","passwordHash":"` + javaBcryptSample + `","username":"前の名前","createdAt":"2026-10-29T04:45:30.123456Z"}`
	if err := client.Set(ctx, "pending-registration:"+id.String(), value, 24*time.Hour).Err(); err != nil {
		t.Fatal(err)
	}
	if err := client.SAdd(ctx, "pending-registration:email:"+email, id.String()).Err(); err != nil {
		t.Fatal(err)
	}
	c := usableClaims(id, purposeRegistration, email)
	if err := client.Set(ctx, "email-verification:current:"+id.String(), c.JTI, 24*time.Hour).Err(); err != nil {
		t.Fatal(err)
	}
	return c
}

// tokenOf は、項目 c のリンクの値を作る。
func tokenOf(t *testing.T, s *Service, c emailVerificationClaims) string {
	t.Helper()
	token, err := s.issueEmailVerificationToken(c)
	if err != nil {
		t.Fatal(err)
	}
	return token
}

// completeRegistration は、リンクの値 token とユーザー名「山田<&>太郎」で登録を終えることを求め、結果の名前が want であることを確かめる。
func completeRegistration(t *testing.T, s *Service, token string, want emailVerificationResult) {
	t.Helper()
	got, err := s.CompleteRegistration(t.Context(), CompleteRegistrationInput{Token: token, Username: "山田<&>太郎", Password: registerPhrase})
	if err != nil || got != string(want) {
		t.Fatalf("CompleteRegistration = %q, %v, want %q", got, err, want)
	}
}

// wantNoAccount は、メールアドレス email の利用者が居ないことを確かめる。
func wantNoAccount(t *testing.T, s *Service, email string) {
	t.Helper()
	if a, found, err := s.findAccountByEmail(t.Context(), email); err != nil || found {
		t.Errorf("利用者 = %+v, %v, %v, want 居ない", a, found, err)
	}
}

// TestRegistration_Record は、登録の途中の記録が、メールアドレスごとに1つで、ID とリンクの jti だけを持つ JSON で、
// 24時間置かれることを確かめる。もう一度送ると、同じ ID のまま jti を書き換える。
func TestRegistration_Record(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	email, token := requestRegistration(t, s, mailer)
	key := "registration-request:" + email
	first, ok := s.readEmailVerificationToken(token)
	if !ok {
		t.Fatal("送ったリンクの値を読めない")
	}
	if got, want := rawValue(t, client, key), `{"id":"`+first.SubjectID.String()+`","jti":"`+first.JTI+`"}`; got != want {
		t.Errorf("記録の値 = %s, want %s", got, want)
	}
	assertTTL(t, client, key, 24*time.Hour)

	releaseRate(t, client, email)
	if err := client.Expire(t.Context(), key, time.Hour).Err(); err != nil {
		t.Fatal(err)
	}
	if err := s.Register(t.Context(), email, nil); err != nil {
		t.Fatalf("2回目の Register: %v", err)
	}
	second, ok := s.readEmailVerificationToken(mailedToken(t, mailer, 1))
	if !ok || second.SubjectID != first.SubjectID || second.JTI == first.JTI {
		t.Fatalf("2回目のリンクの項目 = %+v, want ID が同じで jti が違う(1回目 %+v)", second, first)
	}
	if got, want := rawValue(t, client, key), `{"id":"`+second.SubjectID.String()+`","jti":"`+second.JTI+`"}`; got != want {
		t.Errorf("2回目の記録の値 = %s, want %s", got, want)
	}
	assertTTL(t, client, key, 24*time.Hour)
}

// TestRegistration_AdminMailOptOut は、登録を求めた要求の adminMailOptIn が偽のときだけ、登録の途中の記録に
// adminMailOptOut を書き、その記録で登録を終えた利用者が、重要な連絡でないメールを止める設定になることを確かめる(要件9.1)。
func TestRegistration_AdminMailOptOut(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	optIn := func(v bool) *bool { return &v }

	t.Run("adminMailOptIn が偽なら記録に adminMailOptOut を書き、真か無いときは書かない", func(t *testing.T) {
		for _, tc := range []struct {
			name   string
			optIn  *bool
			suffix string
		}{
			{"無い", nil, `}`},
			{"真", optIn(true), `}`},
			{"偽", optIn(false), `,"adminMailOptOut":true}`},
		} {
			email := uniqueEmail()
			if err := s.Register(t.Context(), email, tc.optIn); err != nil {
				t.Fatalf("%s: Register: %v", tc.name, err)
			}
			c, ok := s.readEmailVerificationToken(mailedToken(t, mailer, len(mailer.got)-1))
			if !ok {
				t.Fatalf("%s: 送ったリンクの値を読めない", tc.name)
			}
			want := `{"id":"` + c.SubjectID.String() + `","jti":"` + c.JTI + `"` + tc.suffix
			if got := rawValue(t, client, "registration-request:"+email); got != want {
				t.Errorf("%s: 記録の値 = %s, want %s", tc.name, got, want)
			}
		}
	})

	t.Run("もう一度登録を求めると、記録を受け取る設定にだけ変え、止める設定には変えない", func(t *testing.T) {
		for _, tc := range []struct {
			name  string
			steps []*bool
			want  []bool
		}{
			{"偽のあとに偽、真、偽、無い", []*bool{optIn(false), optIn(false), optIn(true), optIn(false), nil}, []bool{true, true, false, false, false}},
			{"偽のあとに無い", []*bool{optIn(false), nil}, []bool{true, false}},
			{"真のあとに偽", []*bool{optIn(true), optIn(false)}, []bool{false, false}},
		} {
			email := uniqueEmail()
			key := "registration-request:" + email
			for i, v := range tc.steps {
				releaseRate(t, client, email)
				if err := s.Register(t.Context(), email, v); err != nil {
					t.Fatalf("%s: %d回目の Register: %v", tc.name, i+1, err)
				}
				if got := strings.Contains(rawValue(t, client, key), `"adminMailOptOut":true`); got != tc.want[i] {
					t.Errorf("%s: %d回目の記録に adminMailOptOut があるか = %v, want %v", tc.name, i+1, got, tc.want[i])
				}
			}
		}
	})

	t.Run("期限の切れたリンクから送り直しても、記録の adminMailOptOut を残す", func(t *testing.T) {
		email := uniqueEmail()
		if err := s.Register(t.Context(), email, optIn(false)); err != nil {
			t.Fatalf("Register: %v", err)
		}
		token := mailedToken(t, mailer, len(mailer.got)-1)
		later, _, _ := newEmailVerificationService(t, completionNow.Add(25*time.Hour), nil)
		releaseRate(t, client, email)
		if err := later.ResendEmailVerification(t.Context(), token); err != nil {
			t.Fatalf("ResendEmailVerification: %v", err)
		}
		if got := rawValue(t, client, "registration-request:"+email); !strings.Contains(got, `"adminMailOptOut":true`) {
			t.Errorf("送り直したあとの記録の値 = %s, want adminMailOptOut が真", got)
		}
	})

	t.Run("偽で登録を終えると止める設定の利用者になる", func(t *testing.T) {
		for _, tc := range []struct {
			name  string
			optIn *bool
			want  bool
		}{
			{"偽", optIn(false), false},
			{"真", optIn(true), true},
			{"無い", nil, true},
		} {
			if err := s.Register(t.Context(), uniqueEmail(), tc.optIn); err != nil {
				t.Fatalf("%s: Register: %v", tc.name, err)
			}
			token := mailedToken(t, mailer, len(mailer.got)-1)
			completeRegistration(t, s, token, resultVerified)
			c, _ := s.readEmailVerificationToken(token)
			if got := adminMailOptInOf(t, c.SubjectID); got != tc.want {
				t.Errorf("%s: admin_mail_opt_in = %v, want %v", tc.name, got, tc.want)
			}
		}
	})
}

// TestRegistration_UnreadableRecord は、JSON として読めない記録と ID の無い記録を、無い記録として扱い、
// もう一度登録を求めると新しい記録に置き換えることを確かめる。
func TestRegistration_UnreadableRecord(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	for _, value := range []string{``, `null`, `{`, `[1]`, `{"jti":"x"}`, `{"id":"zz","jti":"x"}`, `{"id":"00000000-0000-0000-0000-000000000000","jti":"x"}`} {
		email := uniqueEmail()
		if err := client.Set(t.Context(), "registration-request:"+email, value, time.Minute).Err(); err != nil {
			t.Fatal(err)
		}
		if r, found, err := s.findRegistrationRequest(t.Context(), email); err != nil || found {
			t.Errorf("値 %q の記録 = %+v, %v, %v, want 無い", value, r, found, err)
		}
		before := len(mailer.got)
		if err := s.Register(t.Context(), email, nil); err != nil {
			t.Fatalf("Register: %v", err)
		}
		completeRegistration(t, s, mailedToken(t, mailer, before), resultVerified)
	}
}

// TestRegistration_ClassifyLink は、登録のリンクを分類する順と条件を確かめる。どの場合も、分類は記録を変えない。
func TestRegistration_ClassifyLink(t *testing.T) {
	ctx := t.Context()
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	latest := func(t *testing.T, email string) emailVerificationClaims {
		if err := s.Register(ctx, email, nil); err != nil {
			t.Fatal(err)
		}
		c, ok := s.readEmailVerificationToken(mailedToken(t, mailer, len(mailer.got)-1))
		if !ok {
			t.Fatal("送ったリンクの値を読めない")
		}
		return c
	}
	previous := func(t *testing.T, email string) emailVerificationClaims {
		return putPreviousRegistration(t, s, client, email)
	}
	account := func(t *testing.T, email string, verified bool) {
		insertAccount(t, testAccount{email: email, verified: verified, version: -1})
	}
	for _, tc := range []struct {
		name string
		link func(t *testing.T, email string) emailVerificationClaims
		want emailVerificationResult
	}{
		{"いちばん新しいリンクを使える", latest, linkUsable},
		{"期限の1ナノ秒前のリンクを使える", func(t *testing.T, email string) emailVerificationClaims {
			c := latest(t, email)
			c.LinkExpiresAt = completionNow.Add(time.Nanosecond)
			return c
		}, linkUsable},
		{"期限ちょうどのリンクは EXPIRED", func(t *testing.T, email string) emailVerificationClaims {
			c := latest(t, email)
			c.LinkExpiresAt = completionNow
			return c
		}, resultExpired},
		{"前に送ったリンクは EXPIRED", func(t *testing.T, email string) emailVerificationClaims {
			c := latest(t, email)
			releaseRate(t, client, email)
			latest(t, email)
			return c
		}, resultExpired},
		{"途中の記録が無ければ REGISTRATION_GONE", func(_ *testing.T, email string) emailVerificationClaims {
			return usableClaims(uuid.New(), purposeRegistration, email)
		}, resultRegistrationGone},
		{"途中の記録の ID が違えば REGISTRATION_GONE", func(t *testing.T, email string) emailVerificationClaims {
			c := latest(t, email)
			c.SubjectID = uuid.New()
			return c
		}, resultRegistrationGone},
		{"途中の記録が無ければ、利用者が居ても REGISTRATION_GONE", func(t *testing.T, email string) emailVerificationClaims {
			account(t, email, true)
			return usableClaims(uuid.New(), purposeRegistration, email)
		}, resultRegistrationGone},
		{"同じメールアドレスの確認済みの利用者が居れば EMAIL_TAKEN", func(t *testing.T, email string) emailVerificationClaims {
			c := latest(t, email)
			account(t, email, true)
			return c
		}, resultEmailTaken},
		{"同じメールアドレスの確認前の利用者が居れば EMAIL_TAKEN", func(t *testing.T, email string) emailVerificationClaims {
			c := latest(t, email)
			account(t, email, false)
			return c
		}, resultEmailTaken},
		{"前の版のリンクを使える", previous, linkUsable},
		{"期限ちょうどの前の版のリンクは EXPIRED", func(t *testing.T, email string) emailVerificationClaims {
			c := previous(t, email)
			c.LinkExpiresAt = completionNow
			return c
		}, resultExpired},
		{"今のリンクでない前の版のリンクは EXPIRED", func(t *testing.T, email string) emailVerificationClaims {
			c := previous(t, email)
			c.JTI = uuid.NewString()
			return c
		}, resultExpired},
		{"今の版で登録を求めたあとの、前の版のリンクは EXPIRED", func(t *testing.T, email string) emailVerificationClaims {
			c := previous(t, email)
			latest(t, email)
			return c
		}, resultExpired},
		{"同じメールアドレスの利用者が居る前の版のリンクは EMAIL_TAKEN", func(t *testing.T, email string) emailVerificationClaims {
			c := previous(t, email)
			account(t, email, true)
			return c
		}, resultEmailTaken},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := tc.link(t, uniqueEmail())
			for range 2 {
				if got, err := s.classifyEmailVerificationLink(ctx, c); err != nil || got != tc.want {
					t.Errorf("classifyEmailVerificationLink = %q, %v, want %q", got, err, tc.want)
				}
			}
		})
	}
}

// TestRegistration_OpenLinkRepeatedly は、登録のリンクを何回開いても、REGISTRATION_READY を返してアカウントを作らず、
// そのあとの送信でアカウントを1つ作って登録の完了のメールを送り、途中の記録を消すことを確かめる。
// 登録を終えたあとに同じリンクを使うと、ALREADY_VERIFIED になる。
func TestRegistration_OpenLinkRepeatedly(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	email, token := requestRegistration(t, s, mailer)
	c, _ := s.readEmailVerificationToken(token)
	for range 3 {
		if got, err := s.VerifyEmail(t.Context(), token); err != nil || got != (VerifyEmailResult{Result: "REGISTRATION_READY"}) {
			t.Fatalf("VerifyEmail = %+v, %v, want REGISTRATION_READY", got, err)
		}
		wantNoAccount(t, s, email)
	}

	completeRegistration(t, s, token, resultVerified)
	got := readStoredRows(t, c.SubjectID)
	hash := got.User.Password.String
	if !strings.HasPrefix(hash, "$2a$10$") || bcrypt.CompareHashAndPassword([]byte(hash), []byte(registerPhrase)) != nil {
		t.Errorf("ハッシュ %q が、強さ10の $2a$ の、入力したパスワードのハッシュでない", hash)
	}
	now := dbWallClock(completionNow)
	wantRows(t, c.SubjectID, storedRows{
		Found: true,
		User: userRow{
			Email:           someText(email),
			Password:        someText(hash),
			Username:        someText("山田<&>太郎"),
			CreatedAt:       now,
			UpdatedAt:       now,
			EmailVerifiedAt: now,
		},
		Roles:      []string{"USER"},
		Providers:  []providerRow{},
		HasVersion: true,
		Version:    0,
		VersionAt:  now.Time,
	})
	m := userRegisteredMail(s.deps.App, "山田<&>太郎")
	body, err := renderMail(s.deps.MailTemplates, m)
	if err != nil {
		t.Fatal(err)
	}
	if len(mailer.got) != 2 {
		t.Fatalf("SendEmail の呼び出し = %d 回, want 確認のメールと登録の完了のメールの2回", len(mailer.got))
	}
	in := mailer.got[1]
	if !slices.Equal(in.Destination.ToAddresses, []string{email}) || deref(in.Message.Subject.Data) != m.subject || deref(in.Message.Body.Text.Data) != body {
		t.Errorf("メール = %v %q %q, want %v %q %q", in.Destination.ToAddresses, deref(in.Message.Subject.Data), deref(in.Message.Body.Text.Data), email, m.subject, body)
	}
	if keyExists(t, client, "registration-request:"+email) {
		t.Error("登録の途中の記録が残った")
	}

	completeRegistration(t, s, token, resultAlreadyVerified)
	if got, err := s.VerifyEmail(t.Context(), token); err != nil || got != (VerifyEmailResult{Result: "ALREADY_VERIFIED"}) {
		t.Errorf("登録のあとの VerifyEmail = %+v, %v, want ALREADY_VERIFIED", got, err)
	}
}

// TestRegistration_CompleteRejects は、使えないリンクの送信が、アカウントを作らずに、理由の名前を返すことを確かめる。
func TestRegistration_CompleteRejects(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)

	t.Run("読めないリンクとほかの目的のリンクは INVALID", func(t *testing.T) {
		email := uniqueEmail()
		id := insertAccount(t, testAccount{email: email, version: -1})
		before := readStoredRows(t, id)
		completeRegistration(t, s, "not-a-token", resultInvalid)
		for _, purpose := range []emailVerificationPurpose{purposeAccountEmail, purposePendingEmail, purposePasswordReset} {
			completeRegistration(t, s, tokenOf(t, s, usableClaims(id, purpose, email)), resultInvalid)
		}
		wantRows(t, id, before)
	})
	t.Run("前に送ったリンクは EXPIRED で、新しいリンクは使える", func(t *testing.T) {
		email, first := requestRegistration(t, s, mailer)
		releaseRate(t, client, email)
		if err := s.Register(t.Context(), email, nil); err != nil {
			t.Fatalf("2回目の Register: %v", err)
		}
		second := mailedToken(t, mailer, len(mailer.got)-1)
		completeRegistration(t, s, first, resultExpired)
		wantNoAccount(t, s, email)
		completeRegistration(t, s, second, resultVerified)
	})
	t.Run("期限の切れたリンクは EXPIRED", func(t *testing.T) {
		email, token := requestRegistration(t, s, mailer)
		later, _, _ := newEmailVerificationService(t, completionNow.Add(25*time.Hour), nil)
		completeRegistration(t, later, token, resultExpired)
		wantNoAccount(t, s, email)
	})
	t.Run("途中の記録が無ければ REGISTRATION_GONE", func(t *testing.T) {
		email := uniqueEmail()
		completeRegistration(t, s, tokenOf(t, s, usableClaims(uuid.New(), purposeRegistration, email)), resultRegistrationGone)
		wantNoAccount(t, s, email)
	})
	t.Run("ほかの利用者が先にメールアドレスを使っていれば EMAIL_TAKEN で、その利用者を変えない", func(t *testing.T) {
		email, token := requestRegistration(t, s, mailer)
		id := insertAccount(t, testAccount{email: email, hash: hashOf(t, "Other0Pass!"), verified: true, version: -1})
		before := readStoredRows(t, id)
		completeRegistration(t, s, token, resultEmailTaken)
		wantRows(t, id, before)
	})
}

// TestRegistration_MailFailureKeepsLink は、登録の完了のメールを送れなければ、足した行をすべて取り消して誤りを返し、
// 同じリンクでもう一度登録を終えられることを確かめる。
func TestRegistration_MailFailureKeepsLink(t *testing.T) {
	s, _, mailer := newEmailVerificationService(t, completionNow, nil)
	email, token := requestRegistration(t, s, mailer)
	c, _ := s.readEmailVerificationToken(token)
	mailer.err = errors.New("SES を使えない")
	got, err := s.CompleteRegistration(t.Context(), CompleteRegistrationInput{Token: token, Username: "taro", Password: registerPhrase})
	if !errors.Is(err, mailer.err) {
		t.Fatalf("CompleteRegistration = %q, %v, want メールの誤り", got, err)
	}
	wantRows(t, c.SubjectID, noRows)
	wantNoAccount(t, s, email)
	mailer.err = nil
	completeRegistration(t, s, token, resultVerified)
}

// TestRegistration_PreviousLink は、前の版が送ったリンクでも、入力したユーザー名とパスワードで登録を終えられ、
// 前の版の記録の中身を使わずに、その記録を消すことを確かめる。
func TestRegistration_PreviousLink(t *testing.T) {
	s, client, _ := newEmailVerificationService(t, completionNow, nil)
	email := uniqueEmail()
	c := putPreviousRegistration(t, s, client, email)
	token := tokenOf(t, s, c)
	for range 2 {
		if got, err := s.VerifyEmail(t.Context(), token); err != nil || got != (VerifyEmailResult{Result: "REGISTRATION_READY"}) {
			t.Fatalf("VerifyEmail = %+v, %v, want REGISTRATION_READY", got, err)
		}
	}
	wantNoAccount(t, s, email)
	completeRegistration(t, s, token, resultVerified)
	rows := readStoredRows(t, c.SubjectID)
	if rows.User.Username.String != "山田<&>太郎" || bcrypt.CompareHashAndPassword([]byte(rows.User.Password.String), []byte(registerPhrase)) != nil {
		t.Errorf("利用者の行 = %+v, want 入力したユーザー名とパスワード", rows.User)
	}
	for _, key := range []string{"pending-registration:" + c.SubjectID.String(), "pending-registration:email:" + email, "email-verification:current:" + c.SubjectID.String()} {
		if keyExists(t, client, key) {
			t.Errorf("%s が残った", key)
		}
	}
	completeRegistration(t, s, token, resultAlreadyVerified)
}

// TestRegistration_ResendFromPreviousLink は、期限の切れた前の版のリンクから送り直すと、今の版の登録のリンクが届いて、
// そのリンクで登録を終えられることを確かめる。
func TestRegistration_ResendFromPreviousLink(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	email := uniqueEmail()
	c := putPreviousRegistration(t, s, client, email)
	c.LinkExpiresAt = completionNow
	if err := s.ResendEmailVerification(t.Context(), tokenOf(t, s, c)); err != nil {
		t.Fatalf("ResendEmailVerification: %v", err)
	}
	completeRegistration(t, s, mailedToken(t, mailer, 0), resultVerified)
}

// TestRegistration_ConcurrentComplete は、同じリンクの送信が同時に2つ届いても、アカウントを1つだけ作り、
// 片方が VERIFIED で、もう片方が ALREADY_VERIFIED になることを確かめる。
func TestRegistration_ConcurrentComplete(t *testing.T) {
	s, _, _ := newEmailVerificationService(t, completionNow, nil)
	mailer := &lockedSES{}
	s.deps.SES = mailer
	email := uniqueEmail()
	if err := s.Register(t.Context(), email, nil); err != nil {
		t.Fatalf("Register: %v", err)
	}
	token := mailedToken(t, &mailer.fakeSES, 0)
	type outcome struct {
		result string
		err    error
	}
	outcomes := make(chan outcome, 2)
	for range 2 {
		go func() {
			result, err := s.CompleteRegistration(t.Context(), CompleteRegistrationInput{Token: token, Username: "taro", Password: registerPhrase})
			outcomes <- outcome{result, err}
		}()
	}
	var results []string
	for range 2 {
		o := <-outcomes
		if o.err != nil {
			t.Errorf("CompleteRegistration: %v", o.err)
		}
		results = append(results, o.result)
	}
	slices.Sort(results)
	if !slices.Equal(results, []string{"ALREADY_VERIFIED", "VERIFIED"}) {
		t.Errorf("結果 = %v, want ALREADY_VERIFIED と VERIFIED が1つずつ", results)
	}
	if len(mailer.got) != 2 {
		t.Errorf("SendEmail の呼び出し = %d 回, want 確認のメールと登録の完了のメールの2回", len(mailer.got))
	}
}

// lockedSES は、同時に呼べる偽の SES のクライアントである。
type lockedSES struct {
	mu sync.Mutex
	fakeSES
}

func (f *lockedSES) SendEmail(ctx context.Context, in *ses.SendEmailInput, opts ...func(*ses.Options)) (*ses.SendEmailOutput, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.fakeSES.SendEmail(ctx, in, opts...)
}

// TestRegistration_AlreadyCreated は、利用者を足すところで、同じリンクの別の処理が先に利用者を作っていたとき、
// ALREADY_VERIFIED を返し、行を変えないことを確かめる。
func TestRegistration_AlreadyCreated(t *testing.T) {
	s, _, mailer := newEmailVerificationService(t, completionNow, nil)
	_, token := requestRegistration(t, s, mailer)
	c, _ := s.readEmailVerificationToken(token)
	for i, want := range []emailVerificationResult{resultVerified, resultAlreadyVerified} {
		got, err := s.createRegisteredUser(t.Context(), c, "taro"+strconv.Itoa(i), javaBcryptSample)
		if err != nil || got != want {
			t.Errorf("%d回目の createRegisteredUser = %q, %v, want %q", i+1, got, err, want)
		}
	}
	if got := readStoredRows(t, c.SubjectID).User.Username.String; got != "taro0" {
		t.Errorf("ユーザー名 = %q, want 先に作った利用者の taro0", got)
	}
}

// TestRegistration_EmailTakenOnCreate は、利用者を足すところで一意の制約に当たったとき、EMAIL_TAKEN を返し、行と登録の途中の
// 記録を変えないことを確かめる。分類のあとで、ほかの利用者がメールアドレスを使い始めたときに当たる。
func TestRegistration_EmailTakenOnCreate(t *testing.T) {
	for _, tc := range []struct {
		name             string
		sameID, verified bool
		// otherEmail が真なら、足す利用者のメールアドレスを、リンクと違うものにする
		otherEmail bool
	}{
		{name: "ほかの利用者が確認済みのメールアドレスに使っている", verified: true},
		{name: "ほかの利用者が確認前のメールアドレスに使っている"},
		{name: "同じ ID の確認前の利用者が居る", sameID: true},
		{name: "同じ ID の確認済みの利用者のメールアドレスが違う", sameID: true, verified: true, otherEmail: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s, client, mailer := newEmailVerificationService(t, completionNow, nil)
			email, token := requestRegistration(t, s, mailer)
			c, _ := s.readEmailVerificationToken(token)
			id, userEmail := uuid.New(), email
			if tc.sameID {
				id = c.SubjectID
			}
			if tc.otherEmail {
				userEmail = uniqueEmail()
			}
			u := userRow{Email: someText(userEmail), Password: someText(javaBcryptSample), CreatedAt: oldStamp, UpdatedAt: oldStamp}
			if tc.verified {
				u.EmailVerifiedAt = oldStamp
			}
			insertStoredUser(t, id, u, []string{"USER"}, nil, 3)
			before := readStoredRows(t, id)
			if got, err := s.createRegisteredUser(t.Context(), c, "taro", javaBcryptSample); err != nil || got != resultEmailTaken {
				t.Errorf("createRegisteredUser = %q, %v, want %q", got, err, resultEmailTaken)
			}
			wantRows(t, id, before)
			if !tc.sameID {
				wantRows(t, c.SubjectID, noRows)
			}
			if !keyExists(t, client, "registration-request:"+email) {
				t.Error("登録の途中の記録が消えた")
			}
			if len(mailer.got) != 1 {
				t.Errorf("SendEmail の呼び出し = %d 回, want 確認のメールの1回", len(mailer.got))
			}
		})
	}
}

// TestRegistration_RedisErrors は、Redis の誤りを包んで返すことを確かめる。
func TestRegistration_RedisErrors(t *testing.T) {
	ctx := t.Context()
	s, _, _ := newEmailVerificationService(t, completionNow, nil)
	closed := redisstore.New(redisstore.Options{Addr: testRedisAddr})
	if err := closed.Close(); err != nil {
		t.Fatal(err)
	}
	s.deps.Redis = closed
	email := uniqueEmail()
	c := usableClaims(uuid.New(), purposeRegistration, email)
	checks := map[string]error{
		"Register": s.Register(ctx, email, nil),
		"delete":   s.deleteRegistrationRequests(ctx, c),
	}
	_, _, checks["find"] = s.findRegistrationRequest(ctx, email)
	_, checks["classify"] = s.classifyEmailVerificationLink(ctx, c)
	_, checks["complete"] = s.CompleteRegistration(ctx, CompleteRegistrationInput{Token: tokenOf(t, s, c), Username: "taro", Password: registerPhrase})
	for name, err := range checks {
		if !errors.Is(err, redis.ErrClosed) {
			t.Errorf("%s の誤り = %v, want redis.ErrClosed を包む", name, err)
		}
	}
}
