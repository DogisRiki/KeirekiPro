package auth

import (
	"context"
	"encoding/json"
	"errors"
	"slices"
	"strings"
	"time"

	"github.com/go-webauthn/webauthn/protocol"
	wa "github.com/go-webauthn/webauthn/webauthn"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

const (
	// ReauthenticationCookieName は、本人を確かめ直した記録の値を入れる Cookie の名前である。
	ReauthenticationCookieName = "reauthentication"
	// ReauthenticationCookiePath は、Cookie の reauthentication を送る経路である。
	ReauthenticationCookiePath = "/api/users/me"
	// ReauthenticationChallengeCookieName は、確かめ直しの2段階認証の途中の値を入れる Cookie の名前である。
	ReauthenticationChallengeCookieName = "reauthenticationChallenge"
	// ReauthenticationChallengeCookiePath は、Cookie の reauthenticationChallenge を送る経路である。
	ReauthenticationChallengeCookiePath = "/api/users/me/reauthentication"

	reauthenticationKeyPrefix         = "reauthentication:"
	reauthenticationFailuresKeyPrefix = "reauthentication:failures:"
	oidcReauthenticationKeyPrefix     = "oidc:reauthentication:"
	reauthenticationValidity          = 10 * time.Minute

	reauthenticationMaxFailures      = 20
	reauthenticationFailuresLifetime = 24 * time.Hour
)

type reauthenticationScope string

const (
	// scopeLogin は、パスワードでログインした直後の記録である。パスワードを持つ利用者の最初のパスキーの登録だけに使える。
	scopeLogin reauthenticationScope = "login"
	// scopeFull は、本人を確かめ直した記録である。
	scopeFull reauthenticationScope = "full"
)

type reauthentication struct {
	UserID  uuid.UUID             `json:"userId"`
	Version int64                 `json:"version"`
	Scope   reauthenticationScope `json:"scope"`
}

// ReauthenticationResult は、パスワードでの確かめ直しの結果である。どちらか1つだけに値が入る。
type ReauthenticationResult struct {
	// TwoFactorChallenge は、続けて確認のコードが要るときに、Cookie の reauthenticationChallenge に入れる値である。
	TwoFactorChallenge string
	// Reauthentication は、確かめが済んだときに、Cookie の reauthentication に入れる値である。
	Reauthentication string
}

func (s *Service) issueReauthentication(ctx context.Context, userID uuid.UUID, version int64, scope reauthenticationScope) (string, error) {
	value, err := randomToken(s.deps.Random)
	if err != nil {
		return "", err
	}
	r := reauthentication{UserID: userID, Version: version, Scope: scope}
	if err := s.setRecord(ctx, reauthenticationKeyPrefix+value, r, reauthenticationValidity); err != nil {
		return "", err
	}
	return value, nil
}

func (s *Service) checkReauthentication(ctx context.Context, q *sqlcgen.Queries, value string, userID uuid.UUID, scopes ...reauthenticationScope) error {
	if value == "" {
		return errReauthenticationRequired()
	}
	text, ok, err := s.getText(ctx, reauthenticationKeyPrefix+value)
	if err != nil {
		return err
	}
	var r reauthentication
	if !ok || json.Unmarshal([]byte(text), &r) != nil || r.UserID != userID || !slices.Contains(scopes, r.Scope) {
		return errReauthenticationRequired()
	}
	version, err := loadTokenVersion(ctx, q, userID)
	if err != nil {
		return err
	}
	if r.Version != version {
		return errReauthenticationRequired()
	}
	return nil
}

// CheckReauthentication は、userID の利用者が本人を確かめ直しているかを確かめる。確かめ直していなければ 403 で断る。
func (s *Service) CheckReauthentication(ctx context.Context, q *sqlcgen.Queries, value string, userID uuid.UUID) error {
	return s.checkReauthentication(ctx, q, value, userID, scopeFull)
}

// ConsumeReauthentication は、確かめ直した記録を消す。1回の確かめ直しで、2つの操作をさせないためである。
func (s *Service) ConsumeReauthentication(ctx context.Context, value string) error {
	return s.deleteKey(ctx, reauthenticationKeyPrefix+value)
}

func (s *Service) findLoginAccount(ctx context.Context, userID uuid.UUID) (account, error) {
	user, ok, err := s.findAccountByID(ctx, userID)
	if err != nil {
		return account{}, err
	}
	if !ok {
		return account{}, errCredentialsNotFound(MessageInvalidAccess)
	}
	return user, nil
}

// StartPasskeyReauthentication は、登録済みのパスキーでの確かめ直しを始める。
func (s *Service) StartPasskeyReauthentication(ctx context.Context, userID uuid.UUID) (PasskeyOptions, error) {
	return s.beginPasskeyCheck(ctx, ceremonyReauthentication, userID, "")
}

// binding は、終わりの finishPasskeyCheck に同じ値を渡したときだけ通る。
func (s *Service) beginPasskeyCheck(ctx context.Context, kind passkeyCeremonyKind, userID uuid.UUID, binding string) (PasskeyOptions, error) {
	rows, err := loadPasskeys(ctx, sqlcgen.New(s.deps.Pool), userID)
	if err != nil {
		return PasskeyOptions{}, err
	}
	if len(rows) == 0 {
		return PasskeyOptions{}, errBusiness(MessageReauthenticationUnavailable)
	}
	w, err := s.webAuthn()
	if err != nil {
		return PasskeyOptions{}, err
	}
	assertion, session, err := w.BeginLogin(passkeyUser{id: userID, credentials: credentialsOf(rows)},
		wa.WithUserVerification(protocol.VerificationRequired))
	if err != nil {
		return PasskeyOptions{}, errors.New("auth: パスキーでの確かめ直しを始められない")
	}
	return s.storePasskeyCeremony(ctx, passkeyCeremony{Kind: kind, UserID: userID, Binding: binding, Session: *session}, assertion.Response)
}

// ReauthenticateWithPasskey は、ブラウザが返した credential を確かめ、Cookie の reauthentication に入れる値を返す。
func (s *Service) ReauthenticateWithPasskey(ctx context.Context, userID uuid.UUID, ceremony string, credential []byte) (string, error) {
	user, err := s.finishPasskeyCheck(ctx, ceremonyReauthentication, userID, "", ceremony, credential)
	if err != nil {
		return "", err
	}
	return s.issueReauthentication(ctx, userID, user.TokenVersion, scopeFull)
}

// 始まりの記録は、確かめに失敗しても使い終えたことにする。1回の本人確認で、2つの操作をさせないためである。
func (s *Service) finishPasskeyCheck(
	ctx context.Context, kind passkeyCeremonyKind, userID uuid.UUID, binding, ceremony string, credential []byte,
) (account, error) {
	c, ok, err := s.takePasskeyCeremony(ctx, ceremony, kind)
	if err != nil {
		return account{}, err
	}
	if !ok || c.UserID != userID || c.Binding != binding {
		return account{}, errBusiness(MessageReauthenticationFailed)
	}
	user, err := s.findLoginAccount(ctx, userID)
	if err != nil {
		return account{}, err
	}
	rows, err := loadPasskeys(ctx, sqlcgen.New(s.deps.Pool), userID)
	if err != nil {
		return account{}, err
	}
	w, err := s.webAuthn()
	if err != nil {
		return account{}, err
	}
	parsed, err := protocol.ParseCredentialRequestResponseBytes(credential)
	if err != nil {
		return account{}, errBusiness(MessageReauthenticationFailed)
	}
	used, err := w.ValidateLogin(passkeyUser{id: userID, credentials: credentialsOf(rows)}, c.Session, parsed)
	if err != nil {
		return account{}, errBusiness(MessageReauthenticationFailed)
	}
	recorded, err := s.recordPasskeyUse(ctx, userID, rows, used)
	if err != nil {
		return account{}, err
	}
	if !recorded {
		return account{}, errBusiness(MessageReauthenticationFailed)
	}
	return user, nil
}

// ReauthenticateWithPassword は、パスワードで本人を確かめ直す。2段階認証が有効なら、確認のコードをメールで送り、途中の値を返す。
// 誤りの回数の上限は checkPasswordCounted が守る。
func (s *Service) ReauthenticateWithPassword(ctx context.Context, userID uuid.UUID, password string) (ReauthenticationResult, error) {
	user, err := s.findLoginAccount(ctx, userID)
	if err != nil {
		return ReauthenticationResult{}, err
	}
	if !user.PasswordHash.Valid {
		return ReauthenticationResult{}, errBusiness(MessageReauthenticationUnavailable)
	}
	match, locked, err := s.checkPasswordCounted(ctx, userID, password, user.PasswordHash)
	if err != nil {
		return ReauthenticationResult{}, err
	}
	if locked {
		return ReauthenticationResult{}, errInvalidInput(map[string][]string{"password": {MessagePhraseLocked}})
	}
	if !match {
		return ReauthenticationResult{}, errInvalidInput(map[string][]string{"password": {msgPhraseWrong}})
	}
	if user.TwoFactorEnabled {
		locked, err := s.twoFactorLocked(ctx, userID, user.PasswordHash.String)
		if err != nil {
			return ReauthenticationResult{}, err
		}
		if locked {
			return ReauthenticationResult{}, errBusiness(MessageReauthenticationLocked)
		}
		challenge, err := s.issueTwoFactor(ctx, userID, user.Email.String, user.PasswordHash.String)
		return ReauthenticationResult{TwoFactorChallenge: challenge}, err
	}
	value, err := s.issueReauthentication(ctx, userID, user.TokenVersion, scopeFull)
	return ReauthenticationResult{Reauthentication: value}, err
}

// hash には値が要る。上限に達すると、正しいパスワードでも照らさずに locked を真にして返す。
// ログインの状態を盗んだ人が、パスワードを総当たりで探すことを防ぐ。回数は、本人の確かめ直しとパスワードの変更で合わせて数える。
func (s *Service) checkPasswordCounted(ctx context.Context, userID uuid.UUID, password string, hash pgtype.Text) (match, locked bool, err error) {
	// パスワードを再設定すると0から数え直すように、キーにハッシュの照合用の値を入れる。
	failuresKey := reauthenticationFailuresKeyPrefix + userID.String() + ":" + s.twoFactorPasswordCheck(hash.String)
	failures, err := s.countUpTo(ctx, failuresKey, reauthenticationMaxFailures, reauthenticationFailuresLifetime)
	if err != nil {
		return false, false, err
	}
	if failures == 0 {
		return false, true, nil
	}
	match, err = passwordMatches(password, hash)
	if err != nil || !match {
		return false, false, err
	}
	return true, false, s.uncount(ctx, failuresKey)
}

// ReauthenticateWithTwoFactorCode は、確認のコードを照らし、Cookie の reauthentication に入れる値を返す。
func (s *Service) ReauthenticateWithTwoFactorCode(ctx context.Context, userID uuid.UUID, challenge, code string) (string, error) {
	checked, err := s.checkTwoFactor(ctx, challenge, code)
	if err != nil {
		// 2段階認証の文言は、ログインできないことを伝えるので、ログイン中の画面に合う文言に替える。
		if refused := (*Error)(nil); errors.As(err, &refused) && refused.Message == MessageTwoFactorLocked {
			return "", errBusiness(MessageReauthenticationLocked)
		}
		return "", err
	}
	user, err := s.findLoginAccount(ctx, userID)
	if err != nil {
		return "", err
	}
	if checked != userID || !s.twoFactorPasswordUnchanged(challenge, user.PasswordHash.String) {
		return "", errBusiness(MessageInvalidTwoFactorSession)
	}
	return s.issueReauthentication(ctx, userID, user.TokenVersion, scopeFull)
}

// OIDCReauthenticationPurpose は、連携先での確かめ直しのあとに、画面が続ける操作である。
type OIDCReauthenticationPurpose string

const (
	// OIDCReauthenticationPasskey は、パスキーの登録のための確かめ直しである。
	OIDCReauthenticationPasskey OIDCReauthenticationPurpose = "passkey"
	// OIDCReauthenticationEmail は、メールアドレスの設定のための確かめ直しである。
	OIDCReauthenticationEmail OIDCReauthenticationPurpose = "email"
)

type oidcReauthentication struct {
	UserID  uuid.UUID                   `json:"userId"`
	Version int64                       `json:"version"`
	Purpose OIDCReauthenticationPurpose `json:"purpose"`
}

// StartOIDCReauthentication は、Google か GitHub のアカウントでログインし直す確かめ直しを始める。
// パスキーかパスワードを持つ利用者は、そちらで確かめ直せるので断る。
func (s *Service) StartOIDCReauthentication(
	ctx context.Context, userID uuid.UUID, provider string, purpose OIDCReauthenticationPurpose, redirectURI string,
) (OIDCStart, error) {
	if purpose != OIDCReauthenticationPasskey && purpose != OIDCReauthenticationEmail {
		return OIDCStart{}, errInvalidInput(map[string][]string{})
	}
	q := sqlcgen.New(s.deps.Pool)
	u, err := loadStoredUserOr(ctx, q, userID, errCredentialsNotFound(MessageInvalidAccess))
	if err != nil {
		return OIDCStart{}, err
	}
	if u.HasPasskey || u.Row.Password.Valid || !hasProvider(u, strings.ToLower(provider)) {
		return OIDCStart{}, errBusiness(MessageReauthenticationUnavailable)
	}
	version, err := loadTokenVersion(ctx, q, userID)
	if err != nil {
		return OIDCStart{}, err
	}
	start, err := s.StartOIDC(ctx, provider, redirectURI)
	if err != nil {
		return OIDCStart{}, err
	}
	r := oidcReauthentication{UserID: userID, Version: version, Purpose: purpose}
	if err := s.setRecord(ctx, oidcReauthenticationKeyPrefix+start.State, r, oidcSessionValidity); err != nil {
		return OIDCStart{}, err
	}
	// 連携先にログインしたままでも、アカウントを選ぶ画面を出させる。
	start.URL += "&prompt=select_account"
	return start, nil
}

func hasProvider(u StoredUser, name string) bool {
	return slices.ContainsFunc(u.Providers, func(p sqlcgen.InsertUserAuthProviderParams) bool {
		return strings.ToLower(p.ProviderName) == name
	})
}

// ログインの記録なら偽を返す。
func (s *Service) findOIDCReauthentication(ctx context.Context, state string) (oidcReauthentication, bool, error) {
	text, ok, err := s.getText(ctx, oidcReauthenticationKeyPrefix+state)
	if err != nil || !ok {
		return oidcReauthentication{}, false, err
	}
	var r oidcReauthentication
	if json.Unmarshal([]byte(text), &r) != nil {
		// ログインとして続けると、確かめ直しのつもりの人をほかのアカウントでログインさせるので、誤りにする。
		return oidcReauthentication{}, false, errors.New("auth: 確かめ直しの記録を読めない")
	}
	return r, true, nil
}

// Cookie の reauthentication に入れる値を返す。
func (s *Service) finishOIDCReauthentication(ctx context.Context, r oidcReauthentication, provider string, info oidcUserInfo) (string, error) {
	q := sqlcgen.New(s.deps.Pool)
	u, err := loadStoredUserOr(ctx, q, r.UserID, errors.New("auth: 確かめ直す利用者が居ない"))
	if err != nil {
		return "", err
	}
	same := info.providerUserID != nil && slices.ContainsFunc(u.Providers, func(p sqlcgen.InsertUserAuthProviderParams) bool {
		return strings.ToLower(p.ProviderName) == provider && p.ProviderUserID == *info.providerUserID
	})
	if !same {
		return "", errOIDCOtherAccount
	}
	return s.issueReauthentication(ctx, r.UserID, r.Version, scopeFull)
}
