package users

import "github.com/DogisRiki/KeirekiPro/backend/internal/auth"

// 要求の検査の値である。認証の spec の値と同じだが、認証のパッケージは公開していないので、ここに写す。
const (
	// phraseMinLength は、パスワードの UTF-16 で数えた長さの下限である。
	phraseMinLength = 8
	// phraseMaxUTF8Bytes は、パスワードの UTF-8 で数えたバイト数の上限である。
	phraseMaxUTF8Bytes = 72
	// emailMaxLength は、メールアドレスの UTF-16 で数えた長さの上限である。
	emailMaxLength = 255
)

// ValidateChangePassword は、パスワードの変更の要求を検査する。
// 1つの項目の文言は、認証の spec と同じく、入力必須、長さの下限、バイト数の上限、形の順に並べる。
func ValidateChangePassword(nowPassword, newPassword string) *auth.Error {
	f := auth.FieldErrors{}
	f.Check("nowPassword", auth.NotBlank(nowPassword), MessageNowPhraseRequired)
	checkPhrase(f, "newPassword", newPassword, MessageNewPhraseRequired, MessageNewPhraseLength, MessageNewPhrasePattern)
	return f.Result()
}

// ValidateSetEmailAndPassword は、メールアドレスとパスワードの設定の要求を検査する。
//   - email が nil なら検査しない。メールアドレスの無い要求は、パスワードだけを設定する要求である。
//     空の文字列は形の誤りにしない。空の誤りは SetEmailAndPassword が項目 email に足す
//   - confirmPassword が nil なら、一致を検査しない。確認のパスワードは、送らなくてもよい項目である
//
// 一致の文言を最初に足すのは、認証の spec の ValidateRegister と同じ順にするためである。
func ValidateSetEmailAndPassword(email *string, password string, confirmPassword *string) *auth.Error {
	f := auth.FieldErrors{}
	if confirmPassword != nil {
		f.Check("confirmPassword", *confirmPassword == password, MessagePhraseMismatch)
	}
	if email != nil {
		f.Check("email", auth.UTF16Len(*email) <= emailMaxLength, MessageEmailTooLong)
		f.Check("email", auth.IsEmailFormat(*email), MessageEmailInvalid)
	}
	checkPhrase(f, "password", password, MessagePhraseRequired, MessagePhraseLength, MessagePhrasePattern)
	return f.Result()
}

// checkPhrase は、パスワードの項目 field を、空白だけでないこと、8文字以上であること、72バイト以下であること、形の順に検査する。
// 8文字より短いことと72バイトを超えることは同時には起きないので、長さの文言が2つ並ぶことは無い。
func checkPhrase(f auth.FieldErrors, field, value, required, length, pattern string) {
	f.Check(field, auth.NotBlank(value), required)
	f.Check(field, auth.UTF16Len(value) >= phraseMinLength, length)
	f.Check(field, len(value) <= phraseMaxUTF8Bytes, length)
	f.Check(field, auth.PasswordPatternOK(value), pattern)
}
