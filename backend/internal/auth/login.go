package auth

import (
	"context"
	"errors"
	"fmt"
	"slices"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"golang.org/x/crypto/bcrypt"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// unmatchableHash は、どのパスワードとも合わない bcrypt のハッシュである。照らすハッシュが無いときに、このハッシュと照らし、
// ハッシュがあるときと同じ時間をかける。強さは registerBcryptCost と同じにする。
const unmatchableHash = "$2a$10$....................................................."

// knownRoles は、役割の名前を、利用者の役割を並べる順に並べたものである。
// 役割の行は順が決まらないので、利用者の役割は、この順に並べる。
var knownRoles = []string{"USER", "ADMIN"}

// SessionTokens は、ログインの状態の値と、ログインを続けるための値である。
// 認証の受け口は、この順に Cookie accessToken と refreshToken を書く。
type SessionTokens struct {
	AccessToken  string
	RefreshToken string
}

// LoginResult は、パスワードのログインの結果である。TwoFactorChallenge と PasskeyRegistrationToken と Session の
// どれか1つだけに値が入る。
type LoginResult struct {
	// TwoFactorChallenge は、続けて確認のコードが要るときの、途中の記録の値である。
	TwoFactorChallenge string
	// PasskeyRegistrationToken は、パスキーをまだ登録していない管理者が、登録に使うトークンである。
	// 登録を終えるまで、ログインの状態の値を発行しない。
	PasskeyRegistrationToken string
	Session                  SessionTokens
	// Reauthentication は、Session と一緒に Cookie の reauthentication に入れる値である。
	// ログインのすぐあとにパスキーを登録するときに、パスワードをもう一度尋ねないために使う。
	Reauthentication string
}

// account は、利用者の行のうち、ログインと2段階認証の確認が使う項目である。
type account struct {
	ID    uuid.UUID
	Email pgtype.Text
	// PasswordHash は、パスワードのハッシュである。Google か GitHub のログインだけの利用者は Valid が偽である。
	PasswordHash     pgtype.Text
	TwoFactorEnabled bool
	HasPasskey       bool
	// EmailVerified は、メールアドレスと確認した日時の両方があるときに真である。
	EmailVerified bool
	// PendingEmail は、確認を待っている設定待ちのメールアドレスである。無ければ Valid が偽である。
	PendingEmail pgtype.Text
	// Roles は、knownRoles の順に並べた役割の名前である。役割が無ければ空の並びで、nil にしない。
	Roles []string
	// TokenVersion は、PasswordHash と同じ時点の世代の番号である。
	TokenVersion int64
}

// Login は、メールアドレスとパスワードでログインする。利用者が居ないときと、利用者にパスワードが無いときは、
// パスワードが違うときと同じ誤りを、同じ時間をかけて返す。パスワードを照らし、メールアドレスの確認が済んでいるかを
// 確かめてから、2段階認証が有効なら確認のコードを送り、そうでなければログインの状態の値2つを発行する。
// 2段階認証が有効で、アカウントごとの確認のコードの誤りが上限に達していれば、コードを送らずに MessageTwoFactorLocked で断る。
// パスワードを照らしたあとに利用者を読み直し、パスワードが変わっているか利用者が居なければ、パスワードが違うときと
// 同じ誤りにする。パスワードを照らすには時間がかかり、その間にパスワードの変更か退会が終わることがあるためである。
func (s *Service) Login(ctx context.Context, email, password string) (LoginResult, error) {
	user, ok, err := s.findAccountByEmail(ctx, email)
	if err != nil {
		return LoginResult{}, err
	}
	match, err := passwordMatches(password, user.PasswordHash)
	if err != nil {
		return LoginResult{}, err
	}
	if !ok || !match {
		return LoginResult{}, errInvalidCredentials()
	}
	checked := user.PasswordHash
	user, ok, err = s.findAccountByID(ctx, user.ID)
	if err != nil {
		return LoginResult{}, err
	}
	if !ok || user.PasswordHash != checked {
		return LoginResult{}, errInvalidCredentials()
	}
	if !user.EmailVerified {
		return LoginResult{}, errEmailNotVerified(KindUnverifiedAccountEmail)
	}
	if user.TwoFactorEnabled {
		locked, err := s.twoFactorLocked(ctx, user.ID, user.PasswordHash.String)
		if err != nil {
			return LoginResult{}, err
		}
		if locked {
			return LoginResult{}, errBusiness(MessageTwoFactorLocked)
		}
		challenge, err := s.issueTwoFactor(ctx, user.ID, user.Email.String, user.PasswordHash.String)
		if err != nil {
			return LoginResult{}, err
		}
		return LoginResult{TwoFactorChallenge: challenge}, nil
	}
	return s.finishPasswordLogin(ctx, user)
}

// finishPasswordLogin は、パスワードと、要るなら確認のコードを照らし終えた利用者のログインを終える。
func (s *Service) finishPasswordLogin(ctx context.Context, user account) (LoginResult, error) {
	if needsAdminPasskey(user.Roles, user.HasPasskey) {
		token, err := s.issuePasskeyEnrollment(ctx, user.ID, user.TokenVersion, enrollmentAdmin)
		return LoginResult{PasskeyRegistrationToken: token}, err
	}
	session, err := s.issueSession(ctx, user.ID, user.Roles, user.TokenVersion)
	if err != nil {
		return LoginResult{}, err
	}
	reauth, err := s.issueReauthentication(ctx, user.ID, user.TokenVersion, scopeLogin)
	if err != nil {
		return LoginResult{}, err
	}
	return LoginResult{Session: session, Reauthentication: reauth}, nil
}

// needsAdminPasskey は、管理者がパスキーをまだ登録していないかを返す。登録するまで、ログインの状態を持たせない。
func needsAdminPasskey(roles []string, hasPasskey bool) bool {
	return !hasPasskey && slices.Contains(roles, adminRole)
}

// VerifyTwoFactor は、2段階認証の途中の記録の値 challenge と確認のコード code を照らし、合えば
// ログインの状態の値2つを発行する。パスキーをまだ登録していない管理者には、代わりに登録用のトークンを返す。
// 途中の記録と確認のコードを消してから利用者を読み、
// 利用者が居なければ MessageUserInfoUnavailable で断る。途中の記録を作ったあとにパスワードが変わっていれば、
// MessageInvalidTwoFactorSession で断る。Cookie が無いときも、受け口は空の challenge を渡す。
func (s *Service) VerifyTwoFactor(ctx context.Context, challenge, code string) (LoginResult, error) {
	userID, err := s.checkTwoFactor(ctx, challenge, code)
	if err != nil {
		return LoginResult{}, err
	}
	user, ok, err := s.findAccountByID(ctx, userID)
	if err != nil {
		return LoginResult{}, err
	}
	if !ok {
		return LoginResult{}, errBusiness(MessageUserInfoUnavailable)
	}
	if !user.PasswordHash.Valid || !s.twoFactorPasswordUnchanged(challenge, user.PasswordHash.String) {
		return LoginResult{}, errBusiness(MessageInvalidTwoFactorSession)
	}
	return s.finishPasswordLogin(ctx, user)
}

// Refresh は、ログインを続けるための値から、新しいログインの状態の値を作る。
// 値が無いか見つからないときは 401 で断る。利用者が居ないときと、値の世代の番号が今の世代の番号と違うときと、
// 利用者がパスキーをまだ登録していない管理者のときは、値を消してから 401 で断る。
// 空の値は、Cookie が無いときと同じに扱う。
// 新しいログインの状態の値には、ログインを続けるための値の世代の番号を使う。番号を照らしたあとにログインの状態を
// すべて使えなくしたときに、新しい値も使えないようにするためである。
func (s *Service) Refresh(ctx context.Context, refreshToken string) (string, error) {
	if refreshToken == "" {
		return "", errUnauthenticated()
	}
	info, ok, err := s.findRefreshToken(ctx, refreshToken)
	if err != nil {
		return "", err
	}
	if !ok {
		return "", errUnauthenticated()
	}
	version, _, err := s.tokenState(ctx, info.UserID)
	gone := errors.Is(err, ErrInvalidToken)
	if err != nil && !gone {
		return "", err
	}
	if gone || info.TokenVersion != version {
		if err := s.removeRefreshToken(ctx, refreshToken); err != nil {
			return "", err
		}
		return "", errUnauthenticated()
	}
	return s.IssueAccessToken(info.UserID, info.Roles, info.TokenVersion)
}

// Logout は、ログインを続けるための値から、無ければログインの状態の値から利用者を特定し、特定できたら利用者のログインの状態をすべて使えなくし、最後にログインを続けるための値を消す。
// ログインの状態の値を受け付けないときは、利用者を特定できなかったとする。データベースの誤りは返す。
// 空の値は、Cookie が無いときと同じに扱う。
func (s *Service) Logout(ctx context.Context, refreshToken, accessToken string) error {
	userID, ok, err := s.logoutUser(ctx, refreshToken, accessToken)
	if err != nil {
		return err
	}
	if ok {
		if err := s.invalidateSessions(ctx, userID); err != nil {
			return err
		}
	}
	if refreshToken != "" {
		return s.removeRefreshToken(ctx, refreshToken)
	}
	return nil
}

func (s *Service) logoutUser(ctx context.Context, refreshToken, accessToken string) (uuid.UUID, bool, error) {
	if refreshToken != "" {
		info, ok, err := s.findRefreshToken(ctx, refreshToken)
		if err != nil {
			return uuid.Nil, false, err
		}
		if ok {
			return info.UserID, true, nil
		}
	}
	if accessToken == "" {
		return uuid.Nil, false, nil
	}
	p, err := s.VerifyAccessToken(ctx, accessToken)
	if errors.Is(err, ErrInvalidToken) {
		return uuid.Nil, false, nil
	}
	if err != nil {
		return uuid.Nil, false, err
	}
	return p.UserID, true, nil
}

// version には、ログインを認めたときに、利用者と一緒に読んだ番号を渡す。
func (s *Service) issueSession(ctx context.Context, userID uuid.UUID, roles []string, version int64) (SessionTokens, error) {
	access, err := s.IssueAccessToken(userID, roles, version)
	if err != nil {
		return SessionTokens{}, err
	}
	refresh, err := s.issueRefreshToken(ctx, userID, roles, version)
	if err != nil {
		return SessionTokens{}, err
	}
	return SessionTokens{AccessToken: access, RefreshToken: refresh}, nil
}

func (s *Service) findAccountByEmail(ctx context.Context, email string) (account, bool, error) {
	return loadAccountByEmail(ctx, sqlcgen.New(s.deps.Pool), email)
}

func loadAccountByEmail(ctx context.Context, q *sqlcgen.Queries, email string) (account, bool, error) {
	rows, err := q.GetUserRowsByEmail(ctx, pgtype.Text{String: email, Valid: true})
	if err != nil {
		return account{}, false, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	return accountFromRows(rows)
}

func (s *Service) findAccountByID(ctx context.Context, id uuid.UUID) (account, bool, error) {
	rows, err := sqlcgen.New(s.deps.Pool).GetUserRowsByID(ctx, pgtype.UUID{Bytes: id, Valid: true})
	if err != nil {
		return account{}, false, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	converted := make([]sqlcgen.GetUserRowsByEmailRow, len(rows))
	for i, r := range rows {
		converted[i] = sqlcgen.GetUserRowsByEmailRow(r)
	}
	return accountFromRows(converted)
}

// accountFromRows は、利用者の行を1人の利用者にまとめる。問い合わせは、外部のログインの連携と役割の
// 組み合わせごとに1行を返すので、役割の名前を集める。knownRoles に無い名前は読み飛ばす。
func accountFromRows(rows []sqlcgen.GetUserRowsByEmailRow) (account, bool, error) {
	if len(rows) == 0 {
		return account{}, false, nil
	}
	first := rows[0]
	if !first.UID.Valid {
		return account{}, false, errors.New("auth: 利用者の行に ID が無い")
	}
	names := map[string]bool{}
	for _, r := range rows {
		if r.RName.Valid {
			names[r.RName.String] = true
		}
	}
	roles := []string{}
	for _, name := range knownRoles {
		if names[name] {
			roles = append(roles, name)
		}
	}
	// 利用者を読むたびに、次の2つを、この順で確かめる。決まりに反する利用者は、パスワードを照らす前に 400 で断る。
	if first.UTwoFactorAuthEnabled && (!first.UEmail.Valid || !first.UPassword.Valid) {
		return account{}, false, errBusiness(MessageTwoFactorPrerequisiteMissing)
	}
	if names[adminRole] && !first.UTwoFactorAuthEnabled && !first.UHasPasskey {
		return account{}, false, errBusiness(MessageAdminNeedsTwoFactor)
	}
	return account{
		ID:               first.UID.Bytes,
		Email:            first.UEmail,
		PasswordHash:     first.UPassword,
		TwoFactorEnabled: first.UTwoFactorAuthEnabled,
		HasPasskey:       first.UHasPasskey,
		EmailVerified:    first.UEmail.Valid && first.UEmailVerifiedAt.Valid,
		PendingEmail:     first.UPendingEmail,
		Roles:            roles,
		TokenVersion:     first.VTokenVersion,
	}, true, nil
}

// passwordMatches は、パスワードとハッシュを bcrypt で照らす。ハッシュが無いか空なら、ハッシュがあるときと
// 同じ時間をかけてから、合わないとする。
// ハッシュが bcrypt の形として読めないときは、照らせない誤りを返す。
// パスワードは、bcrypt.CompareHashAndPassword の決まりのとおり、先頭の72バイトだけを使う。
func passwordMatches(password string, hash pgtype.Text) (bool, error) {
	stored, exists := hash.String, hash.Valid && hash.String != ""
	if !exists {
		stored = unmatchableHash
	}
	err := bcrypt.CompareHashAndPassword([]byte(stored), []byte(password))
	if err == nil {
		return exists, nil
	}
	if errors.Is(err, bcrypt.ErrMismatchedHashAndPassword) {
		return false, nil
	}
	return false, fmt.Errorf("auth: パスワードを照らせない: %w", err)
}
