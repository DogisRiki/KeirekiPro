package auth

// このファイルは、認証の処理のうち、利用者の処理(internal/users)が使うものを、ほかのパッケージから呼べる形にする。
// ここの関数と型は処理の中身を持たず、今ある関数を呼ぶだけにする。

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"golang.org/x/crypto/bcrypt"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// 確認のメールの目的のうち、利用者の処理が SendEmailVerification に渡す2つである。
const (
	// AccountEmail は、利用者のメールアドレスを確かめるリンクの目的 ACCOUNT_EMAIL である。
	AccountEmail = purposeAccountEmail
	// PendingEmail は、設定待ちのメールアドレスを確かめるリンクの目的 PENDING_EMAIL である。
	PendingEmail = purposePendingEmail
)

// FieldErrors は、項目ごとの文言を、検査した順に集める。
type FieldErrors = fieldErrors

// Check は、ok が偽のとき、項目 field に文言 message を足す。
func (f fieldErrors) Check(field string, ok bool, message string) {
	f.check(field, ok, message)
}

// Result は、文言が1つでもあれば入力の誤りを、無ければ nil を返す。
func (f fieldErrors) Result() *Error {
	return f.result()
}

// LoadUser は、トランザクションの問い合わせ q で利用者 id の行と連携と役割を読む。
// 利用者が居なければ notFound を返す。
func LoadUser(ctx context.Context, q *sqlcgen.Queries, id uuid.UUID, notFound error) (StoredUser, error) {
	return loadStoredUserOr(ctx, q, id, notFound)
}

// SaveUser は、利用者の行と連携と役割を書く。書く順は saveUser のとおりである。
func SaveUser(ctx context.Context, q *sqlcgen.Queries, u StoredUser) error {
	return saveUser(ctx, q, u)
}

// InUserTransaction は、利用者 id の情報を書き換える処理 fn を、1つのトランザクションで動かす。同じ利用者の
// 書き換えは、1つずつ順に動く。fn が誤りを返せば、書いた行をすべて取り消す。fn で呼べないものは inUserTransaction のとおりである。
func (s *Service) InUserTransaction(ctx context.Context, id uuid.UUID, fn func(q *sqlcgen.Queries) error) error {
	return s.inUserTransaction(ctx, id, fn)
}

// PasswordMatches は、パスワードとハッシュを bcrypt で照らす。照らし方は passwordMatches のとおりである。
func PasswordMatches(password string, hash pgtype.Text) (bool, error) {
	return passwordMatches(password, hash)
}

// HashPassword は、bcrypt の強さ10で、パスワードのハッシュを作る。
func HashPassword(password string) (string, error) {
	hash, err := bcrypt.GenerateFromPassword([]byte(password), registerBcryptCost)
	if err != nil {
		return "", fmt.Errorf("auth: パスワードのハッシュを作れない: %w", err)
	}
	return string(hash), nil
}

// CheckPasswordCounted は、利用者 userID のパスワードを、誤りの回数を数えながら照らす。照らし方は checkPasswordCounted のとおりである。
func (s *Service) CheckPasswordCounted(ctx context.Context, userID uuid.UUID, password string, hash pgtype.Text) (match, locked bool, err error) {
	return s.checkPasswordCounted(ctx, userID, password, hash)
}

// SendEmailVerification は、email へ確認のメールを送る。送る順は sendEmailVerification のとおりである。
// 宛先ごとの送信数の上限で送らないときは、送り直しを求めた利用者に見せる文言を返し、送ったときは空の文字列を返す。
// purpose には AccountEmail か PendingEmail を渡す。
func (s *Service) SendEmailVerification(ctx context.Context, email string, subjectID uuid.UUID, purpose emailVerificationPurpose) (refusal string, err error) {
	return s.sendEmailVerification(ctx, email, subjectID, purpose)
}

// SendPendingEmailVerification は、利用者 userID の設定待ちのメールアドレス email へ、確認のメールか、設定できないことを
// 知らせるメールを送る。送り方は sendPendingEmailVerification のとおりで、refusal は SendEmailVerification と同じ値である。
func (s *Service) SendPendingEmailVerification(ctx context.Context, q *sqlcgen.Queries, email string, userID uuid.UUID) (refusal string, err error) {
	return s.sendPendingEmailVerification(ctx, q, email, userID)
}

// ClearCurrentEmailVerification は、subjectID の今の確認のリンクの記録を消す。
func (s *Service) ClearCurrentEmailVerification(ctx context.Context, subjectID uuid.UUID) error {
	return s.clearCurrentEmailVerification(ctx, subjectID)
}

// RemoveAllRefreshTokens は、利用者が持つログインを続けるための値をすべて消す。
func (s *Service) RemoveAllRefreshTokens(ctx context.Context, userID uuid.UUID) error {
	return s.removeAllRefreshTokens(ctx, userID)
}

// SendUserDeletedMail は、退会の完了のメールを to へ送る。
// 名前が無いときは、本文に名前を書けないので、送らずに誤りを返す。
func (s *Service) SendUserDeletedMail(ctx context.Context, to string, username pgtype.Text) error {
	if !username.Valid {
		return errors.New("auth: 名前が無いので退会の完了のメールを作れない")
	}
	return s.sendMail(ctx, to, userDeletedMail(s.deps.App, username.String))
}

// ErrBusiness は、業務の決まりで断るときの 400 の誤りを作る。
func ErrBusiness(message string) *Error {
	return errBusiness(message)
}

// ErrInvalidInput は、項目ごとの入力の誤りのときの 400 の誤りを作る。
func ErrInvalidInput(fields map[string][]string) *Error {
	return errInvalidInput(fields)
}

// ErrCredentialsNotFound は、操作の相手の利用者が居ないときの 401 の誤りを作る。Cookie を消させる。
func ErrCredentialsNotFound(message string) *Error {
	return errCredentialsNotFound(message)
}

// NotBlank は、s が空白(unicode.IsSpace)でない字を1つ以上含むかを返す。
func NotBlank(s string) bool {
	return notBlank(s)
}

// UTF16Len は、s を UTF-16 の単位で数えた長さを返す。数え方は utf16Len のとおりである。
func UTF16Len(s string) int {
	return utf16Len(s)
}

// PasswordPatternOK は、パスワードの形の決まりに s が合うかを返す。決まりは passwordPatternOK のとおりである。
func PasswordPatternOK(s string) bool {
	return passwordPatternOK(s)
}

// IsEmailFormat は、s がメールアドレスの形かを返す。空の値は誤りにしない。
func IsEmailFormat(s string) bool {
	return isEmailFormat(s)
}

// EmailErrors は、保存するメールアドレスの空と形の誤りの文言を返す。誤りが無ければ nil を返す。
func EmailErrors(email string) []string {
	return emailErrors(email)
}
