package auth

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// このファイルは、登録の途中の記録を Redis に置いて読み、新規の登録の確認のメールを送る。
//
// 登録の途中の記録は、JSON にして registration-request:<メールアドレス> に置く。記録は1つのメールアドレスに1つだけで、
// もう一度登録を求めると上書きする。記録には、ユーザー名とパスワードを置かない。
//
// 前の版が pending-registration:<ID> に置いた記録もある。前の版が送ったリンクは24時間使えるので、その記録は、
// あるかどうかだけを調べ、登録を終えたら消す。中のユーザー名とパスワードのハッシュは使わない。

const (
	registrationRequestKeyPrefix = "registration-request:"
	// previousRegistrationKeyPrefix と previousRegistrationEmailKeyPrefix は、前の版が使ったキーの頭である。
	// 後ろのキーは、メールアドレスごとの、記録の ID の集合である。
	previousRegistrationKeyPrefix      = "pending-registration:"
	previousRegistrationEmailKeyPrefix = "pending-registration:email:"
)

// registrationRequest は、登録の途中の記録である。
type registrationRequest struct {
	// ID は、登録を終えたときに作る利用者の ID である。リンクの値の sub に入れる。
	ID uuid.UUID `json:"id"`
	// JTI は、いちばん新しく送ったリンクの値の jti である。この jti のリンクだけを使える。
	JTI string `json:"jti"`
}

// findRegistrationRequest は、email の登録の途中の記録を読む。記録が無いとき、JSON として読めないとき、
// ID が無いときは、見つからないとする。
func (s *Service) findRegistrationRequest(ctx context.Context, email string) (registrationRequest, bool, error) {
	text, ok, err := s.getText(ctx, registrationRequestKeyPrefix+email)
	if err != nil || !ok {
		return registrationRequest{}, false, err
	}
	var r registrationRequest
	if json.Unmarshal([]byte(text), &r) != nil || r.ID == uuid.Nil {
		return registrationRequest{}, false, nil
	}
	return r, true, nil
}

// sendRegistrationVerification は、登録の途中の記録を置き、email へ登録の確認のメールを送る。前に置いた記録があれば、
// ID を使い回して上書きするので、前に送ったリンクは使えなくなる。送り直せる間隔の中なら、何もせずに偽を返す。
// メールを送れないときは、届かなかったメールのために送り直しを待たせないよう、送り直せる間隔の記録を消してから、誤りを返す。
// このとき、登録の途中の記録は、新しく置いたものなら消し、前からあったものなら残して、前のリンクから送り直せるようにする。
func (s *Service) sendRegistrationVerification(ctx context.Context, email string) (bool, error) {
	acquired, err := s.tryAcquireEmailVerificationSend(ctx, email)
	if err != nil || !acquired {
		return false, err
	}
	r, found, err := s.findRegistrationRequest(ctx, email)
	if err != nil {
		return false, err
	}
	if !found {
		if r.ID, err = uuid.NewRandomFromReader(readFunc(s.deps.Random)); err != nil {
			return false, fmt.Errorf("auth: 乱数を読めない: %w", err)
		}
	}
	link, err := s.newEmailVerificationLink(email, r.ID, purposeRegistration)
	if err != nil {
		return false, err
	}
	r.JTI = link.jti
	if err := s.setRecord(ctx, registrationRequestKeyPrefix+email, r, link.validity); err != nil {
		return false, err
	}
	if sendErr := s.sendMail(ctx, email, link.mail(s.deps.App)); sendErr != nil {
		if !found {
			// 先に間隔の記録を消すと、すぐあとの要求が置いた登録の途中の記録を消すことがあるので、間隔の記録をあとに消す
			if err := s.deleteKey(ctx, registrationRequestKeyPrefix+email); err != nil {
				return false, errors.Join(sendErr, err)
			}
		}
		return false, errors.Join(sendErr, s.releaseEmailVerificationSend(ctx, email))
	}
	return true, nil
}

// classifyRegistrationLink は、目的が REGISTRATION のリンクを、次の順と条件で分類する。
//
//  1. このリンクで登録を終えた利用者が居れば ALREADY_VERIFIED
//  2. リンクの登録の途中の記録(前の版が置いたものも含む)が無ければ REGISTRATION_GONE
//  3. 同じメールアドレスの利用者が居れば EMAIL_TAKEN
//  4. 期限の前で、いちばん新しく送ったリンクなら linkUsable、そうでなければ EXPIRED
//
// 登録を終える処理は、利用者を作ってから記録を消す。同じリンクの処理が同時に進んでいても、終えた登録を見落として
// REGISTRATION_GONE としないように、記録を読んでから利用者を読む。
func (s *Service) classifyRegistrationLink(ctx context.Context, c emailVerificationClaims) (emailVerificationResult, error) {
	exists, latest, err := s.registrationLinkState(ctx, c)
	if err != nil {
		return "", err
	}
	user, taken, err := s.findAccountByEmail(ctx, c.Email)
	if err != nil {
		return "", err
	}
	switch {
	case taken && user.ID == c.SubjectID && user.EmailVerified:
		return resultAlreadyVerified, nil
	case !exists:
		return resultRegistrationGone, nil
	case taken:
		return resultEmailTaken, nil
	case latest:
		return linkUsable, nil
	default:
		return resultExpired, nil
	}
}

// registrationLinkState は、リンク c の登録の途中の記録があるか(exists)と、リンクが、期限の前で、いちばん新しく送った
// ものか(latest)を返す。前の版が送ったリンクは、今の版で登録を求めていないときだけ、いちばん新しいものになる。
func (s *Service) registrationLinkState(ctx context.Context, c emailVerificationClaims) (exists, latest bool, err error) {
	r, requested, err := s.findRegistrationRequest(ctx, c.Email)
	if err != nil {
		return false, false, err
	}
	if requested && r.ID == c.SubjectID {
		return true, r.JTI == c.JTI && s.deps.Now().Before(c.LinkExpiresAt), nil
	}
	_, exists, err = s.getText(ctx, previousRegistrationKeyPrefix+c.SubjectID.String())
	if err != nil || !exists || requested {
		return exists, false, err
	}
	latest, err = s.isLiveEmailVerificationLink(ctx, c)
	return true, latest, err
}

// createRegisteredUser は、リンク c のメールアドレスで利用者を作り、登録の途中の記録を消す。一意の制約などに当たれば、
// トランザクションの外で利用者を読み直し、確認済みで同じメールアドレスなら ALREADY_VERIFIED を、そうでなければ
// EMAIL_TAKEN を返す。この2つのときは、登録の途中の記録を消さない。
func (s *Service) createRegisteredUser(ctx context.Context, c emailVerificationClaims, username, passwordHash string) (emailVerificationResult, error) {
	err := s.inTransaction(ctx, func(q *sqlcgen.Queries) error {
		return s.createVerifiedUser(ctx, q, c.SubjectID, c.Email, username, passwordHash)
	})
	if isIntegrityViolation(err) {
		user, found, err := s.findAccountByID(ctx, c.SubjectID)
		if err != nil {
			return "", err
		}
		if found && user.EmailVerified && user.Email.String == c.Email {
			return resultAlreadyVerified, nil
		}
		return resultEmailTaken, nil
	}
	if err != nil {
		return "", err
	}
	if err := s.deleteRegistrationRequests(ctx, c); err != nil {
		return "", err
	}
	return resultVerified, nil
}

// deleteRegistrationRequests は、登録を終えたリンク c の、登録の途中の記録と、前の版が置いた記録を消す。
func (s *Service) deleteRegistrationRequests(ctx context.Context, c emailVerificationClaims) error {
	id := c.SubjectID.String()
	for _, key := range []string{registrationRequestKeyPrefix + c.Email, previousRegistrationKeyPrefix + id} {
		if err := s.deleteKey(ctx, key); err != nil {
			return err
		}
	}
	if err := s.clearCurrentEmailVerification(ctx, c.SubjectID); err != nil {
		return err
	}
	return s.sremText(ctx, previousRegistrationEmailKeyPrefix+c.Email, id)
}
