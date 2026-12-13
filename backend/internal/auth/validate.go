package auth

import "strings"

// このファイルは、認証の要求の項目を、操作ごとの検査の関数で検査する。
// 検査の関数は、項目ごとに、検査した順に文言を集め、誤りがあれば入力の誤りの *Error を返す。誤りが無ければ nil を返す。
// 項目の名前は、要求の本文の項目の名前である。
//
// Go 版が受け取る値は、生成した要求の型の string なので、項目が無い要求と、空の文字列の項目を持つ要求を見分けない。
// どちらも空の文字列として検査する。

// 入力の誤りのときに、応答の本文の errors に書く文言である。
// 文言は変えない。画面は、この文言をそのまま利用者に見せるためである。
const (
	msgEmailRequired         = "メールアドレスは入力必須です。"
	msgEmailTooLong          = "メールアドレスは255文字以内で入力してください。"
	msgEmailInvalid          = "メールアドレスの形式が無効です。"
	msgUsernameRequired      = "ユーザー名は入力必須です。"
	msgUsernameTooLong       = "ユーザー名は50文字以内で入力してください。"
	msgPhraseRequired        = "パスワードは入力必須です。"
	msgPhraseLength          = "パスワードは8文字以上で、半角72文字以内で入力してください。全角の文字は1文字を半角3文字分として数えます。"
	msgPhrasePattern         = "パスワードには英小文字、英大文字、数字をそれぞれ1文字以上含める必要があります。"
	msgConfirmRequired       = "パスワード(確認)は入力必須です。"
	msgPhraseMismatch        = "パスワードとパスワード(確認)が一致していません。"
	msgNewPhraseRequired     = "新しいパスワードは入力必須です。"
	msgNewPhraseLength       = "新しいパスワードは8文字以上で、半角72文字以内で入力してください。全角の文字は1文字を半角3文字分として数えます。"
	msgNewPhrasePattern      = "新しいパスワードには英小文字、英大文字、数字をそれぞれ1文字以上含める必要があります。"
	msgNewConfirmRequired    = "新しいパスワード(確認)は入力必須です。"
	msgNewPhraseMismatch     = "新しいパスワードと新しいパスワード(確認)が一致していません。"
	msgVerifyValueRequired   = "トークンは入力必須です。"
	msgVerifyValueTooLong    = "トークンは2048文字以内で入力してください。"
	msgTwoFactorCodeRequired = "認証コードは入力必須です。"
	passwordMinLength        = 8
	passwordMaxUTF8Bytes     = 72
	emailMaxLength           = 255
	usernameMaxLength        = 50
	tokenMaxLength           = 2048
	emailLocalPartMaxLength  = 64
)

// fieldErrors は、項目ごとの文言を、検査した順に集める。
type fieldErrors map[string][]string

// check は、ok が偽のとき、項目 field に文言 message を足す。
func (f fieldErrors) check(field string, ok bool, message string) {
	if !ok {
		f[field] = append(f[field], message)
	}
}

// result は、文言が1つでもあれば入力の誤りを、無ければ nil を返す。
func (f fieldErrors) result() *Error {
	if len(f) == 0 {
		return nil
	}
	return errInvalidInput(f)
}

// ValidateLogin は、ログインの要求を検査する。
func ValidateLogin(email, password string) *Error {
	f := fieldErrors{}
	f.check("email", notBlank(email), msgEmailRequired)
	f.check("password", notBlank(password), msgPhraseRequired)
	return f.result()
}

// ValidateResendEmailVerificationForLogin は、ログインの画面からの確認のメールの送り直しの要求を検査する。
// 検査は ValidateLogin と同じである。
func ValidateResendEmailVerificationForLogin(email, password string) *Error {
	return ValidateLogin(email, password)
}

// ValidateRegister は、新規の登録の受け付けの要求を検査する。
func ValidateRegister(email string) *Error {
	f := fieldErrors{}
	f.check("email", notBlank(email), msgEmailRequired)
	f.check("email", utf16Len(email) <= emailMaxLength, msgEmailTooLong)
	f.check("email", isEmailFormat(email), msgEmailInvalid)
	return f.result()
}

// ValidateCompleteRegistration は、新規の登録の仕上げの要求を検査する。
// パスワードが一致しないかは、ほかの検査より先に確かめ、その文言を confirmPassword の文言の先頭に置く。
func ValidateCompleteRegistration(token, username, password, confirmPassword string) *Error {
	f := fieldErrors{}
	f.check("confirmPassword", password == confirmPassword, msgPhraseMismatch)
	f.checkVerificationToken(token)
	f.check("username", notBlank(username), msgUsernameRequired)
	f.check("username", utf16Len(username) <= usernameMaxLength, msgUsernameTooLong)
	f.check("password", notBlank(password), msgPhraseRequired)
	f.check("password", utf16Len(password) >= passwordMinLength, msgPhraseLength)
	f.check("password", len(password) <= passwordMaxUTF8Bytes, msgPhraseLength)
	f.check("password", passwordPatternOK(password), msgPhrasePattern)
	f.check("confirmPassword", notBlank(confirmPassword), msgConfirmRequired)
	return f.result()
}

// ValidateEmailVerificationToken は、メールアドレスの確認と確認のメールの送り直しの要求を検査する。
func ValidateEmailVerificationToken(token string) *Error {
	f := fieldErrors{}
	f.checkVerificationToken(token)
	return f.result()
}

// checkVerificationToken は、確認のリンクの値を検査する。
func (f fieldErrors) checkVerificationToken(token string) {
	f.check("token", notBlank(token), msgVerifyValueRequired)
	f.check("token", utf16Len(token) <= tokenMaxLength, msgVerifyValueTooLong)
}

// ValidateTwoFactor は、2段階認証の確認のコードの要求を検査する。
func ValidateTwoFactor(code string) *Error {
	f := fieldErrors{}
	f.check("code", notBlank(code), msgTwoFactorCodeRequired)
	return f.result()
}

// ValidatePasswordResetRequest は、パスワードの再設定の申し込みの要求を検査する。
func ValidatePasswordResetRequest(email string) *Error {
	f := fieldErrors{}
	f.check("email", notBlank(email), msgEmailRequired)
	f.check("email", isEmailFormat(email), msgEmailInvalid)
	return f.result()
}

// ValidateResetPassword は、パスワードの再設定の要求を検査する。
// 再設定の値(token)は、ここでは検査しない。記録の無い値は、ResetPassword が
// 「リセットリンクが無効または期限切れです。…」で断る。
func ValidateResetPassword(password, confirmPassword string) *Error {
	f := fieldErrors{}
	f.check("confirmPassword", password == confirmPassword, msgNewPhraseMismatch)
	f.check("password", notBlank(password), msgNewPhraseRequired)
	f.check("password", utf16Len(password) >= passwordMinLength, msgNewPhraseLength)
	f.check("password", len(password) <= passwordMaxUTF8Bytes, msgNewPhraseLength)
	f.check("password", passwordPatternOK(password), msgNewPhrasePattern)
	f.check("confirmPassword", notBlank(confirmPassword), msgNewConfirmRequired)
	return f.result()
}

// notBlank は、s が空白(unicode.IsSpace)でない字を1つ以上含むかを返す。
func notBlank(s string) bool {
	return strings.TrimSpace(s) != ""
}

// utf16Len は、s の UTF-16 の単位の数を返す。画面の入力欄の maxLength も UTF-16 の単位で数えるので、
// 画面で入れられる長さと、ここで受け付ける長さがそろう。
func utf16Len(s string) int {
	n := 0
	for _, r := range s {
		n++
		if r > 0xFFFF {
			n++
		}
	}
	return n
}

// passwordPatternOK は、s が英小文字と英大文字と数字(ASCII)をそれぞれ1文字以上含み、行の終わりの文字を含まないかを返す。
// 行の終わりの文字は、\n と \r と U+0085 と U+2028 と U+2029 である。1つでも含む値は、決まりに合わないとする。
func passwordPatternOK(s string) bool {
	if strings.ContainsAny(s, "\n\r\u0085\u2028\u2029") {
		return false
	}
	return strings.ContainsAny(s, "abcdefghijklmnopqrstuvwxyz") &&
		strings.ContainsAny(s, "ABCDEFGHIJKLMNOPQRSTUVWXYZ") &&
		strings.ContainsAny(s, "0123456789")
}
