package announcement

import "context"

// Tag は、SES のメッセージのタグの1件である。SES は、送った結果のイベントにタグを付けて返す。
type Tag struct {
	Name  string
	Value string
}

// Message は、Mailer が送る1通のメールである。本文は文字だけである。
type Message struct {
	// To は、宛先のメールアドレスである。
	To string
	// Subject は、件名である。
	Subject string
	// Body は、末尾の文を足した本文である。
	Body string
	// ConfigurationSetName は、SES の configuration set の名前である。空なら、configuration set もタグも付けない。
	ConfigurationSetName string
	// Tags は、送った結果を宛先の行に当てはめるためのタグ(kp_announcement_id と kp_recipient_id)である。
	Tags []Tag
}

// Mailer は、メールを1通送る部品である。送り直さず、SES の誤りを errors.go の5つの種類に分けて返す。
type Mailer interface {
	// Send は、m を送り、SES が付けたメッセージの ID を返す。
	Send(ctx context.Context, m Message) (messageID string, err error)
}
