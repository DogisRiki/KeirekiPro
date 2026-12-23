package auth

import (
	"context"
	"slices"
	"time"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

const registerBcryptCost = 10

// verifyEmailMaxAttempts は、確認のリンクの分類と今のリンクの記録の消費を繰り返す回数である。
// 同じリンクが同時に使われたとき、あとの要求は2回目の分類で ALREADY_VERIFIED などになる。
const verifyEmailMaxAttempts = 2

// resultPasswordResetReady は、目的が PASSWORD_RESET のリンクで確認を終え、再設定の値を置いたときの結果の名前である。
const resultPasswordResetReady emailVerificationResult = "PASSWORD_RESET_READY"

// resultPasskeyEnrollmentReady は、目的が PASSWORD_RESET のリンクで確認を終えたが、利用者にパスワードが無いので、
// 代わりにパスキーの登録用のトークンを置いたときの結果の名前である。
const resultPasskeyEnrollmentReady emailVerificationResult = "PASSKEY_ENROLLMENT_READY"

// CompleteRegistrationInput は、新規の登録の仕上げの入力である。入力の検査(ValidateCompleteRegistration)を通った値を渡す。
type CompleteRegistrationInput struct {
	// Token は、登録の確認のリンクの値である。
	Token    string
	Username string
	// Ceremony は、StartRegistrationPasskey が返した、作成の始まりの記録の値である。
	Ceremony string
	// Credential は、ブラウザが作ったパスキーの JSON である。
	Credential []byte
	UserAgent  string
}

// VerifyEmailResult は、メールアドレスの確認の結果である。
type VerifyEmailResult struct {
	// Result は、結果の名前である。画面は、この名前で利用者に見せる内容を分ける。
	Result string
	// PasswordResetToken は、結果が PASSWORD_RESET_READY のときの再設定の値である。ほかの結果では空である。
	PasswordResetToken string
	// PasskeyRegistrationToken は、結果が PASSKEY_ENROLLMENT_READY のときの登録用のトークンである。ほかの結果では空である。
	PasskeyRegistrationToken string
}

// Register は、新規の登録を受け付け、メールアドレスの持ち主へメールを1通送る。アカウントはまだ作らない。
// メールアドレスを保存できない形のときだけ、入力の誤りで断る。送るメールは、次のとおりに決める。どれも、宛先ごとの
// 送信数の上限に達していれば送らない。送っても送らなくても答えは同じで、呼び出し元は、アカウントがあるかどうかを見分けられない。
// 全体の送信数の上限に達していれば、アカウントがあるかどうかによらず、MessageMailBusy の誤りを返す。
//
//  1. 確認の済んだ利用者が居れば、アカウントがすでにあることを知らせるメール
//  2. 確認がまだの利用者が居れば、目的 PASSWORD_RESET の確認のメール
//  3. 利用者が居なければ、目的 REGISTRATION の確認のメール
//
// adminMailOptIn は、管理者からの重要な連絡でないメールを受け取るかどうかである。3のときだけ使い、偽なら、登録の途中の記録に
// 止める設定を書く。nil か真なら、受け取る設定の記録にする。もう一度登録を求めたときも、その要求の値で記録を書き直す。
func (s *Service) Register(ctx context.Context, email string, adminMailOptIn *bool) error {
	if messages := emailErrors(email); messages != nil {
		return errInvalidInput(map[string][]string{"email": messages})
	}
	user, found, err := s.findAccountByEmail(ctx, email)
	if err != nil {
		return err
	}
	switch {
	case !found:
		optOut := adminMailOptIn != nil && !*adminMailOptIn
		_, err = s.sendRegistrationVerification(ctx, email, &optOut)
	case user.EmailVerified:
		_, err = s.sendLimitedMail(ctx, email, func() error { return s.sendMail(ctx, email, accountExistsMail(s.deps.App)) })
	default:
		_, err = s.sendEmailVerification(ctx, email, user.ID, purposePasswordReset)
	}
	return err
}

// StartRegistrationPasskey は、登録の確認のリンクの値とユーザー名で、新規の登録のパスキーの作成を始める。
// 2つ目の戻り値は結果の名前で、REGISTRATION_READY のときだけ、作成に使う値を返す。アカウントはまだ作らない。
func (s *Service) StartRegistrationPasskey(ctx context.Context, token, username string) (PasskeyOptions, string, error) {
	c, state, err := s.classifyCompletionLink(ctx, token)
	if err != nil {
		return PasskeyOptions{}, "", err
	}
	if state != linkUsable {
		return PasskeyOptions{}, string(state), nil
	}
	options, err := s.beginPasskeyCreation(ctx, ceremonyRegistration, s.registeringUser(c, username), c.JTI)
	return options, string(resultRegistrationReady), err
}

func (s *Service) classifyCompletionLink(ctx context.Context, token string) (emailVerificationClaims, emailVerificationResult, error) {
	c, ok := s.readEmailVerificationToken(token)
	if !ok || c.Purpose != purposeRegistration {
		return emailVerificationClaims{}, resultInvalid, nil
	}
	state, err := s.classifyEmailVerificationLink(ctx, c)
	return c, state, err
}

func (s *Service) registeringUser(c emailVerificationClaims, username string) passkeyUser {
	return passkeyUser{id: c.SubjectID, name: s.passkeyUserName(nullableText(c.Email), nullableText(username))}
}

// CompleteRegistration は、登録の確認のリンクの値と、ユーザー名とパスキーで、新規の登録を終えてアカウントを作り、
// 結果の名前を返す。使えないリンクなら、アカウントを作らずに、分類の結果の名前を返す。
// リンクを使い終えるのは、アカウントを作れたときだけである。
func (s *Service) CompleteRegistration(ctx context.Context, in CompleteRegistrationInput) (string, error) {
	c, state, err := s.classifyCompletionLink(ctx, in.Token)
	if err != nil {
		return "", err
	}
	if state != linkUsable {
		return string(state), nil
	}
	p, err := s.finishPasskeyCreation(ctx, in.Ceremony, ceremonyRegistration,
		s.registeringUser(c, in.Username), c.JTI, in.Credential, in.UserAgent)
	if err != nil {
		return "", err
	}
	result, err := s.createRegisteredUser(ctx, c, in.Username, p)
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

// 今のリンクの記録を消費したあとに呼ぶ。再設定の値の有効な時間は、確認のリンクの期限までにする。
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
	user, ok, err := s.findAccountByID(ctx, c.SubjectID)
	if err != nil {
		return VerifyEmailResult{}, err
	}
	if ok && !user.PasswordHash.Valid && !slices.Contains(user.Roles, adminRole) {
		token, err := s.issuePasskeyEnrollment(ctx, user.ID, user.TokenVersion, enrollmentRecovery)
		if err != nil {
			return VerifyEmailResult{}, err
		}
		return VerifyEmailResult{Result: string(resultPasskeyEnrollmentReady), PasskeyRegistrationToken: token}, nil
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
// 確認のメールを送り直す。目的が PENDING_EMAIL なら、sendPendingEmailVerification のとおりに送る。
// ほかのリンクは「このリンクでは確認のメールを送り直せません。」で断る。
// 送信数の上限に達していれば、待つよう求める文言で断る。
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
		return resendResult(s.sendRegistrationVerification(ctx, c.Email, nil))
	}
	if c.Purpose == purposePendingEmail {
		return resendResult(s.sendPendingEmailVerification(ctx, sqlcgen.New(s.deps.Pool), c.Email, c.SubjectID))
	}
	return resendResult(s.sendEmailVerification(ctx, c.Email, c.SubjectID, c.Purpose))
}

// ResendEmailVerificationForLogin は、ログインの画面から確認のメールを送り直す。利用者が居て、パスワードが合い、
// 確認が済んでいないときだけ、目的 ACCOUNT_EMAIL で送る。ほかのときは、ログインの失敗と同じ文言で断る。
// 利用者が居ないときも、パスワードを照らすのと同じ時間をかける。送信数の上限に達していれば、待つよう求める文言で断る。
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

// resendResult は、確認のメールを送り直した結果を誤りに直す。宛先ごとの上限で送らなかったときは、その文言 refusal の誤りにする。
func resendResult(refusal string, err error) error {
	if err == nil && refusal != "" {
		return errBusiness(refusal)
	}
	return err
}
