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

// AdminRef は、送信を作った管理者、取り消した管理者、取り下げた管理者である。
type AdminRef struct {
	// Username は、管理者の今の名前である。退会した管理者と、名前の無い管理者では空である。
	Username string
	// Withdrawn は、管理者が退会したかどうかである。
	Withdrawn bool
}

// Progress は、送信の宛先のうち、送り終えた数と残りの数である。
type Progress struct {
	// Done は、メールの結果が pending、delivered、failed、unknown、not_sent の宛先の数である。
	Done int
	// Remaining は、メールの結果が queued と sending の宛先の数である。
	Remaining int
}

// MailCounts は、送信のメールの結果ごとの宛先の数である。
type MailCounts struct {
	Delivered int
	Failed    int
	// Pending は、結果待ち(queued、sending、pending)の数である。
	Pending int
	// Unknown は、送れたかどうか分からない数である。
	Unknown int
	NotSent int
}

// AnnouncementSummary は、送信の一覧の1行である。
type AnnouncementSummary struct {
	ID          uuid.UUID
	Status      Status
	ScheduledAt time.Time
	// StartedAt は、送り始めた日時である。送り始めていなければ nil である。
	StartedAt *time.Time
	// Title は、メールを含む送信ではメールの件名、お知らせだけの送信ではお知らせの題名である。差し込む前の文である。
	Title     string
	Channel   Channel
	Purpose   Purpose
	CreatedBy AdminRef
	// Progress は、送っている途中の送信だけに付ける。ほかの状態では nil である。
	Progress *Progress
}

// AnnouncementPage は、送信の一覧の1ページと、送信の数である。
type AnnouncementPage struct {
	Items []AnnouncementSummary
	Total int
}

// SelectedUser は、送り先に選んだ利用者の、今の名前とメールアドレスである。
type SelectedUser struct {
	ID       uuid.UUID
	Username string
	Email    string
}

// AudienceDetail は、送信の送り先の決め方と、画面に出す名前である。
type AudienceDetail struct {
	Type AudienceKind
	// FilterKey と FilterLabel は、条件で絞った送信の条件のキーと名前である。一覧から消した条件は、キーを名前にする。
	FilterKey   string
	FilterLabel string
	// FilterValue と FilterValueLabel は、条件の値と、画面に出す値の名前である。選択肢の値は選択肢の名前を、
	// 日付の値と一覧に無い値は値そのものを名前にする。値を持たない条件では空である。
	FilterValue      string
	FilterValueLabel string
	// SelectedUsers は、選んだ利用者のうち、今いる利用者を選んだ順に並べたものである。
	SelectedUsers []SelectedUser
	// WithdrawnSelectedCount は、選んだ利用者のうち、退会した利用者の数である。
	WithdrawnSelectedCount int
}

// AnnouncementDetail は、送信1件の中身と数である。件名と本文と題名は、差し込む前の文である。
type AnnouncementDetail struct {
	ID       uuid.UUID
	Status   Status
	Channel  Channel
	Purpose  Purpose
	Audience AudienceDetail
	// Mail は、メールを含まない送信では nil である。
	Mail *MailInput
	// Notice は、お知らせを出さない送信では nil である。
	Notice              *NoticeInput
	NotifyUndeliverable bool
	ScheduledAt         time.Time
	CreatedAt           time.Time
	CreatedBy           AdminRef
	// StartedAt と FinishedAt は、送り始めた日時と送り終えた日時である。まだなら nil である。
	StartedAt  *time.Time
	FinishedAt *time.Time
	// CancelledAt と CancelledBy は、取り消した日時と管理者である。取り消していなければ nil である。
	CancelledAt *time.Time
	CancelledBy *AdminRef
	// NoticeWithdrawnAt と NoticeWithdrawnBy は、お知らせを取り下げた日時と管理者である。取り下げていなければ nil である。
	NoticeWithdrawnAt *time.Time
	NoticeWithdrawnBy *AdminRef
	// NoticeSkippedExpired は、送り始めたときに表示を終える日を過ぎていて、お知らせを出さなかったかどうかである。
	NoticeSkippedExpired bool
	MailCounts           MailCounts
	Progress             Progress
	// ReadCount は、お知らせを読んだ記録の数である。退会した利用者の記録も数える。
	ReadCount int
}

// RecipientResult は、送信の宛先の一覧の1行である。
type RecipientResult struct {
	// Withdrawn が真なら、宛先の利用者は退会していて、Username と Email は空である。
	Withdrawn bool
	// Username と Email は、利用者の今の名前とメールアドレスである。
	Username string
	Email    string
	// MailStatus は、メールの結果である。お知らせだけの送信では空である。
	MailStatus MailStatus
	// NotSentReason は、メールを送らなかった理由である。送らなかった宛先のほかでは空である。
	NotSentReason NotSentReason
}

// RecipientPage は、送信の宛先の一覧の1ページと、宛先の数である。
type RecipientPage struct {
	Items []RecipientResult
	Total int
}

// ListAnnouncements は、すべての管理者が作った送信を、作った日時の新しい順に並べ、0から数えて page 番目の、
// size 件ずつのページを返す。page と size の範囲は、HTTP の受け口が確かめる。
func (s *Service) ListAnnouncements(ctx context.Context, page, size int) (AnnouncementPage, error) {
	q := sqlcgen.New(s.deps.Pool)
	rows, err := q.ListAnnouncementHistory(ctx, sqlcgen.ListAnnouncementHistoryParams{
		PageOffset: int64(page) * int64(size), PageSize: int64(size),
	})
	if err != nil {
		return AnnouncementPage{}, fmt.Errorf("送信の一覧を読めません: %w", err)
	}
	total, err := q.CountAnnouncements(ctx)
	if err != nil {
		return AnnouncementPage{}, fmt.Errorf("送信の数を読めません: %w", err)
	}
	out := AnnouncementPage{Items: make([]AnnouncementSummary, len(rows)), Total: int(total)}
	for i, row := range rows {
		item := AnnouncementSummary{
			ID: uuid.UUID(row.ID.Bytes), Status: Status(row.Status), ScheduledAt: fromTimestamp(row.ScheduledAt),
			StartedAt: optionalTime(row.StartedAt), Title: row.MailSubject.String, Channel: Channel(row.Channel),
			Purpose: s.purpose(row.PurposeCode), CreatedBy: adminRef(row.CreatedBy, row.CreatedByUsername),
		}
		if item.Channel == ChannelNotice {
			item.Title = row.NoticeTitle.String
		}
		if item.Status == StatusSending {
			item.Progress = &Progress{Done: int(row.Done), Remaining: int(row.Remaining)}
		}
		out.Items[i] = item
	}
	return out, nil
}

// GetAnnouncement は、送信 id の中身と、メールの数と、進み具合と、お知らせを読んだ記録の数を返す。
// どの管理者が作った送信も返す。送信が無いときは 404 の *Error を返す。
func (s *Service) GetAnnouncement(ctx context.Context, id uuid.UUID) (AnnouncementDetail, error) {
	q := sqlcgen.New(s.deps.Pool)
	row, err := q.GetAnnouncementHistory(ctx, toPgUUID(id))
	if errors.Is(err, pgx.ErrNoRows) {
		return AnnouncementDetail{}, announcementNotFound()
	}
	if err != nil {
		return AnnouncementDetail{}, fmt.Errorf("送信を読めません: %w", err)
	}
	counts, err := q.CountAnnouncementMail(ctx, toPgUUID(id))
	if err != nil {
		return AnnouncementDetail{}, fmt.Errorf("送信のメールの数を読めません: %w", err)
	}
	reads, err := q.CountNoticeReads(ctx, toPgUUID(id))
	if err != nil {
		return AnnouncementDetail{}, fmt.Errorf("お知らせを読んだ記録の数を読めません: %w", err)
	}
	audience, err := s.audienceDetail(ctx, q, id, row)
	if err != nil {
		return AnnouncementDetail{}, err
	}
	d := AnnouncementDetail{
		ID: id, Status: Status(row.Status), Channel: Channel(row.Channel), Purpose: s.purpose(row.PurposeCode),
		Audience: audience, NotifyUndeliverable: row.NotifyUndeliverable,
		ScheduledAt: fromTimestamp(row.ScheduledAt), CreatedAt: fromTimestamp(row.CreatedAt),
		CreatedBy: adminRef(row.CreatedBy, row.CreatedByUsername),
		StartedAt: optionalTime(row.StartedAt), FinishedAt: optionalTime(row.FinishedAt),
		CancelledAt: optionalTime(row.CancelledAt), NoticeWithdrawnAt: optionalTime(row.WithdrawnAt),
		NoticeSkippedExpired: row.NoticeSkippedExpired,
		MailCounts: MailCounts{
			Delivered: int(counts.Delivered), Failed: int(counts.Failed), Pending: int(counts.Pending),
			Unknown: int(counts.Unknown), NotSent: int(counts.NotSent),
		},
		Progress:  Progress{Done: int(counts.Done), Remaining: int(counts.Remaining)},
		ReadCount: int(reads),
	}
	if d.CancelledAt != nil {
		ref := adminRef(row.CancelledBy, row.CancelledByUsername)
		d.CancelledBy = &ref
	}
	if d.NoticeWithdrawnAt != nil {
		ref := adminRef(row.WithdrawnBy, row.WithdrawnByUsername)
		d.NoticeWithdrawnBy = &ref
	}
	if row.MailSubject.Valid {
		d.Mail = &MailInput{Subject: row.MailSubject.String, Body: row.MailBody.String, Important: row.Important.Bool}
	}
	if row.NoticeTitle.Valid {
		y, m, day := row.NoticeDisplayUntil.Time.Date()
		d.Notice = &NoticeInput{
			Title: row.NoticeTitle.String, Body: row.NoticeBody.String,
			DisplayUntil: time.Date(y, m, day, 0, 0, 0, 0, time.UTC),
		}
	}
	return d, nil
}

// ListRecipients は、送信 id の宛先を、宛先の行を作った順に並べ、0から数えて page 番目の、size 件ずつのページを返す。
// 名前とメールアドレスは利用者の今の値で、退会した利用者は名前とメールアドレスを返さない。
// 送信が無いときは 404 の *Error を返す。page と size の範囲は、HTTP の受け口が確かめる。
func (s *Service) ListRecipients(ctx context.Context, id uuid.UUID, page, size int) (RecipientPage, error) {
	q := sqlcgen.New(s.deps.Pool)
	if _, err := q.GetAnnouncement(ctx, toPgUUID(id)); errors.Is(err, pgx.ErrNoRows) {
		return RecipientPage{}, announcementNotFound()
	} else if err != nil {
		return RecipientPage{}, fmt.Errorf("送信を読めません: %w", err)
	}
	rows, err := q.ListAnnouncementRecipients(ctx, sqlcgen.ListAnnouncementRecipientsParams{
		ID: toPgUUID(id), PageOffset: int64(page) * int64(size), PageSize: int64(size),
	})
	if err != nil {
		return RecipientPage{}, fmt.Errorf("送信の宛先を読めません: %w", err)
	}
	total, err := q.CountAnnouncementRecipients(ctx, toPgUUID(id))
	if err != nil {
		return RecipientPage{}, fmt.Errorf("送信の宛先の数を読めません: %w", err)
	}
	out := RecipientPage{Items: make([]RecipientResult, len(rows)), Total: int(total)}
	for i, row := range rows {
		out.Items[i] = RecipientResult{
			Withdrawn: !row.UserID.Valid, Username: row.Username.String, Email: row.Email.String,
			MailStatus: MailStatus(row.MailStatus.String), NotSentReason: NotSentReason(row.NotSentReason.String),
		}
	}
	return out, nil
}

// audienceDetail は、送信 id の行 row の送り先の決め方に、条件と値の名前と、選んだ利用者を付けて返す。
func (s *Service) audienceDetail(ctx context.Context, q *sqlcgen.Queries, id uuid.UUID, row sqlcgen.GetAnnouncementHistoryRow) (AudienceDetail, error) {
	a := AudienceDetail{Type: AudienceKind(row.Audience)}
	switch a.Type {
	case AudienceFilter:
		a.FilterKey, a.FilterLabel = row.FilterKey.String, row.FilterKey.String
		a.FilterValue, a.FilterValueLabel = row.FilterValue.String, row.FilterValue.String
		if f, ok := s.deps.Catalog.filter(a.FilterKey); ok {
			a.FilterLabel = f.Label
			for _, c := range f.Choices {
				if c.Value == a.FilterValue {
					a.FilterValueLabel = c.Label
				}
			}
		}
	case AudienceSelected:
		users, err := q.ListAnnouncementSelectedUsers(ctx, toPgUUID(id))
		if err != nil {
			return AudienceDetail{}, fmt.Errorf("選んだ利用者を読めません: %w", err)
		}
		a.SelectedUsers = make([]SelectedUser, 0, len(users))
		for _, u := range users {
			if !u.UserID.Valid {
				a.WithdrawnSelectedCount++
				continue
			}
			a.SelectedUsers = append(a.SelectedUsers, SelectedUser{
				ID: uuid.UUID(u.UserID.Bytes), Username: u.Username.String, Email: u.Email.String,
			})
		}
	}
	return a, nil
}

// adminRef は、管理者の列 id と名前 name から管理者を返す。列が NULL なら、管理者は退会している。
func adminRef(id pgtype.UUID, name pgtype.Text) AdminRef {
	return AdminRef{Username: name.String, Withdrawn: !id.Valid}
}

// optionalTime は、NULL になれる TIMESTAMP を日本の時刻として読む。NULL なら nil を返す。
func optionalTime(ts pgtype.Timestamp) *time.Time {
	if !ts.Valid {
		return nil
	}
	t := fromTimestamp(ts)
	return &t
}

// announcementNotFound は、送信が無いときの 404 の *Error を返す。
func announcementNotFound() *Error {
	return &Error{Status: 404, Message: msgAnnouncementNotFound, Errors: map[string][]string{}}
}
