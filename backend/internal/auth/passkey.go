package auth

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"net/url"
	"time"

	"github.com/go-webauthn/webauthn/protocol"
	"github.com/go-webauthn/webauthn/protocol/webauthncose"
	wa "github.com/go-webauthn/webauthn/webauthn"
	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// このファイルは、パスキーの作成とログインの、ブラウザとのやり取りを扱う。
// やり取りは、ブラウザに渡す値を作る「始まり」と、ブラウザが返した値を確かめる「終わり」の2つの要求に分かれる。
// 始まりの記録は5分だけ使える。置き場所は、始められる人で分ける。
//
//   - ログインした利用者だけが始められるやり取りの記録は、キー passkey-ceremony:<値> に JSON で置き、終わりで読むと同時に消す。
//   - ログインしていない人も始められるやり取りの記録は、署名して Cookie に入れ、Redis に置かない。
//     始まりの要求だけでは、サーバーに記録を残さないためである。
//
// Cookie の記録は消せないので、ログインでは、使い終えたチャレンジを Redis に残して2回目を断る。盗み見た応答をもう一度
// 送られても通さないためである。登録では、登録のリンクか登録用のトークンが1回しか使えないので、チャレンジを残さない。
//
// go-webauthn の誤りの詳しい中身には、ブラウザに渡したチャレンジの値が入る。その誤りは、ログにも応答にも書かない。

const (
	// PasskeyCeremonyCookieName は、始まりの記録の値を入れる Cookie の名前である。
	PasskeyCeremonyCookieName = "passkeyCeremony"
	// PasskeyCeremonyCookiePath は、Cookie の passkeyCeremony を送る経路である。
	PasskeyCeremonyCookiePath = "/api"

	passkeyCeremonyKeyPrefix     = "passkey-ceremony:"
	passkeyCeremonyUsedKeyPrefix = "passkey-ceremony-used:"
	passkeyCeremonyValidity      = 5 * time.Minute
	ceremonyAudience             = "keirekipro-passkey-ceremony"
	ceremonyKeyDerivationLabel   = "keirekipro-passkey-ceremony-v1"

	// maxPasskeys は、1人の利用者が登録できるパスキーの数の上限である。
	maxPasskeys = 10
)

// passkeyCeremonyKind は、始まりの記録の使い道である。ある使い道で始めた記録を、別の使い道で終えることを断る。
type passkeyCeremonyKind string

const (
	ceremonyRegistration     passkeyCeremonyKind = "registration"
	ceremonyEnrollment       passkeyCeremonyKind = "enrollment"
	ceremonyAccount          passkeyCeremonyKind = "account"
	ceremonyLogin            passkeyCeremonyKind = "login"
	ceremonyReauthentication passkeyCeremonyKind = "reauthentication"
	ceremonyAdminGrant       passkeyCeremonyKind = "admin-grant"
	ceremonyAdminRevoke      passkeyCeremonyKind = "admin-revoke"
)

// passkeyAlgorithms は、作るパスキーに使ってよい署名の方式を、望ましい順に並べたものである。
// 端末は、この順で最初に使える方式を選ぶ。先頭の3つ(ML-DSA-65、-87、-44)は、量子計算機でも破れないとされる方式である。
// ES256 は、今の端末の多くがこれしか作れないので、最後に置いて受け付ける。
var passkeyAlgorithms = []webauthncose.COSEAlgorithmIdentifier{
	-49, -50, -48, webauthncose.AlgES384, webauthncose.AlgRS256, webauthncose.AlgES256,
}

// startsWithoutLogin は、ログインしていない人も始められるやり取りかを返す。
func (k passkeyCeremonyKind) startsWithoutLogin() bool {
	return k == ceremonyRegistration || k == ceremonyEnrollment || k == ceremonyLogin
}

type passkeyCeremonyClaims struct {
	Ceremony passkeyCeremony `json:"ceremony"`
	jwt.RegisteredClaims
}

type passkeyCeremony struct {
	Kind passkeyCeremonyKind `json:"kind"`
	// UserID は、パスキーを作るか本人を確かめ直す利用者の ID である。ログインの記録では uuid.Nil である。
	UserID uuid.UUID `json:"userId"`
	// Binding は、始まりの要求が使った登録のリンクか登録用のトークン、または管理者権限を変える相手の利用者を見分ける値である。
	// 使わない記録では空である。
	Binding string         `json:"binding"`
	Session wa.SessionData `json:"session"`
}

// PasskeyOptions は、パスキーのやり取りの始まりの結果である。
type PasskeyOptions struct {
	// PublicKey は、ブラウザの navigator.credentials に渡す値の JSON である。
	PublicKey json.RawMessage
	// Ceremony は、Cookie の passkeyCeremony に入れる値である。
	Ceremony string
}

type passkeyUser struct {
	id uuid.UUID
	// name は、端末のパスキーの一覧に出る名前である。
	name        string
	credentials []wa.Credential
}

// WebAuthnID は、利用者の ID のバイト列を返す。パスキーに残る値なので、個人情報を含めない。
func (u passkeyUser) WebAuthnID() []byte { return u.id[:] }

// WebAuthnName は、端末のパスキーの一覧に出る名前を返す。
func (u passkeyUser) WebAuthnName() string { return u.name }

// WebAuthnDisplayName は、WebAuthnName と同じ名前を返す。
func (u passkeyUser) WebAuthnDisplayName() string { return u.name }

// WebAuthnCredentials は、利用者のパスキーを返す。
func (u passkeyUser) WebAuthnCredentials() []wa.Credential { return u.credentials }

// newPasskey は、確かめが終わり、まだデータベースに書いていないパスキーである。
type newPasskey struct {
	credential *wa.Credential
	algorithm  int32
	name       string
}

func (s *Service) webAuthn() (*wa.WebAuthn, error) {
	origin, err := url.Parse(s.deps.App.FrontendBaseURL)
	if err != nil {
		return nil, fmt.Errorf("auth: 画面の URL を読めない: %w", err)
	}
	w, err := wa.New(&wa.Config{
		RPID:                  origin.Hostname(),
		RPDisplayName:         s.deps.App.SiteName,
		RPOrigins:             []string{origin.Scheme + "://" + origin.Host},
		AttestationPreference: protocol.PreferNoAttestation,
	})
	if err != nil {
		return nil, fmt.Errorf("auth: パスキーの設定を組み立てられない: %w", err)
	}
	return w, nil
}

// u.credentials に入れたパスキーを持つ端末は、作成を断る。
func (s *Service) beginPasskeyCreation(ctx context.Context, kind passkeyCeremonyKind, u passkeyUser, binding string) (PasskeyOptions, error) {
	w, err := s.webAuthn()
	if err != nil {
		return PasskeyOptions{}, err
	}
	params := make([]protocol.CredentialParameter, len(passkeyAlgorithms))
	for i, alg := range passkeyAlgorithms {
		params[i] = protocol.CredentialParameter{Type: protocol.PublicKeyCredentialType, Algorithm: alg}
	}
	creation, session, err := w.BeginRegistration(u,
		wa.WithCredentialParameters(params),
		wa.WithExclusions(wa.Credentials(u.credentials).CredentialDescriptors()),
		// ID の入力なしでログインするには、端末の中に残るパスキーが要る。
		// 本人の確かめを端末に求めるので、パスキーのログインには6桁のコードが要らない。
		wa.WithAuthenticatorSelection(protocol.AuthenticatorSelection{
			ResidentKey:      protocol.ResidentKeyRequirementRequired,
			UserVerification: protocol.VerificationRequired,
		}),
	)
	if err != nil {
		return PasskeyOptions{}, errors.New("auth: パスキーの作成を始められない")
	}
	return s.storePasskeyCeremony(ctx, passkeyCeremony{Kind: kind, UserID: u.id, Binding: binding, Session: *session}, creation.Response)
}

func (s *Service) finishPasskeyCreation(
	ctx context.Context, ceremony string, kind passkeyCeremonyKind, u passkeyUser, binding string, credential []byte, userAgent string,
) (newPasskey, error) {
	c, ok, err := s.takePasskeyCeremony(ctx, ceremony, kind)
	if err != nil {
		return newPasskey{}, err
	}
	if !ok || c.UserID != u.id || c.Binding != binding {
		return newPasskey{}, errBusiness(MessageWebAuthnRegistrationFailed)
	}
	w, err := s.webAuthn()
	if err != nil {
		return newPasskey{}, err
	}
	parsed, err := protocol.ParseCredentialCreationResponseBytes(credential)
	if err != nil {
		return newPasskey{}, errBusiness(MessageWebAuthnRegistrationFailed)
	}
	created, err := w.CreateCredential(u, c.Session, parsed)
	if err != nil {
		return newPasskey{}, errBusiness(MessageWebAuthnRegistrationFailed)
	}
	algorithm, err := passkeyAlgorithm(created.PublicKey)
	if err != nil {
		return newPasskey{}, err
	}
	return newPasskey{credential: created, algorithm: algorithm, name: passkeyName(created.Authenticator.AAGUID, userAgent)}, nil
}

func passkeyAlgorithm(publicKey []byte) (int32, error) {
	key, err := webauthncose.ParsePublicKey(publicKey)
	if err != nil {
		return 0, errors.New("auth: パスキーの公開鍵を読めない")
	}
	var algorithm int64
	switch k := key.(type) {
	case webauthncose.EC2PublicKeyData:
		algorithm = k.Algorithm
	case webauthncose.RSAPublicKeyData:
		algorithm = k.Algorithm
	case webauthncose.AKPPublicKeyData:
		algorithm = k.Algorithm
	default:
		return 0, fmt.Errorf("auth: パスキーの公開鍵の種類 %T を知らない", key)
	}
	if algorithm < math.MinInt32 || algorithm > math.MaxInt32 {
		return 0, fmt.Errorf("auth: パスキーの署名の方式 %d を記録できない", algorithm)
	}
	return int32(algorithm), nil
}

func (s *Service) storePasskeyCeremony(ctx context.Context, c passkeyCeremony, publicKey any) (PasskeyOptions, error) {
	options, err := json.Marshal(publicKey)
	if err != nil {
		return PasskeyOptions{}, fmt.Errorf("auth: パスキーの値を JSON にできない: %w", err)
	}
	if c.Kind.startsWithoutLogin() {
		value, err := s.signPasskeyCeremony(c)
		return PasskeyOptions{PublicKey: options, Ceremony: value}, err
	}
	value, err := randomToken(s.deps.Random)
	if err != nil {
		return PasskeyOptions{}, err
	}
	if err := s.setRecord(ctx, passkeyCeremonyKeyPrefix+value, c, passkeyCeremonyValidity); err != nil {
		return PasskeyOptions{}, err
	}
	return PasskeyOptions{PublicKey: options, Ceremony: value}, nil
}

func (s *Service) signPasskeyCeremony(c passkeyCeremony) (string, error) {
	signed, err := jwt.NewWithClaims(jwt.SigningMethodHS256, passkeyCeremonyClaims{
		Ceremony: c,
		RegisteredClaims: jwt.RegisteredClaims{
			Audience:  jwt.ClaimStrings{ceremonyAudience},
			ExpiresAt: jwt.NewNumericDate(s.deps.Now().Add(passkeyCeremonyValidity)),
		},
	}).SignedString(derivedKey(s.deps.JWT.Secret, ceremonyKeyDerivationLabel))
	if err != nil {
		return "", fmt.Errorf("auth: パスキーの始まりの記録に署名できない: %w", err)
	}
	return signed, nil
}

func (s *Service) readSignedPasskeyCeremony(value string) (passkeyCeremony, bool) {
	var claims passkeyCeremonyClaims
	_, err := jwt.ParseWithClaims(value, &claims,
		func(*jwt.Token) (any, error) {
			return derivedKey(s.deps.JWT.Secret, ceremonyKeyDerivationLabel), nil
		},
		jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}),
		jwt.WithAudience(ceremonyAudience),
		jwt.WithExpirationRequired(),
		jwt.WithTimeFunc(s.deps.Now),
	)
	return claims.Ceremony, err == nil
}

// takePasskeyCeremony は、始まりの記録を読む。Redis の記録は、読むと同時に消す。
func (s *Service) takePasskeyCeremony(ctx context.Context, value string, kind passkeyCeremonyKind) (passkeyCeremony, bool, error) {
	if value == "" {
		return passkeyCeremony{}, false, nil
	}
	if kind.startsWithoutLogin() {
		c, ok := s.readSignedPasskeyCeremony(value)
		if !ok || c.Kind != kind {
			return passkeyCeremony{}, false, nil
		}
		return c, true, nil
	}
	text, ok, err := s.takeText(ctx, passkeyCeremonyKeyPrefix+value)
	if err != nil || !ok {
		return passkeyCeremony{}, false, err
	}
	var c passkeyCeremony
	if json.Unmarshal([]byte(text), &c) != nil || c.Kind != kind {
		return passkeyCeremony{}, false, nil
	}
	return c, true, nil
}

func (s *Service) insertPasskey(ctx context.Context, q *sqlcgen.Queries, userID pgtype.UUID, p newPasskey, now pgtype.Timestamp) error {
	id, err := uuid.NewRandomFromReader(readFunc(s.deps.Random))
	if err != nil {
		return fmt.Errorf("auth: 乱数を読めない: %w", err)
	}
	transports := make([]string, len(p.credential.Transport))
	for i, t := range p.credential.Transport {
		transports[i] = string(t)
	}
	err = q.InsertUserPasskey(ctx, sqlcgen.InsertUserPasskeyParams{
		ID:             pgtype.UUID{Bytes: id, Valid: true},
		UserID:         userID,
		CredentialID:   p.credential.ID,
		PublicKey:      p.credential.PublicKey,
		Algorithm:      p.algorithm,
		SignCount:      int64(p.credential.Authenticator.SignCount),
		Transports:     transports,
		Aaguid:         p.credential.Authenticator.AAGUID,
		BackupEligible: p.credential.Flags.BackupEligible,
		BackupState:    p.credential.Flags.BackupState,
		Name:           p.name,
		CreatedAt:      now,
	})
	if err != nil {
		return fmt.Errorf("auth: パスキーの行を足せない: %w", err)
	}
	return nil
}

func loadPasskeys(ctx context.Context, q *sqlcgen.Queries, userID uuid.UUID) ([]sqlcgen.UserPasskey, error) {
	rows, err := q.ListUserPasskeys(ctx, pgtype.UUID{Bytes: userID, Valid: true})
	if err != nil {
		return nil, fmt.Errorf("auth: パスキーを読めない: %w", err)
	}
	return rows, nil
}

func credentialsOf(rows []sqlcgen.UserPasskey) []wa.Credential {
	credentials := make([]wa.Credential, len(rows))
	for i, r := range rows {
		transports := make([]protocol.AuthenticatorTransport, len(r.Transports))
		for j, t := range r.Transports {
			transports[j] = protocol.AuthenticatorTransport(t)
		}
		credentials[i] = wa.Credential{
			ID:        r.CredentialID,
			PublicKey: r.PublicKey,
			Transport: transports,
			Flags: wa.CredentialFlags{
				UserVerified:   true,
				BackupEligible: r.BackupEligible,
				BackupState:    r.BackupState,
			},
			Authenticator: wa.Authenticator{AAGUID: r.Aaguid, SignCount: uint32(r.SignCount & math.MaxUint32)},
		}
	}
	return credentials
}

// 確かめている間に消されたパスキーなら偽を返す。
//
// 署名の回数が増えていないと、同じパスキーの写しが別の端末にある疑いがある。ただし、回数を数えない端末や同期の遅れでも
// 起きるので、断らずに警告のログだけを残す。
func (s *Service) recordPasskeyUse(ctx context.Context, userID uuid.UUID, rows []sqlcgen.UserPasskey, used *wa.Credential) (bool, error) {
	for _, r := range rows {
		if string(r.CredentialID) != string(used.ID) {
			continue
		}
		if used.Authenticator.CloneWarning {
			s.deps.Logger.LogAttrs(ctx, slog.LevelWarn, "passkey_sign_count_not_increased",
				slog.String("userId", userID.String()), slog.String("passkeyId", uuid.UUID(r.ID.Bytes).String()))
		}
		n, err := sqlcgen.New(s.deps.Pool).RecordUserPasskeyUse(ctx, sqlcgen.RecordUserPasskeyUseParams{
			ID:          r.ID,
			UserID:      r.UserID,
			SignCount:   int64(used.Authenticator.SignCount),
			BackupState: used.Flags.BackupState,
			LastUsedAt:  s.dbNow(),
		})
		if err != nil {
			return false, fmt.Errorf("auth: パスキーの利用を書けない: %w", err)
		}
		return n > 0, nil
	}
	return false, nil
}

// StartPasskeyLogin は、パスキーのログインを始める。だれがログインするかは、終わりの値で決まる。
func (s *Service) StartPasskeyLogin(ctx context.Context) (PasskeyOptions, error) {
	w, err := s.webAuthn()
	if err != nil {
		return PasskeyOptions{}, err
	}
	assertion, session, err := w.BeginDiscoverableLogin(wa.WithUserVerification(protocol.VerificationRequired))
	if err != nil {
		return PasskeyOptions{}, errors.New("auth: パスキーのログインを始められない")
	}
	return s.storePasskeyCeremony(ctx, passkeyCeremony{Kind: ceremonyLogin, Session: *session}, assertion.Response)
}

// LoginWithPasskey は、ブラウザが返した credential を確かめ、ログインを終える。
// 断る理由を文言で見分けられないように、どの理由でも MessageWebAuthnLoginFailed で断る。
func (s *Service) LoginWithPasskey(ctx context.Context, ceremony string, credential []byte) (SessionTokens, error) {
	c, ok, err := s.takePasskeyCeremony(ctx, ceremony, ceremonyLogin)
	if err != nil {
		return SessionTokens{}, err
	}
	if !ok {
		return SessionTokens{}, errBusiness(MessageWebAuthnLoginFailed)
	}
	w, err := s.webAuthn()
	if err != nil {
		return SessionTokens{}, err
	}
	parsed, err := protocol.ParseCredentialRequestResponseBytes(credential)
	if err != nil {
		return SessionTokens{}, errBusiness(MessageWebAuthnLoginFailed)
	}
	var (
		user    account
		rows    []sqlcgen.UserPasskey
		readErr error
	)
	_, used, err := w.ValidatePasskeyLogin(func(_, userHandle []byte) (wa.User, error) {
		var found bool
		user, rows, found, readErr = s.findPasskeyAccount(ctx, userHandle)
		if readErr != nil {
			return nil, readErr
		}
		if !found {
			return nil, errBusiness(MessageWebAuthnLoginFailed)
		}
		return passkeyUser{id: user.ID, credentials: credentialsOf(rows)}, nil
	}, c.Session, parsed)
	if readErr != nil {
		return SessionTokens{}, readErr
	}
	if err != nil {
		return SessionTokens{}, errBusiness(MessageWebAuthnLoginFailed)
	}
	// 署名を確かめたあとに残す。応答が正しくない要求では、Redis に何も残さないためである。
	first, err := s.setTextNX(ctx, passkeyCeremonyUsedKeyPrefix+c.Session.Challenge, "1", passkeyCeremonyValidity)
	if err != nil {
		return SessionTokens{}, err
	}
	if !first {
		return SessionTokens{}, errBusiness(MessageWebAuthnLoginFailed)
	}
	recorded, err := s.recordPasskeyUse(ctx, user.ID, rows, used)
	if err != nil {
		return SessionTokens{}, err
	}
	if !recorded {
		return SessionTokens{}, errBusiness(MessageWebAuthnLoginFailed)
	}
	return s.issueSession(ctx, user.ID, user.Roles, user.TokenVersion)
}

func (s *Service) findPasskeyAccount(ctx context.Context, userHandle []byte) (account, []sqlcgen.UserPasskey, bool, error) {
	id, err := uuid.FromBytes(userHandle)
	if err != nil {
		return account{}, nil, false, nil
	}
	user, ok, err := s.findAccountByID(ctx, id)
	if err != nil || !ok {
		return account{}, nil, false, err
	}
	rows, err := loadPasskeys(ctx, sqlcgen.New(s.deps.Pool), id)
	if err != nil {
		return account{}, nil, false, err
	}
	return user, rows, true, nil
}

// 端末のパスキーの一覧に出す名前を返す。
func (s *Service) passkeyUserName(email, username pgtype.Text) string {
	for _, v := range []pgtype.Text{email, username} {
		if v.Valid && notBlank(v.String) {
			return v.String
		}
	}
	return s.deps.App.SiteName
}
