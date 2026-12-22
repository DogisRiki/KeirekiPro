package auth

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"runtime/debug"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"golang.org/x/crypto/bcrypt"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/logging"
)

// このファイルは、パスワードの再設定の値の記録と、再設定の申し込み、再設定の値の確かめ、パスワードの再設定を扱う。
// 再設定の値の記録は、キー password-reset:<値> に、利用者の ID を、渡された有効な時間だけ置く。

const (
	passwordResetKeyPrefix = "password-reset:"
	// passwordResetTokenValidity は、再設定の申し込みで作る再設定の値の有効な時間である。
	// メールアドレスの確認から作る再設定の値には、確認のリンクの残りの時間を付ける。
	passwordResetTokenValidity = 10 * time.Minute
)

// この誤りは、想定外の誤りとして 500 で答える。
var errPasswordResetUserID = errors.New("auth: パスワードの再設定の値の記録が UUID でない")

// ttl が0以下のときは、記録を置かずに誤りを返す。
func (s *Service) storePasswordResetToken(ctx context.Context, token string, userID uuid.UUID, ttl time.Duration) error {
	return s.setText(ctx, passwordResetKeyPrefix+token, userID.String(), ttl)
}

func (s *Service) findPasswordResetUserID(ctx context.Context, token string) (uuid.UUID, bool, error) {
	text, ok, err := s.getText(ctx, passwordResetKeyPrefix+token)
	if err != nil || !ok {
		return uuid.Nil, false, err
	}
	userID, err := uuid.Parse(text)
	if err != nil {
		return uuid.Nil, false, errPasswordResetUserID
	}
	return userID, true, nil
}

func (s *Service) removePasswordResetToken(ctx context.Context, token string) error {
	return s.deleteKey(ctx, passwordResetKeyPrefix+token)
}

// 強さは、登録のときと同じ10にする。
const passwordResetBcryptCost = 10

// passwordResetMailTimeout は、再設定かパスキーの再登録の申し込みに答えたあとの処理を打ち切るまでの時間である。利用者の接続が切れても
// 打ち切られない処理なので、終わらない処理が残り続けないように置く。入口が止まるときに待つ90秒より短くする。
const passwordResetMailTimeout = 30 * time.Second

// RequestPasswordReset は、パスワードの再設定を受け付ける。
// 送信数の上限だけを確かめて戻り、アカウントを読む処理からメールを送る処理までは、戻ったあとに動かす。
// 宛先ごとの上限に達していれば、メールを送らずに、送るときと同じに答える。全体の上限に達していれば MessageMailBusy の誤りを返す。
// アカウントが無いときも、送るときと同じように数える。送信数の上限への達し方から、アカウントがあるかどうかを
// 見分けられないようにするためである。
// 戻ったあとの処理の誤りは、呼び出し元に返せないので、ERROR のログに書く。
func (s *Service) RequestPasswordReset(ctx context.Context, email string) error {
	return s.requestMail(ctx, email, "password_reset_mail_failed", s.sendPasswordReset)
}

// requestMail は、送信数の上限を確かめて戻り、send は戻ったあとに動かす。send の誤りは、名前が failure のログに書く。
func (s *Service) requestMail(ctx context.Context, email, failure string, send func(ctx context.Context, email string) error) error {
	c, refusal, err := s.countMail(ctx, email)
	if err != nil || refusal != "" {
		return err
	}
	// 要求の ctx は、答えたあとに終わる
	after := context.WithoutCancel(ctx)
	s.background.Go(func() { s.sendRequestedMail(after, c, email, failure, send) })
	return nil
}

// sendRequestedMail は、送信数に数え終えた1通 c で、send を動かす。送れなければ、数えた1通を戻す。
// 要求の外で動くので、パニックは、ここで受け止めなければ backend 全体を止める。
func (s *Service) sendRequestedMail(ctx context.Context, c countedMail, email, failure string, send func(ctx context.Context, email string) error) {
	defer func() {
		if v := recover(); v != nil {
			s.logMailFailure(ctx, failure, fmt.Errorf("panic: %v", v), debug.Stack())
		}
	}()
	err := s.sendCountedMail(ctx, c, func() error {
		limited, cancel := context.WithTimeout(ctx, s.passwordResetMailTimeout)
		defer cancel()
		return send(limited, email)
	})
	if err != nil {
		s.logMailFailure(ctx, failure, err, nil)
	}
}

func (s *Service) logMailFailure(ctx context.Context, name string, err error, stack []byte) {
	s.deps.Logger.LogAttrs(ctx, slog.LevelError, name, logging.ErrorAttr(err, stack))
}

// sendPasswordReset は、確認済みのアカウントなら、再設定の値を10分置き、再設定のリンクのメールを利用者のメールアドレスに送る。
// パスワードの無いアカウントなら、代わりにパスキーの登録のリンクのメールを送る。
// 確認の済んでいないアカウントなら、代わりに目的 PASSWORD_RESET の確認のメールを、申し込んだメールアドレスに送る。
// アカウントが無ければ、何も送らない。
func (s *Service) sendPasswordReset(ctx context.Context, email string) error {
	a, found, err := s.findAccountByEmail(ctx, email)
	if err != nil || !found {
		return err
	}
	if !a.EmailVerified {
		return s.sendCountedEmailVerification(ctx, email, a.ID, purposePasswordReset)
	}
	if !a.PasswordHash.Valid {
		return s.sendPasskeyEnrollmentLink(ctx, a)
	}
	token, err := randomToken(s.deps.Random)
	if err != nil {
		return err
	}
	if err := s.storePasswordResetToken(ctx, token, a.ID, passwordResetTokenValidity); err != nil {
		return err
	}
	link := s.deps.App.FrontendBaseURL + "/password/reset/" + token
	return s.sendMail(ctx, a.Email.String, passwordResetMail(s.deps.App, link))
}

// VerifyPasswordResetToken は、再設定の値の記録があるかを確かめる。
// 無ければ 400 の「リセットリンクが無効または期限切れです。…」で断る。
func (s *Service) VerifyPasswordResetToken(ctx context.Context, token string) error {
	_, ok, err := s.findPasswordResetUserID(ctx, token)
	if err != nil {
		return err
	}
	if !ok {
		return errBusiness(MessageInvalidResetLink)
	}
	return nil
}

// ResetPassword は、次の順で、パスワードを再設定する。
//
//  1. 再設定の値の記録が無ければ、400 の「リセットリンクが無効または期限切れです。…」で断る
//  2. 利用者の順番を待ち、1つのトランザクションで、1 と同じ確かめをもう一度行い(同じリンクの先の再設定が、待つ間に
//     記録を消すことがあるため)、利用者を読み(居なければ Cookie を消させる 401 の「不正なアクセスです。」)、
//     新しいパスワードのハッシュと更新日時を書き、再設定の値の記録を消し、世代の番号を1つ上げ、
//     ログインを続けるための値をすべて消す。途中で誤りがあれば、データベースの書き換えを取り消す
//  3. パスキーの登録を案内するための、登録用のトークンを返す。管理者には、ログインしてから登録させるので、空の値を返す
//
// パスワードの無い利用者なら、2 で記録が無いときと同じに断る。メールのリンクを作ったあとにパスキーを登録した利用者に、
// パスワードを付け直させないためである。
func (s *Service) ResetPassword(ctx context.Context, token, newPassword string) (string, error) {
	userID, ok, err := s.findPasswordResetUserID(ctx, token)
	if err != nil {
		return "", err
	}
	if !ok {
		return "", errBusiness(MessageInvalidResetLink)
	}
	var (
		admin   bool
		version int64
	)
	err = s.inUserTransaction(ctx, userID, func(q *sqlcgen.Queries) error {
		if err := s.VerifyPasswordResetToken(ctx, token); err != nil {
			return err
		}
		u, err := loadStoredUserOr(ctx, q, userID, errCredentialsNotFound(MessageInvalidAccess))
		if err != nil {
			return err
		}
		if !u.Row.Password.Valid {
			return errBusiness(MessageInvalidResetLink)
		}
		admin = slices.Contains(u.Roles, adminRole)
		hash, err := bcrypt.GenerateFromPassword([]byte(newPassword), passwordResetBcryptCost)
		if err != nil {
			return fmt.Errorf("auth: パスワードのハッシュを作れない: %w", err)
		}
		u.Row.Password = pgtype.Text{String: string(hash), Valid: true}
		u.Row.UpdatedAt = s.dbNow()
		if err := saveUser(ctx, q, u); err != nil {
			return err
		}
		if err := s.removePasswordResetToken(ctx, token); err != nil {
			return err
		}
		version, err = s.endSessions(ctx, q, userID)
		return err
	})
	if err != nil || admin {
		return "", err
	}
	return s.issuePasskeyEnrollment(ctx, userID, version, enrollmentReset)
}
