package announcement

import (
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
)

// validNow は、入力の確認で使う今の時刻(日本時間の 2026-12-01 12:00)である。
var validNow = time.Date(2026, 12, 1, 3, 0, 0, 0, time.UTC)

func validInput() Input {
	return Input{
		Channel:  ChannelBoth,
		Purpose:  "service_end",
		Audience: AudienceInput{Type: AudienceAll},
		Mail:     &MailInput{Subject: "{{ユーザー名}} 様へのお知らせ", Body: "本文です。", Important: true},
		Notice:   &NoticeInput{Title: "お知らせ", Body: "本文です。", DisplayUntil: time.Date(2026, 12, 2, 11, 15, 0, 0, japanZone)},
	}
}

func validateFields(t *testing.T, in Input) map[string][]string {
	t.Helper()
	err := New(Deps{Catalog: testCatalog(), Now: fixedNow(validNow)}).validateInput(in)
	if err == nil {
		return nil
	}
	if err.Status != 400 || err.Message != messageInvalidInput {
		t.Fatalf("validateInput の誤り = %+v, want 入力の誤りの 400", err)
	}
	return err.Errors
}

func assertFields(t *testing.T, got map[string][]string, want ...string) {
	t.Helper()
	keys := make([]string, 0, len(got))
	for k := range got {
		keys = append(keys, k)
	}
	slices.Sort(keys)
	slices.Sort(want)
	if !slices.Equal(keys, want) {
		t.Errorf("誤りの欄 = %v, want %v", got, want)
	}
}

// 送信の入力を、欄の名前ごとに確かめることを確かめる。
func TestValidateInput(t *testing.T) {
	t.Run("決まりを満たす入力を受け付ける", func(t *testing.T) {
		mailOnly := validInput()
		mailOnly.Channel, mailOnly.Notice = ChannelMail, nil
		noticeOnly := validInput()
		noticeOnly.Channel, noticeOnly.Mail = ChannelNotice, nil
		scheduled := validInput()
		at := time.Date(2026, 12, 3, 0, 30, 0, 0, time.UTC)
		scheduled.ScheduledAt = &at
		scheduled.Notice.DisplayUntil = at.Add(time.Minute)
		sameDay := validInput()
		sameDay.Notice.DisplayUntil = validNow.Add(time.Minute)
		selected := validInput()
		selected.Audience = AudienceInput{Type: AudienceSelected, UserIDs: []uuid.UUID{uuid.New()}}
		undeliverable := mailOnly
		undeliverable.NotifyUndeliverable = true
		undeliverable.Notice = validInput().Notice
		for i, in := range []Input{validInput(), mailOnly, noticeOnly, scheduled, sameDay, selected, undeliverable} {
			if got := validateFields(t, in); got != nil {
				t.Errorf("%d 番目の入力の誤り = %v, want 無し", i, got)
			}
		}
	})

	t.Run("送る手段か送り先の決め方の無い入力を断る", func(t *testing.T) {
		in := validInput()
		in.Channel, in.Audience.Type = "", ""
		assertFields(t, validateFields(t, in), "channel", "audience")
		in = validInput()
		in.Channel, in.Audience.Type = "fax", "everyone"
		assertFields(t, validateFields(t, in), "channel", "audience")
	})

	t.Run("カタログに無い用途を断る", func(t *testing.T) {
		for _, purpose := range []string{"", "maintenance"} {
			in := validInput()
			in.Purpose = purpose
			assertFields(t, validateFields(t, in), "purpose")
		}
		in := validInput()
		in.Purpose = testPurposeCode
		if got := validateFields(t, in); got != nil {
			t.Errorf("足した用途の誤り = %v, want 無し", got)
		}
	})

	t.Run("101文字の件名、空の本文、10001文字の本文を欄の名前ごとに断る", func(t *testing.T) {
		in := validInput()
		in.Mail.Subject = strings.Repeat("件", 101)
		in.Mail.Body = " \n"
		in.Notice.Title = strings.Repeat("題", 101)
		in.Notice.Body = strings.Repeat("本", 10001)
		got := validateFields(t, in)
		assertFields(t, got, "mail.subject", "mail.body", "notice.title", "notice.body")
		in = validInput()
		in.Mail.Subject = strings.Repeat("件", 100)
		in.Mail.Body = strings.Repeat("本", 10000)
		in.Notice.Title = ""
		assertFields(t, validateFields(t, in), "notice.title")
		in = validInput()
		in.Mail = nil
		assertFields(t, validateFields(t, in), "mail.subject", "mail.body")
	})

	t.Run("表示を終える日時が、無いか、送る日時と同じか前か、分の単位でないものを断る", func(t *testing.T) {
		at := time.Date(2026, 12, 3, 0, 30, 0, 0, japanZone)
		for _, tc := range []struct {
			name        string
			scheduledAt *time.Time
			until       time.Time
			want        string
		}{
			{"無い", nil, time.Time{}, "掲載終了日時は入力必須です。"},
			{"今すぐ送るときの今と同じ", nil, validNow, "掲載終了日時は配信日時より後の日時を指定してください。"},
			{"今すぐ送るときの今の1分前", nil, validNow.Add(-time.Minute), "掲載終了日時は配信日時より後の日時を指定してください。"},
			{"予約の日時と同じ", &at, at, "掲載終了日時は配信日時より後の日時を指定してください。"},
			{"今より後で、予約の日時の1分前", &at, at.Add(-time.Minute), "掲載終了日時は配信日時より後の日時を指定してください。"},
			{"秒がある", nil, validNow.Add(time.Hour + time.Second), "掲載終了日時は分単位で指定してください。"},
		} {
			t.Run(tc.name, func(t *testing.T) {
				in := validInput()
				in.ScheduledAt, in.Notice.DisplayUntil = tc.scheduledAt, tc.until
				got := validateFields(t, in)
				assertFields(t, got, "notice.displayUntil")
				if !slices.Equal(got["notice.displayUntil"], []string{tc.want}) {
					t.Errorf("誤りの文 = %v, want %q", got["notice.displayUntil"], tc.want)
				}
			})
		}
	})

	t.Run("お知らせだけの送信の重要の印を断る", func(t *testing.T) {
		in := validInput()
		in.Channel = ChannelNotice
		assertFields(t, validateFields(t, in), "mail.important")
		in.Mail.Important = false
		if got := validateFields(t, in); got != nil {
			t.Errorf("重要の印の無い入力の誤り = %v, want 無し", got)
		}
	})

	t.Run("一覧に無い差し込みの文字列を断り、文字列を返す", func(t *testing.T) {
		in := validInput()
		in.Mail.Body = "{{会社名}} の {{ユーザー名}} 様 {{部署}}"
		in.Notice.Title = "{{会社名}}"
		got := validateFields(t, in)
		assertFields(t, got, "mail.body", "notice.title")
		for _, want := range []string{"{{会社名}}", "{{部署}}"} {
			if !strings.Contains(strings.Join(got["mail.body"], ""), want) {
				t.Errorf("mail.body の文言 = %v, want %s を含む", got["mail.body"], want)
			}
		}
		if strings.Contains(strings.Join(got["mail.body"], ""), "ユーザー名") {
			t.Errorf("mail.body の文言 = %v, 使える差し込みの文字列を含まない", got["mail.body"])
		}
	})

	t.Run("メールだけでないときの notifyUndeliverable を断る", func(t *testing.T) {
		for _, channel := range []Channel{ChannelBoth, ChannelNotice} {
			in := validInput()
			in.Channel, in.NotifyUndeliverable = channel, true
			if channel == ChannelNotice {
				in.Mail = nil
			}
			assertFields(t, validateFields(t, in), "notifyUndeliverable")
		}
		in := validInput()
		in.Channel, in.NotifyUndeliverable, in.Notice = ChannelMail, true, nil
		assertFields(t, validateFields(t, in), "notice.title", "notice.body", "notice.displayUntil")
	})

	t.Run("今より前の予約の日時を断る", func(t *testing.T) {
		for _, at := range []time.Time{validNow.Add(-time.Minute), validNow} {
			in := validInput()
			in.ScheduledAt = &at
			assertFields(t, validateFields(t, in), "scheduledAt")
		}
	})

	t.Run("秒が0でない予約の日時を断る", func(t *testing.T) {
		for _, at := range []time.Time{validNow.Add(time.Hour + time.Second), validNow.Add(time.Hour + time.Millisecond)} {
			in := validInput()
			in.ScheduledAt = &at
			assertFields(t, validateFields(t, in), "scheduledAt")
		}
	})

	t.Run("選んだ利用者の無い入力を断る", func(t *testing.T) {
		in := validInput()
		in.Audience = AudienceInput{Type: AudienceSelected}
		assertFields(t, validateFields(t, in), "audience.userIds")
	})

	t.Run("日付でない値と選択肢に無い値を断る", func(t *testing.T) {
		for _, tc := range []struct {
			key, value string
			ok         bool
		}{
			{testFilterSince, "2026-11-01", true},
			{testFilterSince, "2026/11/01", false},
			{testFilterSince, "", false},
			{testFilterOptIn, "on", true},
			{testFilterOptIn, "maybe", false},
			{testFilterAdmin, "", true},
			{testFilterAdmin, "x", false},
			{"unknown", "", false},
		} {
			in := validInput()
			in.Audience = AudienceInput{Type: AudienceFilter, FilterKey: tc.key, FilterValue: tc.value}
			got := validateFields(t, in)
			if tc.ok && got != nil {
				t.Errorf("%s=%q の誤り = %v, want 無し", tc.key, tc.value, got)
			}
			if !tc.ok {
				assertFields(t, got, "audience.filter")
			}
		}
	})
}
