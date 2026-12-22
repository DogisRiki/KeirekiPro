package auth

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// このファイルは、ログインしていない利用者が、登録用のトークンでパスキーを登録する処理を扱う。
// トークンの記録は、キー passkey-enrollment:<トークン> に JSON で10分置く。
// 記録には世代の番号を入れるので、パスワードの再設定やパスキーの登録でログインの状態を無効にすると、前のトークンも使えなくなる。

const (
	passkeyEnrollmentKeyPrefix = "passkey-enrollment:"
	passkeyEnrollmentValidity  = 10 * time.Minute
)

// passkeyEnrollmentKind は、登録用のトークンを出した場面である。
type passkeyEnrollmentKind string

const (
	// enrollmentRecovery は、パスキーを使えなくなった利用者が、メールのリンクから登録し直すときである。
	enrollmentRecovery passkeyEnrollmentKind = "recovery"
	// enrollmentReset は、パスワードを再設定した利用者に、続けて登録を案内するときである。
	enrollmentReset passkeyEnrollmentKind = "reset"
	// enrollmentAdmin は、まだ一度も登録していない管理者が、パスワードと確認のコードのあとに必ず登録するときである。
	enrollmentAdmin passkeyEnrollmentKind = "admin"
)

type passkeyEnrollment struct {
	UserID  uuid.UUID             `json:"userId"`
	Version int64                 `json:"version"`
	Kind    passkeyEnrollmentKind `json:"kind"`
}

func (s *Service) issuePasskeyEnrollment(ctx context.Context, userID uuid.UUID, version int64, kind passkeyEnrollmentKind) (string, error) {
	token, err := randomToken(s.deps.Random)
	if err != nil {
		return "", err
	}
	e := passkeyEnrollment{UserID: userID, Version: version, Kind: kind}
	if err := s.setRecord(ctx, passkeyEnrollmentKeyPrefix+token, e, passkeyEnrollmentValidity); err != nil {
		return "", err
	}
	return token, nil
}

// checkPasskeyEnrollment は、トークンの記録と利用者を読み、今も登録に使えるかを確かめる。使えなければ
// MessageInvalidEnrollmentLink で断る。
//
// 管理者は、メールのリンクやパスワードの再設定からは登録できない。管理者のメールを読める人に、管理者の権限を渡さないためである。
// 管理者の登録用のトークンも、パスキーを登録したあとは使えない。
func (s *Service) checkPasskeyEnrollment(ctx context.Context, q *sqlcgen.Queries, token string) (passkeyEnrollment, StoredUser, error) {
	invalid := errBusiness(MessageInvalidEnrollmentLink)
	text, ok, err := s.getText(ctx, passkeyEnrollmentKeyPrefix+token)
	if err != nil {
		return passkeyEnrollment{}, StoredUser{}, err
	}
	var e passkeyEnrollment
	if !ok || json.Unmarshal([]byte(text), &e) != nil {
		return passkeyEnrollment{}, StoredUser{}, invalid
	}
	u, err := loadStoredUserOr(ctx, q, e.UserID, invalid)
	if err != nil {
		return passkeyEnrollment{}, StoredUser{}, err
	}
	version, err := loadTokenVersion(ctx, q, e.UserID)
	if err != nil {
		return passkeyEnrollment{}, StoredUser{}, err
	}
	admin := slices.Contains(u.Roles, adminRole)
	if e.Version != version || admin != (e.Kind == enrollmentAdmin) || (admin && u.HasPasskey) {
		return passkeyEnrollment{}, StoredUser{}, invalid
	}
	return e, u, nil
}

// RequestPasskeyEnrollment は、パスキーの再登録を受け付ける。送信数の上限と、アカウントの有無を答えから見分けられないように
// する扱いは、RequestPasswordReset と同じである。
func (s *Service) RequestPasskeyEnrollment(ctx context.Context, email string) error {
	return s.requestMail(ctx, email, "passkey_enrollment_mail_failed", s.sendPasskeyEnrollment)
}

// sendPasskeyEnrollment は、確認済みの一般の利用者に、登録のリンクのメールを送る。ほかの利用者には何も送らない。
func (s *Service) sendPasskeyEnrollment(ctx context.Context, email string) error {
	a, found, err := s.findAccountByEmail(ctx, email)
	if err != nil || !found || !a.EmailVerified {
		return err
	}
	return s.sendPasskeyEnrollmentLink(ctx, a)
}

func (s *Service) sendPasskeyEnrollmentLink(ctx context.Context, a account) error {
	if slices.Contains(a.Roles, adminRole) {
		return nil
	}
	token, err := s.issuePasskeyEnrollment(ctx, a.ID, a.TokenVersion, enrollmentRecovery)
	if err != nil {
		return err
	}
	link := s.deps.App.FrontendBaseURL + "/passkey/reset/" + token
	return s.sendMail(ctx, a.Email.String, passkeyEnrollmentMail(s.deps.App, link))
}

// VerifyPasskeyEnrollment は、登録用のトークンが今も使えるかを確かめる。
func (s *Service) VerifyPasskeyEnrollment(ctx context.Context, token string) error {
	_, _, err := s.checkPasskeyEnrollment(ctx, sqlcgen.New(s.deps.Pool), token)
	return err
}

// StartPasskeyEnrollment は、登録用のトークンでのパスキーの作成を始める。
// 前のパスキーは登録のときに消えるので、同じ端末で作り直せるように、前のパスキーを持つ端末を断らない。
func (s *Service) StartPasskeyEnrollment(ctx context.Context, token string) (PasskeyOptions, error) {
	e, u, err := s.checkPasskeyEnrollment(ctx, sqlcgen.New(s.deps.Pool), token)
	if err != nil {
		return PasskeyOptions{}, err
	}
	name := s.passkeyUserName(u.Row.Email, u.Row.Username)
	return s.beginPasskeyCreation(ctx, ceremonyEnrollment, passkeyUser{id: e.UserID, name: name}, enrollmentBinding(token))
}

// enrollmentBinding は、作成の始まりと終わりが同じトークンかを見分ける値を作る。トークンを2つの記録に残さないようにハッシュにする。
func enrollmentBinding(token string) string {
	sum := sha256.Sum256([]byte(token))
	return base64.RawURLEncoding.EncodeToString(sum[:])
}

// CompletePasskeyEnrollment は、作ったパスキーを登録し、前からあるパスキーとパスワードを消し、すべての端末をログアウトさせる。
// 管理者が必須の登録をしたときだけ、ログインの状態の値を返す。パスワードと確認のコードで、本人を確かめ終えているためである。
func (s *Service) CompletePasskeyEnrollment(ctx context.Context, token, ceremony string, credential []byte, userAgent string) (SessionTokens, error) {
	e, u, err := s.checkPasskeyEnrollment(ctx, sqlcgen.New(s.deps.Pool), token)
	if err != nil {
		return SessionTokens{}, err
	}
	name := s.passkeyUserName(u.Row.Email, u.Row.Username)
	p, err := s.finishPasskeyCreation(ctx, ceremony, ceremonyEnrollment,
		passkeyUser{id: e.UserID, name: name}, enrollmentBinding(token), credential, userAgent)
	if err != nil {
		return SessionTokens{}, err
	}
	var version int64
	err = s.inUserTransaction(ctx, e.UserID, func(q *sqlcgen.Queries) error {
		// 待つ間に、同じトークンの先の登録が終わっていることがある。
		_, u, err := s.checkPasskeyEnrollment(ctx, q, token)
		if err != nil {
			return err
		}
		if err := q.DeleteUserPasskeys(ctx, u.Row.ID); err != nil {
			return wrapPasskeyDelete(err)
		}
		if err := s.addPasskey(ctx, q, &u, p); err != nil {
			return err
		}
		version, err = s.endSessions(ctx, q, e.UserID)
		if err != nil {
			return err
		}
		return s.deleteKey(ctx, passkeyEnrollmentKeyPrefix+token)
	})
	if isIntegrityViolation(err) {
		return SessionTokens{}, errBusiness(MessageWebAuthnRegistrationFailed)
	}
	if err != nil || e.Kind != enrollmentAdmin {
		return SessionTokens{}, err
	}
	return s.issueSession(ctx, e.UserID, u.Roles, version)
}

// addPasskey は、パスキーの行を足し、パスワードを消して、登録したことをメールで知らせる。
// パスワードを残すと、盗まれたパスワードでログインされるので、パスキーと一緒に持たせない。
// 2段階認証はパスワードのログインのための設定なので、一緒に無効にする。
func (s *Service) addPasskey(ctx context.Context, q *sqlcgen.Queries, u *StoredUser, p newPasskey) error {
	now := s.dbNow()
	if err := s.insertPasskey(ctx, q, u.Row.ID, p, now); err != nil {
		return err
	}
	u.HasPasskey = true
	u.Row.Password, u.Row.TwoFactorAuthEnabled = pgtype.Text{}, false
	u.Row.UpdatedAt = now
	if err := saveUser(ctx, q, *u); err != nil {
		return err
	}
	return s.sendPasskeyRegisteredMail(ctx, u.Row, p.name, now)
}

// endSessions は、世代の番号を上げ、ログインを続けるための値をすべて消して、上げたあとの番号を返す。
func (s *Service) endSessions(ctx context.Context, q *sqlcgen.Queries, userID uuid.UUID) (int64, error) {
	if err := s.BumpTokenVersion(ctx, q, userID); err != nil {
		return 0, err
	}
	version, err := loadTokenVersion(ctx, q, userID)
	if err != nil {
		return 0, err
	}
	return version, s.removeAllRefreshTokens(ctx, userID)
}
