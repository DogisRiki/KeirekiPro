package httpapi

import (
	"context"
	"errors"
	"math"
	"net/http"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/announcement"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/authctx"
)

// AnnouncementService は、管理者のメールとお知らせの受け口と、利用者のお知らせの受け口が使う処理である。
// *announcement.Service が満たす。役割 ADMIN の確認は、ログインを求める段が経路 /api/admin の下で行い、この処理は確認を
// くり返さない。
type AnnouncementService interface {
	Catalog() announcement.Catalog
	SearchUsers(ctx context.Context, query string) ([]announcement.UserSummary, error)
	Create(ctx context.Context, adminID uuid.UUID, in announcement.Input) (uuid.UUID, error)
	Cancel(ctx context.Context, adminID, id uuid.UUID) error
	WithdrawNotice(ctx context.Context, adminID, id uuid.UUID) error
	Preview(ctx context.Context, in announcement.Input, recipientQuery string) (announcement.PreviewResult, error)
	PreviewRender(ctx context.Context, in announcement.Input, userID uuid.UUID) (announcement.PreviewRendered, error)
	TestMail(ctx context.Context, adminID uuid.UUID, in announcement.TestMailInput) error
	ListAnnouncements(ctx context.Context, page, size int) (announcement.AnnouncementPage, error)
	GetAnnouncement(ctx context.Context, id uuid.UUID) (announcement.AnnouncementDetail, error)
	ListRecipients(ctx context.Context, id uuid.UUID, page, size int) (announcement.RecipientPage, error)
	ListTemplates(ctx context.Context, page, size int) (announcement.TemplatePage, error)
	TemplateOptions(ctx context.Context) ([]announcement.TemplateOption, error)
	CreateTemplate(ctx context.Context, adminID uuid.UUID, in announcement.TemplateInput) (uuid.UUID, error)
	GetTemplate(ctx context.Context, id uuid.UUID) (announcement.Template, error)
	UpdateTemplate(ctx context.Context, adminID, id uuid.UUID, in announcement.TemplateInput) error
	DeleteTemplate(ctx context.Context, id uuid.UUID) error
	ListNotices(ctx context.Context, userID uuid.UUID, page, size int) (announcement.NoticePage, error)
	UnreadNoticeCount(ctx context.Context, userID uuid.UUID) (int, error)
	GetNotice(ctx context.Context, userID, id uuid.UUID) (announcement.Notice, error)
	MarkNoticeRead(ctx context.Context, userID, id uuid.UUID) error
	PublicNotices(ctx context.Context) ([]announcement.Notice, error)
}

var _ AnnouncementService = (*announcement.Service)(nil)

// 一覧の操作の page と size の既定の値と範囲である。page は0から数える。
const (
	defaultPageSize = 20
	maxPageSize     = 100
	// maxPage は、page の上限である。page と size の積で読み飛ばす件数を求めるので、積が int64 に収まるように抑える。
	maxPage = math.MaxInt32
)

// announcementHandlers は、管理者のメールとお知らせの送信の11の操作と、テンプレートの6つの操作と、利用者のお知らせの
// 5つの操作の受け口である。お知らせの操作は notices.go に書く。
type announcementHandlers struct {
	svc AnnouncementService
}

// newAnnouncementHandlers は、管理者のメールとお知らせの操作の受け口を作る。
func newAnnouncementHandlers(svc AnnouncementService) *announcementHandlers {
	return &announcementHandlers{svc: svc}
}

// fail は、err が *announcement.Error を含めば、その状態の番号と、message と errors の本文の応答を返し、
// 含まなければ err をそのまま返す。
func (h *announcementHandlers) fail(err error) (authResponse, error) {
	var e *announcement.Error
	if !errors.As(err, &e) {
		return authResponse{}, err
	}
	fields := e.Errors
	if fields == nil {
		fields = map[string][]string{}
	}
	return authJSON(e.Status, authErrorBody{Message: e.Message, Errors: fields}), nil
}

// loginUser は、ログインしている利用者の ID を返す。context に無ければ errNoLoginUser を返す。
func loginUser(ctx context.Context) (uuid.UUID, error) {
	id, ok := authctx.UserID(ctx)
	if !ok {
		return uuid.Nil, errNoLoginUser
	}
	return id, nil
}

// pageParams は、問い合わせの値の page と size を、省いたときの既定の値で埋めて返す。page が0より小さいときと、
// size が1から100の外のときと、page が maxPage より大きいときは、ok が偽である。
func pageParams(page, size *int) (p, s int, ok bool) {
	p, s = 0, defaultPageSize
	if page != nil {
		p = *page
	}
	if size != nil {
		s = *size
	}
	return p, s, p >= 0 && p <= maxPage && s >= 1 && s <= maxPageSize
}

// toInput は、要求の送信の入力を、Service の入力に直す。予約の日時は日本時間に直す。
func toInput(b gen.AnnouncementInput) announcement.Input {
	in := announcement.Input{
		Channel:  announcement.Channel(b.Channel),
		Purpose:  b.Purpose,
		Audience: announcement.AudienceInput{Type: announcement.AudienceKind(b.Audience.Type)},
	}
	if b.Audience.UserIds != nil {
		in.Audience.UserIDs = *b.Audience.UserIds
	}
	if b.Audience.FilterKey != nil {
		in.Audience.FilterKey = *b.Audience.FilterKey
	}
	if b.Audience.FilterValue != nil {
		in.Audience.FilterValue = *b.Audience.FilterValue
	}
	if b.Mail != nil {
		in.Mail = &announcement.MailInput{Subject: b.Mail.Subject, Body: b.Mail.Body, Important: b.Mail.Important}
	}
	if b.Notice != nil {
		in.Notice = &announcement.NoticeInput{Title: b.Notice.Title, Body: b.Notice.Body}
		if b.Notice.DisplayUntil != nil {
			in.Notice.DisplayUntil = b.Notice.DisplayUntil.Time
		}
	}
	if b.NotifyUndeliverable != nil {
		in.NotifyUndeliverable = *b.NotifyUndeliverable
	}
	if b.ScheduledAt != nil {
		t := b.ScheduledAt.In(japanTime)
		in.ScheduledAt = &t
	}
	return in
}

// detail は、送信 id の中身を読み、status と送信の中身の本文で答える。
func (h *announcementHandlers) detail(ctx context.Context, status int, id uuid.UUID) (authResponse, error) {
	d, err := h.svc.GetAnnouncement(ctx, id)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(status, newAnnouncementDetailBody(d)), nil
}

// GetAnnouncementCatalog は、用途、差し込みの項目、絞り込みの条件の一覧を答える。
func (h *announcementHandlers) GetAnnouncementCatalog(
	_ context.Context, _ gen.GetAnnouncementCatalogRequestObject,
) (gen.GetAnnouncementCatalogResponseObject, error) {
	return authJSON(http.StatusOK, newCatalogBody(h.svc.Catalog())), nil
}

// SearchAdminUsers は、送り先に選ぶ利用者を探して答える。
func (h *announcementHandlers) SearchAdminUsers(
	ctx context.Context, request gen.SearchAdminUsersRequestObject,
) (gen.SearchAdminUsersResponseObject, error) {
	query := ""
	if request.Params.Query != nil {
		query = *request.Params.Query
	}
	list, err := h.svc.SearchUsers(ctx, query)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, newUserSearchBody(list)), nil
}

// ListAnnouncements は、送った記録の一覧の1ページを答える。page と size が範囲の外なら、処理を呼ばずに 400 で答える。
func (h *announcementHandlers) ListAnnouncements(
	ctx context.Context, request gen.ListAnnouncementsRequestObject,
) (gen.ListAnnouncementsResponseObject, error) {
	page, size, ok := pageParams(request.Params.Page, request.Params.Size)
	if !ok {
		return badRequest(), nil
	}
	list, err := h.svc.ListAnnouncements(ctx, page, size)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, newAnnouncementListBody(list)), nil
}

// CreateAnnouncement は、ログインしている管理者の送信を作り、201 と作った送信の中身で答える。
func (h *announcementHandlers) CreateAnnouncement(
	ctx context.Context, request gen.CreateAnnouncementRequestObject,
) (gen.CreateAnnouncementResponseObject, error) {
	adminID, err := loginUser(ctx)
	if err != nil {
		return authResponse{}, err
	}
	id, err := h.svc.Create(ctx, adminID, toInput(*request.Body))
	if err != nil {
		return h.fail(err)
	}
	return h.detail(ctx, http.StatusCreated, id)
}

// PreviewAnnouncement は、送る前の人数と宛先の見本を答える。
func (h *announcementHandlers) PreviewAnnouncement(
	ctx context.Context, request gen.PreviewAnnouncementRequestObject,
) (gen.PreviewAnnouncementResponseObject, error) {
	b := request.Body
	in := toInput(gen.AnnouncementInput{
		Channel: b.Channel, Purpose: b.Purpose, Audience: b.Audience, Mail: b.Mail, Notice: b.Notice,
		NotifyUndeliverable: b.NotifyUndeliverable, ScheduledAt: b.ScheduledAt,
	})
	query := ""
	if b.RecipientQuery != nil {
		query = *b.RecipientQuery
	}
	res, err := h.svc.Preview(ctx, in, query)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, newPreviewBody(res)), nil
}

// RenderAnnouncementPreview は、宛先1人に届くメールとお知らせを、差し込んだあとの形で答える。
func (h *announcementHandlers) RenderAnnouncementPreview(
	ctx context.Context, request gen.RenderAnnouncementPreviewRequestObject,
) (gen.RenderAnnouncementPreviewResponseObject, error) {
	b := request.Body
	in := toInput(gen.AnnouncementInput{
		Channel: b.Channel, Purpose: b.Purpose, Audience: b.Audience, Mail: b.Mail, Notice: b.Notice,
		NotifyUndeliverable: b.NotifyUndeliverable, ScheduledAt: b.ScheduledAt,
	})
	res, err := h.svc.PreviewRender(ctx, in, b.UserId)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, newRenderBody(res)), nil
}

// SendAnnouncementTestMail は、ログインしている管理者自身にテストのメールを送り、204 で答える。送り先は要求から受け取らず、
// Service にはログインしている管理者の ID だけを渡す。
func (h *announcementHandlers) SendAnnouncementTestMail(
	ctx context.Context, request gen.SendAnnouncementTestMailRequestObject,
) (gen.SendAnnouncementTestMailResponseObject, error) {
	adminID, err := loginUser(ctx)
	if err != nil {
		return authResponse{}, err
	}
	b := request.Body
	in := announcement.TestMailInput{
		Purpose: b.Purpose,
		Mail:    announcement.MailInput{Subject: b.Mail.Subject, Body: b.Mail.Body, Important: b.Mail.Important},
	}
	if err := h.svc.TestMail(ctx, adminID, in); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent), nil
}

// GetAnnouncement は、送信の中身と数を答える。
func (h *announcementHandlers) GetAnnouncement(
	ctx context.Context, request gen.GetAnnouncementRequestObject,
) (gen.GetAnnouncementResponseObject, error) {
	return h.detail(ctx, http.StatusOK, request.AnnouncementId)
}

// CancelAnnouncement は、ログインしている管理者が予約を取り消し、取り消したあとの送信の中身で答える。
func (h *announcementHandlers) CancelAnnouncement(
	ctx context.Context, request gen.CancelAnnouncementRequestObject,
) (gen.CancelAnnouncementResponseObject, error) {
	adminID, err := loginUser(ctx)
	if err != nil {
		return authResponse{}, err
	}
	if err := h.svc.Cancel(ctx, adminID, request.AnnouncementId); err != nil {
		return h.fail(err)
	}
	return h.detail(ctx, http.StatusOK, request.AnnouncementId)
}

// WithdrawAnnouncementNotice は、ログインしている管理者がお知らせを取り下げ、取り下げたあとの送信の中身で答える。
func (h *announcementHandlers) WithdrawAnnouncementNotice(
	ctx context.Context, request gen.WithdrawAnnouncementNoticeRequestObject,
) (gen.WithdrawAnnouncementNoticeResponseObject, error) {
	adminID, err := loginUser(ctx)
	if err != nil {
		return authResponse{}, err
	}
	if err := h.svc.WithdrawNotice(ctx, adminID, request.AnnouncementId); err != nil {
		return h.fail(err)
	}
	return h.detail(ctx, http.StatusOK, request.AnnouncementId)
}

// ListAnnouncementRecipients は、送信の宛先の一覧の1ページを答える。page と size が範囲の外なら、処理を呼ばずに 400 で答える。
func (h *announcementHandlers) ListAnnouncementRecipients(
	ctx context.Context, request gen.ListAnnouncementRecipientsRequestObject,
) (gen.ListAnnouncementRecipientsResponseObject, error) {
	page, size, ok := pageParams(request.Params.Page, request.Params.Size)
	if !ok {
		return badRequest(), nil
	}
	list, err := h.svc.ListRecipients(ctx, request.AnnouncementId, page, size)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, newRecipientListBody(list)), nil
}

// toTemplateInput は、要求のテンプレートの入力を、Service の入力に直す。
func toTemplateInput(b gen.AnnouncementTemplateInput) announcement.TemplateInput {
	return announcement.TemplateInput{Name: b.Name, Subject: b.Subject, Body: b.Body, Important: b.Important}
}

// template は、テンプレート id の中身を読み、status とテンプレートの中身の本文で答える。
func (h *announcementHandlers) template(ctx context.Context, status int, id uuid.UUID) (authResponse, error) {
	t, err := h.svc.GetTemplate(ctx, id)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(status, newTemplateBody(t)), nil
}

// ListAnnouncementTemplates は、テンプレートの一覧の1ページを答える。page と size が範囲の外なら、処理を呼ばずに 400 で答える。
func (h *announcementHandlers) ListAnnouncementTemplates(
	ctx context.Context, request gen.ListAnnouncementTemplatesRequestObject,
) (gen.ListAnnouncementTemplatesResponseObject, error) {
	page, size, ok := pageParams(request.Params.Page, request.Params.Size)
	if !ok {
		return badRequest(), nil
	}
	list, err := h.svc.ListTemplates(ctx, page, size)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, newTemplateListBody(list)), nil
}

// ListAnnouncementTemplateOptions は、送る画面のテンプレートの選択肢をすべて答える。
func (h *announcementHandlers) ListAnnouncementTemplateOptions(
	ctx context.Context, _ gen.ListAnnouncementTemplateOptionsRequestObject,
) (gen.ListAnnouncementTemplateOptionsResponseObject, error) {
	list, err := h.svc.TemplateOptions(ctx)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, newTemplateOptionsBody(list)), nil
}

// CreateAnnouncementTemplate は、ログインしている管理者のテンプレートを作り、201 と作ったテンプレートの中身で答える。
func (h *announcementHandlers) CreateAnnouncementTemplate(
	ctx context.Context, request gen.CreateAnnouncementTemplateRequestObject,
) (gen.CreateAnnouncementTemplateResponseObject, error) {
	adminID, err := loginUser(ctx)
	if err != nil {
		return authResponse{}, err
	}
	id, err := h.svc.CreateTemplate(ctx, adminID, toTemplateInput(*request.Body))
	if err != nil {
		return h.fail(err)
	}
	return h.template(ctx, http.StatusCreated, id)
}

// GetAnnouncementTemplate は、テンプレートの中身を答える。
func (h *announcementHandlers) GetAnnouncementTemplate(
	ctx context.Context, request gen.GetAnnouncementTemplateRequestObject,
) (gen.GetAnnouncementTemplateResponseObject, error) {
	return h.template(ctx, http.StatusOK, request.TemplateId)
}

// UpdateAnnouncementTemplate は、ログインしている管理者がテンプレートを直し、直したあとのテンプレートの中身で答える。
func (h *announcementHandlers) UpdateAnnouncementTemplate(
	ctx context.Context, request gen.UpdateAnnouncementTemplateRequestObject,
) (gen.UpdateAnnouncementTemplateResponseObject, error) {
	adminID, err := loginUser(ctx)
	if err != nil {
		return authResponse{}, err
	}
	if err := h.svc.UpdateTemplate(ctx, adminID, request.TemplateId, toTemplateInput(*request.Body)); err != nil {
		return h.fail(err)
	}
	return h.template(ctx, http.StatusOK, request.TemplateId)
}

// DeleteAnnouncementTemplate は、テンプレートを消し、204 で答える。
func (h *announcementHandlers) DeleteAnnouncementTemplate(
	ctx context.Context, request gen.DeleteAnnouncementTemplateRequestObject,
) (gen.DeleteAnnouncementTemplateResponseObject, error) {
	if err := h.svc.DeleteTemplate(ctx, request.TemplateId); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent), nil
}
