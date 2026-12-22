package auth

import (
	"encoding/base64"
	"encoding/binary"
	"fmt"
	"io"
)

const randomTokenBytes = 32

// codeModulus は、確認のコードの値の数である。コードは 0 から 999999 の6桁になる。
const codeModulus = 1_000_000

// codeAcceptLimit は、4バイトの値のうち、確認のコードに使う値の上限(この値を含まない)である。
// 1000000 で割り切れる範囲だけを使い、それより大きい値を捨てて、0 から 999999 を一様にする。
const codeAcceptLimit = (1 << 32) / codeModulus * codeModulus

// readFunc は、乱数を返す関数を io.Reader として読むための型である。
type readFunc func([]byte) (int, error)

func (f readFunc) Read(p []byte) (int, error) {
	return f(p)
}

func randomToken(read func([]byte) (int, error)) (string, error) {
	b := make([]byte, randomTokenBytes)
	if _, err := io.ReadFull(readFunc(read), b); err != nil {
		return "", fmt.Errorf("乱数を読めない: %w", err)
	}
	return base64.RawURLEncoding.EncodeToString(b), nil
}

func randomCode(read func([]byte) (int, error)) (string, error) {
	var b [4]byte
	for {
		if _, err := io.ReadFull(readFunc(read), b[:]); err != nil {
			return "", fmt.Errorf("乱数を読めない: %w", err)
		}
		v := binary.BigEndian.Uint32(b[:])
		if v < codeAcceptLimit {
			return fmt.Sprintf("%06d", v%codeModulus), nil
		}
	}
}
