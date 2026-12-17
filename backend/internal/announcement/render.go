package announcement

import (
	"slices"
	"strings"
)

// Renderer は、件名と本文と題名の中の {{項目の名前}} の形の箇所を、差し込みの項目の値に入れ替える。
// 管理者が書いた文を書式として解釈しないように、text/template は使わない。
type Renderer struct {
	placeholders map[string]Placeholder
}

// NewRenderer は、c の差し込みの項目を使う Renderer を作る。
func NewRenderer(c Catalog) Renderer {
	m := make(map[string]Placeholder, len(c.Placeholders))
	for _, p := range c.Placeholders {
		m[p.Key] = p
	}
	return Renderer{placeholders: m}
}

// Check は、差し込みの項目の一覧に無い名前を、書かれた順に重ならずに返す。
// {{ と }} の間の前後の空白は取り除いて名前を比べ、閉じていない {{ はただの文字として扱う。
func (r Renderer) Check(text string) []string {
	var unknown []string
	scan(text, func(_, name, raw string) {
		if _, ok := r.placeholders[name]; raw != "" && !ok && !slices.Contains(unknown, name) {
			unknown = append(unknown, name)
		}
	})
	return unknown
}

// Render は、text の差し込みの文字列を、宛先 rcpt の項目の値に入れ替える。値が空のときと rcpt が nil のときは、
// 項目の Fallback を入れる。一覧に無い名前の箇所と、閉じていない {{ は、書かれたまま残す。
func (r Renderer) Render(text string, rcpt *Recipient) string {
	var b strings.Builder
	scan(text, func(literal, name, raw string) {
		b.WriteString(literal)
		if raw == "" {
			return
		}
		p, ok := r.placeholders[name]
		if !ok {
			b.WriteString(raw)
			return
		}
		v := ""
		if rcpt != nil {
			v = p.Value(*rcpt)
		}
		if v == "" {
			v = p.Fallback
		}
		b.WriteString(v)
	})
	return b.String()
}

// scan は、text を前から読み、差し込みの文字列ごとに、その前の文字と、前後の空白を除いた名前と、書かれたままの
// 差し込みの文字列を onPart に渡す。最後に、残りの文字を raw を空にして渡す。
func scan(text string, onPart func(literal, name, raw string)) {
	for {
		start := strings.Index(text, "{{")
		if start < 0 {
			break
		}
		end := strings.Index(text[start+2:], "}}")
		if end < 0 {
			break
		}
		raw := text[start : start+2+end+2]
		name := strings.TrimSpace(raw[2 : len(raw)-2])
		onPart(text[:start], name, raw)
		text = text[start+len(raw):]
	}
	onPart(text, "", "")
}

// mailFooterDivider は、メールの本文と末尾の文を分ける区切りの線である。
const mailFooterDivider = "----------------------------------------"

// MailFooter は、メールの本文の末尾に足す文を、本文と区切りの線の行で分けた形で返す。重要な連絡でないときは、
// 受信を止められることとユーザー設定の画面の URL を返し、重要な連絡のときは、受信の設定にかかわらず届くことを返す。
func MailFooter(important bool, frontendBaseURL string) string {
	if important {
		return "\n\n" + mailFooterDivider + "\nこのメールは重要なお知らせのため、メールの受信設定にかかわらずお送りしています。\n"
	}
	return "\n\n" + mailFooterDivider + "\nお知らせメールの受信は、ユーザー設定から停止できます。\n" + frontendBaseURL + "/user\n"
}
