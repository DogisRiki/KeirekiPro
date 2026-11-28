package users

import (
	"bytes"
	"image"
	"slices"
	"strings"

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

// checkImage は、形式、拡張子、大きさ、中身の順で画像を検査し、項目 profileImage の文言を返す。
// 誤りが無ければ nil を返す。中身が空の画像は、画像が送られなかったものとして扱い、検査しない。
//
// 形式と拡張子と大きさの誤りは、すべて集める。そのあと、中身の検査で、次のどれか1つを足す。
//   - 大きさを読めなければ、中身の誤り
//   - 縦か横が上限を超えれば、縦と横の長さの誤り
//   - 中身を最後まで読めなければ、中身の誤り
func checkImage(in ImageInput) []string {
	if len(in.Content) == 0 {
		return nil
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
	if m := checkImageContent(in.Content); m != "" {
		messages = append(messages, m)
	}
	return messages
}

// checkImageContent は、先に見出しだけを読んで縦と横の長さを確かめ、上限の内のときだけ
// 中身を最後まで読む。大きな画像の中身を読む前に断るので、読むときに使うメモリが、上限の画像の分を超えない。
func checkImageContent(content []byte) string {
	cfg, _, err := image.DecodeConfig(bytes.NewReader(content))
	if err != nil {
		return MessageImageInvalid
	}
	if cfg.Width > imageMaxDimension || cfg.Height > imageMaxDimension {
		return MessageImageTooBig
	}
	if _, _, err := image.Decode(bytes.NewReader(content)); err != nil {
		return MessageImageInvalid
	}
	return ""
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
