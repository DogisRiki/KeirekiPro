package httpapi

import (
	"net/http"
	"time"

	"github.com/DogisRiki/KeirekiPro/backend/internal/announcement"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
)

// 管理者のメールとお知らせの送信の11の操作と、テンプレートの6つの操作の答えも、認証の操作と同じ authResponse で書く。
var (
	_ gen.ListAnnouncementTemplatesResponseObject       = authResponse{}
	_ gen.ListAnnouncementTemplateOptionsResponseObject = authResponse{}
	_ gen.CreateAnnouncementTemplateResponseObject      = authResponse{}
	_ gen.GetAnnouncementTemplateResponseObject         = authResponse{}
	_ gen.UpdateAnnouncementTemplateResponseObject      = authResponse{}
	_ gen.DeleteAnnouncementTemplateResponseObject      = authResponse{}
	_ gen.GetAnnouncementCatalogResponseObject          = authResponse{}
	_ gen.SearchAdminUsersResponseObject                = authResponse{}
	_ gen.ListAnnouncementsResponseObject               = authResponse{}
	_ gen.CreateAnnouncementResponseObject              = authResponse{}
	_ gen.PreviewAnnouncementResponseObject             = authResponse{}
	_ gen.RenderAnnouncementPreviewResponseObject       = authResponse{}
	_ gen.SendAnnouncementTestMailResponseObject        = authResponse{}
	_ gen.GetAnnouncementResponseObject                 = authResponse{}
	_ gen.CancelAnnouncementResponseObject              = authResponse{}
	_ gen.WithdrawAnnouncementNoticeResponseObject      = authResponse{}
	_ gen.ListAnnouncementRecipientsResponseObject      = authResponse{}
)

// japanTime は、管理者の操作の日時を書く日本時間である。答えの日時には +09:00 を付ける。
var japanTime = time.FixedZone("Asia/Tokyo", 9*60*60)

// japanDateTime は、t を +09:00 付きの日本時間の文字列にする。
func japanDateTime(t time.Time) string {
	return t.In(japanTime).Format(time.RFC3339)
}

// optionalDateTime は、t が nil なら nil を、そうでなければ +09:00 付きの日本時間の文字列を返す。
func optionalDateTime(t *time.Time) *string {
	if t == nil {
		return nil
	}
	s := japanDateTime(*t)
	return &s
}

// optionalString は、s が空なら nil を返す。答えの本文で空の値を null と書くためである。
func optionalString(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

type purposeBody struct {
	Code  string `json:"code"`
	Label string `json:"label"`
}

type placeholderBody struct {
	Key         string `json:"key"`
	Label       string `json:"label"`
	Description string `json:"description"`
	Fallback    string `json:"fallback"`
}

type choiceBody struct {
	Value string `json:"value"`
	Label string `json:"label"`
}

type filterBody struct {
	Key       string       `json:"key"`
	Label     string       `json:"label"`
	ValueType string       `json:"valueType"`
	Choices   []choiceBody `json:"choices"`
}

// catalogBody は、用途、差し込みの項目、絞り込みの条件の一覧の答えの本文である。値を作る関数と、利用者を絞る関数は書かない。
type catalogBody struct {
	Purposes     []purposeBody     `json:"purposes"`
	Placeholders []placeholderBody `json:"placeholders"`
	Filters      []filterBody      `json:"filters"`
}

// newCatalogBody は、一覧 c を答えの本文にする。
func newCatalogBody(c announcement.Catalog) catalogBody {
	body := catalogBody{
		Purposes:     make([]purposeBody, len(c.Purposes)),
		Placeholders: make([]placeholderBody, len(c.Placeholders)),
		Filters:      make([]filterBody, len(c.Filters)),
	}
	for i, p := range c.Purposes {
		body.Purposes[i] = purposeBody{Code: p.Code, Label: p.Label}
	}
	for i, p := range c.Placeholders {
		body.Placeholders[i] = placeholderBody{Key: p.Key, Label: p.Label, Description: p.Description, Fallback: p.Fallback}
	}
	for i, f := range c.Filters {
		choices := make([]choiceBody, len(f.Choices))
		for j, ch := range f.Choices {
			choices[j] = choiceBody{Value: ch.Value, Label: ch.Label}
		}
		body.Filters[i] = filterBody{Key: f.Key, Label: f.Label, ValueType: string(f.ValueType), Choices: choices}
	}
	return body
}

type userSummaryBody struct {
	ID        string `json:"id"`
	Username  string `json:"username"`
	Email     string `json:"email"`
	CreatedAt string `json:"createdAt"`
}

type userSearchBody struct {
	Items []userSummaryBody `json:"items"`
}

// newUserSearchBody は、探した利用者の並び list を答えの本文にする。
func newUserSearchBody(list []announcement.UserSummary) userSearchBody {
	body := userSearchBody{Items: make([]userSummaryBody, len(list))}
	for i, u := range list {
		body.Items[i] = userSummaryBody{
			ID: u.ID.String(), Username: u.Username, Email: u.Email, CreatedAt: japanDateTime(u.CreatedAt),
		}
	}
	return body
}

type adminBody struct {
	Username  string `json:"username"`
	Withdrawn bool   `json:"withdrawn"`
}

// optionalAdmin は、a が nil なら nil を、そうでなければ管理者の本文を返す。
func optionalAdmin(a *announcement.AdminRef) *adminBody {
	if a == nil {
		return nil
	}
	return &adminBody{Username: a.Username, Withdrawn: a.Withdrawn}
}

type progressBody struct {
	Done      int `json:"done"`
	Remaining int `json:"remaining"`
}

type announcementSummaryBody struct {
	ID          string        `json:"id"`
	Status      string        `json:"status"`
	ScheduledAt string        `json:"scheduledAt"`
	StartedAt   *string       `json:"startedAt"`
	Title       string        `json:"title"`
	Channel     string        `json:"channel"`
	Purpose     purposeBody   `json:"purpose"`
	CreatedBy   adminBody     `json:"createdBy"`
	Progress    *progressBody `json:"progress"`
}

type announcementListBody struct {
	Items []announcementSummaryBody `json:"items"`
	Total int                       `json:"total"`
}

// newAnnouncementListBody は、送った記録の一覧の1ページ p を答えの本文にする。
func newAnnouncementListBody(p announcement.AnnouncementPage) announcementListBody {
	body := announcementListBody{Items: make([]announcementSummaryBody, len(p.Items)), Total: p.Total}
	for i, a := range p.Items {
		item := announcementSummaryBody{
			ID:          a.ID.String(),
			Status:      string(a.Status),
			ScheduledAt: japanDateTime(a.ScheduledAt),
			StartedAt:   optionalDateTime(a.StartedAt),
			Title:       a.Title,
			Channel:     string(a.Channel),
			Purpose:     purposeBody{Code: a.Purpose.Code, Label: a.Purpose.Label},
			CreatedBy:   adminBody{Username: a.CreatedBy.Username, Withdrawn: a.CreatedBy.Withdrawn},
		}
		if a.Progress != nil {
			item.Progress = &progressBody{Done: a.Progress.Done, Remaining: a.Progress.Remaining}
		}
		body.Items[i] = item
	}
	return body
}

type selectedUserBody struct {
	ID       string `json:"id"`
	Username string `json:"username"`
	Email    string `json:"email"`
}

type audienceDetailBody struct {
	Type                   string             `json:"type"`
	FilterKey              string             `json:"filterKey"`
	FilterLabel            string             `json:"filterLabel"`
	FilterValue            string             `json:"filterValue"`
	FilterValueLabel       string             `json:"filterValueLabel"`
	SelectedUsers          []selectedUserBody `json:"selectedUsers"`
	WithdrawnSelectedCount int                `json:"withdrawnSelectedCount"`
}

type mailBody struct {
	Subject   string `json:"subject"`
	Body      string `json:"body"`
	Important bool   `json:"important"`
}

type noticeBody struct {
	Title        string `json:"title"`
	Body         string `json:"body"`
	DisplayUntil string `json:"displayUntil"`
}

type mailCountsBody struct {
	Delivered int `json:"delivered"`
	Failed    int `json:"failed"`
	Pending   int `json:"pending"`
	Unknown   int `json:"unknown"`
	NotSent   int `json:"notSent"`
}

// announcementDetailBody は、送信の中身と数の答えの本文である。値の無い項目は省かずに null で書く。
type announcementDetailBody struct {
	ID                   string             `json:"id"`
	Status               string             `json:"status"`
	Channel              string             `json:"channel"`
	Purpose              purposeBody        `json:"purpose"`
	Audience             audienceDetailBody `json:"audience"`
	Mail                 *mailBody          `json:"mail"`
	Notice               *noticeBody        `json:"notice"`
	NotifyUndeliverable  bool               `json:"notifyUndeliverable"`
	ScheduledAt          string             `json:"scheduledAt"`
	CreatedAt            string             `json:"createdAt"`
	CreatedBy            adminBody          `json:"createdBy"`
	StartedAt            *string            `json:"startedAt"`
	FinishedAt           *string            `json:"finishedAt"`
	CancelledAt          *string            `json:"cancelledAt"`
	CancelledBy          *adminBody         `json:"cancelledBy"`
	NoticeWithdrawnAt    *string            `json:"noticeWithdrawnAt"`
	NoticeWithdrawnBy    *adminBody         `json:"noticeWithdrawnBy"`
	NoticeSkippedExpired bool               `json:"noticeSkippedExpired"`
	MailCounts           mailCountsBody     `json:"mailCounts"`
	Progress             progressBody       `json:"progress"`
	ReadCount            int                `json:"readCount"`
}

// newAnnouncementDetailBody は、送信の中身 d を答えの本文にする。
func newAnnouncementDetailBody(d announcement.AnnouncementDetail) announcementDetailBody {
	selected := make([]selectedUserBody, len(d.Audience.SelectedUsers))
	for i, u := range d.Audience.SelectedUsers {
		selected[i] = selectedUserBody{ID: u.ID.String(), Username: u.Username, Email: u.Email}
	}
	body := announcementDetailBody{
		ID:      d.ID.String(),
		Status:  string(d.Status),
		Channel: string(d.Channel),
		Purpose: purposeBody{Code: d.Purpose.Code, Label: d.Purpose.Label},
		Audience: audienceDetailBody{
			Type:                   string(d.Audience.Type),
			FilterKey:              d.Audience.FilterKey,
			FilterLabel:            d.Audience.FilterLabel,
			FilterValue:            d.Audience.FilterValue,
			FilterValueLabel:       d.Audience.FilterValueLabel,
			SelectedUsers:          selected,
			WithdrawnSelectedCount: d.Audience.WithdrawnSelectedCount,
		},
		NotifyUndeliverable:  d.NotifyUndeliverable,
		ScheduledAt:          japanDateTime(d.ScheduledAt),
		CreatedAt:            japanDateTime(d.CreatedAt),
		CreatedBy:            adminBody{Username: d.CreatedBy.Username, Withdrawn: d.CreatedBy.Withdrawn},
		StartedAt:            optionalDateTime(d.StartedAt),
		FinishedAt:           optionalDateTime(d.FinishedAt),
		CancelledAt:          optionalDateTime(d.CancelledAt),
		CancelledBy:          optionalAdmin(d.CancelledBy),
		NoticeWithdrawnAt:    optionalDateTime(d.NoticeWithdrawnAt),
		NoticeWithdrawnBy:    optionalAdmin(d.NoticeWithdrawnBy),
		NoticeSkippedExpired: d.NoticeSkippedExpired,
		MailCounts: mailCountsBody{
			Delivered: d.MailCounts.Delivered, Failed: d.MailCounts.Failed, Pending: d.MailCounts.Pending,
			Unknown: d.MailCounts.Unknown, NotSent: d.MailCounts.NotSent,
		},
		Progress:  progressBody{Done: d.Progress.Done, Remaining: d.Progress.Remaining},
		ReadCount: d.ReadCount,
	}
	if d.Mail != nil {
		body.Mail = &mailBody{Subject: d.Mail.Subject, Body: d.Mail.Body, Important: d.Mail.Important}
	}
	if d.Notice != nil {
		body.Notice = &noticeBody{
			Title: d.Notice.Title, Body: d.Notice.Body, DisplayUntil: d.Notice.DisplayUntil.Format(time.DateOnly),
		}
	}
	return body
}

type recipientBody struct {
	Username      *string `json:"username"`
	Email         *string `json:"email"`
	Withdrawn     bool    `json:"withdrawn"`
	MailStatus    *string `json:"mailStatus"`
	NotSentReason *string `json:"notSentReason"`
}

type recipientListBody struct {
	Items []recipientBody `json:"items"`
	Total int             `json:"total"`
}

// newRecipientListBody は、宛先の一覧の1ページ p を答えの本文にする。退会した宛先の名前とメールアドレス、
// お知らせだけの送信のメールの状態、送らなかった宛先のほかの理由は、空の値なので null で書く。
func newRecipientListBody(p announcement.RecipientPage) recipientListBody {
	body := recipientListBody{Items: make([]recipientBody, len(p.Items)), Total: p.Total}
	for i, r := range p.Items {
		body.Items[i] = recipientBody{
			Username:      optionalString(r.Username),
			Email:         optionalString(r.Email),
			Withdrawn:     r.Withdrawn,
			MailStatus:    optionalString(string(r.MailStatus)),
			NotSentReason: optionalString(string(r.NotSentReason)),
		}
	}
	return body
}

type previewRecipientBody struct {
	UserID   string `json:"userId"`
	Username string `json:"username"`
	Email    string `json:"email"`
}

type previewBody struct {
	Total             int                    `json:"total"`
	MailSend          int                    `json:"mailSend"`
	MailUndeliverable int                    `json:"mailUndeliverable"`
	MailOptedOut      int                    `json:"mailOptedOut"`
	MayChange         bool                   `json:"mayChange"`
	Recipients        []previewRecipientBody `json:"recipients"`
}

// newPreviewBody は、送る前の人数と宛先の見本 res を答えの本文にする。
func newPreviewBody(res announcement.PreviewResult) previewBody {
	body := previewBody{
		Total: res.Total, MailSend: res.MailSend, MailUndeliverable: res.MailUndeliverable,
		MailOptedOut: res.MailOptedOut, MayChange: res.MayChange,
		Recipients: make([]previewRecipientBody, len(res.Recipients)),
	}
	for i, r := range res.Recipients {
		body.Recipients[i] = previewRecipientBody{UserID: r.UserID.String(), Username: r.Username, Email: r.Email}
	}
	return body
}

type renderedMailBody struct {
	Subject string `json:"subject"`
	Body    string `json:"body"`
}

type renderedNoticeBody struct {
	Title string `json:"title"`
	Body  string `json:"body"`
}

// renderBody は、宛先1人に届く形の答えの本文である。メールを含まない送信では mail を、お知らせを出さない送信では notice を書かない。
type renderBody struct {
	Mail   *renderedMailBody   `json:"mail,omitempty"`
	Notice *renderedNoticeBody `json:"notice,omitempty"`
}

// newRenderBody は、差し込んだあとの形 res を答えの本文にする。
func newRenderBody(res announcement.PreviewRendered) renderBody {
	var body renderBody
	if res.Mail != nil {
		body.Mail = &renderedMailBody{Subject: res.Mail.Subject, Body: res.Mail.Body}
	}
	if res.Notice != nil {
		body.Notice = &renderedNoticeBody{Title: res.Notice.Title, Body: res.Notice.Body}
	}
	return body
}

// VisitGetAnnouncementCatalogResponse は、応答を書く。
func (r authResponse) VisitGetAnnouncementCatalogResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitSearchAdminUsersResponse は、応答を書く。
func (r authResponse) VisitSearchAdminUsersResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitListAnnouncementsResponse は、応答を書く。
func (r authResponse) VisitListAnnouncementsResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitCreateAnnouncementResponse は、応答を書く。
func (r authResponse) VisitCreateAnnouncementResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitPreviewAnnouncementResponse は、応答を書く。
func (r authResponse) VisitPreviewAnnouncementResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitRenderAnnouncementPreviewResponse は、応答を書く。
func (r authResponse) VisitRenderAnnouncementPreviewResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitSendAnnouncementTestMailResponse は、応答を書く。
func (r authResponse) VisitSendAnnouncementTestMailResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitGetAnnouncementResponse は、応答を書く。
func (r authResponse) VisitGetAnnouncementResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitCancelAnnouncementResponse は、応答を書く。
func (r authResponse) VisitCancelAnnouncementResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitWithdrawAnnouncementNoticeResponse は、応答を書く。
func (r authResponse) VisitWithdrawAnnouncementNoticeResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitListAnnouncementRecipientsResponse は、応答を書く。
func (r authResponse) VisitListAnnouncementRecipientsResponse(w http.ResponseWriter) error {
	return r.write(w)
}

type templateBody struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	Subject   string `json:"subject"`
	Body      string `json:"body"`
	Important bool   `json:"important"`
	UpdatedAt string `json:"updatedAt"`
}

// newTemplateBody は、テンプレート t を答えの本文にする。
func newTemplateBody(t announcement.Template) templateBody {
	return templateBody{
		ID: t.ID.String(), Name: t.Name, Subject: t.Subject, Body: t.Body, Important: t.Important,
		UpdatedAt: japanDateTime(t.UpdatedAt),
	}
}

type templateSummaryBody struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	Important bool   `json:"important"`
	UpdatedAt string `json:"updatedAt"`
}

type templateListBody struct {
	Items []templateSummaryBody `json:"items"`
	Total int                   `json:"total"`
}

// newTemplateListBody は、テンプレートの一覧の1ページ p を答えの本文にする。
func newTemplateListBody(p announcement.TemplatePage) templateListBody {
	body := templateListBody{Items: make([]templateSummaryBody, len(p.Items)), Total: p.Total}
	for i, t := range p.Items {
		body.Items[i] = templateSummaryBody{
			ID: t.ID.String(), Name: t.Name, Important: t.Important, UpdatedAt: japanDateTime(t.UpdatedAt),
		}
	}
	return body
}

type templateOptionBody struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

// newTemplateOptionsBody は、テンプレートの選択肢の並び list を答えの本文にする。
func newTemplateOptionsBody(list []announcement.TemplateOption) []templateOptionBody {
	body := make([]templateOptionBody, len(list))
	for i, o := range list {
		body[i] = templateOptionBody{ID: o.ID.String(), Name: o.Name}
	}
	return body
}

// VisitListAnnouncementTemplatesResponse は、応答を書く。
func (r authResponse) VisitListAnnouncementTemplatesResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitListAnnouncementTemplateOptionsResponse は、応答を書く。
func (r authResponse) VisitListAnnouncementTemplateOptionsResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitCreateAnnouncementTemplateResponse は、応答を書く。
func (r authResponse) VisitCreateAnnouncementTemplateResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitGetAnnouncementTemplateResponse は、応答を書く。
func (r authResponse) VisitGetAnnouncementTemplateResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitUpdateAnnouncementTemplateResponse は、応答を書く。
func (r authResponse) VisitUpdateAnnouncementTemplateResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitDeleteAnnouncementTemplateResponse は、応答を書く。
func (r authResponse) VisitDeleteAnnouncementTemplateResponse(w http.ResponseWriter) error {
	return r.write(w)
}
