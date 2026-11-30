package resume

import "testing"

// linkCase は、リンクの検査の1つの値と、その答えである。
type linkCase struct {
	input string
	want  bool
}

// checkLinkCases は、検査 fn が表のどの値にも表の答えを返すことを確かめる。
func checkLinkCases(t *testing.T, name string, fn func(string) bool, cases []linkCase) {
	t.Helper()
	for _, c := range cases {
		if got := fn(c.input); got != c.want {
			t.Errorf("%s(%q) = %v, want %v", name, c.input, got, c.want)
		}
	}
}

// TestIsHTTPSLink は、入力の検査が、スキームが https でホスト名のある URL だけを通すことを確かめる。
func TestIsHTTPSLink(t *testing.T) {
	checkLinkCases(t, "isHTTPSLink", isHTTPSLink, []linkCase{
		{input: "", want: true},
		{input: "https://example.com", want: true},
		{input: "https://example.com/path?q=1#frag", want: true},
		{input: "HTTPS://example.com", want: true},
		{input: "Https://example.com", want: true},
		{input: "HtTpS://a", want: true},
		{input: "https://u@[::1]:8/", want: true},
		{input: "https://example.com:8080", want: true},
		{input: "https://example.com:65536", want: true},
		{input: "https://[::1]/", want: true},
		{input: "https://127.0.0.1", want: true},
		{input: "https://xn--r8jz45g.jp", want: true},
		{input: "https://example.com/%E3%81%82", want: true},
		{input: "http://example.com", want: false},
		{input: "ftp://example.com", want: false},
		{input: "mailto:a@example.com", want: false},
		{input: "//example.com", want: false},
		{input: "example.com", want: false},
		{input: " ", want: false},
		{input: " https://example.com", want: false},
		{input: "https://", want: false},
		{input: "https:", want: false},
		{input: "https://exa mple.com", want: false},
		{input: "https://example.com:abc", want: false},
		{input: "https://[::1", want: false},
		{input: "https://example.com/%zz", want: false},
		// 断る書き方
		{input: "https:example.com", want: false},
		{input: "https:/example.com", want: false},
		{input: "https:///path", want: false},
		{input: "https://:80", want: false},
		{input: "https://?q", want: false},
		{input: "https://#f", want: false},
		{input: "https://a@", want: false},
		{input: "url:https://example.com", want: false},
		{input: "https://example.com:-1", want: false},
		{input: "https://a:+5", want: false},
		{input: "https://a:\uff11\uff10", want: false},
		{input: "https://a:\u0663", want: false},
		{input: "https://[::1%eth0]/", want: false},
		{input: "https://ex%41mple.com", want: false},
		{input: "https://u\uff03@a", want: false},
		// 通す書き方
		{input: "https://example.com/a b", want: true},
		{input: "https://a?b c", want: true},
		{input: "https://example.com/\"", want: true},
		{input: "https://example.com/<", want: true},
		{input: "https://example.com/{}", want: true},
		{input: "https://example.com/|", want: true},
		{input: "https://example.com/^", want: true},
		{input: "https://example.com/`", want: true},
		{input: "https://example.com#a#b", want: true},
		{input: "https://example.com/\u3000", want: true},
		{input: "https://a\u00a0b", want: true},
		{input: "https://a\u2028", want: true},
		{input: "https://example.com:99999999999", want: true},
		{input: "https://a\uff03b", want: true},
		{input: "https://\uff20", want: true},
	})
}

// TestHasHTTPSScheme は、戻しの検査が、英字の大文字と小文字を区別せずに https: で始まるリンクを通し、
// 前に付いた url: を除いてから確かめることを確かめる。
func TestHasHTTPSScheme(t *testing.T) {
	checkLinkCases(t, "hasHTTPSScheme", hasHTTPSScheme, []linkCase{
		{input: "https://example.com", want: true},
		{input: "HtTpS://example.com", want: true},
		{input: "https:example.com", want: true},
		{input: "http://example.com", want: false},
		{input: "url:http://example.com", want: false},
		{input: "example.com", want: false},
		{input: "https", want: false},
		{input: "url:", want: false},
		{input: "", want: false},
		// 通す書き方
		{input: "url:https://example.com", want: true},
		{input: "URL:HTTPS://example.com", want: true},
		{input: "https:", want: true},
		{input: "https://", want: true},
		{input: "https:%zz", want: true},
		{input: "https:a b", want: true},
	})
}
