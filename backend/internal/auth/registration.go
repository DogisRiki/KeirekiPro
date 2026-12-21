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
	// AdminMailOptOut は、管理者からの重要な連絡でないメールを止める設定で登録するかどうかである。欄の無い記録は、
	// 受け取る設定として読む。登録を求めた要求で受け取らないと選んだときだけ、欄に真を書く。
	AdminMailOptOut bool `json:"adminMailOptOut,omitempty"`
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
// ID を使い回して上書きするので、前に送ったリンクは使えなくなる。送信数の上限は sendLimitedMail が守る。宛先ごとの上限で
// 送らないときは、何も置かずに、送り直しを求めた利用者に見せる文言を返す。メールを送れないときは、誤りを返す。
// このとき、登録の途中の記録は、新しく置いたものなら消し、前からあったものなら残して、前のリンクから送り直せるようにする。
// adminMailOptOut が nil なら、前からあった記録の値を残す。nil でなければ、新しく置く記録の AdminMailOptOut をその値にする。
// 前からあった記録は、adminMailOptOut が偽のときだけ、AdminMailOptOut を偽にする。
func (s *Service) sendRegistrationVerification(ctx context.Context, email string, adminMailOptOut *bool) (refusal string, err error) {
	return s.sendLimitedMail(ctx, email, func() error {
		r, found, err := s.findRegistrationRequest(ctx, email)
		if err != nil {
			return err
		}
		if !found {
			if r.ID, err = uuid.NewRandomFromReader(readFunc(s.deps.Random)); err != nil {
				return fmt.Errorf("auth: 乱数を読めない: %w", err)
			}
		}
		link, err := s.newEmailVerificationLink(email, r.ID, purposeRegistration)
		if err != nil {
			return err
		}
		r.JTI = link.jti
		switch {
		case adminMailOptOut == nil:
		case !found:
			r.AdminMailOptOut = *adminMailOptOut
		default:
			// 登録の要求は、ログインせずに誰でも送れる。前からあった記録を止める設定に書き換えられると、本人が受け取ると
			// 選んだのに、ほかの人の要求で止める設定の利用者になる。そのため、前からあった記録は、受け取る設定にだけ変える。
			r.AdminMailOptOut = r.AdminMailOptOut && *adminMailOptOut
		}
		if err := s.setRecord(ctx, registrationRequestKeyPrefix+email, r, link.validity); err != nil {
			return err
		}
		err = s.sendMail(ctx, email, link.mail(s.deps.App))
		if err != nil && !found {
			return errors.Join(err, s.deleteKey(ctx, registrationRequestKeyPrefix+email))
		}
		return err
	})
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
	r, requested, err := s.findRegistrationRequest(ctx, c.Email)
	if err != nil {
		return "", err
	}
	// 前の版が置いた記録から登録を終えるときは、今の版の記録が無いので、受け取る設定にする。
	if !requested || r.ID != c.SubjectID {
		r = registrationRequest{}
	}
	err = s.inTransaction(ctx, func(q *sqlcgen.Queries) error {
		return s.createVerifiedUser(ctx, q, c.SubjectID, c.Email, username, passwordHash, r)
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
