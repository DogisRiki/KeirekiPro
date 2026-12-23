package users

import "github.com/DogisRiki/KeirekiPro/backend/internal/auth"

// 要求の検査の値である。認証のパッケージの値と同じだが、公開されていないので、ここに写す。
const (
	// phraseMinLength は、パスワードの UTF-16 で数えた長さの下限である。
	phraseMinLength    = 8
	phraseMaxUTF8Bytes = 72
)

func validateNowPhrase(nowPassword string) *auth.Error {
	f := auth.FieldErrors{}
	f.Check("nowPassword", auth.NotBlank(nowPassword), MessageNowPhraseRequired)
	return f.Result()
}

// 1つの項目の文言は、認証のパッケージと同じく、入力必須、長さの下限、バイト数の上限、形の順に並べる。
func validateNewPhrase(newPassword string) *auth.Error {
	f := auth.FieldErrors{}
	checkPhrase(f, "newPassword", newPassword, MessageNewPhraseRequired, MessageNewPhraseLength, MessageNewPhrasePattern)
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
