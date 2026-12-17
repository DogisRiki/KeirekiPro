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

// defaultSendRate は、設定の SendRatePerSecond が0以下のときの、1秒に送るメールの数である。
const defaultSendRate = 2

// sendTimeout は、SES の1回の呼び出しを打ち切る時間である。止める合図とは別に数える。
const sendTimeout = 10 * time.Second

// rateRetryWait は、SES が速さの上限を返したときに、同じ宛先に送り直すまで待つ時間である。
const rateRetryWait = time.Second

// dailyQuotaWait は、SES が1日の上限を返したときに、メールを送るのを休む時間である。
const dailyQuotaWait = time.Hour

// Dispatcher は、予約の日時を過ぎた送信を送り始め、宛先の行の状態を進める。
// 送る処理の勧告ロックを取った1つのタスクだけが動く。ロックは借りた1つの接続に付き、止めるまで持ち続ける。
// Run を動かす goroutine だけが Dispatcher の値を使う。
type Dispatcher struct {
	deps Deps
	// wake は、Service が置く、Dispatcher を起こす合図である。
	wake <-chan struct{}
	// conn は、送る処理の勧告ロックを持つ接続である。ロックを持っていなければ nil である。
	conn *pgxpool.Conn
	// tick は、Run の PollInterval ごとの合図である。メールを送っているあいだも、この合図で送り始めの処理を行う。
	tick <-chan time.Time
	// lastSent は、最後に Mailer を呼び終えた時刻である。次の1通は、この時刻から 1 / SendRatePerSecond 秒の間を空ける。
	lastSent time.Time
	// pausedUntil は、SES が1日の上限を返したあと、メールを送るのを休む終わりの時刻である。
	pausedUntil time.Time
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
	d.tick = ticker.C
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
// 予約の日時を過ぎた送信を送り始めてから、queued の宛先にメールを1通ずつ送る。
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
	if err := d.sendQueued(ctx); err != nil {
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

// sendQueued は、queued の宛先の行がなくなるまで、1通ずつ、1 / SendRatePerSecond 秒の間を空けてメールを送る。
// 止める合図を受けたとき、1日の上限で休んでいるとき、どの宛先にも送れないときは、残りを次の回に回す。
// 送っているあいだも、PollInterval ごとの合図と起こす合図で、予約の日時を過ぎた送信を送り始める。
func (d *Dispatcher) sendQueued(ctx context.Context) error {
	rate := d.deps.Settings.SendRatePerSecond
	if rate <= 0 {
		rate = defaultSendRate
	}
	gap := time.Second / time.Duration(rate)
	q := sqlcgen.New(d.conn)
	for ctx.Err() == nil && !d.deps.Now().Before(d.pausedUntil) {
		select {
		case <-d.tick:
			if err := d.startDue(ctx); err != nil {
				return err
			}
		case <-d.wake:
			if err := d.startDue(ctx); err != nil {
				return err
			}
		default:
		}
		if !sleepUntil(ctx, d.lastSent.Add(gap)) {
			return nil
		}
		next, err := q.NextQueuedRecipient(ctx)
		if errors.Is(err, pgx.ErrNoRows) {
			return d.finishDrained(ctx)
		}
		if err != nil {
			return fmt.Errorf("次に送る宛先の行を読めません: %w", err)
		}
		more, err := d.sendOne(ctx, q, next)
		if err != nil {
			return err
		}
		if err := d.finishDrained(context.WithoutCancel(ctx)); err != nil {
			return err
		}
		if !more {
			return nil
		}
	}
	return nil
}

// sendOne は、宛先の行 next にメールを1通送り、結果で行を変える。宛先の利用者が退会していたら、または確認を済ませた
// メールアドレスが無くなっていたら、送らずに not_sent にする。続けて次の宛先に送ってよければ真を返す。
// 行を sending にしたあとは、止める合図を受けても、SES の呼び出しと行の更新を終えてから戻る。
func (d *Dispatcher) sendOne(ctx context.Context, q *sqlcgen.Queries, next sqlcgen.NextQueuedRecipientRow) (bool, error) {
	var reason NotSentReason
	switch {
	case !next.UserID.Valid:
		reason = ReasonWithdrawn
	case next.Email.String == "" || !next.EmailVerifiedAt.Valid:
		reason = ReasonNoVerifiedEmail
	}
	if reason != "" {
		if _, err := q.MarkRecipientNotSent(ctx, sqlcgen.MarkRecipientNotSentParams{
			Reason: pgtype.Text{String: string(reason), Valid: true}, Now: toTimestamp(d.deps.Now()), ID: next.ID,
		}); err != nil {
			return false, fmt.Errorf("宛先の行を not_sent にできません: %w", err)
		}
		return true, nil
	}
	n, err := q.MarkRecipientSending(ctx, sqlcgen.MarkRecipientSendingParams{Now: toTimestamp(d.deps.Now()), ID: next.ID})
	if err != nil {
		return false, fmt.Errorf("宛先の行を sending にできません: %w", err)
	}
	if n == 0 {
		return true, nil
	}
	rcpt := Recipient{UserID: uuid.UUID(next.UserID.Bytes), Username: next.Username.String, Email: next.Email.String}
	r := NewRenderer(d.deps.Catalog)
	msg := Message{
		To:                   rcpt.Email,
		Subject:              r.Render(next.MailSubject.String, &rcpt),
		Body:                 r.Render(next.MailBody.String, &rcpt) + MailFooter(next.Important.Bool, d.deps.FrontendBaseURL),
		ConfigurationSetName: d.deps.Settings.ConfigurationSetName,
		Tags: []Tag{
			{Name: "kp_announcement_id", Value: uuid.UUID(next.AnnouncementID.Bytes).String()},
			{Name: "kp_recipient_id", Value: uuid.UUID(next.ID.Bytes).String()},
		},
	}
	busy := context.WithoutCancel(ctx)
	for {
		messageID, err := d.send(busy, msg)
		switch {
		case err == nil:
			if err := q.MarkRecipientAccepted(busy, sqlcgen.MarkRecipientAcceptedParams{
				SesMessageID: pgtype.Text{String: messageID, Valid: true}, Now: toTimestamp(d.deps.Now()), ID: next.ID,
			}); err != nil {
				return false, fmt.Errorf("宛先の行に SES のメッセージの ID を記録できません: %w", err)
			}
			return true, nil
		case errors.Is(err, ErrRateExceeded):
			// SES は受け取っていないので、1秒待って同じ宛先に送り直しても2通にならない。
			if !sleepUntil(ctx, time.Now().Add(rateRetryWait)) {
				return false, d.setSendingStatus(busy, next.ID, MailQueued)
			}
		case errors.Is(err, ErrDailyQuotaExceeded):
			d.pausedUntil = d.deps.Now().Add(dailyQuotaWait)
			return false, d.setSendingStatus(busy, next.ID, MailQueued)
		case errors.Is(err, ErrRecipientRejected):
			return true, d.setSendingStatus(busy, next.ID, MailFailed)
		case errors.Is(err, ErrSendBlocked):
			d.deps.Logger.LogAttrs(ctx, slog.LevelError, "announcement_send_blocked", logging.ErrorAttr(err, nil))
			return false, d.setSendingStatus(busy, next.ID, MailQueued)
		default:
			// 時間切れ、通信の誤り、5xx では、SES が受け取ったかが分からないので、送り直さない。
			return true, d.setSendingStatus(busy, next.ID, MailUnknown)
		}
	}
}

// send は、メール msg を、10秒の時間切れで打ち切る Mailer で1通送り、Mailer を呼び終えた時刻を残す。
func (d *Dispatcher) send(ctx context.Context, msg Message) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, sendTimeout)
	defer cancel()
	messageID, err := d.deps.Mailer.Send(ctx, msg)
	d.lastSent = time.Now()
	return messageID, err
}

// setSendingStatus は、sending の宛先の行 id を status にする。
func (d *Dispatcher) setSendingStatus(ctx context.Context, id pgtype.UUID, status MailStatus) error {
	if _, err := sqlcgen.New(d.conn).SetSendingRecipientStatus(ctx, sqlcgen.SetSendingRecipientStatusParams{
		MailStatus: pgtype.Text{String: string(status), Valid: true}, Now: toTimestamp(d.deps.Now()), ID: id,
	}); err != nil {
		return fmt.Errorf("宛先の行を %s にできません: %w", status, err)
	}
	return nil
}

// finishDrained は、queued と sending の宛先の行が無くなった送信を、送り終えた状態にする。
func (d *Dispatcher) finishDrained(ctx context.Context) error {
	if _, err := sqlcgen.New(d.conn).FinishDrainedAnnouncements(ctx, toTimestamp(d.deps.Now())); err != nil {
		return fmt.Errorf("送信を送り終えた状態にできません: %w", err)
	}
	return nil
}

// sleepUntil は、時刻 t まで待つ。待っているあいだに ctx が終わったら偽を返す。
func sleepUntil(ctx context.Context, t time.Time) bool {
	wait := time.Until(t)
	if wait <= 0 {
		return ctx.Err() == nil
	}
	timer := time.NewTimer(wait)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return false
	case <-timer.C:
		return true
	}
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
