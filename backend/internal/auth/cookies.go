package auth

import (
	"strconv"
	"strings"
	"time"
)

// この節の関数は、属性を決まった順に並べ、Expires を決まった形で書いて、Set-Cookie の値を作る。
// http.Cookie.String() は、属性の順と Expires の書き方がこの形と違うので使わない。
// 属性の順は、名前=値、Path、Max-Age、Expires、Secure、HttpOnly、SameSite である。

const (
	// ChallengeCookieName は、2段階の認証の途中であることを示す Cookie の名前である。
	ChallengeCookieName = "twoFactorChallenge"
	// ChallengeCookiePath は、2段階の認証の途中であることを示す Cookie を送る先である。
	ChallengeCookiePath = "/api/auth/2fa"
	// challengeCookieMaxAge は、2段階の認証の途中であることを示す Cookie の有効な時間(秒)である。
	challengeCookieMaxAge = 600
	// oidcCookieNamePrefix は、Google か GitHub のログインを始めたブラウザの Cookie の名前の、state の前に付く部分である。
	oidcCookieNamePrefix = "oidcLogin_"
	// OIDCCookiePath は、Google か GitHub のログインを始めたブラウザの Cookie を送る先である。
	OIDCCookiePath   = "/api/auth/oidc/callback"
	oidcCookieMaxAge = int(oidcSessionValidity / time.Second)
	// expiresFormat は、Expires を書く形である。時刻は、グリニッジの時刻で書く。
	expiresFormat = "Mon, 02 Jan 2006 15:04:05 GMT"
)

// cookieAttrs は、1つの Set-Cookie の値の属性である。maxAge が負なら、Max-Age と Expires を書かない。
// httpOnlyLax が真なら、HttpOnly と SameSite=Lax を書く。どの Cookie も、この2つをいつも一緒に付けるか、一緒に付けないためである。
type cookieAttrs struct {
	name, value, path   string
	maxAge              int
	expires             time.Time
	secure, httpOnlyLax bool
}

// String は、属性を、この節の初めに書いた順で並べる。
func (c cookieAttrs) String() string {
	var b strings.Builder
	b.WriteString(c.name + "=" + c.value)
	b.WriteString("; Path=" + c.path)
	if c.maxAge >= 0 {
		b.WriteString("; Max-Age=" + strconv.Itoa(c.maxAge))
		b.WriteString("; Expires=" + c.expires.UTC().Format(expiresFormat))
	}
	if c.secure {
		b.WriteString("; Secure")
	}
	if c.httpOnlyLax {
		b.WriteString("; HttpOnly; SameSite=Lax")
	}
	return b.String()
}

// SessionCookie は、accessToken と refreshToken を置く Cookie の値を作る。送る先を / にし、Max-Age を付けない。
func SessionCookie(name, value string, secure bool) string {
	return cookieAttrs{name: name, value: value, path: "/", maxAge: -1, secure: secure, httpOnlyLax: true}.String()
}

// ChallengeCookie は、2段階の認証の途中であることを示す Cookie の値を作る。送る先を ChallengeCookiePath にし、
// Max-Age を600秒にし、Expires には now の600秒あとを書く。
func ChallengeCookie(value string, secure bool, now time.Time) string {
	return cookieAttrs{
		name: ChallengeCookieName, value: value, path: ChallengeCookiePath,
		maxAge: challengeCookieMaxAge, expires: now.Add(challengeCookieMaxAge * time.Second),
		secure: secure, httpOnlyLax: true,
	}.String()
}

// PasskeyCeremonyCookie は、パスキーのやり取りの始まりの記録の値を入れる Cookie の値を作る。
func PasskeyCeremonyCookie(value string, secure bool, now time.Time) string {
	return expiringCookie(PasskeyCeremonyCookieName, value, PasskeyCeremonyCookiePath, passkeyCeremonyValidity, secure, now)
}

// ReauthenticationCookie は、本人を確かめ直した記録の値を入れる Cookie の値を作る。
func ReauthenticationCookie(value string, secure bool, now time.Time) string {
	return expiringCookie(ReauthenticationCookieName, value, ReauthenticationCookiePath, reauthenticationValidity, secure, now)
}

// ReauthenticationChallengeCookie は、確かめ直しの2段階認証の途中の値を入れる Cookie の値を作る。
func ReauthenticationChallengeCookie(value string, secure bool, now time.Time) string {
	return expiringCookie(ReauthenticationChallengeCookieName, value, ReauthenticationChallengeCookiePath, challengeCookieMaxAge*time.Second, secure, now)
}

func expiringCookie(name, value, path string, validity time.Duration, secure bool, now time.Time) string {
	return cookieAttrs{
		name: name, value: value, path: path,
		maxAge: int(validity / time.Second), expires: now.Add(validity),
		secure: secure, httpOnlyLax: true,
	}.String()
}

// OIDCCookieName は、Google か GitHub のログインを始めたブラウザの Cookie の名前を作る。名前に state を入れ、同じブラウザの
// 2つのタブで別々に始めたログインの Cookie を別々に置く。
func OIDCCookieName(state string) string {
	return oidcCookieNamePrefix + state
}

// OIDCCookie は、Google か GitHub のログインを始めたブラウザに渡す Cookie の値を作る。送る先を OIDCCookiePath にし、
// Max-Age をログインの開始の記録の有効な時間と同じ600秒にし、Expires には now の600秒あとを書く。
func OIDCCookie(start OIDCStart, secure bool, now time.Time) string {
	return cookieAttrs{
		name: OIDCCookieName(start.State), value: start.BrowserValue, path: OIDCCookiePath,
		maxAge: oidcCookieMaxAge, expires: now.Add(oidcSessionValidity),
		secure: secure, httpOnlyLax: true,
	}.String()
}

// DeleteCookie は、Cookie を消す値を作る。Max-Age を 0 にし、Expires には1970年1月1日を書く。
func DeleteCookie(name, path string, secure bool) string {
	return cookieAttrs{name: name, path: path, maxAge: 0, expires: time.Unix(0, 0), secure: secure, httpOnlyLax: true}.String()
}

// ExpiredAccessTokenCookie は、正しくない accessToken を消す値を作る。HttpOnly と SameSite と Secure を付けない。
// 送る先を / にし、Max-Age を 0 にし、Expires には1970年1月1日を書く。
func ExpiredAccessTokenCookie() string {
	return cookieAttrs{name: "accessToken", path: "/", maxAge: 0, expires: time.Unix(0, 0)}.String()
}
