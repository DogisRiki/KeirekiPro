package users

import (
	"bufio"
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"encoding/xml"
	"errors"
	"fmt"
	"hash/crc32"
	"io"
	"net/http"
	"strconv"
	"strings"
	"sync"
)

// memoryS3MaxObjectSize は、memoryS3 が受けるオブジェクトの大きさの上限である。利用者が上げる画像より十分に大きくする。
const memoryS3MaxObjectSize = 32 << 20

// memoryS3MetaPrefix は、S3 のオブジェクトのメタデータを運ぶヘッダの名前の始まりである。
const memoryS3MetaPrefix = "X-Amz-Meta-"

// memoryS3 は、結合テストが S3 の代わりにつなぐ HTTP の処理である。オブジェクトをメモリに覚える。
//
// S3 のパスの形の PutObject、GetObject、DeleteObject と、署名付きの URL の GetObject だけを受け、
// ほかの操作は 501 で断る。署名と権限は調べない。
type memoryS3 struct {
	mu      sync.Mutex
	objects map[string]memoryObject // キーは <置き場所>/<画像の名前>
}

// memoryObject は、memoryS3 に置かれたオブジェクトである。
type memoryObject struct {
	contentType string
	metadata    map[string]string
	body        []byte
}

// newMemoryS3 は、何も覚えていない memoryS3 を作る。
func newMemoryS3() *memoryS3 {
	return &memoryS3{objects: map[string]memoryObject{}}
}

// ServeHTTP は、URL のパスの最初の / までを置き場所の名前に、残りを画像の名前にして、操作ごとの処理に振り分ける。
// 名前が / で始まる画像の URL は、/<置き場所>//profile/image/... と // を含むので、パスを整えずにそのまま読む。
func (m *memoryS3) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	rest, _ := strings.CutPrefix(r.URL.Path, "/")
	bucket, key, ok := strings.Cut(rest, "/")
	if !ok || bucket == "" || key == "" || !objectOnlyQuery(r) {
		writeMemoryS3Error(w, http.StatusNotImplemented, "NotImplemented", r.Method+" "+r.URL.Path+" は受けない操作です", key)
		return
	}
	id := bucket + "/" + key
	switch r.Method {
	case http.MethodPut:
		m.putObject(w, r, id, key)
	case http.MethodGet, http.MethodHead:
		m.getObject(w, r, id, key)
	case http.MethodDelete:
		m.mu.Lock()
		delete(m.objects, id)
		m.mu.Unlock()
		w.WriteHeader(http.StatusNoContent)
	default:
		writeMemoryS3Error(w, http.StatusNotImplemented, "NotImplemented", r.Method+" は受けない操作です", key)
	}
}

// objectOnlyQuery は、要求の問い合わせの値が、署名の値と SDK が付ける x-id だけかを返す。
// ほかの問い合わせの値を持つ要求(タグや ACL の操作など)は、受けると決めていない操作である。
func objectOnlyQuery(r *http.Request) bool {
	for name := range r.URL.Query() {
		if name != "x-id" && !strings.HasPrefix(strings.ToLower(name), "x-amz-") {
			return false
		}
	}
	return true
}

// putObject は、S3 の PutObject を受け、本文と Content-Type とメタデータを覚える。
func (m *memoryS3) putObject(w http.ResponseWriter, r *http.Request, id, key string) {
	body, err := readMemoryS3Body(w, r)
	if err != nil {
		writeMemoryS3Error(w, http.StatusBadRequest, "InvalidRequest", err.Error(), key)
		return
	}
	metadata := map[string]string{}
	for name, values := range r.Header {
		if meta, ok := strings.CutPrefix(name, memoryS3MetaPrefix); ok && len(values) > 0 {
			metadata[strings.ToLower(meta)] = values[0]
		}
	}
	m.mu.Lock()
	m.objects[id] = memoryObject{contentType: r.Header.Get("Content-Type"), metadata: metadata, body: body}
	m.mu.Unlock()
	w.WriteHeader(http.StatusOK)
}

// getObject は、S3 の GetObject と、署名付きの URL の GetObject を受ける。署名付きの URL の問い合わせの値は見ない。
func (m *memoryS3) getObject(w http.ResponseWriter, r *http.Request, id, key string) {
	m.mu.Lock()
	o, ok := m.objects[id]
	m.mu.Unlock()
	if !ok {
		writeMemoryS3Error(w, http.StatusNotFound, "NoSuchKey", "The specified key does not exist.", key)
		return
	}
	h := w.Header()
	contentType := o.contentType
	if contentType == "" {
		contentType = "binary/octet-stream"
	}
	h.Set("Content-Type", contentType)
	h.Set("Content-Length", strconv.Itoa(len(o.body)))
	for name, value := range o.metadata {
		h.Set(memoryS3MetaPrefix+name, value)
	}
	// AWS の SDK は、応答の本文の検査の値を求めたときに、その値で本文を確かめる
	if strings.EqualFold(r.Header.Get("X-Amz-Checksum-Mode"), "ENABLED") {
		var sum [4]byte
		binary.BigEndian.PutUint32(sum[:], crc32.ChecksumIEEE(o.body))
		h.Set("X-Amz-Checksum-Crc32", base64.StdEncoding.EncodeToString(sum[:]))
	}
	w.WriteHeader(http.StatusOK)
	if r.Method != http.MethodHead {
		_, _ = w.Write(o.body)
	}
}

// readMemoryS3Body は、PutObject の本文を読む。
// AWS の SDK が本文を aws-chunked の形(大きさの行と中身を繰り返し、最後に検査の値を付ける形)で送ったときは、中身だけを取り出す。
func readMemoryS3Body(w http.ResponseWriter, r *http.Request) ([]byte, error) {
	raw, err := io.ReadAll(http.MaxBytesReader(w, r.Body, memoryS3MaxObjectSize))
	if err != nil {
		return nil, fmt.Errorf("本文を読めません: %w", err)
	}
	if !strings.Contains(r.Header.Get("Content-Encoding"), "aws-chunked") &&
		!strings.HasPrefix(r.Header.Get("X-Amz-Content-Sha256"), "STREAMING-") {
		return raw, nil
	}
	body, err := decodeAWSChunked(raw)
	if err != nil {
		return nil, err
	}
	if decoded := r.Header.Get("X-Amz-Decoded-Content-Length"); decoded != "" && decoded != strconv.Itoa(len(body)) {
		return nil, fmt.Errorf("aws-chunked の中身の大きさ %d が x-amz-decoded-content-length の %s と違います", len(body), decoded)
	}
	return body, nil
}

// decodeAWSChunked は、aws-chunked の形の本文から中身を取り出す。
// 形は、「16進の大きさ[;chunk-signature=…]」の行、中身、改行の繰り返しで、大きさ 0 の行のあとに検査の値の行が続く。
func decodeAWSChunked(raw []byte) ([]byte, error) {
	reader := bufio.NewReader(bytes.NewReader(raw))
	var body bytes.Buffer
	for {
		line, err := reader.ReadString('\n')
		if err != nil {
			return nil, fmt.Errorf("aws-chunked の大きさの行を読めません: %w", err)
		}
		sizeText, _, _ := strings.Cut(strings.TrimRight(line, "\r\n"), ";")
		size, err := strconv.ParseInt(strings.TrimSpace(sizeText), 16, 64)
		if err != nil || size < 0 || size > memoryS3MaxObjectSize {
			return nil, fmt.Errorf("aws-chunked の大きさの行 %q が誤っています", line)
		}
		if size == 0 {
			return body.Bytes(), nil
		}
		if _, err := io.CopyN(&body, reader, size); err != nil {
			return nil, fmt.Errorf("aws-chunked の中身を読めません: %w", err)
		}
		end, err := reader.ReadString('\n')
		if err != nil || strings.TrimRight(end, "\r\n") != "" {
			return nil, errors.New("aws-chunked の中身のあとに改行がありません")
		}
	}
}

// memoryS3Error は、S3 の誤りの応答の本文である。AWS の SDK は、Code の値で誤りの型(NoSuchKey など)を決める。
type memoryS3Error struct {
	XMLName xml.Name `xml:"Error"`
	Code    string   `xml:"Code"`
	Message string   `xml:"Message"`
	Key     string   `xml:"Key,omitempty"`
}

// writeMemoryS3Error は、S3 の誤りの応答を XML で書く。
func writeMemoryS3Error(w http.ResponseWriter, status int, code, message, key string) {
	body, err := xml.Marshal(memoryS3Error{Code: code, Message: message, Key: key})
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "application/xml")
	w.WriteHeader(status)
	_, _ = w.Write(append([]byte(xml.Header), body...))
}
