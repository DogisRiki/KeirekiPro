package announcement

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// templateNameMaxLength は、テンプレートの名前の最大の文字の数である。
const templateNameMaxLength = 50

// テンプレートの入力の誤りと、見つからないときの文言である。
const (
	msgTemplateNameRequired  = "テンプレート名は入力必須です。"
	msgTemplateNameTooLong   = "テンプレート名は50文字以内で入力してください。"
	msgTemplateNameDuplicate = "同じ名前のテンプレートが既に存在します。"
	msgTemplateNotFound      = "テンプレートが見つかりません。"
)

// pgUniqueViolation は、PostgreSQL の一意の制約の違反の SQLSTATE である。
const pgUniqueViolation = "23505"

// TemplateInput は、テンプレートの作成と編集の入力である。
type TemplateInput struct {
	// Name は、テンプレートの名前である。1〜50文字で、ほかのテンプレートと重ならない。
	Name string
	// Subject は、メールの件名である。
	Subject string
	// Body は、メールの本文である。
	Body string
	// Important は、重要な連絡にするかどうかである。
	Important bool
}

// Template は、テンプレート1件の中身である。
type Template struct {
	ID        uuid.UUID
	Name      string
	Subject   string
	Body      string
	Important bool
	// UpdatedAt は、最後に直した日時である。作ったままなら作った日時である。
	UpdatedAt time.Time
}

// TemplateSummary は、テンプレートの一覧の1行である。
type TemplateSummary struct {
	ID        uuid.UUID
	Name      string
	Important bool
	UpdatedAt time.Time
}

// TemplatePage は、テンプレートの一覧の1ページと、テンプレートの数である。
type TemplatePage struct {
	Items []TemplateSummary
	Total int
}

// TemplateOption は、送る画面のテンプレートの欄の選択肢である。
type TemplateOption struct {
	ID   uuid.UUID
	Name string
}

// ListTemplates は、テンプレートを名前の順に並べ、0から数えて page 番目の、size 件ずつのページを返す。
// page と size の範囲(0以上と1〜100)は、HTTP の受け口が確かめる。
func (s *Service) ListTemplates(ctx context.Context, page, size int) (TemplatePage, error) {
	q := sqlcgen.New(s.deps.Pool)
	rows, err := q.ListAnnouncementTemplates(ctx, sqlcgen.ListAnnouncementTemplatesParams{
		PageOffset: int64(page) * int64(size),
		PageSize:   int64(size),
	})
	if err != nil {
		return TemplatePage{}, fmt.Errorf("テンプレートの一覧を読めません: %w", err)
	}
	total, err := q.CountAnnouncementTemplates(ctx)
	if err != nil {
		return TemplatePage{}, fmt.Errorf("テンプレートの数を読めません: %w", err)
	}
	out := TemplatePage{Items: make([]TemplateSummary, len(rows)), Total: int(total)}
	for i, r := range rows {
		out.Items[i] = TemplateSummary{ID: uuid.UUID(r.ID.Bytes), Name: r.Name, Important: r.Important, UpdatedAt: fromTimestamp(r.UpdatedAt)}
	}
	return out, nil
}

// TemplateOptions は、送る画面のテンプレートの欄に出す選択肢を、名前の順にすべて返す。
func (s *Service) TemplateOptions(ctx context.Context) ([]TemplateOption, error) {
	rows, err := sqlcgen.New(s.deps.Pool).ListAnnouncementTemplateOptions(ctx)
	if err != nil {
		return nil, fmt.Errorf("テンプレートの選択肢を読めません: %w", err)
	}
	out := make([]TemplateOption, len(rows))
	for i, r := range rows {
		out[i] = TemplateOption{ID: uuid.UUID(r.ID.Bytes), Name: r.Name}
	}
	return out, nil
}

// CreateTemplate は、管理者 adminID が入力 in のテンプレートを作り、その ID を返す。
// 入力が確認の決まりに外れたときと、同じ名前のテンプレートがあるときは、400 の *Error を返す。
func (s *Service) CreateTemplate(ctx context.Context, adminID uuid.UUID, in TemplateInput) (uuid.UUID, error) {
	if e := s.validateTemplate(in); e != nil {
		return uuid.Nil, e
	}
	id := uuid.New()
	err := sqlcgen.New(s.deps.Pool).InsertAnnouncementTemplate(ctx, sqlcgen.InsertAnnouncementTemplateParams{
		ID: toPgUUID(id), Name: in.Name, Subject: in.Subject, Body: in.Body, Important: in.Important,
		AdminID: toPgUUID(adminID), Now: toTimestamp(s.deps.Now()),
	})
	if err != nil {
		return uuid.Nil, templateWriteError(err, "作れません")
	}
	return id, nil
}

// GetTemplate は、テンプレート id の中身を返す。見つからなければ 404 の *Error を返す。
func (s *Service) GetTemplate(ctx context.Context, id uuid.UUID) (Template, error) {
	row, err := sqlcgen.New(s.deps.Pool).GetAnnouncementTemplate(ctx, toPgUUID(id))
	if errors.Is(err, pgx.ErrNoRows) {
		return Template{}, templateNotFound()
	}
	if err != nil {
		return Template{}, fmt.Errorf("テンプレートを読めません: %w", err)
	}
	return Template{
		ID: id, Name: row.Name, Subject: row.Subject, Body: row.Body, Important: row.Important,
		UpdatedAt: fromTimestamp(row.UpdatedAt),
	}, nil
}

// UpdateTemplate は、管理者 adminID がテンプレート id を入力 in の中身に直す。作った管理者が誰かは見ない。
// 入力が確認の決まりに外れたときと、ほかのテンプレートと同じ名前のときは 400、見つからなければ 404 の *Error を返す。
func (s *Service) UpdateTemplate(ctx context.Context, adminID, id uuid.UUID, in TemplateInput) error {
	if e := s.validateTemplate(in); e != nil {
		return e
	}
	n, err := sqlcgen.New(s.deps.Pool).UpdateAnnouncementTemplate(ctx, sqlcgen.UpdateAnnouncementTemplateParams{
		Name: in.Name, Subject: in.Subject, Body: in.Body, Important: in.Important,
		AdminID: toPgUUID(adminID), Now: toTimestamp(s.deps.Now()), ID: toPgUUID(id),
	})
	if err != nil {
		return templateWriteError(err, "直せません")
	}
	if n == 0 {
		return templateNotFound()
	}
	return nil
}

// DeleteTemplate は、テンプレート id を消す。作った管理者が誰かは見ない。見つからなければ 404 の *Error を返す。
func (s *Service) DeleteTemplate(ctx context.Context, id uuid.UUID) error {
	n, err := sqlcgen.New(s.deps.Pool).DeleteAnnouncementTemplate(ctx, toPgUUID(id))
	if err != nil {
		return fmt.Errorf("テンプレートを消せません: %w", err)
	}
	if n == 0 {
		return templateNotFound()
	}
	return nil
}

// validateTemplate は、テンプレートの入力 in を確かめる。名前は1〜50文字、件名と本文の長さと差し込みの文字列は
// 送信と同じ決まりで確かめる。決まりに外れた欄があれば、欄 name subject body ごとの文言を持つ 400 を返す。
func (s *Service) validateTemplate(in TemplateInput) *Error {
	errs := fieldErrors{}
	switch {
	case strings.TrimSpace(in.Name) == "":
		errs.add("name", msgTemplateNameRequired)
	case utf8.RuneCountInString(in.Name) > templateNameMaxLength:
		errs.add("name", msgTemplateNameTooLong)
	}
	renderer := NewRenderer(s.deps.Catalog)
	validateText(errs, renderer, "subject", in.Subject, subjectMaxLength, msgSubjectRequired, msgSubjectTooLong)
	validateText(errs, renderer, "body", in.Body, bodyMaxLength, msgBodyRequired, msgBodyTooLong)
	if len(errs) > 0 {
		return invalidInput(errs)
	}
	return nil
}

// templateWriteError は、テンプレートの行を書けなかった誤り err を返す形にする。名前の一意の制約の違反は、
// 欄 name の 400 の *Error にする。テンプレートの表の一意の制約は、名前のほかには新しく作る ID しかない。
func templateWriteError(err error, action string) error {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == pgUniqueViolation {
		return invalidInput(map[string][]string{"name": {msgTemplateNameDuplicate}})
	}
	return fmt.Errorf("テンプレートを%s: %w", action, err)
}

// templateNotFound は、テンプレートが見つからないときの 404 の *Error を返す。
func templateNotFound() *Error {
	return &Error{Status: 404, Message: msgTemplateNotFound, Errors: map[string][]string{}}
}

// fromTimestamp は、日本の時刻の見た目で書いた時差の無い TIMESTAMP を、日本の時刻として読む。
func fromTimestamp(ts pgtype.Timestamp) time.Time {
	t := ts.Time
	return time.Date(t.Year(), t.Month(), t.Day(), t.Hour(), t.Minute(), t.Second(), t.Nanosecond(), japanZone)
}
