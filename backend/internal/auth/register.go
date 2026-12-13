package auth

import (
	"context"
	"errors"
	"time"
)

// このファイルは、新規の登録の受け付けと仕上げと、メールアドレスの確認と、確認のメールの送り直しを扱う。
// 確認のメールの送り直しは、期限の切れたリンクからと、ログインの画面からの2つがある。

// registerBcryptCost は、登録のパスワードの bcrypt のハッシュの強さである。
const registerBcryptCost = 10

// verifyEmailMaxAttempts は、確認のリンクの分類と今のリンクの記録の消費を繰り返す回数である。
// 同じリンクが同時に使われたとき、あとの要求は2回目の分類で ALREADY_VERIFIED などになる。
const verifyEmailMaxAttempts = 2

// resultPasswordResetReady は、目的が PASSWORD_RESET のリンクで確認を終え、再設定の値を置いたときの結果の名前である。
const resultPasswordResetReady emailVerificationResult = "PASSWORD_RESET_READY"

// CompleteRegistrationInput は、新規の登録の仕上げの入力である。入力の検査(ValidateCompleteRegistration)を通った値を渡す。
type CompleteRegistrationInput struct {
	// Token は、登録の確認のリンクの値である。
	Token    string
	Username string
	Password string
}

// VerifyEmailResult は、メールアドレスの確認の結果である。
type VerifyEmailResult struct {
	// Result は、結果の名前である。画面は、この名前で利用者に見せる内容を分ける。
	Result string
	// PasswordResetToken は、結果が PASSWORD_RESET_READY のときの再設定の値である。ほかの結果では空である。
	PasswordResetToken string
}

// Register は、新規の登録を受け付け、メールアドレスの持ち主へメールを1通送る。アカウントはまだ作らない。
// メールアドレスを保存できない形のときだけ、入力の誤りで断る。送るメールは、次のとおりに決める。どれも、送り直せる間隔の
// 中なら送らない。送っても送らなくても答えは同じで、呼び出し元は、アカウントがあるかどうかを見分けられない。
//
//  1. 確認の済んだ利用者が居れば、アカウントがすでにあることを知らせるメール
//  2. 確認がまだの利用者が居れば、目的 PASSWORD_RESET の確認のメール
//  3. 利用者が居なければ、目的 REGISTRATION の確認のメール
func (s *Service) Register(ctx context.Context, email string) error {
	if messages := emailErrors(email); messages != nil {
		return errInvalidInput(map[string][]string{"email": messages})
	}
	user, found, err := s.findAccountByEmail(ctx, email)
	if err != nil {
		return err
	}
	switch {
	case !found:
		_, err = s.sendRegistrationVerification(ctx, email)
	case user.EmailVerified:
		err = s.sendAccountExists(ctx, email)
	default:
		_, err = s.sendEmailVerification(ctx, email, user.ID, purposePasswordReset)
	}
	return err
}

// sendAccountExists は、送り直せる間隔の記録を置き、アカウントがすでにあることを知らせるメールを email へ送る。
// メールを送れなければ、置いた記録を消してから誤りを返す。
func (s *Service) sendAccountExists(ctx context.Context, email string) error {
	acquired, err := s.tryAcquireEmailVerificationSend(ctx, email)
	if err != nil || !acquired {
		return err
	}
	if sendErr := s.sendMail(ctx, email, accountExistsMail(s.deps.App)); sendErr != nil {
		return errors.Join(sendErr, s.releaseEmailVerificationSend(ctx, email))
	}
	return nil
}

// CompleteRegistration は、登録の確認のリンクの値と、ユーザー名とパスワードで、新規の登録を終えてアカウントを作り、
// 結果の名前を返す。使えないリンクなら、アカウントを作らずに、分類の結果の名前を返す。読めないリンクと、目的が
// REGISTRATION でないリンクは INVALID にする。リンクを使い終えるのは、アカウントを作れたときだけである。
func (s *Service) CompleteRegistration(ctx context.Context, in CompleteRegistrationInput) (string, error) {
	c, ok := s.readEmailVerificationToken(in.Token)
	if !ok || c.Purpose != purposeRegistration {
		return string(resultInvalid), nil
	}
	state, err := s.classifyEmailVerificationLink(ctx, c)
	if err != nil {
		return "", err
	}
	if state != linkUsable {
		return string(state), nil
	}
	hash, err := HashPassword(in.Password)
	if err != nil {
		return "", err
	}
	result, err := s.createRegisteredUser(ctx, c, in.Username, hash)
	return string(result), err
}

// VerifyEmail は、確認のリンクを使う。読めないリンクは INVALID にする。
// リンクを分類し、使えるリンクなら今のリンクの記録を消費して、目的ごとの書き換えを行う。消費できなければ(同じリンクが
// 同時に使われたとき)、分類からやり直す。2回とも消費できなければ INVALID にする。
// 登録のリンクは、使えるリンクでも消費せず、REGISTRATION_READY を返す。アカウントは CompleteRegistration が作る。
func (s *Service) VerifyEmail(ctx context.Context, token string) (VerifyEmailResult, error) {
	c, ok := s.readEmailVerificationToken(token)
	if !ok {
		return VerifyEmailResult{Result: string(resultInvalid)}, nil
	}
	for range verifyEmailMaxAttempts {
		state, err := s.classifyEmailVerificationLink(ctx, c)
		if err != nil {
			return VerifyEmailResult{}, err
		}
		if state != linkUsable {
			return VerifyEmailResult{Result: string(state)}, nil
		}
		if c.Purpose == purposeRegistration {
			return VerifyEmailResult{Result: string(resultRegistrationReady)}, nil
		}
		consumed, err := s.consumeCurrentEmailVerification(ctx, c.SubjectID, c.JTI)
		if err != nil {
			return VerifyEmailResult{}, err
		}
		if consumed {
			return s.finishEmailVerification(ctx, c)
		}
	}
	return VerifyEmailResult{Result: string(resultInvalid)}, nil
}

// finishEmailVerification は、今のリンクの記録を消費したあとの書き換えを行う。目的が PASSWORD_RESET なら、
// メールアドレスを確認済みにし、確認のリンクの期限までを有効な時間にして再設定の値を置く。
// 有効な時間は、ミリ秒に切り捨てる。1ミリ秒より短いときは、置かずに誤りを返す(storePasswordResetToken が0以下を断る)。
func (s *Service) finishEmailVerification(ctx context.Context, c emailVerificationClaims) (VerifyEmailResult, error) {
	if c.Purpose != purposePasswordReset {
		result, err := s.completeEmailVerification(ctx, c)
		if err != nil {
			return VerifyEmailResult{}, err
		}
		return VerifyEmailResult{Result: string(result)}, nil
	}
	if err := s.verifyAccountEmail(ctx, c.SubjectID, c.Email); err != nil {
		return VerifyEmailResult{}, err
	}
	resetToken, err := randomToken(s.deps.Random)
	if err != nil {
		return VerifyEmailResult{}, err
	}
	ttl := c.LinkExpiresAt.Sub(s.deps.Now()).Truncate(time.Millisecond)
	if err := s.storePasswordResetToken(ctx, resetToken, c.SubjectID, ttl); err != nil {
		return VerifyEmailResult{}, err
	}
	return VerifyEmailResult{Result: string(resultPasswordResetReady), PasswordResetToken: resetToken}, nil
}

// ResendEmailVerification は、期限の切れた確認のリンク(分類が EXPIRED のリンク)と同じ宛先と目的で、
// 確認のメールを送り直す。ほかのリンクは「このリンクでは確認のメールを送り直せません。」で断る。
func (s *Service) ResendEmailVerification(ctx context.Context, token string) error {
	c, ok := s.readEmailVerificationToken(token)
	if !ok {
		return errBusiness(MessageNotResendable)
	}
	state, err := s.classifyEmailVerificationLink(ctx, c)
	if err != nil {
		return err
	}
	if state != resultExpired {
		return errBusiness(MessageNotResendable)
	}
	if c.Purpose == purposeRegistration {
		return resendResult(s.sendRegistrationVerification(ctx, c.Email))
	}
	return resendResult(s.sendEmailVerification(ctx, c.Email, c.SubjectID, c.Purpose))
}

// ResendEmailVerificationForLogin は、ログインの画面から確認のメールを送り直す。利用者が居て、パスワードが合い、
// 確認が済んでいないときだけ、目的 ACCOUNT_EMAIL で送る。ほかのときは、ログインの失敗と同じ文言で断る。
// 利用者が居ないときも、パスワードを照らすのと同じ時間をかける。
func (s *Service) ResendEmailVerificationForLogin(ctx context.Context, email, password string) error {
	a, found, err := s.findAccountByEmail(ctx, email)
	if err != nil {
		return err
	}
	match, err := passwordMatches(password, a.PasswordHash)
	if err != nil {
		return err
	}
	if !found || !match || a.EmailVerified {
		return errInvalidCredentials()
	}
	return resendResult(s.sendEmailVerification(ctx, email, a.ID, purposeAccountEmail))
}

// resendResult は、確認のメールを送り直した結果を誤りに直す。送り直せる間隔の中で送れなかったときは、
// 「確認のメールは1分に1回まで送れます。…」の誤りにする。
func resendResult(sent bool, err error) error {
	if err != nil {
		return err
	}
	if !sent {
		return errBusiness(MessageResendRateLimited)
	}
	return nil
}
