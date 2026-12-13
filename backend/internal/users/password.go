package users

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// SetEmailAndPasswordInput は、メールアドレスとパスワードの設定の要求の値である。
// Email と CurrentPassword は、要求の本文に無いか null のとき nil にする。
type SetEmailAndPasswordInput struct {
	UserID          uuid.UUID
	Email           *string
	Password        string
	CurrentPassword *string
}

// ChangePassword は、利用者 userID のパスワードを newPassword に変える。利用者の読み書きは1つのトランザクションで行う。
// 途中で失敗したときに、役割と連携の行が消えたまま残らないためである(Issue #971)。
//   - 利用者が居なければ、Cookie を消させる 401 の誤りを返す
//   - 今のパスワードが nowPassword と合わなければ項目 nowPassword に、newPassword と合えば項目 newPassword に文言を集め、
//     1つでもあれば 400 の入力の誤りを返す。パスワードを持たない利用者では、どちらの照合も合わない
//   - 新しいパスワードを強さ10でハッシュにして利用者の行を書き、すべての端末のログインの状態を使えなくする。
//     使えなくできなければ、パスワードを変えずに誤りを返す
func (s *Service) ChangePassword(ctx context.Context, userID uuid.UUID, nowPassword, newPassword string) error {
	return s.deps.Auth.InUserTransaction(ctx, userID, func(q *sqlcgen.Queries) error {
		u, err := auth.LoadUser(ctx, q, userID, auth.ErrCredentialsNotFound(MessageInvalidAccess))
		if err != nil {
			return err
		}

		nowMatches, err := auth.PasswordMatches(nowPassword, u.Row.Password)
		if err != nil {
			return err
		}
		sameAsNow, err := auth.PasswordMatches(newPassword, u.Row.Password)
		if err != nil {
			return err
		}
		f := auth.FieldErrors{}
		f.Check("nowPassword", nowMatches, MessageNowPhraseWrong)
		f.Check("newPassword", !sameAsNow, MessageNewPhraseSameAsNow)
		if e := f.Result(); e != nil {
			return e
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

// SetEmailAndPassword は、1つのトランザクションの中で、次の順で利用者にメールアドレスとパスワードを設定する。
// メールアドレスは設定待ちにし、確認が済むまで利用者のメールアドレスにしない。
//  1. 利用者を読む。居なければ、Cookie を消させる 401 の誤りを返す
//  2. メールアドレスがあれば、空と形の誤りの文言を項目 email に集める。ここでは返さない。続けて、そのメールアドレスを持つ
//     利用者が居れば、自分でも「このメールアドレスは登録できません。」の 400 を返す
//  3. 利用者がパスワードを持ち、今のパスワードが無いか合わなければ、「今のパスワードが正しくありません。」の 400 を返す
//  4. メールアドレスがあれば、利用者がすでにメールアドレスを持つときに項目 email に文言を足し、集めた文言が1つでもあれば
//     400 の入力の誤りを返す。無ければ、設定待ちのメールアドレスにする
//  5. パスワードを強さ10でハッシュにして、利用者の行を書く
//  6. メールアドレスがあれば、設定待ちのメールアドレスへ目的 PENDING_EMAIL の確認のメールを送る。前に送ったリンクは使えなくなる。
//     宛先ごとの送信数の上限で送らないときは、誤りにせず、前に送ったリンクを使えなくする
//
// データベースへの問い合わせは、すべてトランザクションの問い合わせで送り、DB の接続を1本だけ使う。
//
// 確認のメールを送れないときと、全体の送信数の上限に達しているときは、トランザクションを戻して誤りを返す。
func (s *Service) SetEmailAndPassword(ctx context.Context, in SetEmailAndPasswordInput) error {
	return s.deps.Auth.InUserTransaction(ctx, in.UserID, func(q *sqlcgen.Queries) error {
		u, err := auth.LoadUser(ctx, q, in.UserID, auth.ErrCredentialsNotFound(MessageInvalidAccess))
		if err != nil {
			return err
		}

		f := auth.FieldErrors{}
		if in.Email != nil {
			for _, m := range auth.EmailErrors(*in.Email) {
				f.Check("email", false, m)
			}
			inUse, err := auth.EmailInUse(ctx, q, *in.Email)
			if err != nil {
				return err
			}
			if inUse {
				return auth.ErrBusiness(auth.MessageEmailNotRegistrable)
			}
		}

		if u.Row.Password.Valid {
			matches := false
			if in.CurrentPassword != nil {
				if matches, err = auth.PasswordMatches(*in.CurrentPassword, u.Row.Password); err != nil {
					return err
				}
			}
			if !matches {
				return auth.ErrBusiness(MessageCurrentPhraseWrong)
			}
		}

		if in.Email != nil {
			f.Check("email", !u.Row.Email.Valid, MessageEmailAlreadySet)
			if e := f.Result(); e != nil {
				return e
			}
			u.Row.PendingEmail = pgtype.Text{String: *in.Email, Valid: true}
			u.Row.UpdatedAt = s.dbNow()
		}

		if err := s.setPhrase(&u, in.Password); err != nil {
			return err
		}
		if err := auth.SaveUser(ctx, q, u); err != nil {
			return err
		}

		if in.Email == nil {
			return nil
		}
		refusal, err := s.deps.Auth.SendEmailVerification(ctx, *in.Email, in.UserID, auth.PendingEmail)
		if err != nil || refusal == "" {
			return err
		}
		return s.deps.Auth.ClearCurrentEmailVerification(ctx, in.UserID)
	})
}

// setPhrase は、利用者 u のパスワードを phrase の強さ10のハッシュにし、updated_at を今の時刻にする。
func (s *Service) setPhrase(u *auth.StoredUser, phrase string) error {
	hash, err := auth.HashPassword(phrase)
	if err != nil {
		return err
	}
	u.Row.Password = pgtype.Text{String: hash, Valid: true}
	u.Row.UpdatedAt = s.dbNow()
	return nil
}
