package resume

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

// このファイルは、1人の利用者が短い時間のうちに作れる PDF の数の上限を扱う。PDF のプレビューと出力を合わせて数える。
// 数は、サーバーが何台動いていても1人の上限が台数の分だけ増えないよう、Redis に置く。
// Redis には、利用者ごとに pdf-export:user:<利用者の ID> のキーを置く。直前の pdfCountWindow に数えた PDF を、
// 1件を1つの要素にした、時刻の順の集合で置く。
// 上限で断った要求は数えない。数えた要求は、PDF を作れなかったときも戻さない。PDF を作る部品は、作り始めたあとに
// 時間切れになっても仕事をしているためである。

const (
	pdfCountKeyPrefix = "pdf-export:user:"

	// pdfCountWindow は、PDF の数を数える長さである。
	pdfCountWindow = time.Minute
	// pdfCountLimit は、pdfCountWindow のあいだに1人の利用者が作れる PDF の数である。
	pdfCountLimit = 10
)

// errPDFCounterMissing は、Deps の Redis が nil のときに PDF を求められた、組み立ての誤りである。
var errPDFCounterMissing = errors.New("resume: PDF の数を数える Redis が渡されていない")

// countPDF は、利用者 userID の PDF を1件数える。直前の pdfCountWindow に数えた数が pdfCountLimit に達していれば、
// 数えずに偽を返す。Deps の Redis が nil のときは、組み立ての誤りを返す。
func (s *Service) countPDF(ctx context.Context, userID uuid.UUID) (bool, error) {
	if s.deps.Redis == nil {
		return false, errPDFCounterMissing
	}
	n, err := redisstore.CountInWindow.Run(ctx, s.deps.Redis, []string{pdfCountKeyPrefix + userID.String()},
		pdfCountLimit, pdfCountWindow.Milliseconds(), uuid.NewString()).Int()
	if err != nil {
		return false, fmt.Errorf("resume: Redis に PDF の数を数えられない: %w", err)
	}
	return n == 1, nil
}
