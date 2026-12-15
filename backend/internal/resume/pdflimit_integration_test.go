package resume

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

// testRedis は、テストの Valkey につなぐクライアントを返す。テストの終わりに閉じる。
func testRedis(t *testing.T) redis.UniversalClient {
	t.Helper()
	client := redisstore.New(redisstore.Options{Addr: testRedisAddr})
	t.Cleanup(func() { _ = client.Close() })
	return client
}

// forgetPDFCount は、利用者 users が作った PDF の数を、今とテストの終わりに消す。
func forgetPDFCount(t *testing.T, client redis.UniversalClient, users ...uuid.UUID) {
	t.Helper()
	keys := make([]string, len(users))
	for i, u := range users {
		keys[i] = pdfCountKeyPrefix + u.String()
	}
	if err := client.Del(t.Context(), keys...).Err(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { client.Del(context.Background(), keys...) })
}

// fillPDFCount は、利用者 user が、age だけ前に n 件の PDF を作ったとして数を置く。
func fillPDFCount(t *testing.T, client redis.UniversalClient, user uuid.UUID, n int, age time.Duration) {
	t.Helper()
	members := make([]redis.Z, n)
	for i := range members {
		members[i] = redis.Z{Score: float64(time.Now().Add(-age).UnixMilli()), Member: uuid.NewString()}
	}
	if err := client.ZAdd(t.Context(), pdfCountKeyPrefix+user.String(), members...).Err(); err != nil {
		t.Fatal(err)
	}
}

// wantPDFCount は、利用者 user について数えた PDF の数が want であることを確かめる。
func wantPDFCount(t *testing.T, client redis.UniversalClient, user uuid.UUID, want int64) {
	t.Helper()
	if got, err := client.ZCard(t.Context(), pdfCountKeyPrefix+user.String()).Result(); err != nil || got != want {
		t.Errorf("利用者 %s について数えた PDF の数 = %d, %v, want %d", user, got, err, want)
	}
}

// pdfLimitService は、偽の PDF の部品とテストの Valkey を渡した Service と、その Valkey のクライアントを返す。
// 初期のデータの2人の利用者が作った PDF の数を、今とテストの終わりに消す。
func pdfLimitService(t *testing.T, renderer *fakePDFRenderer) (*Service, redis.UniversalClient) {
	t.Helper()
	client := testRedis(t)
	forgetPDFCount(t, client, exportUser1, exportUser2)
	return New(Deps{Pool: testPool, PDF: renderer, Redis: client}), client
}

// wantPDFLimited は、err が、PDF の数の上限で断ったときの 400 と文言であることを確かめる。
func wantPDFLimited(t *testing.T, name string, err error) {
	t.Helper()
	var e *auth.Error
	if !errors.As(err, &e) || e.Status != http.StatusBadRequest ||
		e.Message != "PDFを作成できませんでした。少し待ってからもう一度お試しください。" {
		t.Errorf("%s の誤り = %v, want 400 と、少し待ってからもう一度試すよう求める文言", name, err)
	}
}

// TestPDFLimit_TenPerMinute は、1人の利用者が、プレビューと出力を合わせて直前の1分間に10件まで PDF を作れ、
// 11件目は、プレビューも出力も、PDF を作らずに文言で断ることを確かめる。断った要求は数えないことと、
// 上限に達した利用者の Markdown とほかの利用者の PDF は断らないことも確かめる。
func TestPDFLimit_TenPerMinute(t *testing.T) {
	loadExportFixtures(t)
	ctx := t.Context()
	renderer := &fakePDFRenderer{Body: []byte("%PDF")}
	svc, client := pdfLimitService(t, renderer)
	preview := []byte(strings.Replace(validExportPDFBody, `"attachment"`, `"inline"`, 1))

	for i := range pdfCountLimit {
		var err error
		if i%2 == 0 {
			_, err = svc.ExportResumeWithSettings(ctx, exportUser1, exportReadyResumeID, preview)
		} else {
			_, err = svc.ExportResume(ctx, exportUser1, exportReadyResumeID, ExportPDF)
		}
		if err != nil {
			t.Fatalf("%d 件目の PDF を作れない: %v", i+1, err)
		}
	}

	got, err := svc.ExportResumeWithSettings(ctx, exportUser1, exportReadyResumeID, preview)
	wantPDFLimited(t, "11件目のプレビュー", err)
	if got.Body != nil {
		t.Errorf("断ったプレビューの本文 = %q, want 空", got.Body)
	}
	_, err = svc.ExportResume(ctx, exportUser1, exportReadyResumeID, ExportPDF)
	wantPDFLimited(t, "11件目の設定を付けない出力", err)
	_, err = svc.ExportResumeWithSettings(ctx, exportUser1, exportReadyResumeID, []byte(validExportPDFBody))
	wantPDFLimited(t, "11件目の設定を付けた出力", err)
	if renderer.Calls != pdfCountLimit {
		t.Errorf("偽の部品が呼ばれた回数 = %d, want %d", renderer.Calls, pdfCountLimit)
	}
	wantPDFCount(t, client, exportUser1, pdfCountLimit)

	if _, err := svc.ExportResume(ctx, exportUser1, exportReadyResumeID, ExportMarkdown); err != nil {
		t.Errorf("上限に達した利用者の Markdown を出力できない: %v", err)
	}
	// 利用者2は経歴書を持たないので、上限で断られなければ、経歴書が無い 404 になる
	var e *auth.Error
	if _, err := svc.ExportResume(ctx, exportUser2, exportReadyResumeID, ExportPDF); !errors.As(err, &e) || e.Status != http.StatusNotFound {
		t.Errorf("ほかの利用者の PDF の誤り = %v, want 経歴書が無い 404", err)
	}
	wantPDFCount(t, client, exportUser2, 1)
}

// TestPDFLimit_SlidingWindow は、1分より前に作った PDF を数えず、1分のうちに作った PDF だけを数えることを確かめる。
func TestPDFLimit_SlidingWindow(t *testing.T) {
	loadExportFixtures(t)
	ctx := t.Context()

	t.Run("1分より前の10件", func(t *testing.T) {
		svc, client := pdfLimitService(t, &fakePDFRenderer{Body: []byte("%PDF")})
		fillPDFCount(t, client, exportUser1, pdfCountLimit, pdfCountWindow+5*time.Second)
		if _, err := svc.ExportResume(ctx, exportUser1, exportReadyResumeID, ExportPDF); err != nil {
			t.Errorf("1分より前に10件作った利用者の PDF を作れない: %v", err)
		}
		wantPDFCount(t, client, exportUser1, 1)
	})

	t.Run("1分のうちの10件", func(t *testing.T) {
		svc, client := pdfLimitService(t, &fakePDFRenderer{Body: []byte("%PDF")})
		fillPDFCount(t, client, exportUser1, pdfCountLimit, pdfCountWindow-5*time.Second)
		_, err := svc.ExportResume(ctx, exportUser1, exportReadyResumeID, ExportPDF)
		wantPDFLimited(t, "1分のうちに10件作った利用者の PDF", err)
	})

	t.Run("1分のうちの9件", func(t *testing.T) {
		svc, client := pdfLimitService(t, &fakePDFRenderer{Body: []byte("%PDF")})
		fillPDFCount(t, client, exportUser1, pdfCountLimit-1, pdfCountWindow-5*time.Second)
		if _, err := svc.ExportResume(ctx, exportUser1, exportReadyResumeID, ExportPDF); err != nil {
			t.Errorf("1分のうちに9件作った利用者の PDF を作れない: %v", err)
		}
		wantPDFCount(t, client, exportUser1, pdfCountLimit)
	})
}

// TestPDFLimit_WhatCounts は、PDF を作れなかった要求と、経歴書が無い要求を数え、経歴書の ID が読めない要求と、
// 本文を断った要求と、Markdown の要求を数えないことを確かめる。
func TestPDFLimit_WhatCounts(t *testing.T) {
	loadExportFixtures(t)
	ctx := t.Context()
	broken := errors.New("Chromium が落ちた")
	svc, client := pdfLimitService(t, &fakePDFRenderer{Err: broken})

	if _, err := svc.ExportResume(ctx, exportUser1, exportReadyResumeID, ExportPDF); !errors.Is(err, broken) {
		t.Fatalf("PDF の部品の誤り = %v, want %v", err, broken)
	}
	wantPDFCount(t, client, exportUser1, 1)
	if _, err := svc.ExportResume(ctx, exportUser1, exportMissingResumeID, ExportPDF); err == nil {
		t.Fatal("無い経歴書の PDF を作った")
	}
	wantPDFCount(t, client, exportUser1, 2)

	if _, err := svc.ExportResume(ctx, exportUser1, "読めない ID", ExportPDF); err == nil {
		t.Fatal("読めない ID の経歴書の PDF を作った")
	}
	if _, err := svc.ExportResumeWithSettings(ctx, exportUser1, exportReadyResumeID, []byte(`{"format":"pdf","disposition":"inline"}`)); err == nil {
		t.Fatal("PDF の設定の無い本文で PDF を作った")
	}
	if _, err := svc.ExportResume(ctx, exportUser1, exportReadyResumeID, ExportMarkdown); err != nil {
		t.Fatalf("Markdown を出力できない: %v", err)
	}
	wantPDFCount(t, client, exportUser1, 2)
}

// TestPDFLimit_RedisDown は、PDF の数を数えられないとき、PDF を作らずに、業務の誤りでない誤りを返すことを確かめる。
func TestPDFLimit_RedisDown(t *testing.T) {
	loadExportFixtures(t)
	closed := redisstore.New(redisstore.Options{Addr: testRedisAddr})
	_ = closed.Close()
	renderer := &fakePDFRenderer{Body: []byte("%PDF")}
	svc := New(Deps{Pool: testPool, PDF: renderer, Redis: closed})

	_, err := svc.ExportResume(t.Context(), exportUser1, exportReadyResumeID, ExportPDF)
	var e *auth.Error
	if err == nil || errors.As(err, &e) {
		t.Errorf("Redis を使えないときの誤り = %v, want 業務の誤りでない誤り", err)
	}
	if renderer.Calls != 0 {
		t.Errorf("Redis を使えないのに、偽の部品が %d 回呼ばれた", renderer.Calls)
	}
}
