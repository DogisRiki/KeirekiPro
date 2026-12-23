package auth

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"errors"
	"fmt"
	"strconv"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// 送信数の上限は、maillimit.go が扱う。
// 確認のリンクの値の形と Redis のキーは、前に送ったリンクを読めるように変えない。
//
// 確認のリンクの値は、HS256 の JWT で、項目は aud、jti、sub、purpose、email、lexp(リンクの期限の秒)である。
// exp を持たないので、値を読むときは期限を確かめない。期限は、値を読んだ側が lexp で確かめる。
// 今のリンクの記録は、キー email-verification:current:<sub> に jti を、リンクの有効な時間で置く。
// 新しいリンクを送ると記録が上書きされるので、前のリンクは使えなくなる。目的が REGISTRATION のリンクの記録は、
// registration.go が、登録の途中の記録の中に置く。

const (
	emailVerificationAudience           = "keirekipro-email-verification"
	emailVerificationKeyDerivationLabel = "keirekipro-email-verification-v1"
	emailVerificationCurrentKeyPrefix   = "email-verification:current:"
)

// emailVerificationPurpose は、確認のリンクの目的である。名前は、リンクの値の purpose に書くので変えない。
type emailVerificationPurpose string

const (
	purposeRegistration  emailVerificationPurpose = "REGISTRATION"
	purposeAccountEmail  emailVerificationPurpose = "ACCOUNT_EMAIL"
	purposePendingEmail  emailVerificationPurpose = "PENDING_EMAIL"
	purposePasswordReset emailVerificationPurpose = "PASSWORD_RESET"
)

func (p emailVerificationPurpose) linkValidity() (time.Duration, bool) {
	switch p {
	case purposeRegistration, purposeAccountEmail, purposePendingEmail:
		return 24 * time.Hour, true
	case purposePasswordReset:
		return 10 * time.Minute, true
	default:
		return 0, false
	}
}

type emailVerificationClaims struct {
	JTI           string
	SubjectID     uuid.UUID
	Purpose       emailVerificationPurpose
	Email         string
	LinkExpiresAt time.Time
}

// emailVerificationReadClaims は、確認のリンクの値を読むときの項目である。
// jti と sub は、RegisteredClaims の同じ名前の項目より浅い位置に置き、項目が無い値と null の値を、
// 空の文字列と分けて読む。aud は RegisteredClaims が読み、golang-jwt が確かめる。
type emailVerificationReadClaims struct {
	JTI           *string `json:"jti"`
	Subject       *string `json:"sub"`
	Purpose       *string `json:"purpose"`
	Email         *string `json:"email"`
	LinkExpiresAt *int64  `json:"lexp"`
	jwt.RegisteredClaims
}

func emailVerificationKey(secret string) []byte {
	return derivedKey(secret, emailVerificationKeyDerivationLabel)
}

// derivedKey は、署名の鍵を、HMAC-SHA256(secret, label)で導く。使い道ごとに鍵を分け、ある使い道の値を、
// 別の使い道の値として受け付けないようにするためである。
func derivedKey(secret, label string) []byte {
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(label))
	return mac.Sum(nil)
}

func (s *Service) issueEmailVerificationToken(c emailVerificationClaims) (string, error) {
	token := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
		"aud":     emailVerificationAudience,
		"jti":     c.JTI,
		"sub":     c.SubjectID.String(),
		"purpose": string(c.Purpose),
		"email":   c.Email,
		"lexp":    c.LinkExpiresAt.Unix(),
	})
	signed, err := token.SignedString(emailVerificationKey(s.deps.JWT.Secret))
	if err != nil {
		return "", fmt.Errorf("auth: 確認のリンクの値に署名できない: %w", err)
	}
	return signed, nil
}

// readEmailVerificationToken は、確認のリンクの値を読む。署名か aud が合わないとき、5つの項目のどれかが無いとき、
// sub が UUID でないとき、purpose が知らない目的のときは、偽を返す。署名の方式を HS256 に限り、
// exp と nbf と iat があれば猶予無しで確かめる。
func (s *Service) readEmailVerificationToken(token string) (emailVerificationClaims, bool) {
	var c emailVerificationReadClaims
	_, err := jwt.ParseWithClaims(token, &c,
		func(*jwt.Token) (any, error) { return emailVerificationKey(s.deps.JWT.Secret), nil },
		jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}),
		jwt.WithAudience(emailVerificationAudience),
		jwt.WithIssuedAt(),
		jwt.WithTimeFunc(s.deps.Now),
	)
	if err != nil {
		return emailVerificationClaims{}, false
	}
	if c.JTI == nil || c.Subject == nil || c.Purpose == nil || c.Email == nil || c.LinkExpiresAt == nil {
		return emailVerificationClaims{}, false
	}
	subjectID, err := uuid.Parse(*c.Subject)
	if err != nil {
		return emailVerificationClaims{}, false
	}
	purpose := emailVerificationPurpose(*c.Purpose)
	if _, ok := purpose.linkValidity(); !ok {
		return emailVerificationClaims{}, false
	}
	return emailVerificationClaims{
		JTI:           *c.JTI,
		SubjectID:     subjectID,
		Purpose:       purpose,
		Email:         *c.Email,
		LinkExpiresAt: time.Unix(*c.LinkExpiresAt, 0),
	}, true
}

func (s *Service) putCurrentEmailVerification(ctx context.Context, subjectID uuid.UUID, jti string, ttl time.Duration) error {
	return s.setText(ctx, emailVerificationCurrentKeyPrefix+subjectID.String(), jti, ttl)
}

func (s *Service) findCurrentEmailVerification(ctx context.Context, subjectID uuid.UUID) (string, bool, error) {
	return s.getText(ctx, emailVerificationCurrentKeyPrefix+subjectID.String())
}

func (s *Service) consumeCurrentEmailVerification(ctx context.Context, subjectID uuid.UUID, jti string) (bool, error) {
	return s.consumeTextIfEqual(ctx, emailVerificationCurrentKeyPrefix+subjectID.String(), jti)
}

func (s *Service) clearCurrentEmailVerification(ctx context.Context, subjectID uuid.UUID) error {
	return s.deleteKey(ctx, emailVerificationCurrentKeyPrefix+subjectID.String())
}

type emailVerificationLink struct {
	url      string
	jti      string
	validity time.Duration
}

func (l emailVerificationLink) mail(app config.App) mail {
	return emailVerificationMail(app, l.url, linkLifetimeText(l.validity))
}

func (s *Service) newEmailVerificationLink(email string, subjectID uuid.UUID, purpose emailVerificationPurpose) (emailVerificationLink, error) {
	validity, ok := purpose.linkValidity()
	if !ok {
		return emailVerificationLink{}, fmt.Errorf("auth: 確認のリンクの目的 %q を知らない", purpose)
	}
	jti, err := uuid.NewRandomFromReader(readFunc(s.deps.Random))
	if err != nil {
		return emailVerificationLink{}, fmt.Errorf("auth: 乱数を読めない: %w", err)
	}
	token, err := s.issueEmailVerificationToken(emailVerificationClaims{
		JTI:           jti.String(),
		SubjectID:     subjectID,
		Purpose:       purpose,
		Email:         email,
		LinkExpiresAt: s.deps.Now().Add(validity),
	})
	if err != nil {
		return emailVerificationLink{}, err
	}
	// 値を # のあとに置き、ブラウザが要求にも Referer にも載せないようにする
	return emailVerificationLink{url: s.deps.App.FrontendBaseURL + "/email/verify#" + token, jti: jti.String(), validity: validity}, nil
}

// sendEmailVerification は、リンクの値を作り、今のリンクの記録を置いてから、email へ確認のメールを送る。
// 送信数の上限は sendLimitedMail が守る。宛先ごとの上限で送らないときは、何も置かずに、送り直しを求めた利用者に見せる文言を返す。
// メールを送れないときは、今のリンクの記録を消してから、誤りを返す。
// 目的が REGISTRATION のメールは sendRegistrationVerification で送る。
func (s *Service) sendEmailVerification(ctx context.Context, email string, subjectID uuid.UUID, purpose emailVerificationPurpose) (refusal string, err error) {
	return s.sendLimitedMail(ctx, email, func() error {
		return s.sendCountedEmailVerification(ctx, email, subjectID, purpose)
	})
}

// sendCountedEmailVerification は、送信数に数え終えた確認のメールを送る。送り方は sendEmailVerification のとおりである。
func (s *Service) sendCountedEmailVerification(ctx context.Context, email string, subjectID uuid.UUID, purpose emailVerificationPurpose) error {
	link, err := s.newEmailVerificationLink(email, subjectID, purpose)
	if err != nil {
		return err
	}
	// 前に送ったリンクを使えなくする
	if err := s.putCurrentEmailVerification(ctx, subjectID, link.jti, link.validity); err != nil {
		return err
	}
	if err := s.sendMail(ctx, email, link.mail(s.deps.App)); err != nil {
		return errors.Join(err, s.clearCurrentEmailVerification(ctx, subjectID))
	}
	return nil
}

// sendPendingEmailVerification は、利用者 subjectID の設定待ちのメールアドレス email へ、目的 PENDING_EMAIL の確認のメールを送る。
// ほかの利用者がメールアドレスに使っていれば、代わりに、設定できないことを知らせるメールを送り、今のリンクの記録を消す。
// 送信数の数え方と返す値はどちらも同じにし、使われているかどうかを、設定した利用者に見分けさせない。
func (s *Service) sendPendingEmailVerification(ctx context.Context, q *sqlcgen.Queries, email string, subjectID uuid.UUID) (refusal string, err error) {
	inUse, err := emailUsedByOther(ctx, q, email, subjectID)
	if err != nil {
		return "", err
	}
	if !inUse {
		return s.sendEmailVerification(ctx, email, subjectID, purposePendingEmail)
	}
	return s.sendLimitedMail(ctx, email, func() error {
		if err := s.clearCurrentEmailVerification(ctx, subjectID); err != nil {
			return err
		}
		return s.sendMail(ctx, email, emailNotSettableMail(s.deps.App))
	})
}

// emailUsedByOther は、subjectID のほかの利用者が email をメールアドレスに使っているかを返す。
// loadAccountByEmail は、2段階認証と管理者の決まりに反する利用者を誤りにする。その誤りを返すと、メールアドレスが使われて
// いることが伝わり、設定待ちの利用者が Google か GitHub でログインできなくなるので、ここでは使わない。
func emailUsedByOther(ctx context.Context, q *sqlcgen.Queries, email string, subjectID uuid.UUID) (bool, error) {
	rows, err := q.GetUserRowsByEmail(ctx, pgtype.Text{String: email, Valid: true})
	if err != nil {
		return false, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	return len(rows) > 0 && rows[0].UID.Bytes != subjectID, nil
}

// linkLifetimeText は、リンクの有効な時間を、分の端数が無ければ「24時間」のように時間で、あれば「10分」のように分で書く。
func linkLifetimeText(d time.Duration) string {
	minutes := int64(d / time.Minute)
	if minutes%60 == 0 {
		return strconv.FormatInt(int64(d/time.Hour), 10) + "時間"
	}
	return strconv.FormatInt(minutes, 10) + "分"
}

// emailVerificationResult は、確認のリンクを使った結果の名前である。名前は、応答の result に書いて画面が読むので変えない。
type emailVerificationResult string

const (
	resultVerified         emailVerificationResult = "VERIFIED"
	resultAlreadyVerified  emailVerificationResult = "ALREADY_VERIFIED"
	resultExpired          emailVerificationResult = "EXPIRED"
	resultInvalid          emailVerificationResult = "INVALID"
	resultRegistrationGone emailVerificationResult = "REGISTRATION_GONE"
	resultEmailTaken       emailVerificationResult = "EMAIL_TAKEN"
	// resultRegistrationReady は、登録のリンクを使えて、ユーザー名の入力とパスキーの作成を待つときの結果の名前である。
	resultRegistrationReady emailVerificationResult = "REGISTRATION_READY"
	// linkUsable は、リンクを使えることを表す分類である。結果の名前ではないので、応答に書かない。
	linkUsable emailVerificationResult = "USABLE"
)

// classifyEmailVerificationLink は、次の順と条件で、確認のリンクを分類する。使えるリンクなら linkUsable を、使えなければ結果の名前を返す。
//
//  1. 利用者が居て、メールアドレスの確認が済み、メールアドレスがリンクと同じなら ALREADY_VERIFIED
//  2. 期限の前で、今のリンクの記録の値の ID がリンクと同じなら linkUsable
//  3. 利用者が居て、目的の宛先(PENDING_EMAIL なら設定待ちのメールアドレス、ほかはメールアドレス)が
//     リンクと同じなら EXPIRED、そうでなければ INVALID
//
// 目的が REGISTRATION のリンクは、classifyRegistrationLink の順と条件で分類する。
func (s *Service) classifyEmailVerificationLink(ctx context.Context, c emailVerificationClaims) (emailVerificationResult, error) {
	if c.Purpose == purposeRegistration {
		return s.classifyRegistrationLink(ctx, c)
	}
	user, found, err := s.findAccountByID(ctx, c.SubjectID)
	if err != nil {
		return "", err
	}
	if found && user.EmailVerified && user.Email.String == c.Email {
		return resultAlreadyVerified, nil
	}
	live, err := s.isLiveEmailVerificationLink(ctx, c)
	if err != nil {
		return "", err
	}
	if live {
		return linkUsable, nil
	}
	target := user.Email
	if c.Purpose == purposePendingEmail {
		target = user.PendingEmail
	}
	if found && target.Valid && target.String == c.Email {
		return resultExpired, nil
	}
	return resultInvalid, nil
}

// 今の時刻が期限ちょうどなら、期限の後とする。
func (s *Service) isLiveEmailVerificationLink(ctx context.Context, c emailVerificationClaims) (bool, error) {
	if !s.deps.Now().Before(c.LinkExpiresAt) {
		return false, nil
	}
	jti, found, err := s.findCurrentEmailVerification(ctx, c.SubjectID)
	if err != nil {
		return false, err
	}
	return found && jti == c.JTI, nil
}

// completeEmailVerification は、今のリンクの記録を消費したあとの書き換えを、目的ごとに行う。
// 目的が PASSWORD_RESET のリンクは再設定の値を作る呼び出し元が、REGISTRATION のリンクは CompleteRegistration が扱うので、
// この関数は書き換えずに誤りを返す。
func (s *Service) completeEmailVerification(ctx context.Context, c emailVerificationClaims) (emailVerificationResult, error) {
	switch c.Purpose {
	case purposePendingEmail:
		err := s.promotePendingEmail(ctx, c.SubjectID, c.Email)
		if isIntegrityViolation(err) {
			return resultEmailTaken, nil
		}
		if err != nil {
			return "", err
		}
		return resultVerified, nil
	case purposeAccountEmail:
		if err := s.verifyAccountEmail(ctx, c.SubjectID, c.Email); err != nil {
			return "", err
		}
		return resultVerified, nil
	default:
		return "", fmt.Errorf("auth: 目的 %s の確認のリンクは、呼び出し元が書き換える", c.Purpose)
	}
}

// メールはトランザクションの中で送るので、送れなければ足した行をすべて取り消す。
func (s *Service) createVerifiedUser(ctx context.Context, q *sqlcgen.Queries, userID uuid.UUID, email, username string, p newPasskey, r registrationRequest) error {
	now := s.dbNow()
	id := pgtype.UUID{Bytes: userID, Valid: true}
	u := StoredUser{
		Row: sqlcgen.UpsertUserParams{
			ID:              id,
			Email:           nullableText(email),
			Username:        nullableText(username),
			CreatedAt:       now,
			UpdatedAt:       now,
			EmailVerifiedAt: now,
			AdminMailOptIn:  !r.AdminMailOptOut,
		},
		Roles: []string{"USER"},
	}
	if err := saveUser(ctx, q, u); err != nil {
		return err
	}
	if err := q.InsertTokenVersion(ctx, sqlcgen.InsertTokenVersionParams{UserID: id, UpdatedAt: now}); err != nil {
		return fmt.Errorf("auth: 世代の番号の行を足せない: %w", err)
	}
	if err := s.insertPasskey(ctx, q, id, p, now); err != nil {
		return err
	}
	if err := s.sendMail(ctx, email, userRegisteredMail(s.deps.App, username)); err != nil {
		return err
	}
	return s.sendPasskeyRegisteredMail(ctx, u.Row, p.name, now)
}

// verifyAccountEmail は、利用者のメールアドレスがリンクと同じなら、確認した日時と更新日時を今の時刻にして保存する。
// 確認済みなら、日時を変えずに同じ値を保存する。メールアドレスがリンクと違えば、確認のリンクが無効な 400 の誤りを返す。
func (s *Service) verifyAccountEmail(ctx context.Context, id uuid.UUID, email string) error {
	return s.inUserTransaction(ctx, id, func(q *sqlcgen.Queries) error {
		u, err := loadStoredUser(ctx, q, id)
		if err != nil {
			return err
		}
		if !u.Row.Email.Valid || u.Row.Email.String != email {
			return errBusiness(MessageInvalidVerificationLink)
		}
		if !u.Row.EmailVerifiedAt.Valid {
			now := s.dbNow()
			u.Row.UpdatedAt = now
			u.Row.EmailVerifiedAt = now
		}
		return saveUser(ctx, q, u)
	})
}

// promotePendingEmail は、設定待ちのメールアドレスがリンクと同じなら、それをメールアドレスに移して確認済みにし、
// 設定待ちを空にして保存する。設定待ちがリンクと違えば、確認のリンクが無効な 400 の誤りを返す。
// 利用者がすでにメールアドレスを持っていれば、MessagePendingEmailMissing の 400 の誤りを返す。
func (s *Service) promotePendingEmail(ctx context.Context, id uuid.UUID, email string) error {
	return s.inUserTransaction(ctx, id, func(q *sqlcgen.Queries) error {
		u, err := loadStoredUser(ctx, q, id)
		if err != nil {
			return err
		}
		if !u.Row.PendingEmail.Valid || u.Row.PendingEmail.String != email {
			return errBusiness(MessageInvalidVerificationLink)
		}
		if u.Row.Email.Valid {
			return errBusiness(MessagePendingEmailMissing)
		}
		now := s.dbNow()
		u.Row.Email = u.Row.PendingEmail
		u.Row.PendingEmail = pgtype.Text{}
		u.Row.UpdatedAt = now
		u.Row.EmailVerifiedAt = now
		return saveUser(ctx, q, u)
	})
}

func nullableText(v string) pgtype.Text {
	return pgtype.Text{String: v, Valid: v != ""}
}

// StoredUser は、saveUser が書き、loadStoredUser が読む、利用者1人の行と連携の行と役割の行である。
type StoredUser struct {
	Row       sqlcgen.UpsertUserParams
	Providers []sqlcgen.InsertUserAuthProviderParams
	Roles     []string
	// HasPasskey は、読んだときにパスキーがあったかである。saveUser は、パスキーの行を変えない。
	HasPasskey bool
}

// loadStoredUser は、トランザクションの中で利用者 id の行を読む。accountFromRows と同じく、
// 2段階認証と管理者の決まりに反する利用者なら 400 の誤りを返す。居なければ、確認のリンクが無効な 400 の誤りを返す。
func loadStoredUser(ctx context.Context, q *sqlcgen.Queries, id uuid.UUID) (StoredUser, error) {
	return loadStoredUserOr(ctx, q, id, errBusiness(MessageInvalidVerificationLink))
}

func loadStoredUserOr(ctx context.Context, q *sqlcgen.Queries, id uuid.UUID, notFound error) (StoredUser, error) {
	rows, err := q.GetUserRowsByID(ctx, pgtype.UUID{Bytes: id, Valid: true})
	if err != nil {
		return StoredUser{}, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	converted := make([]sqlcgen.GetUserRowsByEmailRow, len(rows))
	for i, r := range rows {
		converted[i] = sqlcgen.GetUserRowsByEmailRow(r)
	}
	acc, found, err := accountFromRows(converted)
	if err != nil {
		return StoredUser{}, err
	}
	if !found {
		return StoredUser{}, notFound
	}
	first := rows[0]
	u := StoredUser{
		Row: sqlcgen.UpsertUserParams{
			ID:                   first.UID,
			Email:                first.UEmail,
			Password:             first.UPassword,
			Username:             first.UUsername,
			ProfileImage:         first.UProfileImage,
			TwoFactorAuthEnabled: first.UTwoFactorAuthEnabled,
			CreatedAt:            first.UCreatedAt,
			UpdatedAt:            first.UUpdatedAt,
			EmailVerifiedAt:      first.UEmailVerifiedAt,
			PendingEmail:         first.UPendingEmail,
			AdminMailOptIn:       first.UAdminMailOptIn,
		},
		Roles:      acc.Roles,
		HasPasskey: acc.HasPasskey,
	}
	seen := map[[16]byte]bool{}
	for _, r := range rows {
		if !r.PID.Valid || seen[r.PID.Bytes] {
			continue
		}
		seen[r.PID.Bytes] = true
		u.Providers = append(u.Providers, sqlcgen.InsertUserAuthProviderParams{
			ID:             r.PID,
			UserID:         first.UID,
			ProviderName:   r.PProviderName.String,
			ProviderUserID: r.PProviderUserID.String,
			CreatedAt:      r.PCreatedAt,
			UpdatedAt:      r.PUpdatedAt,
		})
	}
	return u, nil
}

// saveUser は、利用者の行を書き、連携の行を消して足し直し、役割の行を消して足し直す。
func saveUser(ctx context.Context, q *sqlcgen.Queries, u StoredUser) error {
	if err := q.UpsertUser(ctx, u.Row); err != nil {
		return fmt.Errorf("auth: 利用者の行を書けない: %w", err)
	}
	if err := q.DeleteUserAuthProviders(ctx, u.Row.ID); err != nil {
		return fmt.Errorf("auth: 連携の行を消せない: %w", err)
	}
	for _, p := range u.Providers {
		if err := q.InsertUserAuthProvider(ctx, p); err != nil {
			return fmt.Errorf("auth: 連携の行を足せない: %w", err)
		}
	}
	if err := q.DeleteUserRoles(ctx, u.Row.ID); err != nil {
		return fmt.Errorf("auth: 役割の行を消せない: %w", err)
	}
	for _, role := range u.Roles {
		if err := q.InsertUserRole(ctx, sqlcgen.InsertUserRoleParams{UserID: u.Row.ID, RoleName: role}); err != nil {
			return fmt.Errorf("auth: 役割の行を足せない: %w", err)
		}
	}
	return nil
}

func (s *Service) inTransaction(ctx context.Context, fn func(q *sqlcgen.Queries) error) error {
	tx, err := s.deps.Pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("auth: トランザクションを始められない: %w", err)
	}
	defer func() { _ = tx.Rollback(context.WithoutCancel(ctx)) }()
	if err := fn(sqlcgen.New(tx)); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("auth: トランザクションを確定できない: %w", err)
	}
	return nil
}

// integrityViolationClasses は、データの整合の誤りとみなす SQLSTATE の分類である。分類は、SQLSTATE の先頭の2文字である。
var integrityViolationClasses = map[string]bool{"01": true, "02": true, "22": true, "23": true, "27": true, "44": true}

// isIntegrityViolation は、err が、データの整合の誤りにあたる PostgreSQL の誤りかを返す。SQLSTATE が 21000 のときと、
// SQLSTATE の分類が integrityViolationClasses に当たるときに真を返す。一意の制約の違反の 23505 と、
// そのほかの制約の違反の 23000、23502、23503、23514 は、分類 23 に当たる。
func isIntegrityViolation(err error) bool {
	var pgErr *pgconn.PgError
	if !errors.As(err, &pgErr) {
		return false
	}
	if pgErr.Code == "21000" {
		return true
	}
	return len(pgErr.Code) >= 2 && integrityViolationClasses[pgErr.Code[:2]]
}
