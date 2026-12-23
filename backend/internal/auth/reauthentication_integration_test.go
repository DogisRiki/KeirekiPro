package auth

import (
	"errors"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

func mustReauthenticate(t *testing.T, s *Service, id uuid.UUID, version int64, scope reauthenticationScope) string {
	t.Helper()
	value, err := s.issueReauthentication(t.Context(), id, version, scope)
	if err != nil {
		t.Fatalf("issueReauthentication: %v", err)
	}
	return value
}

func providerUserRow(email string) userRow {
	return userRow{Email: someText(email), Username: someText("taro"), CreatedAt: oldStamp, UpdatedAt: oldStamp, EmailVerifiedAt: oldStamp}
}

// 足す利用者の世代の番号は3である。
func insertGoogleUser(t *testing.T, sub string, roles ...string) uuid.UUID {
	t.Helper()
	id := uuid.New()
	insertStoredUser(t, id, providerUserRow(uniqueEmail()), roles, []providerRow{{ID: uuid.New(), Name: "google", ProviderUserID: sub, CreatedAt: oldStamp, UpdatedAt: oldStamp}}, 3)
	return id
}

func wantReauthenticationRequired(t *testing.T, err error) {
	t.Helper()
	wantStatusError(t, err, 403, MessageReauthenticationRequired, "")
}

func wantPasswordError(t *testing.T, err error, message string) {
	t.Helper()
	var e *Error
	want := &Error{Status: 400, Message: MessageInvalidInput, Errors: map[string][]string{"password": {message}}}
	if !errors.As(err, &e) || !reflect.DeepEqual(e, want) {
		t.Errorf("誤り = %+v, want %+v", err, want)
	}
}

func wantReauthenticated(t *testing.T, s *Service, value string, id uuid.UUID) {
	t.Helper()
	if err := s.CheckReauthentication(t.Context(), sqlcgen.New(testPool), value, id); err != nil {
		t.Errorf("確かめ直した記録が使えない: %v", err)
	}
}

// TestCheckReauthentication は、確かめ直した記録が、本人の、今のログインの状態の、10分の間だけ使えることを確かめる。
func TestCheckReauthentication(t *testing.T) {
	s, client, _ := newLoginService(t)
	id, _ := insertPasskeyAccount(t, s, "USER")
	other, _ := insertPasskeyAccount(t, s, "USER")
	full := mustReauthenticate(t, s, id, 3, scopeFull)
	assertTTL(t, client, "reauthentication:"+full, 10*time.Minute)
	wantReauthenticated(t, s, full, id)

	broken := uuid.NewString()
	if err := client.Set(t.Context(), "reauthentication:"+broken, "{", time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	for name, value := range map[string]string{
		"値が無い": "", "記録が無い": uuid.NewString(), "記録を読めない": broken,
		"別の利用者の記録":     mustReauthenticate(t, s, other, 3, scopeFull),
		"前のログインの状態の記録": mustReauthenticate(t, s, id, 2, scopeFull),
		"ログインした直後の記録":  mustReauthenticate(t, s, id, 3, scopeLogin),
	} {
		t.Run(name, func(t *testing.T) {
			wantReauthenticationRequired(t, s.CheckReauthentication(t.Context(), sqlcgen.New(testPool), value, id))
		})
	}
	if err := s.ConsumeReauthentication(t.Context(), full); err != nil {
		t.Fatal(err)
	}
	wantReauthenticationRequired(t, s.CheckReauthentication(t.Context(), sqlcgen.New(testPool), full, id))
}

// TestReauthenticateWithPasskey は、登録済みのパスキーでの確かめ直しを確かめる。
func TestReauthenticateWithPasskey(t *testing.T) {
	ctx := t.Context()
	s, _, _ := newLoginService(t)
	id, k := insertPasskeyAccount(t, s, "USER")
	start := func(t *testing.T) PasskeyOptions {
		t.Helper()
		options, err := s.StartPasskeyReauthentication(ctx, id)
		if err != nil {
			t.Fatalf("StartPasskeyReauthentication: %v", err)
		}
		return options
	}
	options := start(t)
	if text := string(options.PublicKey); !strings.Contains(text, b64(k.id)) || !strings.Contains(text, `"userVerification":"required"`) {
		t.Errorf("ブラウザに渡す値 = %s, want 登録済みのパスキーと、本人の確かめの求め", text)
	}
	credential := k.sign(t, options.PublicKey)
	value, err := s.ReauthenticateWithPasskey(ctx, id, options.Ceremony, credential)
	if err != nil {
		t.Fatalf("ReauthenticateWithPasskey: %v", err)
	}
	wantReauthenticated(t, s, value, id)
	if !passkeysOf(t, id)[0].LastUsedAt.Valid {
		t.Error("最終利用日時を書いていない")
	}

	refused := func(t *testing.T, id uuid.UUID, ceremony string, credential []byte) {
		t.Helper()
		value, err := s.ReauthenticateWithPasskey(ctx, id, ceremony, credential)
		wantBusinessError(t, err, MessageReauthenticationFailed)
		if value != "" {
			t.Errorf("記録の値 = %q, want 空", value)
		}
	}
	t.Run("同じ応答の2回目", func(t *testing.T) { refused(t, id, options.Ceremony, credential) })
	t.Run("ログインのために始めた記録", func(t *testing.T) {
		o := startLogin(t, s)
		refused(t, id, o.Ceremony, k.sign(t, o.PublicKey))
	})
	t.Run("別の利用者の記録", func(t *testing.T) {
		other, _ := insertPasskeyAccount(t, s, "USER")
		o := start(t)
		refused(t, other, o.Ceremony, k.sign(t, o.PublicKey))
	})
	t.Run("別の利用者のパスキー", func(t *testing.T) {
		_, otherKey := insertPasskeyAccount(t, s, "USER")
		o := start(t)
		refused(t, id, o.Ceremony, otherKey.sign(t, o.PublicKey))
	})
	t.Run("端末が本人を確かめていない", func(t *testing.T) {
		o := start(t)
		k.unverified = true
		defer func() { k.unverified = false }()
		refused(t, id, o.Ceremony, k.sign(t, o.PublicKey))
	})
	t.Run("応答が JSON でない", func(t *testing.T) { refused(t, id, start(t).Ceremony, []byte("{")) })
	t.Run("パスキーの無い利用者", func(t *testing.T) {
		_, err := s.StartPasskeyReauthentication(ctx, insertGoogleUser(t, uuid.NewString()))
		wantBusinessError(t, err, MessageReauthenticationUnavailable)
	})
	t.Run("退会した利用者", func(t *testing.T) {
		gone, goneKey := insertPasskeyAccount(t, s, "USER")
		o, err := s.StartPasskeyReauthentication(ctx, gone)
		if err != nil {
			t.Fatal(err)
		}
		removeUser(t, gone)
		_, err = s.ReauthenticateWithPasskey(ctx, gone, o.Ceremony, goneKey.sign(t, o.PublicKey))
		wantClearSessionError(t, err, MessageInvalidAccess)
	})
}

// TestReauthenticateWithPassword は、2段階認証が無効な利用者のパスワードでの確かめ直しと、パスワードの誤りの回数の上限を確かめる。
func TestReauthenticateWithPassword(t *testing.T) {
	ctx := t.Context()
	s, client, mailer := newLoginService(t)
	id := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, javaSamplePhrase), verified: true, roles: []string{"USER"}, version: 3})
	key := reauthenticationFailuresKeyPrefix + id.String() + ":" + s.twoFactorPasswordCheck(storedPasswordHash(t, id))

	got, err := s.ReauthenticateWithPassword(ctx, id, javaSamplePhrase)
	if err != nil || got.TwoFactorChallenge != "" {
		t.Fatalf("ReauthenticateWithPassword = %+v, %v, want 確かめ直した記録だけ", got, err)
	}
	wantReauthenticated(t, s, got.Reauthentication, id)
	if n := rawValue(t, client, key); n != "" && n != "0" {
		t.Errorf("合ったあとの回数 = %s, want 0", n)
	}

	for i := range 20 {
		got, err := s.ReauthenticateWithPassword(ctx, id, "Wrong-Phrase-1")
		wantPasswordError(t, err, msgPhraseWrong)
		if got != (ReauthenticationResult{}) {
			t.Errorf("%d 回目の誤りの結果 = %+v, want 空", i+1, got)
		}
	}
	if n := rawValue(t, client, key); n != "20" {
		t.Errorf("誤ったあとの回数 = %s, want 20", n)
	}
	_, err = s.ReauthenticateWithPassword(ctx, id, javaSamplePhrase)
	wantPasswordError(t, err, MessagePhraseLocked)

	execSQL(t, `UPDATE users SET password = $2 WHERE id = $1::uuid`, id.String(), hashOf(t, "Changed-Phrase-2"))
	if got, err := s.ReauthenticateWithPassword(ctx, id, "Changed-Phrase-2"); err != nil || got.Reauthentication == "" {
		t.Errorf("変えたあとの ReauthenticateWithPassword = %+v, %v, want 確かめ直した記録", got, err)
	}
	if len(mailer.got) != 0 {
		t.Errorf("メールの送り出し = %d 回, want 0 回", len(mailer.got))
	}

	_, err = s.ReauthenticateWithPassword(ctx, insertGoogleUser(t, uuid.NewString()), javaSamplePhrase)
	wantBusinessError(t, err, MessageReauthenticationUnavailable)
	_, err = s.ReauthenticateWithPassword(ctx, uuid.New(), javaSamplePhrase)
	wantClearSessionError(t, err, MessageInvalidAccess)
}

// TestReauthenticateWithTwoFactorCode は、2段階認証が有効な利用者が、パスワードのあとに確認のコードも求められることを確かめる。
func TestReauthenticateWithTwoFactorCode(t *testing.T) {
	ctx := t.Context()
	newUser := func(t *testing.T, s *Service) (uuid.UUID, string) {
		t.Helper()
		id := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, javaSamplePhrase), twoFactor: true, verified: true, roles: []string{"USER"}, version: 3})
		got, err := s.ReauthenticateWithPassword(ctx, id, javaSamplePhrase)
		if err != nil || got.TwoFactorChallenge == "" || got.Reauthentication != "" {
			t.Fatalf("ReauthenticateWithPassword = %+v, %v, want 途中の値だけ", got, err)
		}
		return id, got.TwoFactorChallenge
	}
	t.Run("合ったコード", func(t *testing.T) {
		s, _, mailer := newLoginService(t)
		id, challenge := newUser(t, s)
		if len(mailer.got) != 1 {
			t.Errorf("メールの送り出し = %d 回, want 1 回", len(mailer.got))
		}
		value, err := s.ReauthenticateWithTwoFactorCode(ctx, id, challenge, twoFactorTestCode)
		if err != nil {
			t.Fatalf("ReauthenticateWithTwoFactorCode: %v", err)
		}
		wantReauthenticated(t, s, value, id)
	})
	t.Run("誤ったコード", func(t *testing.T) {
		s, _, _ := newLoginService(t)
		id, challenge := newUser(t, s)
		_, err := s.ReauthenticateWithTwoFactorCode(ctx, id, challenge, twoFactorWrongCode)
		wantBusinessError(t, err, MessageInvalidTwoFactorCode)
	})
	t.Run("別の利用者の途中の値", func(t *testing.T) {
		s, _, _ := newLoginService(t)
		owner, challenge := newUser(t, s)
		// パスワードの照らし合わせで断られないように、同じパスワードの利用者で確かめる
		other := insertAccount(t, testAccount{email: uniqueEmail(), hash: new(storedPasswordHash(t, owner)), twoFactor: true, verified: true, roles: []string{"USER"}, version: 3})
		_, err := s.ReauthenticateWithTwoFactorCode(ctx, other, challenge, twoFactorTestCode)
		wantBusinessError(t, err, MessageInvalidTwoFactorSession)
	})
	t.Run("途中でパスワードが変わった", func(t *testing.T) {
		s, _, _ := newLoginService(t)
		id, challenge := newUser(t, s)
		execSQL(t, `UPDATE users SET password = $2 WHERE id = $1::uuid`, id.String(), hashOf(t, "Changed-Phrase-2"))
		_, err := s.ReauthenticateWithTwoFactorCode(ctx, id, challenge, twoFactorTestCode)
		wantBusinessError(t, err, MessageInvalidTwoFactorSession)
	})
	t.Run("コードの誤りの上限", func(t *testing.T) {
		s, client, _ := newLoginService(t)
		id, challenge := newUser(t, s)
		u := twoFactorUser{id: id, hash: storedPasswordHash(t, id)}
		if err := client.Set(ctx, failuresKeyOf(s, u), "19", time.Hour).Err(); err != nil {
			t.Fatal(err)
		}
		_, err := s.ReauthenticateWithTwoFactorCode(ctx, id, challenge, twoFactorWrongCode)
		wantBusinessError(t, err, MessageReauthenticationLocked)
		_, err = s.ReauthenticateWithPassword(ctx, id, javaSamplePhrase)
		wantBusinessError(t, err, MessageReauthenticationLocked)
	})
	t.Run("途中で退会した", func(t *testing.T) {
		s, _, _ := newLoginService(t)
		id, challenge := newUser(t, s)
		removeUser(t, id)
		_, err := s.ReauthenticateWithTwoFactorCode(ctx, id, challenge, twoFactorTestCode)
		wantClearSessionError(t, err, MessageInvalidAccess)
	})
}

// TestOIDCReauthentication は、Google だけでログインする利用者が、つないだアカウントでログインし直すと、ログインの状態を
// 作り直さずに確かめ直した記録を受け取り、別のアカウントや失敗では受け取れないことを確かめる。
func TestOIDCReauthentication(t *testing.T) {
	s, client, _, f := newOIDCCallbackService(t, nil)
	sub := uuid.NewString()
	id := insertGoogleUser(t, sub, "USER")
	f.reply("/google/token", jsonReply(oidcGrantReply))
	finish := func(t *testing.T, purpose OIDCReauthenticationPurpose, account string) OIDCCallbackResult {
		t.Helper()
		start, err := s.StartOIDCReauthentication(t.Context(), id, "google", purpose, testCallbackURI)
		if err != nil {
			t.Fatalf("StartOIDCReauthentication: %v", err)
		}
		if !strings.HasSuffix(start.URL, "&prompt=select_account") {
			t.Errorf("移る先 = %q, want アカウントを選ばせる項目で終わる", start.URL)
		}
		assertTTL(t, client, "oidc:reauthentication:"+start.State, oidcSessionValidity)
		f.reply("/google/userinfo", jsonReply(googleUserInfo(account, uniqueEmail())))
		code := oidcCode
		got := s.HandleOIDCCallback(t.Context(), &code, &start.State, nil, start.BrowserValue, testCallbackURI)
		wantKeysRemoved(t, client, start.State)
		if keyExists(t, client, "oidc:reauthentication:"+start.State) {
			t.Error("確かめ直しの記録が残った")
		}
		if got.Session != (SessionTokens{}) {
			t.Errorf("ログインの状態の値 = %+v, want 空", got.Session)
		}
		return got
	}
	for _, c := range []struct {
		purpose OIDCReauthenticationPurpose
		path    string
	}{
		{OIDCReauthenticationPasskey, "/user?tab=login&reauthentication=passkey"},
		{OIDCReauthenticationEmail, "/user?reauthentication=email"},
	} {
		t.Run("同じアカウント/"+string(c.purpose), func(t *testing.T) {
			got := finish(t, c.purpose, sub)
			if want := s.deps.App.FrontendBaseURL + c.path; got.Location != want || got.Cause != nil {
				t.Errorf("移る先 = %q, 誤り = %v, want %q", got.Location, got.Cause, want)
			}
			wantReauthenticated(t, s, got.Reauthentication, id)
		})
	}
	wantFailedAt := func(t *testing.T, got OIDCCallbackResult, path string) {
		t.Helper()
		wantFailure(t, got, s.deps.App.FrontendBaseURL+path)
		if got.Reauthentication != "" {
			t.Errorf("記録の値 = %q, want 空", got.Reauthentication)
		}
	}
	wantFailed := func(t *testing.T, got OIDCCallbackResult) {
		t.Helper()
		wantFailedAt(t, got, "/user?tab=login&reauthentication=failed")
	}
	t.Run("違うアカウント", func(t *testing.T) {
		before := readStoredRows(t, id)
		got := finish(t, OIDCReauthenticationPasskey, uuid.NewString())
		wantFailed(t, got)
		if !errors.Is(got.Cause, errOIDCOtherAccount) {
			t.Errorf("誤り = %v, want %v", got.Cause, errOIDCOtherAccount)
		}
		wantRows(t, id, before)
	})
	t.Run("違うアカウント/メールアドレスの設定", func(t *testing.T) {
		wantFailedAt(t, finish(t, OIDCReauthenticationEmail, uuid.NewString()), "/user?reauthentication=failed")
	})
	t.Run("始めたブラウザではない", func(t *testing.T) {
		start, err := s.StartOIDCReauthentication(t.Context(), id, "google", OIDCReauthenticationPasskey, testCallbackURI)
		if err != nil {
			t.Fatal(err)
		}
		code := oidcCode
		wantFailed(t, s.HandleOIDCCallback(t.Context(), &code, &start.State, nil, "other", testCallbackURI))
	})
	t.Run("途中で退会した", func(t *testing.T) {
		gone := insertGoogleUser(t, uuid.NewString())
		start, err := s.StartOIDCReauthentication(t.Context(), gone, "google", OIDCReauthenticationPasskey, testCallbackURI)
		if err != nil {
			t.Fatal(err)
		}
		removeUser(t, gone)
		code := oidcCode
		wantFailed(t, s.HandleOIDCCallback(t.Context(), &code, &start.State, nil, start.BrowserValue, testCallbackURI))
	})
	t.Run("記録を読めない", func(t *testing.T) {
		state := putOIDCSession(t, s, "google")
		if err := client.Set(t.Context(), "oidc:reauthentication:"+state, "{", time.Minute).Err(); err != nil {
			t.Fatal(err)
		}
		wantFailure(t, callback(t, s, state), loginFailedURL(t))
	})
}

// TestStartOIDCReauthentication_Refuses は、もっと確かな方法がある利用者と、つないでいない連携先を断ることを確かめる。
func TestStartOIDCReauthentication_Refuses(t *testing.T) {
	s, _, _, _ := newOIDCCallbackService(t, nil)
	google := insertGoogleUser(t, uuid.NewString())
	withPasskey := insertGoogleUser(t, uuid.NewString())
	insertPasskeyRow(t, withPasskey)
	withPassword := insertGoogleUser(t, uuid.NewString())
	execSQL(t, `UPDATE users SET password = $2 WHERE id = $1::uuid`, withPassword.String(), hashOf(t, javaSamplePhrase))
	for _, tc := range []struct {
		name     string
		id       uuid.UUID
		provider string
	}{
		{"パスキーを持つ", withPasskey, "google"},
		{"パスワードを持つ", withPassword, "google"},
		{"つないでいない連携先", google, "github"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			_, err := s.StartOIDCReauthentication(t.Context(), tc.id, tc.provider, OIDCReauthenticationPasskey, testCallbackURI)
			wantBusinessError(t, err, MessageReauthenticationUnavailable)
		})
	}
	_, err := s.StartOIDCReauthentication(t.Context(), google, "google", "delete", testCallbackURI)
	wantBusinessError(t, err, MessageInvalidInput)
	_, err = s.StartOIDCReauthentication(t.Context(), uuid.New(), "google", OIDCReauthenticationPasskey, testCallbackURI)
	wantClearSessionError(t, err, MessageInvalidAccess)
}

// TestHandleOIDCCallback_ReauthenticationReadError は、確かめ直しの記録を読めないときに、ログインとして続けないことを確かめる。
func TestHandleOIDCCallback_ReauthenticationReadError(t *testing.T) {
	random, _, _ := oidcLoginRandom()
	s, client, _, f := newOIDCCallbackService(t, random)
	f.reply("/google/token", jsonReply(oidcGrantReply))
	f.reply("/google/userinfo", jsonReply(googleUserInfo(uuid.NewString(), uniqueEmail())))
	state := putOIDCSession(t, s, "google")
	// 文字列のはずのキーに一覧を置くと、記録を読めない
	if err := client.RPush(t.Context(), oidcReauthenticationKeyPrefix+state, "x").Err(); err != nil {
		t.Fatal(err)
	}
	wantFailure(t, callback(t, s, state), loginFailedURL(t))
	if n := len(f.received("/google/token")); n != 0 {
		t.Errorf("コードの交換 = %d 回, want 0 回", n)
	}
}
