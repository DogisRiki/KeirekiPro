package contact

import (
	"bytes"
	"encoding/base64"
	"fmt"
	"io"
	"mime"
	"net/mail"
	"regexp"
	"strings"

	"golang.org/x/text/encoding/htmlindex"
)

// maxMessageBytes は、転送するメールの大きさの上限である。SES の v1 の SendRawEmail は10MBを超えるメールを断る。
const maxMessageBytes = 10_000_000

// maxNameRunes は、差出人の名前のうち転送するメールに載せる文字数の上限である。
// SES はヘッダの1行が1,000文字を超えるメールを断るので、長い名前でも1行に収まるようにする。
const maxNameRunes = 60

type skipReason string

const (
	skipNothing      skipReason = ""
	skipVirus        skipReason = "virus"
	skipSpam         skipReason = "spam"
	skipNotDelivered skipReason = "not_delivered_notice"
	skipAutoReply    skipReason = "auto_reply"
	skipSetupNotice  skipReason = "setup_notice"
)

const (
	unknownSenderName = "差出人不明"
	unverifiedLabel   = "【送信元未確認】"
)

// keptHeaders は、受け取ったメールから転送するメールにそのまま写すヘッダである。
// DKIM-Signature や Return-Path を写すと、差出人を書き換えたメールと食い違って、迷惑メールとして扱われる。
var keptHeaders = []string{"Subject", "Date", "MIME-Version", "Content-Type", "Content-Transfer-Encoding", "Content-Disposition", "Content-ID", "Content-Language"}

var wordDecoder = &mime.WordDecoder{CharsetReader: func(charset string, input io.Reader) (io.Reader, error) {
	if name, ok := charsetAliases[strings.ToLower(charset)]; ok {
		charset = name
	}
	enc, err := htmlindex.Get(charset)
	if err != nil {
		return nil, fmt.Errorf("文字コードを読めない: %w", err)
	}
	return enc.NewDecoder().Reader(input), nil
}}

// charsetAliases は、日本のメールソフトが使う文字コードの名前のうち、htmlindex が知らない名前の読み替えである。
var charsetAliases = map[string]string{
	"cp932": "shift_jis", "cp50220": "iso-2022-jp", "cp50221": "iso-2022-jp", "iso-2022-jp-ms": "iso-2022-jp",
}

// looseAddress は、「名前 <アドレス>」か、アドレスだけの値の、名前とアドレスを取り出す。
// アドレスの @ の前は、空白と山括弧と @ のほかの ASCII の文字を何でも受け入れる。
var looseAddress = regexp.MustCompile(`^(?:([^<]*)<)?\s*([!-;=?A-~]+@[A-Za-z0-9.-]+)`)

// dmarcPass は、Authentication-Results の最後にある DMARC の合格の結果から、確かめた差出人のドメインを取り出す。
// header.from の値は、ドメインだけのときと、アドレスのときがある。
var dmarcPass = regexp.MustCompile(`(?:^|;)\s*dmarc=pass\s(?:[^;]*\s)?header\.from=(?:[^\s;]*@)?([A-Za-z0-9.-]+)\s*;?\s*$`)

type headerField struct {
	name string
	// raw は、名前と折り返しを含む、受け取ったままの行である。末尾の改行を除く。
	raw []byte
}

// message は、SES が保存したメールである。
type message struct {
	fields []headerField
	body   []byte
}

// net/mail の ReadMessage は、崩れた行が1つでもあるとメールの全体を読めないので使わない。
func parseMessage(raw []byte) message {
	var m message
	valid := false
	for len(raw) > 0 {
		line, rest, _ := bytes.Cut(raw, []byte("\n"))
		raw = rest
		line = bytes.TrimRight(line, "\r")
		if len(line) == 0 {
			m.body = raw
			return m
		}
		if line[0] == ' ' || line[0] == '\t' {
			if valid {
				last := &m.fields[len(m.fields)-1]
				last.raw = append(append(last.raw, "\r\n"...), line...)
			}
			continue
		}
		name, _, found := bytes.Cut(line, []byte(":"))
		valid = found
		if found {
			m.fields = append(m.fields, headerField{name: string(bytes.TrimSpace(name)), raw: bytes.Clone(line)})
		}
	}
	return m
}

func (m message) field(name string) (headerField, bool) {
	for _, f := range m.fields {
		if strings.EqualFold(f.name, name) {
			return f, true
		}
	}
	return headerField{}, false
}

// get は、名前が name の最初のヘッダの値を、折り返しを除いて返す。
// SES は判定のヘッダをメールの先頭に足すので、送った人が同じ名前のヘッダを付けていても、SES の判定を読む。
func (m message) get(name string) string {
	f, ok := m.field(name)
	if !ok {
		return ""
	}
	_, value, _ := strings.Cut(string(f.raw), ":")
	return strings.TrimSpace(strings.ReplaceAll(value, "\r\n", ""))
}

func (m message) skip() skipReason {
	if strings.EqualFold(m.get("X-SES-Virus-Verdict"), "FAIL") {
		return skipVirus
	}
	if strings.EqualFold(m.get("X-SES-Spam-Verdict"), "FAIL") {
		return skipSpam
	}
	if strings.HasPrefix(strings.ToLower(m.get("Auto-Submitted")), "auto-replied") ||
		strings.EqualFold(m.get("Precedence"), "auto_reply") || m.get("X-Autoreply") != "" {
		return skipAutoReply
	}
	// 届かなかったという通知は、通知どうしが行き来し続けないように、返す先を空(<>)にして送られる
	if m.get("Return-Path") == "<>" {
		return skipNotDelivered
	}
	if _, params, err := mime.ParseMediaType(m.get("Content-Type")); err == nil &&
		strings.EqualFold(params["report-type"], "delivery-status") {
		return skipNotDelivered
	}
	if local, _, _ := strings.Cut(m.sender().Address, "@"); strings.EqualFold(local, "mailer-daemon") {
		return skipNotDelivered
	}
	return skipNothing
}

// address は、ヘッダの最初のアドレスを返す。net/mail は、@ の前に点が続くアドレスや、@ の直前が点のアドレスを断る。
// 日本の携帯電話会社の古いアドレスにはこの形のものがあるので、net/mail が断った値は looseAddress で読む。
func (m message) address(name string) *mail.Address {
	value := m.get(name)
	parser := mail.AddressParser{WordDecoder: wordDecoder}
	if list, err := parser.ParseList(value); err == nil && len(list) > 0 {
		return list[0]
	}
	found := looseAddress.FindStringSubmatch(value)
	if found == nil {
		return nil
	}
	display, err := wordDecoder.DecodeHeader(strings.Trim(found[1], "\" \t"))
	if err != nil {
		display = ""
	}
	return &mail.Address{Name: display, Address: found[2]}
}

// Return-Path は、送信のときに使われたアドレスである。
func (m message) sender() mail.Address {
	for _, name := range []string{"From", "Return-Path"} {
		if a := m.address(name); a != nil {
			return mail.Address{Name: strings.ToValidUTF8(a.Name, ""), Address: a.Address}
		}
	}
	return mail.Address{}
}

func (m message) subject() string {
	raw := m.get("Subject")
	decoded, err := wordDecoder.DecodeHeader(raw)
	if err != nil {
		decoded = raw
	}
	return strings.ToValidUTF8(decoded, "")
}

func (m message) senderLabel(sender mail.Address) string {
	if sender.Address == "" {
		return unknownSenderName
	}
	label := sender.Address
	if name := []rune(sender.Name); len(name) > 0 {
		label = fmt.Sprintf("%s (%s)", string(name[:min(len(name), maxNameRunes)]), sender.Address)
	}
	if !m.verified(sender.Address) {
		label = unverifiedLabel + label
	}
	return label
}

// verified は、address のドメインからのメールだと、SES が DMARC で確かめたかを返す。
// 転送したメールは KeirekiPro のドメインから届くので、所有者のメールソフトは、元の差出人が偽物でも知らせない。
// 結果のヘッダには、送った人が決められる値(送信のときに使われたアドレスなど)も入る。
// その値に合格の結果を書かれてもだまされないように、確かめたドメインが1つだけで、DMARC の結果が最後にあるときだけ信じる。
func (m message) verified(address string) bool {
	results := m.get("Authentication-Results")
	if strings.Count(results, "header.from=") != 1 {
		return false
	}
	found := dmarcPass.FindStringSubmatch(results)
	if found == nil {
		return false
	}
	domain := strings.ToLower(address[strings.LastIndex(address, "@")+1:])
	passed := strings.ToLower(found[1])
	return domain == passed || strings.HasSuffix(domain, "."+passed)
}

func (m message) writeEnvelope(b *bytes.Buffer, from, to string) {
	sender := m.sender()
	fmt.Fprintf(b, "From: %s\r\n", (&mail.Address{Name: m.senderLabel(sender), Address: from}).String())
	fmt.Fprintf(b, "To: %s\r\n", (&mail.Address{Address: to}).String())
	reply := sender.Address
	if a := m.address("Reply-To"); a != nil {
		reply = a.Address
	}
	if reply != "" {
		fmt.Fprintf(b, "Reply-To: %s\r\n", (&mail.Address{Address: reply}).String())
	}
}

func (m message) forwarded(from, to string) []byte {
	var b bytes.Buffer
	m.writeEnvelope(&b, from, to)
	for _, name := range keptHeaders {
		if f, ok := m.field(name); ok {
			b.Write(f.raw)
			b.WriteString("\r\n")
		}
	}
	b.WriteString("\r\n")
	b.Write(m.body)
	return b.Bytes()
}

func (m message) tooLargeNotice(from, to, key string) []byte {
	text := fmt.Sprintf("%s 宛てのメールは、10MBを超えているため転送できませんでした。\r\n\r\n"+
		"差出人: %s\r\n件名: %s\r\n保存先: %s\r\n\r\n保存したメールは、受信から30日後に削除されます。\r\n",
		from, m.senderLabel(m.sender()), m.subject(), key)

	var b bytes.Buffer
	m.writeEnvelope(&b, from, to)
	fmt.Fprintf(&b, "Subject: %s\r\n", mime.BEncoding.Encode("UTF-8", "【KeirekiPro】転送できなかったメールのお知らせ"))
	b.WriteString("MIME-Version: 1.0\r\nContent-Type: text/plain; charset=UTF-8\r\nContent-Transfer-Encoding: base64\r\n\r\n")
	encoded := base64.StdEncoding.EncodeToString([]byte(text))
	for len(encoded) > 76 {
		b.WriteString(encoded[:76] + "\r\n")
		encoded = encoded[76:]
	}
	b.WriteString(encoded + "\r\n")
	return b.Bytes()
}
