package announcement

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/logging"
)

// defaultPollInterval は、設定の PollInterval が0以下のときの、送る処理の間隔である。
const defaultPollInterval = 60 * time.Second

// releaseTimeout は、止めるときと誤りのあとに、ロックを返して接続を閉じるのを待つ時間である。
const releaseTimeout = 5 * time.Second

// Dispatcher は、予約の日時を過ぎた送信を送り始め、宛先の行の状態を進める。
// 送る処理の勧告ロックを取った1つのタスクだけが動く。ロックは借りた1つの接続に付き、止めるまで持ち続ける。
// Run を動かす goroutine だけが Dispatcher の値を使う。
type Dispatcher struct {
	deps Deps
	// wake は、Service が置く、Dispatcher を起こす合図である。
	wake <-chan struct{}
	// conn は、送る処理の勧告ロックを持つ接続である。ロックを持っていなければ nil である。
	conn *pgxpool.Conn
}

// NewDispatcher は、Service s の部品の束と、s が置く起こす合図を使う Dispatcher を作る。
func NewDispatcher(s *Service) *Dispatcher {
	return &Dispatcher{deps: s.deps, wake: s.wake}
}

// Run は、ctx が終わるまで、起動の直後と、設定の PollInterval ごとと、起こす合図を受けたときに、送る処理を1回ずつ動かす。
// 処理の誤りは ERROR のログに書き、次の回で続ける。ctx が終わると、ロックを返してから戻る。
func (d *Dispatcher) Run(ctx context.Context) {
	interval := d.deps.Settings.PollInterval
	if interval <= 0 {
		interval = defaultPollInterval
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	defer d.release()
	for {
		if err := d.runOnce(ctx); err != nil && ctx.Err() == nil {
			d.deps.Logger.LogAttrs(ctx, slog.LevelError, "announcement_dispatch_failed", logging.ErrorAttr(err, nil))
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		case <-d.wake:
		}
	}
}

// runOnce は、送る処理を1回動かす。ロックを持っていなければ取りに行き、ほかのタスクが持っていれば何もしない。
// データベースの誤りのときは、接続を閉じてロックを放し、誤りを返す。次の回でロックを取り直す。
func (d *Dispatcher) runOnce(ctx context.Context) error {
	if d.conn == nil {
		got, err := d.acquire(ctx)
		if err != nil || !got {
			return err
		}
	}
	if err := d.startDue(ctx); err != nil {
		d.drop()
		return err
	}
	return nil
}

// acquire は、接続を1つ借りて送る処理の勧告ロックを取る。取れたら、送っている途中で止まり sending のまま残った
// 宛先の行を unknown にし、真を返す。ほかのタスクがロックを持っていれば、接続を返して偽を返す。
func (d *Dispatcher) acquire(ctx context.Context) (bool, error) {
	conn, err := d.deps.Pool.Acquire(ctx)
	if err != nil {
		return false, fmt.Errorf("送る処理の接続を借りられません: %w", err)
	}
	q := sqlcgen.New(conn)
	got, err := q.TryLockDispatcher(ctx)
	if err != nil {
		closeConn(conn)
		return false, fmt.Errorf("送る処理のロックを取れません: %w", err)
	}
	if !got {
		conn.Release()
		return false, nil
	}
	d.conn = conn
	if _, err := q.MarkInterruptedRecipientsUnknown(ctx, toTimestamp(d.deps.Now())); err != nil {
		d.drop()
		return false, fmt.Errorf("sending のまま残った宛先の行を unknown にできません: %w", err)
	}
	return true, nil
}

// startDue は、予約の日時を過ぎた送信を、予約の日時の古い順に1件ずつ、それぞれ1つのトランザクションで送り始める。
func (d *Dispatcher) startDue(ctx context.Context) error {
	now := d.deps.Now()
	ids, err := sqlcgen.New(d.conn).ListDueAnnouncementIDs(ctx, toTimestamp(now))
	if err != nil {
		return fmt.Errorf("予約の日時を過ぎた送信を読めません: %w", err)
	}
	for _, id := range ids {
		if err := pgx.BeginFunc(ctx, d.conn, func(tx pgx.Tx) error {
			return d.start(ctx, sqlcgen.New(tx), id, now)
		}); err != nil {
			return fmt.Errorf("送信を送り始められません: %w", err)
		}
	}
	return nil
}

// start は、送信 id を送っている途中にし、宛先の行を作る。予約が取り消されていれば何もしない。
// メールを含む送信では、送る宛先を queued、送らない宛先を not_sent と理由にする。表示を終える日を過ぎていれば、
// お知らせを出す宛先を作らない。queued の宛先の行が無い送信は、同じトランザクションで送り終えた状態にする。
func (d *Dispatcher) start(ctx context.Context, q *sqlcgen.Queries, id pgtype.UUID, now time.Time) error {
	y, m, day := now.In(japanZone).Date()
	row, err := q.StartAnnouncement(ctx, sqlcgen.StartAnnouncementParams{
		Now: toTimestamp(now), Today: pgtype.Date{Time: time.Date(y, m, day, 0, 0, 0, 0, time.UTC), Valid: true}, ID: id,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("送信の状態を変えられません: %w", err)
	}
	spec, err := audienceSpecOf(ctx, q, row)
	if err != nil {
		return err
	}
	channel := Channel(row.Channel)
	classified, err := Audience{Catalog: d.deps.Catalog}.Resolve(ctx, q, spec, row.Important.Bool, channel, row.NotifyUndeliverable)
	if err != nil {
		return fmt.Errorf("宛先を決められません: %w", err)
	}
	params := sqlcgen.InsertAnnouncementRecipientsParams{
		Ids:            make([]pgtype.UUID, len(classified)),
		AnnouncementID: id,
		UserIds:        make([]pgtype.UUID, len(classified)),
		MailStatuses:   make([]string, len(classified)),
		NotSentReasons: make([]string, len(classified)),
		NoticeTargets:  make([]bool, len(classified)),
		Now:            toTimestamp(now),
	}
	for i, c := range classified {
		// 行の ID は時刻の順に増える UUIDv7 にし、ID の順に送ると宛先を決めた順になるようにする。
		params.Ids[i] = toPgUUID(uuid.Must(uuid.NewV7()))
		params.UserIds[i] = pgtype.UUID{Bytes: c.Recipient.UserID, Valid: c.Recipient.UserID != uuid.Nil}
		switch {
		case channel == ChannelNotice:
		case c.SendMail:
			params.MailStatuses[i] = string(MailQueued)
		default:
			params.MailStatuses[i] = string(MailNotSent)
			params.NotSentReasons[i] = string(c.Reason)
		}
		params.NoticeTargets[i] = c.NoticeTarget && !row.NoticeSkippedExpired
	}
	if err := q.InsertAnnouncementRecipients(ctx, params); err != nil {
		return fmt.Errorf("宛先の行を作れません: %w", err)
	}
	if _, err := q.FinishAnnouncement(ctx, sqlcgen.FinishAnnouncementParams{Now: toTimestamp(now), ID: id}); err != nil {
		return fmt.Errorf("送信を送り終えた状態にできません: %w", err)
	}
	return nil
}

// audienceSpecOf は、送信の行 row から送り先の決め方を作る。選んだ利用者のうち退会した利用者は uuid.Nil にする。
func audienceSpecOf(ctx context.Context, q *sqlcgen.Queries, row sqlcgen.Announcement) (AudienceSpec, error) {
	spec := AudienceSpec{Kind: AudienceKind(row.Audience), FilterKey: row.FilterKey.String, FilterValue: row.FilterValue.String}
	if spec.Kind != AudienceSelected {
		return spec, nil
	}
	ids, err := q.ListAnnouncementSelectedUserIDs(ctx, row.ID)
	if err != nil {
		return AudienceSpec{}, fmt.Errorf("選んだ利用者を読めません: %w", err)
	}
	spec.SelectedUserIDs = toUUIDs(ids)
	return spec, nil
}

// release は、送る処理の勧告ロックを返し、接続を接続の束に戻す。ロックを返せなければ、接続を閉じてロックを放す。
func (d *Dispatcher) release() {
	if d.conn == nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), releaseTimeout)
	defer cancel()
	if _, err := sqlcgen.New(d.conn).UnlockDispatcher(ctx); err != nil {
		d.drop()
		return
	}
	d.conn.Release()
	d.conn = nil
}

// drop は、ロックを持つ接続を閉じて捨てる。接続が閉じると、PostgreSQL は勧告ロックを放す。
func (d *Dispatcher) drop() {
	if d.conn == nil {
		return
	}
	closeConn(d.conn)
	d.conn = nil
}

// closeConn は、借りた接続 conn を閉じてから返す。閉じた接続は、接続の束が捨てる。
func closeConn(conn *pgxpool.Conn) {
	ctx, cancel := context.WithTimeout(context.Background(), releaseTimeout)
	defer cancel()
	_ = conn.Conn().Close(ctx)
	conn.Release()
}
