package announcement

import (
	"slices"
	"strings"
	"testing"

	"github.com/google/uuid"
)

// Renderer が、差し込みの文字列を宛先ごとの値に入れ替え、使えない差し込みの文字列を返すことを確かめる。
func TestRenderer(t *testing.T) {
	r := NewRenderer(DefaultCatalog())
	yamada := &Recipient{UserID: uuid.New(), Username: "山田 太郎", Email: "yamada@example.com"}

	t.Run("{{ユーザー名}} を宛先の名前に入れ替える", func(t *testing.T) {
		got := r.Render("{{ユーザー名}} 様、{{ ユーザー名 }} 様へのお知らせです。", yamada)
		if want := "山田 太郎 様、山田 太郎 様へのお知らせです。"; got != want {
			t.Errorf("Render = %q, want %q", got, want)
		}
	})

	t.Run("名前が空なら「ご利用者」を入れる", func(t *testing.T) {
		got := r.Render("{{ユーザー名}} 様", &Recipient{UserID: uuid.New(), Email: "a@example.com"})
		if want := "ご利用者 様"; got != want {
			t.Errorf("Render = %q, want %q", got, want)
		}
	})

	t.Run("宛先の無いときはすべての項目に Fallback を入れる", func(t *testing.T) {
		got := NewRenderer(testCatalog()).Render("{{ユーザー名}} 様({{メールアドレス}})", nil)
		if want := "ご利用者 様(メールアドレス無し)"; got != want {
			t.Errorf("Render = %q, want %q", got, want)
		}
	})

	t.Run("一覧に無い名前を書かれた順に重ならずに返す", func(t *testing.T) {
		got := r.Check("{{会社名}} の {{ユーザー名}} 様、{{ 部署 }} {{会社名}} {{}}")
		if want := []string{"会社名", "部署", ""}; !slices.Equal(got, want) {
			t.Errorf("Check = %q, want %q", got, want)
		}
		if got := r.Check("{{ユーザー名}} 様"); len(got) != 0 {
			t.Errorf("使える名前だけの文の Check = %q, want 空", got)
		}
	})

	t.Run("閉じていない {{ を文字として残す", func(t *testing.T) {
		text := "{{ユーザー名}} 様、{{ユーザー名 と書くと"
		if got := r.Check(text); len(got) != 0 {
			t.Errorf("Check = %q, want 空", got)
		}
		if got, want := r.Render(text, yamada), "山田 太郎 様、{{ユーザー名 と書くと"; got != want {
			t.Errorf("Render = %q, want %q", got, want)
		}
	})

	t.Run("テストのための差し込みの項目を足すと Check が受け付け、Render が値を入れる", func(t *testing.T) {
		tr := NewRenderer(testCatalog())
		text := "{{ユーザー名}} 様({{メールアドレス}})"
		if got := tr.Check(text); len(got) != 0 {
			t.Errorf("Check = %q, want 空", got)
		}
		if got := r.Check(text); !slices.Equal(got, []string{"メールアドレス"}) {
			t.Errorf("既定の一覧の Check = %q, want [メールアドレス]", got)
		}
		if got, want := tr.Render(text, yamada), "山田 太郎 様(yamada@example.com)"; got != want {
			t.Errorf("Render = %q, want %q", got, want)
		}
	})
}

// MailFooter が、重要な連絡かどうかで、メールの末尾に足す文を変えることを確かめる。
func TestMailFooter(t *testing.T) {
	const base = "https://keirekipro.example"

	t.Run("重要でないメールの末尾に受信を止める文とユーザー設定の URL を足す", func(t *testing.T) {
		got := MailFooter(false, base)
		for _, want := range []string{mailFooterDivider, "お知らせメールの受信は、ユーザー設定から停止できます。", base + "/user?tab=notice\n"} {
			if !strings.Contains(got, want) {
				t.Errorf("MailFooter(false) = %q, want %q を含む", got, want)
			}
		}
		if strings.Contains(got, "重要なお知らせ") {
			t.Errorf("MailFooter(false) = %q, 重要な連絡の文を含まない", got)
		}
	})

	t.Run("重要なメールの末尾に受信の設定にかかわらず届く文を足す", func(t *testing.T) {
		got := MailFooter(true, base)
		for _, want := range []string{mailFooterDivider, "このメールは重要なお知らせのため、メールの受信設定にかかわらずお送りしています。"} {
			if !strings.Contains(got, want) {
				t.Errorf("MailFooter(true) = %q, want %q を含む", got, want)
			}
		}
		if strings.Contains(got, base) || strings.Contains(got, "停止できます") {
			t.Errorf("MailFooter(true) = %q, 受信を止める文と URL を含まない", got)
		}
	})

	t.Run("末尾の文は本文と区切りの線の行で分ける", func(t *testing.T) {
		got := "本文" + MailFooter(true, base)
		if !strings.HasPrefix(got, "本文\n\n"+mailFooterDivider+"\n") {
			t.Errorf("本文と末尾の文 = %q, 区切りの線の行で分ける", got)
		}
	})
}
