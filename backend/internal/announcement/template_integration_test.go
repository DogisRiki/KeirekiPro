package announcement

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
)

// templateService は、テストの Postgres とテストのカタログと、今の時刻を at に固定した Service を返す。
func templateService(at time.Time) *Service {
	return New(Deps{Pool: testPool, Catalog: testCatalog(), Now: fixedNow(at)})
}

// templateInput は、ほかのテンプレートと重ならない名前の、テンプレートの入力を返す。
func templateInput() TemplateInput {
	return TemplateInput{
		Name:    "テンプレート" + uuid.NewString()[:8],
		Subject: "{{ユーザー名}} 様へのご案内",
		Body:    "{{ユーザー名}} 様\nメンテナンスのお知らせです。",
	}
}

// assertFieldError は、err が欄 field に文言 msg を持つ 400 の *Error かを確かめる。
func assertFieldError(t *testing.T, label string, err error, field, msg string) {
	t.Helper()
	var e *Error
	if !errors.As(err, &e) || e.Status != 400 || !slices.Contains(e.Errors[field], msg) {
		t.Errorf("%s の誤り = %v, want 欄 %s に %q を持つ 400", label, err, field, msg)
	}
}

// templateAuthors は、テンプレートの行の、作った管理者と最後に直した管理者を読む。
func templateAuthors(t *testing.T, id uuid.UUID) (createdBy, updatedBy uuid.UUID) {
	t.Helper()
	if err := testPool.QueryRow(context.Background(), "SELECT created_by, updated_by FROM announcement_templates WHERE id = $1", id).
		Scan(&createdBy, &updatedBy); err != nil {
		t.Fatalf("テンプレートの行を読めません: %v", err)
	}
	return createdBy, updatedBy
}

// テンプレートの作成、編集、削除、読み出しを確かめる。
func TestTemplate(t *testing.T) {
	ctx := context.Background()

	t.Run("作り、直し、消せる", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		in := templateInput()
		id, err := templateService(testNow).CreateTemplate(ctx, admin.ID, in)
		if err != nil {
			t.Fatalf("CreateTemplate: %v", err)
		}
		got, err := templateService(testNow).GetTemplate(ctx, id)
		if err != nil {
			t.Fatalf("GetTemplate: %v", err)
		}
		want := Template{ID: id, Name: in.Name, Subject: in.Subject, Body: in.Body, Important: false, UpdatedAt: testNow}
		if got.ID != want.ID || got.Name != want.Name || got.Subject != want.Subject || got.Body != want.Body ||
			got.Important != want.Important || !got.UpdatedAt.Equal(want.UpdatedAt) {
			t.Errorf("作ったテンプレート = %+v, want %+v", got, want)
		}

		later := testNow.Add(time.Hour)
		edited := TemplateInput{Name: in.Name + "改", Subject: "新しい件名", Body: "新しい本文", Important: true}
		if err := templateService(later).UpdateTemplate(ctx, admin.ID, id, edited); err != nil {
			t.Fatalf("UpdateTemplate: %v", err)
		}
		if got, err = templateService(later).GetTemplate(ctx, id); err != nil {
			t.Fatalf("直したあとの GetTemplate: %v", err)
		}
		if got.Name != edited.Name || got.Subject != edited.Subject || got.Body != edited.Body || !got.Important || !got.UpdatedAt.Equal(later) {
			t.Errorf("直したテンプレート = %+v, want %+v と更新日時 %v", got, edited, later)
		}

		if err := templateService(later).DeleteTemplate(ctx, id); err != nil {
			t.Fatalf("DeleteTemplate: %v", err)
		}
		_, err = templateService(later).GetTemplate(ctx, id)
		assertStatusError(t, "消したテンプレートの読み出し", err, 404)
		assertStatusError(t, "消したテンプレートの削除", templateService(later).DeleteTemplate(ctx, id), 404)
		assertStatusError(t, "消したテンプレートの編集", templateService(later).UpdateTemplate(ctx, admin.ID, id, edited), 404)
	})

	t.Run("51文字の名前と同じ名前を断る", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		svc := templateService(testNow)
		suffix := uuid.NewString()[:8]

		long := templateInput()
		long.Name = strings.Repeat("名", 51-len(suffix)) + suffix
		_, err := svc.CreateTemplate(ctx, admin.ID, long)
		assertFieldError(t, "51文字の名前", err, "name", msgTemplateNameTooLong)
		blank := templateInput()
		blank.Name = " "
		_, err = svc.CreateTemplate(ctx, admin.ID, blank)
		assertFieldError(t, "空白だけの名前", err, "name", msgTemplateNameRequired)

		first := templateInput()
		first.Name = strings.Repeat("名", 50-len(suffix)) + suffix
		firstID, err := svc.CreateTemplate(ctx, admin.ID, first)
		if err != nil {
			t.Fatalf("50文字の名前の CreateTemplate: %v", err)
		}
		_, err = svc.CreateTemplate(ctx, admin.ID, first)
		assertFieldError(t, "同じ名前の作成", err, "name", msgTemplateNameDuplicate)

		second := templateInput()
		secondID, err := svc.CreateTemplate(ctx, admin.ID, second)
		if err != nil {
			t.Fatalf("2つ目の CreateTemplate: %v", err)
		}
		second.Name = first.Name
		assertFieldError(t, "ほかのテンプレートと同じ名前への編集", svc.UpdateTemplate(ctx, admin.ID, secondID, second), "name", msgTemplateNameDuplicate)
		first.Subject = "名前を変えずに直す"
		if err := svc.UpdateTemplate(ctx, admin.ID, firstID, first); err != nil {
			t.Errorf("名前を変えない編集: %v", err)
		}
	})

	t.Run("一覧に無い差し込みの文字列を断る", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		svc := templateService(testNow)
		in := templateInput()
		in.Subject = "{{会社名}} のご案内"
		in.Body = "{{ユーザー名}} 様 {{部署}}"
		_, err := svc.CreateTemplate(ctx, admin.ID, in)
		assertFieldError(t, "件名の知らない差し込み", err, "subject", msgUnknownPlaceholder+"{{会社名}}")
		assertFieldError(t, "本文の知らない差し込み", err, "body", msgUnknownPlaceholder+"{{部署}}")

		empty := TemplateInput{Name: "空" + uuid.NewString()[:8]}
		_, err = svc.CreateTemplate(ctx, admin.ID, empty)
		assertFieldError(t, "空の件名", err, "subject", msgSubjectRequired)
		assertFieldError(t, "空の本文", err, "body", msgBodyRequired)

		id, err := svc.CreateTemplate(ctx, admin.ID, templateInput())
		if err != nil {
			t.Fatalf("CreateTemplate: %v", err)
		}
		long := templateInput()
		long.Subject = strings.Repeat("件", 101)
		long.Body = strings.Repeat("本", 10001)
		err = svc.UpdateTemplate(ctx, admin.ID, id, long)
		assertFieldError(t, "長すぎる件名の編集", err, "subject", msgSubjectTooLong)
		assertFieldError(t, "長すぎる本文の編集", err, "body", msgBodyTooLong)
	})

	t.Run("テストのための差し込みの項目を受け付ける", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		in := templateInput()
		in.Body = "{{" + testPlaceholderKey + "}} 宛てのご案内"
		if _, err := templateService(testNow).CreateTemplate(ctx, admin.ID, in); err != nil {
			t.Errorf("テストのための差し込みの項目を含む CreateTemplate: %v", err)
		}
		in.Name = templateInput().Name
		_, err := New(Deps{Pool: testPool, Catalog: DefaultCatalog(), Now: fixedNow(testNow)}).CreateTemplate(ctx, admin.ID, in)
		assertFieldError(t, "項目を足していない一覧での作成", err, "body", msgUnknownPlaceholder+"{{"+testPlaceholderKey+"}}")
	})

	t.Run("テンプレートを直しても消しても送信の件名と本文が変わらない", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		svc := templateService(testNow)
		tmpl := templateInput()
		tmplID, err := svc.CreateTemplate(ctx, admin.ID, tmpl)
		if err != nil {
			t.Fatalf("CreateTemplate: %v", err)
		}
		in := scheduledInput()
		in.Mail.Subject, in.Mail.Body = tmpl.Subject, tmpl.Body
		annID, err := composeService().Create(ctx, admin.ID, in)
		if err != nil {
			t.Fatalf("Create: %v", err)
		}
		edited := tmpl
		edited.Subject, edited.Body = "直した件名", "直した本文"
		if err := svc.UpdateTemplate(ctx, admin.ID, tmplID, edited); err != nil {
			t.Fatalf("UpdateTemplate: %v", err)
		}
		row := getAnnouncement(t, annID)
		if row.MailSubject.String != tmpl.Subject || row.MailBody.String != tmpl.Body {
			t.Errorf("直したあとの送信の件名と本文 = %q %q, want %q %q", row.MailSubject.String, row.MailBody.String, tmpl.Subject, tmpl.Body)
		}
		if err := svc.DeleteTemplate(ctx, tmplID); err != nil {
			t.Fatalf("DeleteTemplate: %v", err)
		}
		row = getAnnouncement(t, annID)
		if row.MailSubject.String != tmpl.Subject || row.MailBody.String != tmpl.Body || row.Status != "scheduled" {
			t.Errorf("消したあとの送信 = %q %q %s, want %q %q scheduled", row.MailSubject.String, row.MailBody.String, row.Status, tmpl.Subject, tmpl.Body)
		}
	})

	t.Run("別の管理者が作ったテンプレートを読み、直せる", func(t *testing.T) {
		author := makeUser(t, userSpec{Admin: true})
		other := makeUser(t, userSpec{Admin: true})
		in := templateInput()
		id, err := templateService(testNow).CreateTemplate(ctx, author.ID, in)
		if err != nil {
			t.Fatalf("CreateTemplate: %v", err)
		}
		if createdBy, updatedBy := templateAuthors(t, id); createdBy != author.ID || updatedBy != author.ID {
			t.Errorf("作ったあとの作成者と更新者 = %s %s, want どちらも %s", createdBy, updatedBy, author.ID)
		}
		got, err := templateService(testNow).GetTemplate(ctx, id)
		if err != nil || got.Name != in.Name {
			t.Fatalf("別の管理者の GetTemplate = %+v %v", got, err)
		}
		in.Body = "別の管理者が直した本文"
		if err := templateService(testNow).UpdateTemplate(ctx, other.ID, id, in); err != nil {
			t.Fatalf("別の管理者の UpdateTemplate: %v", err)
		}
		if createdBy, updatedBy := templateAuthors(t, id); createdBy != author.ID || updatedBy != other.ID {
			t.Errorf("直したあとの作成者と更新者 = %s %s, want %s %s", createdBy, updatedBy, author.ID, other.ID)
		}
		if err := templateService(testNow).DeleteTemplate(ctx, id); err != nil {
			t.Errorf("別の管理者の DeleteTemplate: %v", err)
		}
	})

	t.Run("一覧をページに分けて名前の順に返し、選択肢をすべて名前の順に返す", func(t *testing.T) {
		if _, err := testPool.Exec(ctx, "DELETE FROM announcement_templates"); err != nil {
			t.Fatal(err)
		}
		admin := makeUser(t, userSpec{Admin: true})
		svc := templateService(testNow)
		names := make([]string, 0, 5)
		ids := map[string]uuid.UUID{}
		for i := range 5 {
			in := templateInput()
			in.Name = fmt.Sprintf("一覧%d", 4-i)
			in.Important = i == 0
			id, err := svc.CreateTemplate(ctx, admin.ID, in)
			if err != nil {
				t.Fatalf("CreateTemplate: %v", err)
			}
			names = append(names, in.Name)
			ids[in.Name] = id
		}
		slices.Sort(names)

		var paged []string
		for page := range 3 {
			got, err := svc.ListTemplates(ctx, page, 2)
			if err != nil {
				t.Fatalf("ListTemplates(%d): %v", page, err)
			}
			if got.Total != 5 {
				t.Errorf("ListTemplates(%d) の総数 = %d, want 5", page, got.Total)
			}
			for _, item := range got.Items {
				paged = append(paged, item.Name)
				if item.ID != ids[item.Name] || item.Important != (item.Name == "一覧4") || !item.UpdatedAt.Equal(testNow) {
					t.Errorf("一覧の項目 = %+v", item)
				}
			}
		}
		if !slices.Equal(paged, names) {
			t.Errorf("ページに分けた一覧の名前 = %v, want %v", paged, names)
		}

		options, err := svc.TemplateOptions(ctx)
		if err != nil {
			t.Fatalf("TemplateOptions: %v", err)
		}
		optionNames := make([]string, len(options))
		for i, o := range options {
			optionNames[i] = o.Name
			if o.ID != ids[o.Name] {
				t.Errorf("選択肢 %s の ID = %s, want %s", o.Name, o.ID, ids[o.Name])
			}
		}
		if !slices.Equal(optionNames, names) {
			t.Errorf("選択肢の名前 = %v, want %v", optionNames, names)
		}
	})
}
