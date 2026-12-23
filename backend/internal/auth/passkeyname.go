package auth

import (
	"strings"

	"github.com/google/uuid"
)

const defaultDeviceName = "パスキー"

// 保存先が登録のときに返す ID。値は https://github.com/passkeydeveloper/passkey-authenticator-aaguids の aaguid.json による。
var passkeyProviders = map[uuid.UUID]string{
	uuid.MustParse("fbfc3007-154e-4ecc-8c0b-6e020557d7bd"): "iCloud キーチェーン",
	uuid.MustParse("dd4ec289-e01d-41c9-bb89-70fa845d4bf2"): "iCloud キーチェーン",
	uuid.MustParse("ea9b8d66-4d01-1d21-3ce4-b6b48cb575d4"): "Google パスワード マネージャー",
	uuid.MustParse("08987058-cadc-4b81-b6e1-30de50dcbe96"): "Windows Hello",
	uuid.MustParse("9ddd1817-af5a-4672-a2b9-3e3dd95000a9"): "Windows Hello",
	uuid.MustParse("6028b017-b1d4-4c02-b4b3-afcdafc96bb2"): "Windows Hello",
}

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

// パソコンの画面で登録して、スマートフォンに保存することがあるので、保存先が分かるときは、登録した端末とブラウザの名前を使わない。
// User-Agent は利用者が自由に送れる値なので、そのまま名前に入れず、決まった語だけを使う。
func passkeyName(aaguid []byte, userAgent string) string {
	if id, err := uuid.FromBytes(aaguid); err == nil && passkeyProviders[id] != "" {
		return passkeyProviders[id]
	}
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
