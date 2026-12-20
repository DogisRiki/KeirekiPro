package announcement

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
)

// noticeYear は、お知らせのテストが今日とする日の年である。noticeWindowFor が下位テストごとに1年ずつ進めるので、
// 前の下位テストとほかのテストのお知らせは、表示を終える日を過ぎて、下位テストの結果に混ざらない。
var noticeYear = 2030

// noticeWindow は、お知らせの下位テストが使う、今日の時刻と表示を終える日である。
type noticeWindow struct {
	// Today は、今日の日本時間の 8:00 である。お知らせを読む Service の今の時刻にする。
	// 協定世界時ではまだ前の日なので、今日の日付を日本時間で決めていることも確かめられる。
	Today time.Time
	// Until は、今日より後の、表示を終える日である。
	Until time.Time
}

// nextNoticeWindow は、前の下位テストより1年後の今日と表示を終える日を返す。
func nextNoticeWindow() noticeWindow {
	noticeYear++
	return noticeWindow{
		Today: time.Date(noticeYear, 6, 15, 8, 0, 0, 0, japanZone),
		Until: time.Date(noticeYear, 6, 30, 0, 0, 0, 0, time.UTC),
	}
}

// day は、今日から days 日あとの日付を、表示を終える日の形で返す。
func (w noticeWindow) day(days int) time.Time {
	return time.Date(w.Today.Year(), w.Today.Month(), w.Today.Day()+days, 0, 0, 0, 0, time.UTC)
}

// service は、今の時刻を w.Today にした、お知らせを読む Service を返す。
func (w noticeWindow) service() *Service {
	return New(Deps{Pool: testPool, Catalog: testCatalog(), Now: fixedNow(w.Today)})
}

// noticeInput は、表示を終える日を until にし、題名と本文に差し込みの文字列を入れた、送る手段 channel の入力を返す。
// users を渡せば送り先を選んだ利用者に、渡さなければ全員にする。メールは重要でない連絡にする。
func noticeInput(channel Channel, until time.Time, users ...testUser) Input {
	in := selectedInput(ChannelBoth, users...)
	if len(users) == 0 {
		in.Audience = AudienceInput{Type: AudienceAll}
	}
	in.Channel = channel
	in.Notice.Title = "{{ユーザー名}} 様へのお知らせ"
	in.Notice.Body = "{{ユーザー名}} 様\nサービスのお知らせです。"
	in.Notice.DisplayUntil = until
	if channel == ChannelNotice {
		in.Mail = nil
	}
	return in
}

// mailOnlyNotifyInput は、送り先が全員の「メールだけ」の送信で、メールを送れない人にお知らせも出す入力を返す。
func mailOnlyNotifyInput(until time.Time) Input {
	in := noticeInput(ChannelMail, until)
	in.NotifyUndeliverable = true
	return in
}

// startNotice は、入力 in の送信を作り、予約の日時の minute 分あとに送り始め、送信の ID を返す。
// 送り始めた日時が送った日になる。メールは送らず、残った queued の宛先の行は unknown にする。
func startNotice(t *testing.T, in Input, minute int) uuid.UUID {
	t.Helper()
	id := createAnnouncement(t, in)
	d, _ := dispatcherAt(t, scheduledAt.Add(time.Duration(minute)*time.Minute))
	startDispatcher(t, d)
	clearQueued(t)
	return id
}

// scheduledNotice は、送り先が全員で、表示を終える日を until にしたお知らせを、予約の日時の1時間あとに予約し、
// 送信の ID を返す。テストが終わると、ほかのテストの送り始めで送らないように取り消す。
func scheduledNotice(t *testing.T, until time.Time) uuid.UUID {
	t.Helper()
	in := noticeInput(ChannelNotice, until)
	at := scheduledAt.Add(time.Hour)
	in.ScheduledAt = &at
	id, admin := createAnnouncement(t, in), dispatchAdmin(t)
	t.Cleanup(func() {
		if err := composeService().Cancel(context.Background(), admin, id); err != nil {
			t.Errorf("予約を取り消せません: %v", err)
		}
	})
	return id
}

// summaryIDs は、お知らせの一覧の行の ID を並べる。
func summaryIDs(items []NoticeSummary) []uuid.UUID {
	ids := make([]uuid.UUID, len(items))
	for i, it := range items {
		ids[i] = it.ID
	}
	return ids
}

// noticeIDs は、お知らせの ID を並べる。
func noticeIDs(items []Notice) []uuid.UUID {
	ids := make([]uuid.UUID, len(items))
	for i, it := range items {
		ids[i] = it.ID
	}
	return ids
}

// listNotices は、s で利用者 u のお知らせの一覧の page 番目を、size 件ずつで読む。誤りがあればテストを止める。
func listNotices(t *testing.T, s *Service, u testUser, page, size int) NoticePage {
	t.Helper()
	p, err := s.ListNotices(t.Context(), u.ID, page, size)
	if err != nil {
		t.Fatalf("ListNotices: %v", err)
	}
	return p
}

// unreadCount は、s で利用者 u の読んでいないお知らせの数を読む。誤りがあればテストを止める。
func unreadCount(t *testing.T, s *Service, u testUser) int {
	t.Helper()
	n, err := s.UnreadNoticeCount(t.Context(), u.ID)
	if err != nil {
		t.Fatalf("UnreadNoticeCount: %v", err)
	}
	return n
}

// publicNotices は、s でログインしていない人のお知らせを読む。誤りがあればテストを止める。
func publicNotices(t *testing.T, s *Service) []Notice {
	t.Helper()
	items, err := s.PublicNotices(t.Context())
	if err != nil {
		t.Fatalf("PublicNotices: %v", err)
	}
	return items
}

// markRead は、s で利用者 u がお知らせ id を読んだ記録を残す。誤りがあればテストを止める。
func markRead(t *testing.T, s *Service, u testUser, id uuid.UUID) {
	t.Helper()
	if err := s.MarkNoticeRead(t.Context(), u.ID, id); err != nil {
		t.Fatalf("MarkNoticeRead: %v", err)
	}
}

// readRows は、利用者 u がお知らせ id を読んだ記録の行の数を返す。
func readRows(t *testing.T, u testUser, id uuid.UUID) int {
	t.Helper()
	var n int
	if err := testPool.QueryRow(context.Background(),
		"SELECT count(*) FROM notice_reads WHERE announcement_id = $1 AND user_id = $2", id, u.ID).Scan(&n); err != nil {
		t.Fatalf("読んだ記録を数えられません: %v", err)
	}
	return n
}

// assertNoticeNotFound は、err がお知らせの見つからない 404 の *Error かを確かめる。
func assertNoticeNotFound(t *testing.T, err error) {
	t.Helper()
	var e *Error
	if !errors.As(err, &e) || e.Status != 404 || e.Message != msgNoticeNotFound || e.Errors == nil {
		t.Errorf("誤り = %v, want 404 の %q", err, msgNoticeNotFound)
	}
}

// 利用者のお知らせとログインしていない人のお知らせを、要件10と要件3の受入基準6、要件4の受入基準5、
// 要件5の受入基準2と5、要件9の受入基準2、要件12の受入基準1のとおりに選んで返すことを確かめる。
func TestNotice(t *testing.T) {
	ctx := context.Background()

	t.Run("読んでいない数を数える", func(t *testing.T) {
		w := nextNoticeWindow()
		s := w.service()
		u, other := makeUser(t, userSpec{}), makeUser(t, userSpec{})
		if got := unreadCount(t, s, u); got != 0 {
			t.Fatalf("お知らせを送る前の読んでいない数 = %d, want 0", got)
		}
		mine := startNotice(t, noticeInput(ChannelNotice, w.Until, u), 1)
		all := startNotice(t, noticeInput(ChannelBoth, w.Until), 2)
		startNotice(t, noticeInput(ChannelNotice, w.Until, other), 3)
		if got := unreadCount(t, s, u); got != 2 {
			t.Errorf("読んでいない数 = %d, want 2(自分宛てと全員宛て)", got)
		}
		markRead(t, s, u, mine)
		if got := unreadCount(t, s, u); got != 1 {
			t.Errorf("1つ読んだあとの読んでいない数 = %d, want 1", got)
		}
		markRead(t, s, u, mine)
		if got := unreadCount(t, s, u); got != 1 {
			t.Errorf("同じお知らせを2回読んだあとの読んでいない数 = %d, want 1", got)
		}
		if got := readRows(t, u, mine); got != 1 {
			t.Errorf("同じお知らせを2回読んだあとの読んだ記録 = %d 行, want 1", got)
		}
		markRead(t, s, u, all)
		if got := unreadCount(t, s, u); got != 0 {
			t.Errorf("すべて読んだあとの読んでいない数 = %d, want 0", got)
		}
		if got := unreadCount(t, s, other); got != 2 {
			t.Errorf("ほかの利用者の読んでいない数 = %d, want 2(ほかの利用者が読んでも変わらない)", got)
		}
	})

	t.Run("自分宛てのお知らせを新しい順に、題名と送った日と用途と既読で返す", func(t *testing.T) {
		w := nextNoticeWindow()
		s := w.service()
		u, other := makeUser(t, userSpec{Username: "山田"}), makeUser(t, userSpec{})
		first := startNotice(t, noticeInput(ChannelNotice, w.Until, u), 1)
		second := startNotice(t, noticeInput(ChannelNotice, w.Until), 2)
		startNotice(t, noticeInput(ChannelNotice, w.Until, other), 3)
		third := startNotice(t, noticeInput(ChannelBoth, w.Until, u), 4)
		markRead(t, s, u, first)
		markRead(t, s, other, second)

		p := listNotices(t, s, u, 0, 20)
		if want := []uuid.UUID{third, second, first}; !slices.Equal(summaryIDs(p.Items), want) || p.Total != 3 {
			t.Fatalf("一覧 = %v(全体 %d 件), want %v(全体 3 件)", summaryIDs(p.Items), p.Total, want)
		}
		wantSent := []time.Time{scheduledAt.Add(4 * time.Minute), scheduledAt.Add(2 * time.Minute), scheduledAt.Add(time.Minute)}
		wantRead := []bool{false, false, true}
		for i, it := range p.Items {
			if it.Title != "山田 様へのお知らせ" {
				t.Errorf("%d 件目の題名 = %q, want %q", i+1, it.Title, "山田 様へのお知らせ")
			}
			if !it.SentAt.Equal(wantSent[i]) {
				t.Errorf("%d 件目の送った日 = %v, want %v", i+1, it.SentAt, wantSent[i])
			}
			if it.Purpose != (Purpose{Code: "service_end", Label: "サービス終了のお知らせ"}) {
				t.Errorf("%d 件目の用途 = %+v, want service_end の用途", i+1, it.Purpose)
			}
			if it.Read != wantRead[i] {
				t.Errorf("%d 件目の既読 = %t, want %t", i+1, it.Read, wantRead[i])
			}
		}

		if p := listNotices(t, s, u, 0, 2); !slices.Equal(summaryIDs(p.Items), []uuid.UUID{third, second}) || p.Total != 3 {
			t.Errorf("2件ずつの1ページ目 = %v(全体 %d 件), want [%v %v](全体 3 件)", summaryIDs(p.Items), p.Total, third, second)
		}
		if p := listNotices(t, s, u, 1, 2); !slices.Equal(summaryIDs(p.Items), []uuid.UUID{first}) || p.Total != 3 {
			t.Errorf("2件ずつの2ページ目 = %v(全体 %d 件), want [%v](全体 3 件)", summaryIDs(p.Items), p.Total, first)
		}
	})

	t.Run("中身を読んでも既読にならず、既読の記録で既読になる", func(t *testing.T) {
		w := nextNoticeWindow()
		s := w.service()
		u := makeUser(t, userSpec{Username: "鈴木"})
		id := startNotice(t, noticeInput(ChannelNotice, w.Until, u), 1)

		n, err := s.GetNotice(t.Context(), u.ID, id)
		if err != nil {
			t.Fatalf("GetNotice: %v", err)
		}
		want := Notice{
			ID: id, Title: "鈴木 様へのお知らせ", Body: "鈴木 様\nサービスのお知らせです。",
			SentAt: scheduledAt.Add(time.Minute), Purpose: Purpose{Code: "service_end", Label: "サービス終了のお知らせ"},
		}
		if n.ID != want.ID || n.Title != want.Title || n.Body != want.Body || !n.SentAt.Equal(want.SentAt) || n.Purpose != want.Purpose {
			t.Errorf("お知らせの中身 = %+v, want %+v", n, want)
		}
		if p := listNotices(t, s, u, 0, 20); len(p.Items) != 1 || p.Items[0].Read {
			t.Errorf("中身を読んだあとの一覧 = %+v, want 既読でない1件", p.Items)
		}
		if got := unreadCount(t, s, u); got != 1 {
			t.Errorf("中身を読んだあとの読んでいない数 = %d, want 1", got)
		}
		if got := readRows(t, u, id); got != 0 {
			t.Errorf("中身を読んだあとの読んだ記録 = %d 行, want 0", got)
		}

		markRead(t, s, u, id)
		var readAt pgtype.Timestamp
		if err := testPool.QueryRow(ctx, "SELECT read_at FROM notice_reads WHERE announcement_id = $1 AND user_id = $2", id, u.ID).
			Scan(&readAt); err != nil {
			t.Fatalf("読んだ記録を読めません: %v", err)
		}
		if got := jstTime(readAt); !got.Equal(w.Today) {
			t.Errorf("読んだ日時 = %v, want %v", got, w.Today)
		}
		if p := listNotices(t, s, u, 0, 20); len(p.Items) != 1 || !p.Items[0].Read {
			t.Errorf("既読の記録のあとの一覧 = %+v, want 既読の1件", p.Items)
		}
		if got := unreadCount(t, s, u); got != 0 {
			t.Errorf("既読の記録のあとの読んでいない数 = %d, want 0", got)
		}
	})

	t.Run("表示を終える日を過ぎたものと取り下げたものを一覧と数とログインしていない人のお知らせから外す", func(t *testing.T) {
		w := nextNoticeWindow()
		s := w.service()
		u := makeUser(t, userSpec{})
		live := startNotice(t, noticeInput(ChannelNotice, w.Until), 1)
		lastDay := startNotice(t, noticeInput(ChannelNotice, w.day(0)), 2)
		startNotice(t, noticeInput(ChannelNotice, w.day(-1)), 3)
		withdrawn := startNotice(t, noticeInput(ChannelNotice, w.Until), 4)
		if err := composeService().WithdrawNotice(t.Context(), dispatchAdmin(t), withdrawn); err != nil {
			t.Fatalf("WithdrawNotice: %v", err)
		}
		skipped := startNotice(t, noticeInput(ChannelNotice, w.Until), 5)
		if _, err := testPool.Exec(ctx, "UPDATE announcements SET notice_skipped_expired = TRUE WHERE id = $1", skipped); err != nil {
			t.Fatalf("notice_skipped_expired を真にできません: %v", err)
		}

		want := []uuid.UUID{lastDay, live}
		if p := listNotices(t, s, u, 0, 20); !slices.Equal(summaryIDs(p.Items), want) || p.Total != 2 {
			t.Errorf("一覧 = %v(全体 %d 件), want %v(全体 2 件)", summaryIDs(p.Items), p.Total, want)
		}
		if got := unreadCount(t, s, u); got != 2 {
			t.Errorf("読んでいない数 = %d, want 2", got)
		}
		if got := noticeIDs(publicNotices(t, s)); !slices.Equal(got, want) {
			t.Errorf("ログインしていない人のお知らせ = %v, want %v", got, want)
		}
	})

	t.Run("ログインしていない人のお知らせは全員宛てだけを started_at の新しい順に返す", func(t *testing.T) {
		w := nextNoticeWindow()
		s := w.service()
		u := makeUser(t, userSpec{})
		notice := startNotice(t, noticeInput(ChannelNotice, w.Until), 1)
		both := startNotice(t, noticeInput(ChannelBoth, w.Until), 2)
		selected := startNotice(t, noticeInput(ChannelNotice, w.Until, u), 3)
		filtered := noticeInput(ChannelNotice, w.Until)
		filtered.Audience = AudienceInput{Type: AudienceFilter, FilterKey: testFilterAdmin}
		startNotice(t, filtered, 4)
		scheduledNotice(t, w.Until)

		got := publicNotices(t, s)
		if want := []uuid.UUID{both, notice}; !slices.Equal(noticeIDs(got), want) {
			t.Fatalf("ログインしていない人のお知らせ = %v, want %v", noticeIDs(got), want)
		}
		for i, n := range got {
			if wantSent := scheduledAt.Add(time.Duration(2-i) * time.Minute); !n.SentAt.Equal(wantSent) {
				t.Errorf("%d 件目の送った日 = %v, want %v", i+1, n.SentAt, wantSent)
			}
			if n.Body != "ご利用者 様\nサービスのお知らせです。" || n.Purpose.Code != "service_end" {
				t.Errorf("%d 件目の本文と用途 = (%q, %+v), want 差し込んだ本文と service_end", i+1, n.Body, n.Purpose)
			}
		}
		list := listNotices(t, s, u, 0, 20)
		if want := []uuid.UUID{selected, both, notice}; !slices.Equal(summaryIDs(list.Items), want) || list.Total != 3 {
			t.Errorf("利用者の一覧 = %v(全体 %d 件), want %v(全体 3 件。送り始めていないお知らせを出さない)", summaryIDs(list.Items), list.Total, want)
		}
		if got := unreadCount(t, s, u); got != 3 {
			t.Errorf("利用者の読んでいない数 = %d, want 3(送り始めていないお知らせを数えない)", got)
		}
		if got := readRows(t, u, notice); got != 0 {
			t.Errorf("ログインしていない人のお知らせを読んだあとの読んだ記録 = %d 行, want 0", got)
		}
	})

	t.Run("全員宛てのお知らせを送ったあとに登録した利用者にも出し、notifyUndeliverable のお知らせは出さない", func(t *testing.T) {
		w := nextNoticeWindow()
		s := w.service()
		before, deliverable := makeUser(t, userSpec{Unverified: true}), makeUser(t, userSpec{})
		all := startNotice(t, noticeInput(ChannelNotice, w.Until), 1)
		undeliverable := startNotice(t, mailOnlyNotifyInput(w.Until), 2)
		after := makeUser(t, userSpec{Unverified: true})

		if p := listNotices(t, s, after, 0, 20); !slices.Equal(summaryIDs(p.Items), []uuid.UUID{all}) || p.Total != 1 {
			t.Errorf("送ったあとに登録した利用者の一覧 = %v(全体 %d 件), want [%v]", summaryIDs(p.Items), p.Total, all)
		}
		if got := unreadCount(t, s, after); got != 1 {
			t.Errorf("送ったあとに登録した利用者の読んでいない数 = %d, want 1", got)
		}
		if want := []uuid.UUID{undeliverable, all}; !slices.Equal(summaryIDs(listNotices(t, s, before, 0, 20).Items), want) {
			t.Errorf("送る前からいたメールを送れない利用者の一覧 = %v, want %v",
				summaryIDs(listNotices(t, s, before, 0, 20).Items), want)
		}
		if got := summaryIDs(listNotices(t, s, deliverable, 0, 20).Items); !slices.Equal(got, []uuid.UUID{all}) {
			t.Errorf("メールを送れる利用者の一覧 = %v, want [%v]", got, all)
		}
	})

	t.Run("notifyUndeliverable のお知らせをログインしていない人に出さない", func(t *testing.T) {
		w := nextNoticeWindow()
		s := w.service()
		u := makeUser(t, userSpec{Unverified: true})
		undeliverable := startNotice(t, mailOnlyNotifyInput(w.Until), 1)
		if got := summaryIDs(listNotices(t, s, u, 0, 20).Items); !slices.Equal(got, []uuid.UUID{undeliverable}) {
			t.Fatalf("メールを送れない利用者の一覧 = %v, want [%v]", got, undeliverable)
		}
		if got := publicNotices(t, s); len(got) != 0 {
			t.Errorf("ログインしていない人のお知らせ = %v, want 空", noticeIDs(got))
		}
	})

	t.Run("利用者には名前を入れ、ログインしていない人には「ご利用者」を入れる", func(t *testing.T) {
		w := nextNoticeWindow()
		s := w.service()
		named, unnamed := makeUser(t, userSpec{Username: "佐藤"}), makeUser(t, userSpec{})
		if _, err := testPool.Exec(ctx, "UPDATE users SET username = NULL WHERE id = $1", unnamed.ID); err != nil {
			t.Fatalf("名前を消せません: %v", err)
		}
		id := startNotice(t, noticeInput(ChannelNotice, w.Until), 1)

		for _, tc := range []struct {
			user testUser
			name string
		}{{named, "佐藤"}, {unnamed, "ご利用者"}} {
			p := listNotices(t, s, tc.user, 0, 20)
			if wantTitle := tc.name + " 様へのお知らせ"; len(p.Items) != 1 || p.Items[0].Title != wantTitle {
				t.Errorf("%s の一覧 = %+v, want 題名 %q の1件", tc.name, p.Items, wantTitle)
			}
			n, err := s.GetNotice(t.Context(), tc.user.ID, id)
			if err != nil {
				t.Fatalf("GetNotice: %v", err)
			}
			if n.Title != tc.name+" 様へのお知らせ" || n.Body != tc.name+" 様\nサービスのお知らせです。" {
				t.Errorf("%s の中身 = (%q, %q), want 名前を差し込んだ題名と本文", tc.name, n.Title, n.Body)
			}
		}
		if p := listNotices(t, s, testUser{ID: uuid.New()}, 0, 20); len(p.Items) != 1 || p.Items[0].Title != "ご利用者 様へのお知らせ" {
			t.Errorf("利用者の行が無いときの一覧 = %+v, want 「ご利用者」を差し込んだ1件", p.Items)
		}
		got := publicNotices(t, s)
		if len(got) != 1 || got[0].Title != "ご利用者 様へのお知らせ" || got[0].Body != "ご利用者 様\nサービスのお知らせです。" {
			t.Errorf("ログインしていない人のお知らせ = %+v, want 「ご利用者」を差し込んだ1件", got)
		}
	})

	t.Run("受信を止めた利用者にもお知らせを出す", func(t *testing.T) {
		w := nextNoticeWindow()
		s := w.service()
		u := makeUser(t, userSpec{OptedOut: true})
		id := startNotice(t, noticeInput(ChannelBoth, w.Until, u), 1)
		if rows := recipientRows(t, id); len(rows) != 1 || rows[0].Reason != string(ReasonOptedOut) || !rows[0].NoticeTarget {
			t.Fatalf("宛先の行 = %+v, want 受信を止めた理由でお知らせを出す1行", rows)
		}
		if got := summaryIDs(listNotices(t, s, u, 0, 20).Items); !slices.Equal(got, []uuid.UUID{id}) {
			t.Errorf("受信を止めた利用者の一覧 = %v, want [%v]", got, id)
		}
		if got := unreadCount(t, s, u); got != 1 {
			t.Errorf("受信を止めた利用者の読んでいない数 = %d, want 1", got)
		}
		if _, err := s.GetNotice(t.Context(), u.ID, id); err != nil {
			t.Errorf("受信を止めた利用者の GetNotice: %v", err)
		}
	})

	t.Run("自分宛てでないお知らせと、取り下げたお知らせと、表示を終える日を過ぎたお知らせの中身は、見つからない誤りを返す", func(t *testing.T) {
		w := nextNoticeWindow()
		s := w.service()
		u, other := makeUser(t, userSpec{}), makeUser(t, userSpec{})
		othersOnly := startNotice(t, noticeInput(ChannelNotice, w.Until, other), 1)
		withdrawn := startNotice(t, noticeInput(ChannelNotice, w.Until, u), 2)
		if err := composeService().WithdrawNotice(t.Context(), dispatchAdmin(t), withdrawn); err != nil {
			t.Fatalf("WithdrawNotice: %v", err)
		}
		expired := startNotice(t, noticeInput(ChannelNotice, w.day(-1), u), 3)
		scheduled := scheduledNotice(t, w.Until)

		for _, tc := range []struct {
			name string
			id   uuid.UUID
		}{
			{"自分宛てでない", othersOnly},
			{"取り下げた", withdrawn},
			{"表示を終える日を過ぎた", expired},
			{"送り始めていない", scheduled},
			{"無い", uuid.New()},
		} {
			t.Run(tc.name, func(t *testing.T) {
				_, err := s.GetNotice(t.Context(), u.ID, tc.id)
				assertNoticeNotFound(t, err)
				assertNoticeNotFound(t, s.MarkNoticeRead(t.Context(), u.ID, tc.id))
				if got := readRows(t, u, tc.id); got != 0 {
					t.Errorf("読んだ記録 = %d 行, want 0", got)
				}
			})
		}
		if _, err := s.GetNotice(t.Context(), other.ID, othersOnly); err != nil {
			t.Errorf("宛先の利用者の GetNotice: %v", err)
		}
	})

	t.Run("テストのための用途がお知らせの一覧に出る", func(t *testing.T) {
		w := nextNoticeWindow()
		s := w.service()
		u := makeUser(t, userSpec{})
		in := noticeInput(ChannelNotice, w.Until)
		in.Purpose = testPurposeCode
		id := startNotice(t, in, 1)

		want := Purpose{Code: testPurposeCode, Label: "テストの用途"}
		if p := listNotices(t, s, u, 0, 20); len(p.Items) != 1 || p.Items[0].ID != id || p.Items[0].Purpose != want {
			t.Errorf("一覧 = %+v, want 用途 %+v の1件", p.Items, want)
		}
		if n, err := s.GetNotice(t.Context(), u.ID, id); err != nil || n.Purpose != want {
			t.Errorf("GetNotice の用途 = %+v(誤り %v), want %+v", n.Purpose, err, want)
		}
		if got := publicNotices(t, s); len(got) != 1 || got[0].Purpose != want {
			t.Errorf("ログインしていない人のお知らせ = %+v, want 用途 %+v の1件", got, want)
		}

		withoutTestPurpose := New(Deps{Pool: testPool, Catalog: DefaultCatalog(), Now: fixedNow(w.Today)})
		removed := Purpose{Code: testPurposeCode, Label: testPurposeCode}
		if p := listNotices(t, withoutTestPurpose, u, 0, 20); len(p.Items) != 1 || p.Items[0].Purpose != removed {
			t.Errorf("一覧から用途を消したあとの一覧 = %+v, want 用途 %+v の1件", p.Items, removed)
		}
	})
}
