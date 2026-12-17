package announcement

import "errors"

// Mailer が返す誤りの5つの種類である。Dispatcher は、errors.Is で種類を見分け、宛先の行の状態を決める。
var (
	// ErrRateExceeded は、SES の1秒に送れる数の上限を超えたときの誤りである。SES はメールを受け取っていない。
	ErrRateExceeded = errors.New("announcement: SES の1秒に送れる数の上限を超えました")
	// ErrDailyQuotaExceeded は、SES の1日に送れる数の上限を超えたときの誤りである。SES はメールを受け取っていない。
	ErrDailyQuotaExceeded = errors.New("announcement: SES の1日に送れる数の上限を超えました")
	// ErrRecipientRejected は、SES がこの宛先へのメールだけを断ったときの誤りである。
	ErrRecipientRejected = errors.New("announcement: SES がこの宛先へのメールを断りました")
	// ErrSendBlocked は、configuration set が無いときや、アカウントの送信が止まっているときなど、
	// どの宛先にもメールを送れないときの誤りである。
	ErrSendBlocked = errors.New("announcement: SES がどの宛先にもメールを送れない状態です")
	// ErrResultUnknown は、時間切れや通信の誤りや 5xx で、SES がメールを受け取ったかが分からないときの誤りである。
	// Mailer は、元の誤りをこの誤りで包んで返す。
	ErrResultUnknown = errors.New("announcement: SES がメールを受け取ったかが分かりません")
)

// Error は、管理者の操作と利用者のお知らせの操作が断るときの誤りである。受け口は、errors.As でこの型を取り出し、
// 状態の番号 Status と、本文の message と errors を書く。
type Error struct {
	// Status は、HTTP の状態の番号である(400、404、409)。
	Status int
	// Message は、本文の message に書く文言である。
	Message string
	// Errors は、本文の errors に書く、欄の名前ごとの文言の束である。空でも nil にしない。
	Errors map[string][]string
}

// Error は、本文の message に書く文言を返す。
func (e *Error) Error() string {
	return e.Message
}

// messageInvalidInput は、入力の誤りのときの文言である。
const messageInvalidInput = "入力エラーがあります。"

// invalidInput は、欄の名前ごとの文言 fields を持つ、入力の誤りの 400 を返す。
func invalidInput(fields map[string][]string) *Error {
	return &Error{Status: 400, Message: messageInvalidInput, Errors: fields}
}
