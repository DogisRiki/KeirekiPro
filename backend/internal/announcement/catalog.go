package announcement

import (
	"context"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// Purpose は、送る用途の1件である。データベースには Code だけを書く。
type Purpose struct {
	// Code は、用途を見分ける名前である。
	Code string
	// Label は、画面に出す用途の名前である。
	Label string
}

// Placeholder は、件名と本文と題名に {{Key}} の形で差し込める項目の1件である。
type Placeholder struct {
	// Key は、{{ と }} の間に書く項目の名前である。
	Key string
	// Label は、画面に出す項目の名前である。
	Label string
	// Description は、画面に出す項目の説明である。
	Description string
	// Value は、宛先ごとの差し込む値を返す。
	Value func(Recipient) string
	// Fallback は、値が空のときと、宛先の無いとき(ログインしていない人に出すお知らせ)に入れる言葉である。
	Fallback string
}

// FilterValueType は、絞り込みの条件が持つ値の種類である。
type FilterValueType string

const (
	// FilterValueNone は、値を持たない条件である。
	FilterValueNone FilterValueType = "none"
	// FilterValueDate は、YYYY-MM-DD の形の日付の値を持つ条件である。
	FilterValueDate FilterValueType = "date"
	// FilterValueChoice は、Choices のどれかの値を持つ条件である。
	FilterValueChoice FilterValueType = "choice"
)

// Choice は、選択肢の値を持つ条件の選択肢の1件である。
type Choice struct {
	// Value は、データベースに書く選択肢の値である。
	Value string
	// Label は、画面に出す選択肢の名前である。
	Label string
}

// Filter は、送り先を絞り込む条件の1件である。データベースには Key と値だけを書く。
type Filter struct {
	// Key は、条件を見分ける名前である。
	Key string
	// Label は、画面に出す条件の名前である。
	Label string
	// ValueType は、条件が持つ値の種類である。
	ValueType FilterValueType
	// Choices は、ValueType が FilterValueChoice のときの選択肢である。
	Choices []Choice
	// Match は、条件に合う利用者の ID を返す。value は、値を持たない条件では空である。
	Match func(ctx context.Context, q *sqlcgen.Queries, value string) ([]uuid.UUID, error)
}

// Catalog は、用途、差し込みの項目、絞り込みの条件の3つの一覧である。
// ほかの部品は、この一覧で用途のコード、項目の名前、条件のキーを引き、一覧に無いものを受け付けない。
type Catalog struct {
	Purposes     []Purpose
	Placeholders []Placeholder
	Filters      []Filter
}

// 既定の条件 resume_count の選択肢の値である。
const (
	resumeCountHas  = "has"
	resumeCountNone = "none"
)

// DefaultCatalog は、本番で使う既定の一覧を返す。用途、差し込みの項目、条件を足すときは、ここに1件足す。
func DefaultCatalog() Catalog {
	return Catalog{
		Purposes: []Purpose{
			{Code: "service_end", Label: "サービス終了のお知らせ"},
		},
		Placeholders: []Placeholder{
			{
				Key:         "ユーザー名",
				Label:       "ユーザー名",
				Description: "宛先の利用者の名前を入れます。名前が無い利用者には「ご利用者」を入れます。",
				Value:       func(r Recipient) string { return r.Username },
				Fallback:    "ご利用者",
			},
		},
		Filters: []Filter{
			{
				Key:       "resume_count",
				Label:     "職務経歴書",
				ValueType: FilterValueChoice,
				Choices: []Choice{
					{Value: resumeCountHas, Label: "1件以上持っている"},
					{Value: resumeCountNone, Label: "1件も持っていない"},
				},
				Match: matchResumeCount,
			},
		},
	}
}

// matchResumeCount は、職務経歴書を持っているか(has)、持っていないか(none)で利用者の ID を返す。
func matchResumeCount(ctx context.Context, q *sqlcgen.Queries, value string) ([]uuid.UUID, error) {
	var ids []pgtype.UUID
	var err error
	switch value {
	case resumeCountHas:
		ids, err = q.ListUserIDsWithResumes(ctx)
	case resumeCountNone:
		ids, err = q.ListUserIDsWithoutResumes(ctx)
	default:
		return nil, fmt.Errorf("announcement: 条件 resume_count の値 %q は選択肢にありません", value)
	}
	if err != nil {
		return nil, fmt.Errorf("announcement: 職務経歴書の数で利用者を絞れません: %w", err)
	}
	return toUUIDs(ids), nil
}

// filter は、キーが key の条件を返す。一覧に無ければ ok が偽である。
func (c Catalog) filter(key string) (Filter, bool) {
	for _, f := range c.Filters {
		if f.Key == key {
			return f, true
		}
	}
	return Filter{}, false
}

// Catalog は、Service を組み立てたときに受け取った、用途、差し込みの項目、絞り込みの条件の一覧を返す。
// HTTP の受け口は、この一覧から Value と Match を除いた形を答える。
func (s *Service) Catalog() Catalog {
	return s.deps.Catalog
}
