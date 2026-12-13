package auth

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"golang.org/x/crypto/bcrypt"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// このファイルは、メールアドレスとパスワードのログイン、2段階認証の確認、ログインの状態の値の作り直し、ログアウトと、
// それらが使うログインの状態の値とログインを続けるための値の発行を扱う。

// maxPendingRegistrationsForLogin は、アカウントが無いときに照らす登録の途中の記録の数の上限である。
const maxPendingRegistrationsForLogin = 5

// knownRoles は、役割の名前を、利用者の役割を並べる順に並べたものである。
// 役割の行は順が決まらないので、利用者の役割は、この順に並べる。
var knownRoles = []string{"USER", "ADMIN"}

// SessionTokens は、ログインの状態の値と、ログインを続けるための値である。
// 認証の受け口は、この順に Cookie accessToken と refreshToken を書く。
type SessionTokens struct {
	AccessToken  string
	RefreshToken string
}

// LoginResult は、ログインの結果である。2段階認証が有効な利用者なら、TwoFactorChallenge に
// 途中の記録の値が入り、Session は空である。そうでなければ、TwoFactorChallenge は空で、Session に値が入る。
type LoginResult struct {
	TwoFactorChallenge string
	Session            SessionTokens
}

// account は、利用者の行のうち、ログインと2段階認証の確認が使う項目である。
type account struct {
	ID    uuid.UUID
	Email pgtype.Text
	// PasswordHash は、パスワードのハッシュである。Google か GitHub のログインだけの利用者は Valid が偽である。
	PasswordHash     pgtype.Text
	TwoFactorEnabled bool
	// EmailVerified は、メールアドレスと確認した日時の両方があるときに真である。
	EmailVerified bool
	// PendingEmail は、確認を待っている設定待ちのメールアドレスである。無ければ Valid が偽である。
	PendingEmail pgtype.Text
	// Roles は、knownRoles の順に並べた役割の名前である。役割が無ければ空の並びで、nil にしない。
	Roles []string
	// TokenVersion は、PasswordHash と同じ時点の世代の番号である。
	TokenVersion int64
}

// Login は、メールアドレスとパスワードでログインする。利用者が無ければ登録の途中の記録を照らし、
// パスワードを照らし、メールアドレスの確認が済んでいるかを確かめてから、2段階認証が有効なら確認のコードを送り、
// そうでなければログインの状態の値2つを発行する。
// パスワードを照らしたあとに利用者を読み直し、パスワードが変わっているか利用者が居なければ、パスワードが違うときと
// 同じ誤りにする。パスワードを照らすには時間がかかり、その間にパスワードの変更か退会が終わることがあるためである。
func (s *Service) Login(ctx context.Context, email, password string) (LoginResult, error) {
	user, ok, err := s.findAccountByEmail(ctx, email)
	if err != nil {
		return LoginResult{}, err
	}
	if !ok {
		return LoginResult{}, s.rejectWithoutAccount(ctx, email, password)
	}
	match, err := passwordMatches(password, user.PasswordHash)
	if err != nil {
		return LoginResult{}, err
	}
	if !match {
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
		challenge, err := s.issueTwoFactor(ctx, user.ID, user.Email.String, user.PasswordHash.String)
		if err != nil {
			return LoginResult{}, err
		}
		return LoginResult{TwoFactorChallenge: challenge}, nil
	}
	session, err := s.issueSession(ctx, user.ID, user.Roles, user.TokenVersion)
	if err != nil {
		return LoginResult{}, err
	}
	return LoginResult{Session: session}, nil
}

// rejectWithoutAccount は、アカウントが無いときの誤りを返す。メールアドレスの登録の途中の記録を
// 最大5件読み、どれかのパスワードが合えば 409 の PENDING_REGISTRATION、どれも合わなければ、パスワードが違うときと
// 同じ誤りにする。
func (s *Service) rejectWithoutAccount(ctx context.Context, email, password string) error {
	pending, err := s.findPendingRegistrationsByEmail(ctx, email, maxPendingRegistrationsForLogin)
	if err != nil {
		return err
	}
	for _, r := range pending {
		match, err := passwordMatches(password, pgtype.Text{String: r.PasswordHash, Valid: true})
		if err != nil {
			return err
		}
		if match {
			return errEmailNotVerified(KindPendingRegistration)
		}
	}
	return errInvalidCredentials()
}

// VerifyTwoFactor は、2段階認証の途中の記録の値 challenge と確認のコード code を照らし、合えば
// ログインの状態の値2つを発行する。途中の記録と確認のコードを消してから利用者を読み、
// 利用者が居なければ MessageUserInfoUnavailable で断る。途中の記録を作ったあとにパスワードが変わっていれば、
// MessageInvalidTwoFactorSession で断る。Cookie が無いときも、受け口は空の challenge を渡す。
func (s *Service) VerifyTwoFactor(ctx context.Context, challenge, code string) (SessionTokens, error) {
	userID, err := s.checkTwoFactor(ctx, challenge, code)
	if err != nil {
		return SessionTokens{}, err
	}
	user, ok, err := s.findAccountByID(ctx, userID)
	if err != nil {
		return SessionTokens{}, err
	}
	if !ok {
		return SessionTokens{}, errBusiness(MessageUserInfoUnavailable)
	}
	if !s.twoFactorPasswordUnchanged(challenge, user.PasswordHash.String) {
		return SessionTokens{}, errBusiness(MessageInvalidTwoFactorSession)
	}
	return s.issueSession(ctx, user.ID, user.Roles, user.TokenVersion)
}

// Refresh は、ログインを続けるための値から、新しいログインの状態の値を作る。
// 値が無いか見つからないときは 401 で断り、利用者が居ないときと、値の世代の番号が今の世代の番号と違うときは、
// 値を消してから 401 で断る。空の値は、Cookie が無いときと同じに扱う。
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
	version, err := sqlcgen.New(s.deps.Pool).GetExistingUserTokenVersion(ctx, pgtype.UUID{Bytes: info.UserID, Valid: true})
	gone := errors.Is(err, pgx.ErrNoRows)
	if err != nil && !gone {
		return "", fmt.Errorf("auth: 利用者の世代の番号を読めない: %w", err)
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

// logoutUser は、ログアウトする利用者を、ログインを続けるための値から、無ければログインの状態の値から特定する。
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

// issueSession は、世代の番号が version の、ログインの状態の値とログインを続けるための値を作る。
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

// findAccountByEmail は、メールアドレスが email の利用者を読む。居なければ偽を返す。
func (s *Service) findAccountByEmail(ctx context.Context, email string) (account, bool, error) {
	return loadAccountByEmail(ctx, sqlcgen.New(s.deps.Pool), email)
}

// loadAccountByEmail は、問い合わせ q で、メールアドレスが email の利用者を読む。居なければ偽を返す。
func loadAccountByEmail(ctx context.Context, q *sqlcgen.Queries, email string) (account, bool, error) {
	rows, err := q.GetUserRowsByEmail(ctx, pgtype.Text{String: email, Valid: true})
	if err != nil {
		return account{}, false, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	return accountFromRows(rows)
}

// findAccountByID は、ID が id の利用者を読む。居なければ偽を返す。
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
	if names["ADMIN"] && !first.UTwoFactorAuthEnabled {
		return account{}, false, errBusiness(MessageAdminNeedsTwoFactor)
	}
	return account{
		ID:               first.UID.Bytes,
		Email:            first.UEmail,
		PasswordHash:     first.UPassword,
		TwoFactorEnabled: first.UTwoFactorAuthEnabled,
		EmailVerified:    first.UEmail.Valid && first.UEmailVerifiedAt.Valid,
		PendingEmail:     first.UPendingEmail,
		Roles:            roles,
		TokenVersion:     first.VTokenVersion,
	}, true, nil
}

// passwordMatches は、パスワードとハッシュを bcrypt で照らす。ハッシュが無いか空なら、合わないとする。
// ハッシュが bcrypt の形として読めないときは、照らせない誤りを返す。
// パスワードは、bcrypt.CompareHashAndPassword の決まりのとおり、先頭の72バイトだけを使う。
func passwordMatches(password string, hash pgtype.Text) (bool, error) {
	if !hash.Valid || hash.String == "" {
		return false, nil
	}
	err := bcrypt.CompareHashAndPassword([]byte(hash.String), []byte(password))
	if err == nil {
		return true, nil
	}
	if errors.Is(err, bcrypt.ErrMismatchedHashAndPassword) {
		return false, nil
	}
	return false, fmt.Errorf("auth: パスワードを照らせない: %w", err)
}
