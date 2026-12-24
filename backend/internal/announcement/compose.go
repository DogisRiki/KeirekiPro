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

const (
	msgSelectedUserMissing   = "選択したユーザーに、存在しないユーザーが含まれています。"
	msgAnnouncementNotFound  = "配信が見つかりません。"
	msgCancelNotScheduled    = "この配信は既に開始されているため、キャンセルできません。"
	msgWithdrawNotApplicable = "このお知らせは既に掲載を終了しています。"
)

// Create は、管理者 adminID の入力 in から、予約の状態の送信の行を作り、送信の ID を返す。
// 件名と本文は入力から行に写し、テンプレートの ID は残さない。予約の日時の無い入力は今の時刻で作り、Dispatcher を起こす合図を置く。
// 入力が確認の決まりに外れたときと、選んだ利用者に居ない利用者がいるときは、欄の名前ごとの文言を持つ 400 の *Error を返す。
func (s *Service) Create(ctx context.Context, adminID uuid.UUID, in Input) (uuid.UUID, error) {
	if e := s.validateInput(in); e != nil {
		return uuid.Nil, e
	}
	now := s.deps.Now()
	scheduledAt := now
	if in.ScheduledAt != nil {
		scheduledAt = *in.ScheduledAt
	}
	id := uuid.New()
	params := sqlcgen.InsertAnnouncementParams{
		ID:                  toPgUUID(id),
		Channel:             string(in.Channel),
		PurposeCode:         in.Purpose,
		Audience:            string(in.Audience.Type),
		NotifyUndeliverable: in.NotifyUndeliverable,
		ScheduledAt:         toTimestamp(scheduledAt),
		CreatedBy:           toPgUUID(adminID),
		CreatedAt:           toTimestamp(now),
	}
	if in.Audience.Type == AudienceFilter {
		params.FilterKey = pgtype.Text{String: in.Audience.FilterKey, Valid: true}
		params.FilterValue = pgtype.Text{String: in.Audience.FilterValue, Valid: in.Audience.FilterValue != ""}
	}
	if in.Channel != ChannelNotice {
		params.MailSubject = pgtype.Text{String: in.Mail.Subject, Valid: true}
		params.MailBody = pgtype.Text{String: in.Mail.Body, Valid: true}
		params.Important = pgtype.Bool{Bool: in.Mail.Important, Valid: true}
	}
	if in.Channel != ChannelMail || in.NotifyUndeliverable {
		until := in.Notice.DisplayUntil.In(japanZone)
		y, m, d := until.Date()
		params.NoticeTitle = pgtype.Text{String: in.Notice.Title, Valid: true}
		params.NoticeBody = pgtype.Text{String: in.Notice.Body, Valid: true}
		params.NoticeDisplayUntil = pgtype.Date{Time: time.Date(y, m, d, 0, 0, 0, 0, time.UTC), Valid: true}
		params.NoticeDisplayUntilTime = pgtype.Time{
			Microseconds: (time.Duration(until.Hour())*time.Hour + time.Duration(until.Minute())*time.Minute).Microseconds(), Valid: true,
		}
	}

	err := pgx.BeginFunc(ctx, s.deps.Pool, func(tx pgx.Tx) error {
		q := sqlcgen.New(tx)
		var selected []uuid.UUID
		if in.Audience.Type == AudienceSelected {
			selected = uniqueIDs(in.Audience.UserIDs)
			if err := checkSelectedUsers(ctx, q, selected); err != nil {
				return err
			}
		}
		if err := q.InsertAnnouncement(ctx, params); err != nil {
			return fmt.Errorf("送信の行を作れません: %w", err)
		}
		if len(selected) == 0 {
			return nil
		}
		// 行の ID は時刻の順に増える UUIDv7 にし、ID の順に読むと管理者が選んだ順になるようにする。
		rowIDs := make([]uuid.UUID, len(selected))
		for i := range rowIDs {
			rowIDs[i] = uuid.Must(uuid.NewV7())
		}
		if err := q.InsertAnnouncementSelectedUsers(ctx, sqlcgen.InsertAnnouncementSelectedUsersParams{
			Ids: toPgUUIDs(rowIDs), AnnouncementID: params.ID, UserIds: toPgUUIDs(selected),
		}); err != nil {
			return fmt.Errorf("選んだ利用者の行を作れません: %w", err)
		}
		return nil
	})
	if err != nil {
		return uuid.Nil, err
	}
	if in.ScheduledAt == nil {
		s.wakeDispatcher()
	}
	return id, nil
}

// Cancel は、予約の状態の送信 id を、管理者 adminID が取り消した状態にする。どの管理者が作った予約も取り消せる。
// 送信が無いときは 404、予約の状態でないときは 409 の *Error を返す。
func (s *Service) Cancel(ctx context.Context, adminID, id uuid.UUID) error {
	q := sqlcgen.New(s.deps.Pool)
	n, err := q.CancelAnnouncement(ctx, sqlcgen.CancelAnnouncementParams{
		ID: toPgUUID(id), CancelledAt: toTimestamp(s.deps.Now()), CancelledBy: toPgUUID(adminID),
	})
	if err != nil {
		return fmt.Errorf("予約を取り消せません: %w", err)
	}
	if n == 0 {
		return s.notUpdated(ctx, q, id, msgCancelNotScheduled)
	}
	return nil
}

// WithdrawNotice は、送り始めた送信 id のお知らせを、管理者 adminID が取り下げた状態にする。
// 送信が無いときは 404、お知らせを持たないとき、送り始めていないとき、取り下げたあとと、
// 表示を終える日時を過ぎていてお知らせを出さなかったときは 409 の *Error を返す。
func (s *Service) WithdrawNotice(ctx context.Context, adminID, id uuid.UUID) error {
	q := sqlcgen.New(s.deps.Pool)
	n, err := q.WithdrawAnnouncementNotice(ctx, sqlcgen.WithdrawAnnouncementNoticeParams{
		ID: toPgUUID(id), WithdrawnAt: toTimestamp(s.deps.Now()), WithdrawnBy: toPgUUID(adminID),
	})
	if err != nil {
		return fmt.Errorf("お知らせを取り下げられません: %w", err)
	}
	if n == 0 {
		return s.notUpdated(ctx, q, id, msgWithdrawNotApplicable)
	}
	return nil
}

// notUpdated は、送信 id の行を書き換えられなかったときの誤りを返す。行が無ければ 404、あれば conflict の文言の 409 である。
func (s *Service) notUpdated(ctx context.Context, q *sqlcgen.Queries, id uuid.UUID, conflict string) error {
	_, err := q.GetAnnouncement(ctx, toPgUUID(id))
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return announcementNotFound()
	case err != nil:
		return fmt.Errorf("送信の行を読めません: %w", err)
	}
	return &Error{Status: 409, Message: conflict, Errors: map[string][]string{}}
}

// checkSelectedUsers は、重なりを除いた選んだ利用者 ids がすべて今いることを確かめる。
// 居ない利用者がいれば、欄 audience.userIds の 400 の *Error を返す。
func checkSelectedUsers(ctx context.Context, q *sqlcgen.Queries, ids []uuid.UUID) error {
	found, err := q.ListAudienceUsersByIDs(ctx, toPgUUIDs(ids))
	if err != nil {
		return fmt.Errorf("選んだ利用者を読めません: %w", err)
	}
	if len(found) != len(ids) {
		return invalidInput(map[string][]string{"audience.userIds": {msgSelectedUserMissing}})
	}
	return nil
}

// wakeDispatcher は、Dispatcher を起こす合図を、受け取りを待たずに置く。
// Dispatcher がまだ受け取っていない合図があって置けないときは、新しい合図を捨てる。
func (s *Service) wakeDispatcher() {
	select {
	case s.wake <- struct{}{}:
	default:
	}
}

func uniqueIDs(ids []uuid.UUID) []uuid.UUID {
	seen := make(map[uuid.UUID]bool, len(ids))
	out := make([]uuid.UUID, 0, len(ids))
	for _, id := range ids {
		if !seen[id] {
			seen[id] = true
			out = append(out, id)
		}
	}
	return out
}

func toPgUUID(id uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: id, Valid: true}
}

func toPgUUIDs(ids []uuid.UUID) []pgtype.UUID {
	out := make([]pgtype.UUID, len(ids))
	for i, id := range ids {
		out[i] = toPgUUID(id)
	}
	return out
}

// toTimestamp は、日時を、表の時差の無い日時の列に書く日本の時刻の見た目にし、マイクロ秒に四捨五入する。
// pgx は、マイクロ秒より細かい桁を切り捨てて書くためである。
func toTimestamp(t time.Time) pgtype.Timestamp {
	return pgtype.Timestamp{Time: t.In(japanZone).Round(time.Microsecond), Valid: true}
}
