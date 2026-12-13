package auth

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"golang.org/x/crypto/bcrypt"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// このファイルは、パスワードの再設定の値の記録と、再設定の申し込み、再設定の値の確かめ、パスワードの再設定を扱う。
// 再設定の値の記録は、キー password-reset:<値> に、利用者の ID を、渡された有効な時間だけ置く。

const (
	passwordResetKeyPrefix = "password-reset:"
	// passwordResetTokenValidity は、再設定の申し込みで作る再設定の値の有効な時間である。
	// メールアドレスの確認から作る再設定の値には、確認のリンクの残りの時間を付ける。
	passwordResetTokenValidity = 10 * time.Minute
)

// errPasswordResetUserID は、再設定の値の記録が UUID の文字列でないことを表す。
// この誤りは、想定外の誤りとして 500 で答える。
var errPasswordResetUserID = errors.New("auth: パスワードの再設定の値の記録が UUID でない")

// storePasswordResetToken は、再設定の値 token に、利用者の ID を ttl のあいだ置く。
// ttl が0以下のときは、記録を置かずに誤りを返す。
func (s *Service) storePasswordResetToken(ctx context.Context, token string, userID uuid.UUID, ttl time.Duration) error {
	return s.setText(ctx, passwordResetKeyPrefix+token, userID.String(), ttl)
}

// findPasswordResetUserID は、再設定の値 token の利用者の ID を返す。記録が無いときは、偽を返す。
// 記録が UUID でないときは、errPasswordResetUserID を返す。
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

// removePasswordResetToken は、再設定の値 token の記録を消す。記録が無くても誤りにしない。
func (s *Service) removePasswordResetToken(ctx context.Context, token string) error {
	return s.deleteKey(ctx, passwordResetKeyPrefix+token)
}

// passwordResetBcryptCost は、再設定する新しいパスワードのハッシュの強さである。
// 強さは、登録のときと同じ10にする。
const passwordResetBcryptCost = 10

// RequestPasswordReset は、パスワードの再設定を受け付ける。
// 確認の済んでいないアカウントには、再設定のメールの代わりに目的 PASSWORD_RESET の確認のメールを申し込んだメールアドレスに送る。
// 確認済みなら、再設定の値を10分置き、再設定のリンクのメールを利用者のメールアドレスに送る。
// アカウントが無ければメールを送らないが、送ったときと同じように数える。送信数の上限への達し方から、アカウントがあるかどうかを
// 見分けられないようにするためである。宛先ごとの上限で送らなくても同じに答え、全体の上限に達していれば MessageMailBusy の
// 誤りを返す。メールを送れなければ誤りを返す。
func (s *Service) RequestPasswordReset(ctx context.Context, email string) error {
	a, found, err := s.findAccountByEmail(ctx, email)
	if err != nil {
		return err
	}
	if found && !a.EmailVerified {
		_, err := s.sendEmailVerification(ctx, email, a.ID, purposePasswordReset)
		return err
	}
	_, err = s.sendLimitedMail(ctx, email, func() error {
		if !found {
			return nil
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
	})
	return err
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
func (s *Service) ResetPassword(ctx context.Context, token, newPassword string) error {
	userID, ok, err := s.findPasswordResetUserID(ctx, token)
	if err != nil {
		return err
	}
	if !ok {
		return errBusiness(MessageInvalidResetLink)
	}
	return s.inUserTransaction(ctx, userID, func(q *sqlcgen.Queries) error {
		if err := s.VerifyPasswordResetToken(ctx, token); err != nil {
			return err
		}
		u, err := loadStoredUserOr(ctx, q, userID, errCredentialsNotFound(MessageInvalidAccess))
		if err != nil {
			return err
		}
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
		if err := s.BumpTokenVersion(ctx, q, userID); err != nil {
			return err
		}
		return s.removeAllRefreshTokens(ctx, userID)
	})
}
