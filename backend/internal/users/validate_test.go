package users

import (
	"encoding/json"
	"reflect"
	"strings"
	"testing"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
)

const validPhrase = "Abcdefg1"

type fieldMessages = map[string][]string

// want が nil なら誤りが無いことを期待する。
type validateCase struct {
	name string
	got  *auth.Error
	want fieldMessages
}

// 1つの項目の文言は、並ぶ順まで比べる。
func checkValidateCases(t *testing.T, tests []validateCase) {
	t.Helper()
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if tt.want == nil {
				if tt.got != nil {
					t.Fatalf("誤りが無いはずが %+v", tt.got.Errors)
				}
				return
			}
			if tt.got == nil {
				t.Fatalf("誤りがあるはずが nil。期待: %v", tt.want)
			}
			if tt.got.Status != 400 || tt.got.Message != auth.MessageInvalidInput {
				t.Errorf("状態と文言 = %d %q", tt.got.Status, tt.got.Message)
			}
			if !reflect.DeepEqual(map[string][]string(tt.got.Errors), tt.want) {
				t.Errorf("項目ごとの文言\n 得た: %v\n 期待: %v", tt.got.Errors, tt.want)
			}
		})
	}
}

func TestValidate_ChangePasswordBoundaries(t *testing.T) {
	checkValidateCases(t, []validateCase{
		{"正しい値", ValidateChangePassword("x", validPhrase), nil},
		{"空", ValidateChangePassword("", ""), fieldMessages{
			"nowPassword": {MessageNowPhraseRequired},
			"newPassword": {MessageNewPhraseRequired, MessageNewPhraseLength, MessageNewPhrasePattern},
		}},
		{"空白だけ", ValidateChangePassword(" \t", "        "), fieldMessages{
			"nowPassword": {MessageNowPhraseRequired},
			"newPassword": {MessageNewPhraseRequired, MessageNewPhrasePattern},
		}},
		{"全角の空白だけ", ValidateChangePassword("　", validPhrase), fieldMessages{"nowPassword": {MessageNowPhraseRequired}}},
		// 空白だけかは unicode.IsSpace で決める。
		{"改行しない空白と次の行の字だけ", ValidateChangePassword("\u00a0\u2007\u202f\u0085", validPhrase), fieldMessages{"nowPassword": {MessageNowPhraseRequired}}},
		{"情報の区切りの制御の字は空白でない", ValidateChangePassword("\u001c\u001f", validPhrase), nil},
		{"現在のパスワードは長さと形を検査しない", ValidateChangePassword("a", validPhrase), nil},
		{"7文字", ValidateChangePassword("x", "Abcdef1"), fieldMessages{"newPassword": {MessageNewPhraseLength}}},
		{"8文字", ValidateChangePassword("x", "Abcdef12"), nil},
		{"72バイト", ValidateChangePassword("x", "Ab1"+strings.Repeat("a", 69)), nil},
		{"73バイト", ValidateChangePassword("x", "Ab1"+strings.Repeat("a", 70)), fieldMessages{"newPassword": {MessageNewPhraseLength}}},
		{"全角で72バイト", ValidateChangePassword("x", "Ab1"+strings.Repeat("あ", 23)), nil},
		{"全角で73バイト", ValidateChangePassword("x", "Ab1a"+strings.Repeat("あ", 23)), fieldMessages{"newPassword": {MessageNewPhraseLength}}},
		{"数字が無い", ValidateChangePassword("x", "Abcdefgh"), fieldMessages{"newPassword": {MessageNewPhrasePattern}}},
		{"英大文字が無い", ValidateChangePassword("x", "abcdefg1"), fieldMessages{"newPassword": {MessageNewPhrasePattern}}},
		{"英小文字が無い", ValidateChangePassword("x", "ABCDEFG1"), fieldMessages{"newPassword": {MessageNewPhrasePattern}}},
		{"改行を含む", ValidateChangePassword("x", validPhrase+"\n"), fieldMessages{"newPassword": {MessageNewPhrasePattern}}},
	})
}

// changePasswordBody は、生成した要求の型(internal/httpapi/gen の ChangePasswordRequest)と同じ項目の型と JSON の名前を持つ。
// 機能のパッケージは internal/httpapi を読めないので、ここに写す。項目を省いた本文を読むと、文字列の項目は空の文字列になる。
type changePasswordBody struct {
	NewPassword string `json:"newPassword"`
	NowPassword string `json:"nowPassword"`
}

func TestValidate_MissingFields(t *testing.T) {
	decode := func(t *testing.T, body string, v any) {
		t.Helper()
		if err := json.Unmarshal([]byte(body), v); err != nil {
			t.Fatalf("本文 %s を読めない: %v", body, err)
		}
	}

	var change changePasswordBody
	decode(t, `{}`, &change)
	var changeNow changePasswordBody
	decode(t, `{"newPassword":"`+validPhrase+`"}`, &changeNow)
	var changeNew changePasswordBody
	decode(t, `{"nowPassword":"x"}`, &changeNew)

	checkValidateCases(t, []validateCase{
		{"パスワードの変更: 2つとも省く", ValidateChangePassword(change.NowPassword, change.NewPassword), fieldMessages{
			"nowPassword": {MessageNowPhraseRequired},
			"newPassword": {MessageNewPhraseRequired, MessageNewPhraseLength, MessageNewPhrasePattern},
		}},
		{"パスワードの変更: 2つとも空の文字列", ValidateChangePassword("", ""), fieldMessages{
			"nowPassword": {MessageNowPhraseRequired},
			"newPassword": {MessageNewPhraseRequired, MessageNewPhraseLength, MessageNewPhrasePattern},
		}},
		{"パスワードの変更: nowPassword を省く", ValidateChangePassword(changeNow.NowPassword, changeNow.NewPassword), fieldMessages{
			"nowPassword": {MessageNowPhraseRequired},
		}},
		{"パスワードの変更: newPassword を省く", ValidateChangePassword(changeNew.NowPassword, changeNew.NewPassword), fieldMessages{
			"newPassword": {MessageNewPhraseRequired, MessageNewPhraseLength, MessageNewPhrasePattern},
		}},
	})
}
