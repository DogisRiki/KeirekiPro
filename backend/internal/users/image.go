package users

import (
	"bytes"
	"context"
	"fmt"
	"image"
	"io"
	"runtime/debug"
	"slices"
	"strings"
	"time"

	// Go 版が読む画像の形式は、PNG と JPEG と GIF だけである。image.DecodeConfig と image.Decode は、ここで読み込んだ形式だけを読む。
	_ "image/gif"
	_ "image/jpeg"
	_ "image/png"
)

// 画像の検査の上限と、許可する形式と拡張子である。
const (
	// imageMaxBytes は、画像の大きさの上限である。
	imageMaxBytes = 1024 * 1024
	// imageMaxDimension は、画像の縦と横の長さの上限である。
	imageMaxDimension = 4096
	// imageMaxConcurrent は、同時に中身を読み込む画像の数の上限である。
	// 検査を通る画像には、1枚の読み込みに約400MB を使うものがある。本番のメモリの 1GB に収めるために、1枚ずつ読み込む。
	imageMaxConcurrent = 1
	// imageReadTimeout は、1枚の画像の中身の読み込みにかける時間の上限である。
	imageReadTimeout = 20 * time.Second
)

var (
	// imageContentTypes は、許可する部分の Content-Type である。文字列が完全に一致するものだけを許可する。
	imageContentTypes = []string{"image/jpeg", "image/png", "image/gif"}
	// imageExtensions は、許可する拡張子である。
	imageExtensions = []string{"jpg", "jpeg", "png", "gif"}
)

// ImageInput は、名前と画像と2段階認証の設定の変更の要求で送られたプロフィール画像である。
type ImageInput struct {
	// FileName は、部分のファイルの名前である。
	FileName string
	// ContentType は、部分の Content-Type の見出しの値である。
	ContentType string
	// Content は、画像のバイトの並びである。
	Content []byte
}

// imageChecker は、画像を検査する部品である。同時に中身を読み込む数と、読み込みにかける時間を限る。
type imageChecker struct {
	// slots は、中身を読み込んでいるあいだ1つ入れておく枠である。枠の数が、同時に読み込む数の上限になる。
	slots chan struct{}
	// timeout は、1枚の画像の中身の読み込みにかける時間の上限である。順番を待つ時間は入らない。
	timeout time.Duration
}

// newImageChecker は、上限を imageMaxConcurrent と imageReadTimeout にした imageChecker を作る。
func newImageChecker() imageChecker {
	return imageChecker{slots: make(chan struct{}, imageMaxConcurrent), timeout: imageReadTimeout}
}

// check は、形式、拡張子、大きさ、中身の順で画像を検査し、項目 profileImage の文言を返す。
// 誤りが無ければ nil を返す。中身が空の画像は、画像が送られなかったものとして扱い、検査しない。
//
// 形式と拡張子と大きさの誤りは、すべて集める。そのあと、中身の検査で、次のどれか1つを足す。
//   - 大きさを読めなければ、中身の誤り
//   - 縦か横が上限を超えれば、縦と横の長さの誤り
//   - 中身を最後まで読めないか、読み込みが時間の上限を超えれば、中身の誤り
//
// 検査の途中で要求が終わったときは、文言の代わりに誤りを返す。
func (c imageChecker) check(ctx context.Context, in ImageInput) ([]string, error) {
	if len(in.Content) == 0 {
		return nil, nil
	}
	var messages []string
	if !slices.Contains(imageContentTypes, in.ContentType) {
		messages = append(messages, MessageImageTypeNotAllowed)
	}
	if !slices.Contains(imageExtensions, imageExtension(in.FileName)) {
		messages = append(messages, MessageImageExtensionNotAllowed)
	}
	if len(in.Content) > imageMaxBytes {
		messages = append(messages, MessageImageTooLarge)
	}
	m, err := c.checkContent(ctx, in.Content)
	if err != nil {
		return nil, err
	}
	if m != "" {
		messages = append(messages, m)
	}
	return messages, nil
}

// checkContent は、先に見出しだけを読んで縦と横の長さを確かめ、上限の内のときだけ
// 中身を最後まで読む。大きな画像の中身を読む前に断るので、読むときに使うメモリが、上限の画像の分を超えない。
// 同時に読み込む数が上限に達しているときは、空くまで待つ。
func (c imageChecker) checkContent(ctx context.Context, content []byte) (string, error) {
	cfg, _, err := image.DecodeConfig(bytes.NewReader(content))
	if err != nil {
		return MessageImageInvalid, nil
	}
	if cfg.Width > imageMaxDimension || cfg.Height > imageMaxDimension {
		return MessageImageTooBig, nil
	}

	select {
	case c.slots <- struct{}{}:
	case <-ctx.Done():
		return "", fmt.Errorf("users: 画像を読み込む順番を待つあいだに要求が終わりました: %w", ctx.Err())
	}
	defer func() { <-c.slots }()
	// 読み込みに使ったメモリを、次の画像を読み込む前に OS に返す。返さないと、PDF を作る Chromium が使う分と合わせて、
	// 本番のメモリの 1GB を超えることがある。
	defer debug.FreeOSMemory()

	limited, cancel := context.WithTimeout(ctx, c.timeout)
	defer cancel()
	if _, _, err := image.Decode(contextReader{ctx: limited, r: bytes.NewReader(content)}); err != nil {
		if ctx.Err() != nil {
			return "", fmt.Errorf("users: 画像を読み込むあいだに要求が終わりました: %w", ctx.Err())
		}
		return MessageImageInvalid, nil
	}
	return "", nil
}

// contextReader は、ctx が終わったら r を読むのをやめて誤りを返す読み手である。image.Decode は ctx を受け取らないので、
// 中身を渡すのをやめて読み込みを打ち切る。
type contextReader struct {
	ctx context.Context
	r   io.Reader
}

// Read は、ctx が終わっていなければ r を読む。
func (c contextReader) Read(p []byte) (int, error) {
	if err := c.ctx.Err(); err != nil {
		return 0, err
	}
	return c.r.Read(p)
}

// imageExtension は、ファイルの名前の最後の . のあとの文字列を、ASCII の字だけを小文字にして返す。
// . が無いときと、. が最後の字のときは、空の文字列を返す。. が最後の字のときは、. のあとの文字列が空になる。
//
// ASCII でない字は小文字にしないので、ASCII でない字を含む拡張子は、許可する拡張子のどれとも一致しない。
func imageExtension(fileName string) string {
	dot := strings.LastIndexByte(fileName, '.')
	if dot < 0 {
		return ""
	}
	return asciiLower(fileName[dot+1:])
}

// asciiLower は、ASCII の大文字だけを小文字にする。
func asciiLower(s string) string {
	b := []byte(s)
	for i, c := range b {
		if 'A' <= c && c <= 'Z' {
			b[i] = c + ('a' - 'A')
		}
	}
	return string(b)
}
