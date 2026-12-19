package announcement

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// msgNoticeNotFound は、出せないお知らせを開いたときの文言である。
const msgNoticeNotFound = "お知らせが見つかりません。"

// NoticeSummary は、利用者のお知らせの一覧の1行である。題名は、利用者の名前で差し込んだあとの文である。
type NoticeSummary struct {
	ID    uuid.UUID
	Title string
	// SentAt は、送り始めた日時である。
	SentAt  time.Time
	Purpose Purpose
	// Read は、利用者がこのお知らせを読んだ記録があるかどうかである。
	Read bool
}

// NoticePage は、利用者のお知らせの一覧の1ページと、利用者に出すお知らせの数である。
type NoticePage struct {
	Items []NoticeSummary
	Total int
}

// Notice は、開いたお知らせの中身である。題名と本文は、差し込んだあとの文である。
type Notice struct {
	ID    uuid.UUID
	Title string
	Body  string
	// SentAt は、送り始めた日時である。
	SentAt  time.Time
	Purpose Purpose
}

// ListNotices は、利用者 userID に出すお知らせを、送り始めた日時の新しい順に並べ、0から数えて page 番目の、
// size 件ずつのページを返す。題名には利用者の名前を差し込む。page と size の範囲は、HTTP の受け口が確かめる。
func (s *Service) ListNotices(ctx context.Context, userID uuid.UUID, page, size int) (NoticePage, error) {
	q := sqlcgen.New(s.deps.Pool)
	today := s.today()
	rows, err := q.ListUserNotices(ctx, sqlcgen.ListUserNoticesParams{
		UserID: toPgUUID(userID), Today: today,
		PageOffset: int64(page) * int64(size), PageSize: int64(size),
	})
	if err != nil {
		return NoticePage{}, fmt.Errorf("お知らせの一覧を読めません: %w", err)
	}
	total, err := q.CountUserNotices(ctx, sqlcgen.CountUserNoticesParams{Today: today, UserID: toPgUUID(userID)})
	if err != nil {
		return NoticePage{}, fmt.Errorf("お知らせの数を読めません: %w", err)
	}
	rcpt, err := s.noticeRecipient(ctx, q, userID)
	if err != nil {
		return NoticePage{}, err
	}
	r := NewRenderer(s.deps.Catalog)
	out := NoticePage{Items: make([]NoticeSummary, len(rows)), Total: int(total)}
	for i, row := range rows {
		out.Items[i] = NoticeSummary{
			ID: uuid.UUID(row.ID.Bytes), Title: r.Render(row.NoticeTitle.String, rcpt),
			SentAt: fromTimestamp(row.StartedAt), Purpose: s.purpose(row.PurposeCode), Read: row.IsRead,
		}
	}
	return out, nil
}

// UnreadNoticeCount は、利用者 userID に出すお知らせのうち、利用者が読んでいないものの数を返す。
func (s *Service) UnreadNoticeCount(ctx context.Context, userID uuid.UUID) (int, error) {
	n, err := sqlcgen.New(s.deps.Pool).CountUnreadUserNotices(ctx, sqlcgen.CountUnreadUserNoticesParams{
		Today: s.today(), UserID: toPgUUID(userID),
	})
	if err != nil {
		return 0, fmt.Errorf("読んでいないお知らせの数を読めません: %w", err)
	}
	return int(n), nil
}

// GetNotice は、利用者 userID に出すお知らせ id の中身を、利用者の名前で差し込んで返す。読んだ記録は残さない。
// 利用者に出せないお知らせと、無い送信では、404 の *Error を返す。
func (s *Service) GetNotice(ctx context.Context, userID, id uuid.UUID) (Notice, error) {
	q := sqlcgen.New(s.deps.Pool)
	row, err := q.GetUserNotice(ctx, sqlcgen.GetUserNoticeParams{ID: toPgUUID(id), Today: s.today(), UserID: toPgUUID(userID)})
	if errors.Is(err, pgx.ErrNoRows) {
		return Notice{}, noticeNotFound()
	}
	if err != nil {
		return Notice{}, fmt.Errorf("お知らせを読めません: %w", err)
	}
	rcpt, err := s.noticeRecipient(ctx, q, userID)
	if err != nil {
		return Notice{}, err
	}
	r := NewRenderer(s.deps.Catalog)
	return Notice{
		ID: id, Title: r.Render(row.NoticeTitle.String, rcpt), Body: r.Render(row.NoticeBody.String, rcpt),
		SentAt: fromTimestamp(row.StartedAt), Purpose: s.purpose(row.PurposeCode),
	}, nil
}

// MarkNoticeRead は、利用者 userID がお知らせ id を読んだ記録を残す。すでに読んだ記録があれば何もしない。
// 利用者に出せないお知らせと、無い送信では、記録を残さずに 404 の *Error を返す。
func (s *Service) MarkNoticeRead(ctx context.Context, userID, id uuid.UUID) error {
	q := sqlcgen.New(s.deps.Pool)
	_, err := q.GetUserNotice(ctx, sqlcgen.GetUserNoticeParams{ID: toPgUUID(id), Today: s.today(), UserID: toPgUUID(userID)})
	if errors.Is(err, pgx.ErrNoRows) {
		return noticeNotFound()
	}
	if err != nil {
		return fmt.Errorf("お知らせを読めません: %w", err)
	}
	if err := q.InsertNoticeRead(ctx, sqlcgen.InsertNoticeReadParams{
		ID: toPgUUID(uuid.Must(uuid.NewV7())), AnnouncementID: toPgUUID(id), UserID: toPgUUID(userID),
		ReadAt: toTimestamp(s.deps.Now()),
	}); err != nil {
		return fmt.Errorf("お知らせを読んだ記録を残せません: %w", err)
	}
	return nil
}

// PublicNotices は、ログインしていない人に出すお知らせを、送り始めた日時の新しい順にすべて返す。
// 差し込みの文字列の箇所には、項目の Fallback の言葉を入れる。
func (s *Service) PublicNotices(ctx context.Context) ([]Notice, error) {
	rows, err := sqlcgen.New(s.deps.Pool).ListPublicNotices(ctx, s.today())
	if err != nil {
		return nil, fmt.Errorf("ログインしていない人のお知らせを読めません: %w", err)
	}
	r := NewRenderer(s.deps.Catalog)
	out := make([]Notice, len(rows))
	for i, row := range rows {
		out[i] = Notice{
			ID: uuid.UUID(row.ID.Bytes), Title: r.Render(row.NoticeTitle.String, nil), Body: r.Render(row.NoticeBody.String, nil),
			SentAt: fromTimestamp(row.StartedAt), Purpose: s.purpose(row.PurposeCode),
		}
	}
	return out, nil
}

// today は、今の時刻の日本時間の日付を、表示を終える日と比べる DATE の値で返す。
func (s *Service) today() pgtype.Date {
	y, m, d := s.deps.Now().In(japanZone).Date()
	return pgtype.Date{Time: time.Date(y, m, d, 0, 0, 0, 0, time.UTC), Valid: true}
}

// purpose は、用途のコード code の用途を Catalog から返す。一覧から消した用途は、コードを名前にして返す。
func (s *Service) purpose(code string) Purpose {
	for _, p := range s.deps.Catalog.Purposes {
		if p.Code == code {
			return p
		}
	}
	return Purpose{Code: code, Label: code}
}

// noticeRecipient は、お知らせの差し込みに使う、利用者 userID の宛先を返す。
// 利用者の行が無いときは、名前もメールアドレスも無い宛先を返し、差し込みの文字列には Fallback の言葉が入る。
func (s *Service) noticeRecipient(ctx context.Context, q *sqlcgen.Queries, userID uuid.UUID) (*Recipient, error) {
	row, err := q.GetNoticeUser(ctx, toPgUUID(userID))
	if errors.Is(err, pgx.ErrNoRows) {
		return &Recipient{UserID: userID}, nil
	}
	if err != nil {
		return nil, fmt.Errorf("お知らせの差し込みに使う利用者を読めません: %w", err)
	}
	return &Recipient{UserID: userID, Username: row.Username.String, Email: row.Email.String}, nil
}

// noticeNotFound は、利用者に出せないお知らせのときの 404 の *Error を返す。
func noticeNotFound() *Error {
	return &Error{Status: 404, Message: msgNoticeNotFound, Errors: map[string][]string{}}
}
