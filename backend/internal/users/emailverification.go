package users

import (
	"context"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// SendAccountEmailVerification は、利用者 userID に、確認の済んでいないメールアドレスを確かめるメールを送る。
//   - 利用者が居なければ、Cookie を消させる 401 の誤りを返す
//   - 設定待ちのメールアドレスがあれば、そのメールアドレスへ、目的 PENDING_EMAIL のリンクを送る。ほかの利用者が使っている
//     メールアドレスなら、代わりに設定できないことを知らせるメールを送り、答えは変えない
//   - 設定待ちのメールアドレスが無く、メールアドレスの確認が済んでいなければ、メールアドレスへ、目的 ACCOUNT_EMAIL のリンクを送る
//   - どちらでもなければ、「確認が必要なメールアドレスはありません。」の 400 を返す
//   - 送信数の上限に達していて送れなければ、待つよう求める文言の 400 を返す
//
// 送信数の上限と、新しいリンクを送ると前のリンクを使えなくすることは、認証の処理が守る。
// この操作は表の行を書き換えないので、利用者の行はトランザクションの外で読む。
func (s *Service) SendAccountEmailVerification(ctx context.Context, userID uuid.UUID) error {
	q := sqlcgen.New(s.deps.Pool)
	u, err := auth.LoadUser(ctx, q, userID, auth.ErrCredentialsNotFound(MessageInvalidAccess))
	if err != nil {
		return err
	}

	var refusal string
	switch {
	case u.Row.PendingEmail.Valid:
		refusal, err = s.deps.Auth.SendPendingEmailVerification(ctx, q, u.Row.PendingEmail.String, userID)
	case u.Row.Email.Valid && !emailVerified(u):
		refusal, err = s.deps.Auth.SendEmailVerification(ctx, u.Row.Email.String, userID, auth.AccountEmail)
	default:
		return auth.ErrBusiness(MessageNothingToVerify)
	}
	if err != nil {
		return err
	}
	if refusal != "" {
		return auth.ErrBusiness(refusal)
	}
	return nil
}
