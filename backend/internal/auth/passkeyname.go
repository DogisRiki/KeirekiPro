package auth

import "strings"

const defaultDeviceName = "パスキー"

// 先に書いた語を優先する。Edge と Opera の User-Agent は Chrome と Safari の語も含み、Chrome の User-Agent は Safari の語も
// 含むためである。Android と ChromeOS の User-Agent も、Linux か X11 の語を含む。
var (
	passkeyDevices = [][2]string{
		{"iPhone", "iPhone"},
		{"iPad", "iPad"},
		{"Android", "Android"},
		{"Windows", "Windows"},
		{"CrOS", "ChromeOS"},
		{"Macintosh", "Mac"},
		{"Linux", "Linux"},
	}
	passkeyBrowsers = [][2]string{
		{"Edg/", "Edge"},
		{"EdgA/", "Edge"},
		{"EdgiOS/", "Edge"},
		{"OPR/", "Opera"},
		{"SamsungBrowser/", "Samsung Internet"},
		{"Firefox/", "Firefox"},
		{"FxiOS/", "Firefox"},
		{"CriOS/", "Chrome"},
		{"Chrome/", "Chrome"},
		{"Safari/", "Safari"},
	}
)

// passkeyName は、登録に使った端末とブラウザから、「Windows の Chrome」の形のパスキーの名前を作る。
// User-Agent は利用者が自由に送れる値なので、そのまま名前に入れず、決まった語だけを使う。
func passkeyName(userAgent string) string {
	device, browser := firstName(userAgent, passkeyDevices), firstName(userAgent, passkeyBrowsers)
	switch {
	case device != "" && browser != "":
		return device + " の " + browser
	case device != "":
		return device
	case browser != "":
		return browser
	}
	return defaultDeviceName
}

func firstName(userAgent string, names [][2]string) string {
	for _, n := range names {
		if strings.Contains(userAgent, n[0]) {
			return n[1]
		}
	}
	return ""
}
