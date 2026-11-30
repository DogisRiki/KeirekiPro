package resume

import (
	"strings"
	"testing"
)

// sanitizeFileNameTests は、経歴書の名前と、sanitizeFileName が作るファイル名の表である。
var sanitizeFileNameTests = []struct {
	name, in, want string
}{
	{name: "日本語と _ の名前", in: "職務経歴書_山田太郎", want: "職務経歴書_山田太郎"},
	{name: "絵文字を含む名前", in: "経歴書🎉✨", want: "経歴書🎉✨"},
	{name: "英字と数字と - の名前", in: "resume-2026", want: "resume-2026"},
	{name: "前後の半角の空白を除く", in: "  前後に空白  ", want: "前後に空白"},
	{name: "前後のタブと改行を除く", in: "\t タブと空白 \n", want: "タブと空白"},
	{name: "前後の全角の空白は残す", in: "　全角の空白　", want: "　全角の空白　"},
	{name: "前後の改行しない空白は残す", in: " 改行しない空白 ", want: " 改行しない空白 "},
	{name: "使えない9つの字を _ にする", in: `a/b\c:d*e?f"g<h>i|j`, want: "a_b_c_d_e_f_g_h_i_j"},
	{name: "制御の字を消す", in: "制御\u0001の\u001fとを含む", want: "制御のとを含む"},
	{name: "途中の改行と復帰を消す", in: "改行\nと\r復帰", want: "改行と復帰"},
	{name: "前後の制御の字を消す", in: "\u0001a\u007f", want: "a"},
	{name: "C1 の制御の字は残す", in: "a\u0080b", want: "a\u0080b"},
	{name: "_ だけの名前", in: "___", want: defaultFileName},
	{name: "使えない字だけの名前", in: "/:*", want: defaultFileName},
	{name: "制御の字だけの名前", in: "\u0001\u0002", want: defaultFileName},
	{name: "制御の字と _ だけの名前", in: "\u0001_", want: defaultFileName},
	{name: "制御の字と空白だけの名前", in: " \u0001 ", want: defaultFileName},
	{name: "空白だけの名前", in: "   ", want: defaultFileName},
	{name: "全角の空白だけの名前", in: "　", want: defaultFileName},
	{name: "空の名前", in: "", want: defaultFileName},
	{name: "前後の _ は残す", in: "_a_", want: "_a_"},
	{name: "_ の間に空白がある名前", in: "_ _", want: "_ _"},
	{name: "_ の間に行の区切りがある名前", in: "_ _", want: "_ _"},
	{name: ". で始まり . で終わる名前", in: ".dot.", want: ".dot."},
	// _ のあとに行の終わりの字が1つだけある名前は、_ だけの名前として扱わない
	{name: "_ と最後の次の行の字", in: "__\u0085", want: "__\u0085"},
	{name: "_ と最後の行の区切り", in: "__ ", want: "__ "},
	{name: "_ と最後の段落の区切り", in: "__ ", want: "__ "},
	// 255 字で切る。絵文字も1字と数える
	{name: "255 字の名前", in: strings.Repeat("あ", 255), want: strings.Repeat("あ", 255)},
	{name: "256 字の名前", in: strings.Repeat("a", 256), want: strings.Repeat("a", 255)},
	{name: "255 字目が絵文字の名前", in: strings.Repeat("a", 254) + "😀", want: strings.Repeat("a", 254) + "😀"},
	{name: "絵文字の200字の名前", in: strings.Repeat("😀", 200), want: strings.Repeat("😀", 200)},
	{name: "絵文字の256字の名前", in: strings.Repeat("😀", 256), want: strings.Repeat("😀", 255)},
}

// TestSanitizeFileName は、経歴書の名前から、表のとおりのファイル名を作ることを確かめる。
func TestSanitizeFileName(t *testing.T) {
	for _, tt := range sanitizeFileNameTests {
		t.Run(tt.name, func(t *testing.T) {
			if got := sanitizeFileName(tt.in); got != tt.want {
				t.Errorf("sanitizeFileName(%q) = %q、want %q", tt.in, got, tt.want)
			}
		})
	}
}
