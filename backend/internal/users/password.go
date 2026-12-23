package users

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// ChangePassword は、利用者 userID のパスワードを newPassword に変える。利用者の読み書きは1つのトランザクションで行う。
// 途中で失敗したときに、役割と連携の行が消えたまま残らないためである。
//   - 利用者が居なければ、Cookie を消させる 401 の誤りを返す
//   - 今のパスワードが nowPassword と合わないか、誤りの回数の上限に達していれば、項目 nowPassword だけに文言を付けた 400 を返す。
//     ログインの状態を盗んだ人に、newPassword が今のパスワードと同じかを答えないためである。
//     パスワードを持たない利用者では、照合は合わない
//   - newPassword に空と長さと形の誤りがあるか、今のパスワードと同じなら、項目 newPassword に文言を付けた 400 を返す
//   - 新しいパスワードを強さ10でハッシュにして利用者の行を書き、すべての端末のログインの状態を使えなくする。
//     使えなくできなければ、パスワードを変えずに誤りを返す
func (s *Service) ChangePassword(ctx context.Context, userID uuid.UUID, nowPassword, newPassword string) error {
	if e := validateNowPhrase(nowPassword); e != nil {
		return e
	}
	return s.deps.Auth.InUserTransaction(ctx, userID, func(q *sqlcgen.Queries) error {
		u, err := auth.LoadUser(ctx, q, userID, auth.ErrCredentialsNotFound(MessageInvalidAccess))
		if err != nil {
			return err
		}

		if err := s.checkNowPhrase(ctx, u, nowPassword); err != nil {
			return err
		}
		if e := validateNewPhrase(newPassword); e != nil {
			return e
		}
		sameAsNow, err := auth.PasswordMatches(newPassword, u.Row.Password)
		if err != nil {
			return err
		}
		if sameAsNow {
			return auth.ErrInvalidInput(map[string][]string{"newPassword": {MessageNewPhraseSameAsNow}})
		}

		if err := s.setPhrase(&u, newPassword); err != nil {
			return err
		}
		if err := auth.SaveUser(ctx, q, u); err != nil {
			return err
		}
		if err := s.deps.Auth.BumpTokenVersion(ctx, q, userID); err != nil {
			return err
		}
		return s.deps.Auth.RemoveAllRefreshTokens(ctx, userID)
	})
}

func (s *Service) checkNowPhrase(ctx context.Context, u auth.StoredUser, nowPassword string) error {
	wrong := auth.ErrInvalidInput(map[string][]string{"nowPassword": {MessageNowPhraseWrong}})
	if !u.Row.Password.Valid {
		return wrong
	}
	match, locked, err := s.deps.Auth.CheckPasswordCounted(ctx, u.Row.ID.Bytes, nowPassword, u.Row.Password)
	switch {
	case err != nil:
		return err
	case locked:
		return auth.ErrInvalidInput(map[string][]string{"nowPassword": {auth.MessagePhraseLocked}})
	case !match:
		return wrong
	}
	return nil
}

// SetEmail は、本人を確かめ直した利用者に、1つのトランザクションの中で、次の順でメールアドレスを設定する。
// メールアドレスは設定待ちにし、確認が済むまで利用者のメールアドレスにしない。
//  1. 利用者を読む。居なければ、Cookie を消させる 401 の誤りを返す
//  2. 確かめ直しの記録 reauthentication が使えなければ、403 の誤りを返す。メールアドレスは、パスキーを登録し直すリンクの
//     宛先になるので、ログインの状態を盗んだ人に設定させないためである
//  3. 空と形の誤りがあるか、利用者がすでにメールアドレスを持てば、項目 email に文言を付けた 400 を返す
//  4. 設定待ちのメールアドレスへ目的 PENDING_EMAIL の確認のメールを送る。ほかの利用者が使っているメールアドレスなら、代わりに
//     設定できないことを知らせるメールを送り、答えと保存する値は変えない。登録済みのメールアドレスを調べさせないためである。
//     前に送ったリンクは使えなくなる。宛先ごとの送信数の上限で送らないときは、誤りにせず、前に送ったリンクを使えなくする
//
// メールを送れないときと、全体の送信数の上限に達しているときは、トランザクションを戻して誤りを返す。
func (s *Service) SetEmail(ctx context.Context, userID uuid.UUID, reauthentication, email string) error {
	return s.deps.Auth.InUserTransaction(ctx, userID, func(q *sqlcgen.Queries) error {
		u, err := auth.LoadUser(ctx, q, userID, auth.ErrCredentialsNotFound(MessageInvalidAccess))
		if err != nil {
			return err
		}
		if err := s.deps.Auth.CheckReauthentication(ctx, q, reauthentication, userID); err != nil {
			return err
		}

		f := auth.FieldErrors{}
		for _, m := range auth.EmailErrors(email) {
			f.Check("email", false, m)
		}
		f.Check("email", !u.Row.Email.Valid, MessageEmailAlreadySet)
		if e := f.Result(); e != nil {
			return e
		}

		u.Row.PendingEmail = pgtype.Text{String: email, Valid: true}
		u.Row.UpdatedAt = s.dbNow()
		if err := auth.SaveUser(ctx, q, u); err != nil {
			return err
		}
		refusal, err := s.deps.Auth.SendPendingEmailVerification(ctx, q, email, userID)
		if err != nil {
			return err
		}
		if refusal != "" {
			if err := s.deps.Auth.ClearCurrentEmailVerification(ctx, userID); err != nil {
				return err
			}
		}
		return s.deps.Auth.ConsumeReauthentication(ctx, reauthentication)
	})
}

func (s *Service) setPhrase(u *auth.StoredUser, phrase string) error {
	hash, err := auth.HashPassword(phrase)
	if err != nil {
		return err
	}
	u.Row.Password = pgtype.Text{String: hash, Valid: true}
	u.Row.UpdatedAt = s.dbNow()
	return nil
}
