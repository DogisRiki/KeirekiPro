package announcement

import (
	"context"
	"errors"
	"testing"
)

// testMailService は、偽の Mailer で送る、テストのための Service と偽の Mailer を返す。
func testMailService() (*Service, *fakeMailer) {
	mailer := &fakeMailer{}
	svc := New(Deps{Pool: testPool, Catalog: testCatalog(), Mailer: mailer, Now: fixedNow(testNow), FrontendBaseURL: previewBaseURL})
	return svc, mailer
}

// testMailInput は、差し込みの文字列を件名と本文に持つ、重要でないテストのメールの入力を返す。
func testMailInput() TestMailInput {
	return TestMailInput{
		Purpose: "service_end",
		Mail:    MailInput{Subject: "{{ユーザー名}} 様へのご案内", Body: "{{ユーザー名}} 様\nサービスを終了します。"},
	}
}

// テストのメールを確かめる。
func TestTestMail(t *testing.T) {
	ctx := context.Background()

	t.Run("管理者の名前を入れ、件名の先頭に【テスト】を付けて管理者に送る", func(t *testing.T) {
		admin := makeUser(t, userSpec{Username: "管理者の山田", Admin: true})
		svc, mailer := testMailService()
		if err := svc.TestMail(ctx, admin.ID, testMailInput()); err != nil {
			t.Fatalf("TestMail: %v", err)
		}
		want := Message{
			To:      admin.Email,
			Subject: "【テスト】管理者の山田 様へのご案内",
			Body:    "管理者の山田 様\nサービスを終了します。" + MailFooter(false, previewBaseURL),
		}
		got := mailer.Sent()
		if len(got) != 1 || got[0].To != want.To || got[0].Subject != want.Subject || got[0].Body != want.Body ||
			got[0].ConfigurationSetName != "" || len(got[0].Tags) != 0 {
			t.Errorf("送ったメール = %+v, want %+v(configuration set とタグ無し)", got, want)
		}
	})

	t.Run("確認を済ませたメールアドレスの無い管理者と、届かないと分かったメールアドレスの管理者を、それぞれの誤りで断る", func(t *testing.T) {
		for _, tc := range []struct {
			label string
			spec  userSpec
			want  string
		}{
			{"確認を済ませていない", userSpec{Admin: true, Unverified: true}, msgTestMailUnverified},
			{"届かないと分かった", userSpec{Admin: true, Suppressed: true}, msgTestMailSuppressed},
		} {
			admin := makeUser(t, tc.spec)
			svc, mailer := testMailService()
			err := svc.TestMail(ctx, admin.ID, testMailInput())
			var e *Error
			if !errors.As(err, &e) || e.Status != 400 || len(e.Errors["testMail"]) != 1 || e.Errors["testMail"][0] != tc.want {
				t.Errorf("%s 管理者の TestMail の誤り = %v, want testMail の 400 %q", tc.label, err, tc.want)
			}
			if len(mailer.Sent()) != 0 {
				t.Errorf("%s 管理者にメールを送った: %+v", tc.label, mailer.Sent())
			}
		}
	})

	t.Run("受信を止めた管理者にも送り、本文の末尾に送信と同じ末尾の文を付ける", func(t *testing.T) {
		admin := makeUser(t, userSpec{Username: "受信を止めた管理者", Admin: true, OptedOut: true})
		for _, important := range []bool{false, true} {
			svc, mailer := testMailService()
			in := testMailInput()
			in.Mail.Important = important
			if err := svc.TestMail(ctx, admin.ID, in); err != nil {
				t.Fatalf("重要=%v の TestMail: %v", important, err)
			}
			want := "受信を止めた管理者 様\nサービスを終了します。" + MailFooter(important, previewBaseURL)
			if got := mailer.Sent(); len(got) != 1 || got[0].To != admin.Email || got[0].Body != want {
				t.Errorf("重要=%v の送ったメール = %+v, want 本文 %q", important, got, want)
			}
		}
	})

	t.Run("要求にほかの利用者のメールアドレスと ID を載せても偽の Mailer の宛先が管理者だけ", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		other := makeUser(t, userSpec{Username: "一般の利用者"})
		svc, mailer := testMailService()
		in := testMailInput()
		in.Mail.Subject = other.Email + " " + other.ID.String()
		in.Mail.Body = "宛先: " + other.Email + "\nID: " + other.ID.String()
		if err := svc.TestMail(ctx, admin.ID, in); err != nil {
			t.Fatalf("TestMail: %v", err)
		}
		got := mailer.Sent()
		if len(got) != 1 || got[0].To != admin.Email {
			t.Errorf("送ったメールの宛先 = %+v, want %s だけ", got, admin.Email)
		}
	})

	t.Run("送っても送信の行と宛先の行が増えない", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		count := func() [2]int {
			t.Helper()
			var n [2]int
			if err := testPool.QueryRow(ctx, "SELECT (SELECT count(*) FROM announcements), (SELECT count(*) FROM announcement_recipients)").
				Scan(&n[0], &n[1]); err != nil {
				t.Fatal(err)
			}
			return n
		}
		before := count()
		svc, mailer := testMailService()
		if err := svc.TestMail(ctx, admin.ID, testMailInput()); err != nil {
			t.Fatalf("TestMail: %v", err)
		}
		if len(mailer.Sent()) != 1 {
			t.Fatalf("送ったメールの数 = %d, want 1", len(mailer.Sent()))
		}
		if after := count(); after != before {
			t.Errorf("送信の行と宛先の行の数 = %v, want %v のまま", after, before)
		}
	})

	t.Run("入力の確認に外れた入力を断り、SES の誤りをそのまま返す", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		svc, mailer := testMailService()
		in := testMailInput()
		in.Mail.Subject = ""
		in.Purpose = "unknown"
		err := svc.TestMail(ctx, admin.ID, in)
		var e *Error
		if !errors.As(err, &e) || e.Status != 400 || len(e.Errors["mail.subject"]) != 1 || len(e.Errors["purpose"]) != 1 {
			t.Errorf("入力の誤り = %v, want mail.subject と purpose の 400", err)
		}
		if len(mailer.Sent()) != 0 {
			t.Errorf("入力の誤りでメールを送った: %+v", mailer.Sent())
		}

		mailer.answer = func(Message) (string, error) { return "", ErrSendBlocked }
		if err := svc.TestMail(ctx, admin.ID, testMailInput()); !errors.Is(err, ErrSendBlocked) {
			t.Errorf("SES の誤り = %v, want ErrSendBlocked", err)
		}
		if n := len(mailer.Sent()); n != 1 {
			t.Errorf("SES に送った回数 = %d, want 1(送り直さない)", n)
		}
	})
}
