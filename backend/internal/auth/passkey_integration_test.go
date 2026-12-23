package auth

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/redis/go-redis/v9"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

func insertPasskeyAccount(t *testing.T, s *Service, roles ...string) (uuid.UUID, *softKey) {
	t.Helper()
	id := insertAccount(t, testAccount{email: uniqueEmail(), verified: true, roles: roles, version: 3})
	return id, addSoftKey(t, s, id)
}

func startLogin(t *testing.T, s *Service) PasskeyOptions {
	t.Helper()
	options, err := s.StartPasskeyLogin(t.Context())
	if err != nil {
		t.Fatalf("StartPasskeyLogin: %v", err)
	}
	return options
}

func passkeyLogin(t *testing.T, s *Service, k *softKey) (SessionTokens, error) {
	t.Helper()
	options := startLogin(t, s)
	return s.LoginWithPasskey(t.Context(), options.Ceremony, k.sign(t, options.PublicKey))
}

func challengeOf(t *testing.T, options PasskeyOptions) string {
	t.Helper()
	var o struct {
		Challenge string `json:"challenge"`
	}
	if err := json.Unmarshal(options.PublicKey, &o); err != nil || o.Challenge == "" {
		t.Fatalf("チャレンジを読めない: %v", err)
	}
	return o.Challenge
}

// redisWrites は、値を読むだけの命令と接続の命令を除いて、Redis に送った命令を数える。
type redisWrites struct{ count int }

func (w *redisWrites) DialHook(next redis.DialHook) redis.DialHook { return next }

func (w *redisWrites) ProcessHook(next redis.ProcessHook) redis.ProcessHook {
	return func(ctx context.Context, cmd redis.Cmder) error {
		w.add(cmd)
		return next(ctx, cmd)
	}
}

func (w *redisWrites) ProcessPipelineHook(next redis.ProcessPipelineHook) redis.ProcessPipelineHook {
	return func(ctx context.Context, cmds []redis.Cmder) error {
		w.add(cmds...)
		return next(ctx, cmds)
	}
}

func (w *redisWrites) add(cmds ...redis.Cmder) {
	for _, cmd := range cmds {
		if !slices.Contains([]string{"get", "exists", "ttl", "hello", "client"}, cmd.Name()) {
			w.count++
		}
	}
}

func usableRegistrationLink(t *testing.T, s *Service, mailer *fakeSES) string {
	t.Helper()
	if err := s.Register(t.Context(), uniqueEmail(), nil); err != nil {
		t.Fatalf("Register: %v", err)
	}
	return mailedToken(t, mailer, 0)
}

func captureLog(s *Service) *bytes.Buffer {
	var log bytes.Buffer
	s.deps.Logger = slog.New(slog.NewJSONHandler(&log, nil))
	return &log
}

// TestLoginWithPasskey_Success は、パスキーのログインが、確認のコードを求めずにログインの状態の値を返し、
// 署名の回数と最終利用日時を書き、使い終えたチャレンジを5分残すことを、一般の利用者と管理者で確かめる。
func TestLoginWithPasskey_Success(t *testing.T) {
	for _, roles := range [][]string{{"USER"}, {"ADMIN"}} {
		t.Run(roles[0], func(t *testing.T) {
			s, client, mailer := newLoginService(t)
			id, k := insertPasskeyAccount(t, s, roles...)
			k.count = 7
			options := startLogin(t, s)
			tokens, err := s.LoginWithPasskey(t.Context(), options.Ceremony, k.sign(t, options.PublicKey))
			if err != nil {
				t.Fatalf("LoginWithPasskey: %v", err)
			}
			wantSession(t, s, tokens, id, roles, 3)
			if len(mailer.got) != 0 {
				t.Errorf("メールの送り出し = %d 回, want 0 回", len(mailer.got))
			}
			assertTTL(t, client, "passkey-ceremony-used:"+challengeOf(t, options), 5*time.Minute)
			if row := passkeysOf(t, id)[0]; row.SignCount != 7 || !row.LastUsedAt.Valid {
				t.Errorf("使ったあとの行の回数 = %d, 最終利用日時 = %v, want 7 と値がある", row.SignCount, row.LastUsedAt)
			}
		})
	}
}

// TestLoginWithPasskey_RedisDown は、使い終えたチャレンジを Redis に残せないときに、ログインを通さないことを確かめる。
func TestLoginWithPasskey_RedisDown(t *testing.T) {
	s, client, _ := newLoginService(t)
	_, k := insertPasskeyAccount(t, s, "USER")
	options := startLogin(t, s)
	if err := client.Close(); err != nil {
		t.Fatal(err)
	}
	tokens, err := s.LoginWithPasskey(t.Context(), options.Ceremony, k.sign(t, options.PublicKey))
	var refused *Error
	if err == nil || errors.As(err, &refused) || tokens != (SessionTokens{}) {
		t.Errorf("LoginWithPasskey = %+v, %v, want 空と、*Error でない誤り", tokens, err)
	}
}

// TestPasskeyCeremony_WithoutLogin は、ログインしていない人が始められるやり取りが、始めるだけでは Redis に何も書かず、
// Cookie に入る長さの記録を返すことを確かめる。
func TestPasskeyCeremony_WithoutLogin(t *testing.T) {
	s, client, mailer := newLoginService(t)
	id, _ := insertPasskeyAccount(t, s, "USER")
	token := mustEnroll(t, s, id, 3, enrollmentRecovery)
	registrationLink := usableRegistrationLink(t, s, mailer)
	writes := &redisWrites{}
	client.AddHook(writes)
	for name, start := range map[string]func() (PasskeyOptions, error){
		"ログイン":  func() (PasskeyOptions, error) { return s.StartPasskeyLogin(t.Context()) },
		"登録し直し": func() (PasskeyOptions, error) { return s.StartPasskeyEnrollment(t.Context(), token) },
		"新規の登録": func() (PasskeyOptions, error) {
			o, _, err := s.StartRegistrationPasskey(t.Context(), registrationLink, "taro")
			return o, err
		},
	} {
		t.Run(name, func(t *testing.T) {
			writes.count = 0
			options, err := start()
			if err != nil {
				t.Fatal(err)
			}
			if writes.count != 0 {
				t.Errorf("Redis に書いた回数 = %d, want 0", writes.count)
			}
			// ブラウザが1つの Cookie に入れられるのは、名前と値と属性を合わせて 4096 バイトまでである。
			if cookie := PasskeyCeremonyCookie(options.Ceremony, true, time.Now()); options.Ceremony == "" || len(cookie) > 4096 {
				t.Errorf("Cookie の長さ = %d, want 1 から 4096", len(cookie))
			}
		})
	}
}

// TestTakePasskeyCeremony_OtherKind は、ある使い道で始めた署名つきの記録を、別の使い道では読まないことを確かめる。
func TestTakePasskeyCeremony_OtherKind(t *testing.T) {
	s, _, _ := newLoginService(t)
	kinds := []passkeyCeremonyKind{ceremonyRegistration, ceremonyEnrollment, ceremonyLogin}
	for _, started := range kinds {
		options, err := s.storePasskeyCeremony(t.Context(), passkeyCeremony{Kind: started}, nil)
		if err != nil {
			t.Fatal(err)
		}
		for _, used := range kinds {
			if _, ok, err := s.takePasskeyCeremony(t.Context(), options.Ceremony, used); err != nil || ok != (started == used) {
				t.Errorf("%s で始めた記録を %s で読んだ結果 = %v, %v, want %v, nil", started, used, ok, err, started == used)
			}
		}
	}
}

// TestStartPasskeyLogin_Options は、だれのパスキーかを決めずに始め、端末に本人の確かめを求めることを確かめる。
func TestStartPasskeyLogin_Options(t *testing.T) {
	s, _, _ := newLoginService(t)
	var got map[string]any
	if err := json.Unmarshal(startLogin(t, s).PublicKey, &got); err != nil {
		t.Fatal(err)
	}
	if got["rpId"] != "localhost" || got["userVerification"] != "required" || got["allowCredentials"] != nil {
		t.Errorf("ブラウザに渡す値 = %v, want localhost、required、パスキーの一覧なし", got)
	}
}

// TestBeginPasskeyCreation_Options は、作成のときにブラウザに渡す値のうち、守りに関わるものを確かめる。
func TestBeginPasskeyCreation_Options(t *testing.T) {
	s, _, _ := newLoginService(t)
	id, k := insertPasskeyAccount(t, s, "USER")
	options, err := s.beginPasskeyCreation(t.Context(), ceremonyAccount,
		passkeyUser{id: id, name: "taro", credentials: credentialsOf(passkeysOf(t, id))}, "")
	if err != nil {
		t.Fatal(err)
	}
	var got struct {
		RP                     map[string]string `json:"rp"`
		User                   map[string]string `json:"user"`
		PubKeyCredParams       []map[string]any  `json:"pubKeyCredParams"`
		Attestation            string            `json:"attestation"`
		AuthenticatorSelection map[string]any    `json:"authenticatorSelection"`
		ExcludeCredentials     []map[string]any  `json:"excludeCredentials"`
	}
	if err := json.Unmarshal(options.PublicKey, &got); err != nil {
		t.Fatal(err)
	}
	if want := map[string]string{"id": "localhost", "name": "KeirekiPro"}; !reflect.DeepEqual(got.RP, want) {
		t.Errorf("サイト = %v, want %v", got.RP, want)
	}
	if want := map[string]string{"id": b64(id[:]), "name": "taro", "displayName": "taro"}; !reflect.DeepEqual(got.User, want) {
		t.Errorf("利用者 = %v, want %v", got.User, want)
	}
	algorithms := []float64{}
	for _, p := range got.PubKeyCredParams {
		algorithms = append(algorithms, p["alg"].(float64))
	}
	if want := []float64{-49, -50, -48, -35, -257, -7}; !slices.Equal(algorithms, want) {
		t.Errorf("署名の方式 = %v, want %v", algorithms, want)
	}
	if got.Attestation != "none" || got.AuthenticatorSelection["residentKey"] != "required" ||
		got.AuthenticatorSelection["userVerification"] != "required" {
		t.Errorf("attestation = %q, 端末の条件 = %v, want none と、residentKey と userVerification が required", got.Attestation, got.AuthenticatorSelection)
	}
	if len(got.ExcludeCredentials) != 1 || got.ExcludeCredentials[0]["id"] != b64(k.id) {
		t.Errorf("作成を断るパスキー = %v, want 登録済みの1つ", got.ExcludeCredentials)
	}
}

// TestLoginWithPasskey_Refuses は、通してはいけない応答を、どれも同じ文言で断ることを確かめる。
// 誤りの文に、ブラウザに渡したチャレンジが入らないことも確かめる。
func TestLoginWithPasskey_Refuses(t *testing.T) {
	for _, tc := range []struct {
		name string
		// answer は、始まりの値 options に対して送る、始まりの記録の値と応答を作る。
		answer func(t *testing.T, s *Service, id uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte)
	}{
		{"同じ応答の2回目", func(t *testing.T, s *Service, _ uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			credential := k.sign(t, options.PublicKey)
			if _, err := s.LoginWithPasskey(t.Context(), options.Ceremony, credential); err != nil {
				t.Fatalf("1回目の LoginWithPasskey: %v", err)
			}
			return options.Ceremony, credential
		}},
		{"前の応答を新しい記録に使う", func(t *testing.T, s *Service, _ uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			return startLogin(t, s).Ceremony, k.sign(t, options.PublicKey)
		}},
		{"始まりの記録の Cookie が無い", func(t *testing.T, _ *Service, _ uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			return "", k.sign(t, options.PublicKey)
		}},
		{"始まりの記録の期限が切れた", func(t *testing.T, s *Service, _ uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			s.deps.Now = func() time.Time { return time.Now().Add(5*time.Minute + time.Second) }
			return options.Ceremony, k.sign(t, options.PublicKey)
		}},
		{"始まりの記録を書き換えた", func(t *testing.T, s *Service, _ uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			old, now := strings.Split(options.Ceremony, "."), strings.Split(startLogin(t, s).Ceremony, ".")
			return strings.Join([]string{now[0], old[1], now[2]}, "."), k.sign(t, options.PublicKey)
		}},
		{"別の鍵で署名した始まりの記録", func(t *testing.T, s *Service, _ uuid.UUID, k *softKey, _ PasskeyOptions) (string, []byte) {
			other := *s
			other.deps.JWT.Secret = strings.Repeat("x", 64)
			options := startLogin(t, &other)
			return options.Ceremony, k.sign(t, options.PublicKey)
		}},
		{"本人の確かめ直しのために始めた記録", func(t *testing.T, s *Service, id uuid.UUID, k *softKey, _ PasskeyOptions) (string, []byte) {
			options, err := s.StartPasskeyReauthentication(t.Context(), id)
			if err != nil {
				t.Fatal(err)
			}
			return options.Ceremony, k.sign(t, options.PublicKey)
		}},
		{"端末が本人を確かめていない", func(t *testing.T, _ *Service, _ uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			k.unverified = true
			return options.Ceremony, k.sign(t, options.PublicKey)
		}},
		{"別のサイトで作った応答", func(t *testing.T, _ *Service, _ uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			k.origin = "http://localhost:5174"
			return options.Ceremony, k.sign(t, options.PublicKey)
		}},
		{"別の鍵の署名", func(t *testing.T, _ *Service, _ uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			k.private = newSoftKey(t).private
			return options.Ceremony, k.sign(t, options.PublicKey)
		}},
		{"消したパスキー", func(t *testing.T, _ *Service, id uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			execSQL(t, `DELETE FROM user_passkeys WHERE user_id = $1::uuid`, id.String())
			return options.Ceremony, k.sign(t, options.PublicKey)
		}},
		{"退会した利用者", func(t *testing.T, _ *Service, id uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			removeUser(t, id)
			return options.Ceremony, k.sign(t, options.PublicKey)
		}},
		{"別の利用者の ID", func(t *testing.T, s *Service, _ uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			other, _ := insertPasskeyAccount(t, s, "USER")
			k.userHandle = other[:]
			return options.Ceremony, k.sign(t, options.PublicKey)
		}},
		{"利用者の ID が UUID でない", func(t *testing.T, _ *Service, _ uuid.UUID, k *softKey, options PasskeyOptions) (string, []byte) {
			k.userHandle = []byte("taro")
			return options.Ceremony, k.sign(t, options.PublicKey)
		}},
		{"応答が JSON でない", func(_ *testing.T, _ *Service, _ uuid.UUID, _ *softKey, options PasskeyOptions) (string, []byte) {
			return options.Ceremony, []byte("{")
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s, _, _ := newLoginService(t)
			log := captureLog(s)
			id, k := insertPasskeyAccount(t, s, "USER")
			options := startLogin(t, s)
			ceremony, credential := tc.answer(t, s, id, k, options)
			tokens, err := s.LoginWithPasskey(t.Context(), ceremony, credential)
			wantBusinessError(t, err, MessageWebAuthnLoginFailed)
			if tokens != (SessionTokens{}) {
				t.Errorf("ログインの状態の値 = %+v, want 空", tokens)
			}
			if challenge := challengeOf(t, options); strings.Contains(fmt.Sprintf("%+v", err)+log.String(), challenge) {
				t.Errorf("誤りかログにチャレンジが入った: %+v\n%s", err, log)
			}
		})
	}
}

// TestLoginWithPasskey_CountNotIncreased は、署名の回数が増えていない応答を、断らずに、警告のログを残して通すことを確かめる。
func TestLoginWithPasskey_CountNotIncreased(t *testing.T) {
	s, _, _ := newLoginService(t)
	id, k := insertPasskeyAccount(t, s, "USER")
	log := captureLog(s)
	k.count = 5
	if _, err := passkeyLogin(t, s, k); err != nil {
		t.Fatalf("1回目のログイン: %v", err)
	}
	if log.Len() != 0 {
		t.Errorf("回数が増えたときのログ = %s, want 空", log)
	}
	if _, err := passkeyLogin(t, s, k); err != nil {
		t.Fatalf("回数が同じログイン = %v, want nil", err)
	}
	passkeyID := uuid.UUID(passkeysOf(t, id)[0].ID.Bytes).String()
	var line map[string]any
	if err := json.Unmarshal(log.Bytes(), &line); err != nil {
		t.Fatalf("ログ %q を読めない: %v", log, err)
	}
	delete(line, "time")
	want := map[string]any{"level": "WARN", "msg": "passkey_sign_count_not_increased", "userId": id.String(), "passkeyId": passkeyID}
	if !reflect.DeepEqual(line, want) {
		t.Errorf("ログ = %v, want %v", line, want)
	}
}

// TestRecordPasskeyUse_Deleted は、確かめている間に消されたパスキーを、使えなかったと答えることを確かめる。
func TestRecordPasskeyUse_Deleted(t *testing.T) {
	s, _, _ := newLoginService(t)
	id, _ := insertPasskeyAccount(t, s, "USER")
	rows := passkeysOf(t, id)
	used := credentialsOf(rows)[0]
	execSQL(t, `DELETE FROM user_passkeys WHERE user_id = $1::uuid`, id.String())
	if ok, err := s.recordPasskeyUse(t.Context(), id, rows, &used); ok || err != nil {
		t.Errorf("recordPasskeyUse = %v, %v, want false, nil", ok, err)
	}
	if ok, err := s.recordPasskeyUse(t.Context(), id, nil, &used); ok || err != nil {
		t.Errorf("行が無いときの recordPasskeyUse = %v, %v, want false, nil", ok, err)
	}
}

// TestInsertPasskey_Row は、登録したパスキーの行の値を確かめる。
func TestInsertPasskey_Row(t *testing.T) {
	s, _, _ := newLoginService(t)
	id := insertAccount(t, testAccount{email: uniqueEmail(), verified: true, version: 0})
	k := newSoftKey(t)
	k.count = 4
	p := verifiedPasskey(t, s, id, k)
	now := pgtype.Timestamp{Time: time.Date(2026, 12, 1, 9, 0, 0, 0, time.UTC), Valid: true}
	if err := s.insertPasskey(t.Context(), sqlcgen.New(testPool), pgtype.UUID{Bytes: id, Valid: true}, p, now); err != nil {
		t.Fatal(err)
	}
	row := passkeysOf(t, id)[0]
	want := sqlcgen.UserPasskey{
		ID: row.ID, UserID: pgtype.UUID{Bytes: id, Valid: true}, CredentialID: k.id, PublicKey: p.credential.PublicKey,
		Algorithm: -7, SignCount: 4, Transports: []string{"internal"}, Aaguid: make([]byte, 16), Name: "Windows の Chrome", CreatedAt: now,
	}
	if !reflect.DeepEqual(row, want) || len(row.PublicKey) == 0 {
		t.Errorf("行 = %+v, want %+v", row, want)
	}
}

// TestPasskey_InfrastructureErrors は、Redis かデータベースを使えないときに、パスキーの処理が、利用者のせいにする誤りではなく、
// 500 になる誤りを返すことを確かめる。
func TestPasskey_InfrastructureErrors(t *testing.T) {
	broken, _, _ := newLoginService(t)
	closed := newPool(t, 1, nil)
	closed.Close()
	broken.deps.Pool = closed
	s, _, _ := newLoginService(t)
	id, k := insertPasskeyAccount(t, s, "USER")
	google := insertGoogleUser(t, uuid.NewString())
	full := mustReauthenticate(t, s, id, 3, scopeFull)
	enrollment := mustEnroll(t, s, id, 3, enrollmentRecovery)
	login := startLogin(t, s)
	loginCredential := k.sign(t, login.PublicKey)
	again, err := s.StartPasskeyReauthentication(t.Context(), id)
	if err != nil {
		t.Fatal(err)
	}
	againCredential := k.sign(t, again.PublicKey)
	stopped, cancel := context.WithCancel(t.Context())
	cancel()

	for name, run := range map[string]func(ctx context.Context, s *Service) error{
		"ログイン": func(ctx context.Context, s *Service) error {
			_, err := s.LoginWithPasskey(ctx, login.Ceremony, loginCredential)
			return err
		},
		"登録のリンクの確かめ": func(ctx context.Context, s *Service) error { return s.VerifyPasskeyEnrollment(ctx, enrollment) },
		"登録し直しの始まり": func(ctx context.Context, s *Service) error {
			_, err := s.StartPasskeyEnrollment(ctx, enrollment)
			return err
		},
		"登録し直し": func(ctx context.Context, s *Service) error {
			_, err := s.CompletePasskeyEnrollment(ctx, enrollment, "x", nil, "")
			return err
		},
		"追加の始まり": func(ctx context.Context, s *Service) error {
			_, err := s.StartPasskeyRegistration(ctx, id, full)
			return err
		},
		"追加": func(ctx context.Context, s *Service) error {
			_, err := s.RegisterPasskey(ctx, id, full, "x", nil, "")
			return err
		},
		"削除": func(ctx context.Context, s *Service) error {
			_, err := s.DeletePasskey(ctx, id, full, uuid.New())
			return err
		},
		"パスキーの確かめ直しの始まり": func(ctx context.Context, s *Service) error {
			_, err := s.StartPasskeyReauthentication(ctx, id)
			return err
		},
		"パスキーの確かめ直し": func(ctx context.Context, s *Service) error {
			_, err := s.ReauthenticateWithPasskey(ctx, id, again.Ceremony, againCredential)
			return err
		},
		"パスワードの確かめ直し": func(ctx context.Context, s *Service) error {
			_, err := s.ReauthenticateWithPassword(ctx, id, "x")
			return err
		},
		"連携先での確かめ直しの始まり": func(ctx context.Context, s *Service) error {
			_, err := s.StartOIDCReauthentication(ctx, google, "google", OIDCReauthenticationPasskey, testCallbackURI)
			return err
		},
	} {
		check := func(t *testing.T, err error) {
			t.Helper()
			var refused *Error
			if err == nil || errors.As(err, &refused) {
				t.Errorf("誤り = %v, want *Error でない誤り", err)
			}
		}
		t.Run(name, func(t *testing.T) {
			check(t, run(stopped, s))
			check(t, run(t.Context(), broken))
		})
	}
}
