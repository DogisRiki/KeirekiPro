package httpapi

import (
	"context"
	"net/http"

	"github.com/DogisRiki/KeirekiPro/backend/internal/announcement"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
)

// 利用者のお知らせの5つの操作の答えも、認証の操作と同じ authResponse で書く。
var (
	_ gen.ListNoticesResponseObject          = authResponse{}
	_ gen.GetUnreadNoticeCountResponseObject = authResponse{}
	_ gen.GetNoticeResponseObject            = authResponse{}
	_ gen.MarkNoticeReadResponseObject       = authResponse{}
	_ gen.ListPublicNoticesResponseObject    = authResponse{}
)

// ListNotices は、ログインしている利用者に出すお知らせの一覧の1ページを答える。page と size が範囲の外なら、処理を
// 呼ばずに 400 で答える。
func (h *announcementHandlers) ListNotices(
	ctx context.Context, request gen.ListNoticesRequestObject,
) (gen.ListNoticesResponseObject, error) {
	userID, err := loginUser(ctx)
	if err != nil {
		return authResponse{}, err
	}
	page, size, ok := pageParams(request.Params.Page, request.Params.Size)
	if !ok {
		return badRequest(), nil
	}
	list, err := h.svc.ListNotices(ctx, userID, page, size)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, newNoticeListBody(list)), nil
}

// GetUnreadNoticeCount は、ログインしている利用者が読んでいないお知らせの数を答える。
func (h *announcementHandlers) GetUnreadNoticeCount(
	ctx context.Context, _ gen.GetUnreadNoticeCountRequestObject,
) (gen.GetUnreadNoticeCountResponseObject, error) {
	userID, err := loginUser(ctx)
	if err != nil {
		return authResponse{}, err
	}
	n, err := h.svc.UnreadNoticeCount(ctx, userID)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, unreadCountBody{Count: n}), nil
}

// GetNotice は、ログインしている利用者に出すお知らせの中身を答える。読んだ記録は残さない。
func (h *announcementHandlers) GetNotice(
	ctx context.Context, request gen.GetNoticeRequestObject,
) (gen.GetNoticeResponseObject, error) {
	userID, err := loginUser(ctx)
	if err != nil {
		return authResponse{}, err
	}
	n, err := h.svc.GetNotice(ctx, userID, request.NoticeId)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, newUserNoticeBody(n)), nil
}

// MarkNoticeRead は、ログインしている利用者がお知らせを読んだ記録を残し、204 で答える。
func (h *announcementHandlers) MarkNoticeRead(
	ctx context.Context, request gen.MarkNoticeReadRequestObject,
) (gen.MarkNoticeReadResponseObject, error) {
	userID, err := loginUser(ctx)
	if err != nil {
		return authResponse{}, err
	}
	if err := h.svc.MarkNoticeRead(ctx, userID, request.NoticeId); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent), nil
}

// ListPublicNotices は、ログインしていない人に出すお知らせをすべて答える。ログインを求めず、読んだ記録も残さない。
func (h *announcementHandlers) ListPublicNotices(
	ctx context.Context, _ gen.ListPublicNoticesRequestObject,
) (gen.ListPublicNoticesResponseObject, error) {
	list, err := h.svc.PublicNotices(ctx)
	if err != nil {
		return h.fail(err)
	}
	body := make([]userNoticeBody, len(list))
	for i, n := range list {
		body[i] = newUserNoticeBody(n)
	}
	return authJSON(http.StatusOK, body), nil
}

type noticeSummaryBody struct {
	ID      string      `json:"id"`
	Title   string      `json:"title"`
	SentAt  string      `json:"sentAt"`
	Purpose purposeBody `json:"purpose"`
	Read    bool        `json:"read"`
}

type noticeListBody struct {
	Items []noticeSummaryBody `json:"items"`
	Total int                 `json:"total"`
}

// newNoticeListBody は、お知らせの一覧の1ページ p を答えの本文にする。
func newNoticeListBody(p announcement.NoticePage) noticeListBody {
	body := noticeListBody{Items: make([]noticeSummaryBody, len(p.Items)), Total: p.Total}
	for i, n := range p.Items {
		body.Items[i] = noticeSummaryBody{
			ID:      n.ID.String(),
			Title:   n.Title,
			SentAt:  japanDateTime(n.SentAt),
			Purpose: purposeBody{Code: n.Purpose.Code, Label: n.Purpose.Label},
			Read:    n.Read,
		}
	}
	return body
}

type unreadCountBody struct {
	Count int `json:"count"`
}

type userNoticeBody struct {
	ID      string      `json:"id"`
	Title   string      `json:"title"`
	Body    string      `json:"body"`
	SentAt  string      `json:"sentAt"`
	Purpose purposeBody `json:"purpose"`
}

// newUserNoticeBody は、お知らせの中身 n を答えの本文にする。
func newUserNoticeBody(n announcement.Notice) userNoticeBody {
	return userNoticeBody{
		ID:      n.ID.String(),
		Title:   n.Title,
		Body:    n.Body,
		SentAt:  japanDateTime(n.SentAt),
		Purpose: purposeBody{Code: n.Purpose.Code, Label: n.Purpose.Label},
	}
}

// VisitListNoticesResponse は、応答を書く。
func (r authResponse) VisitListNoticesResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitGetUnreadNoticeCountResponse は、応答を書く。
func (r authResponse) VisitGetUnreadNoticeCountResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitGetNoticeResponse は、応答を書く。
func (r authResponse) VisitGetNoticeResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitMarkNoticeReadResponse は、応答を書く。
func (r authResponse) VisitMarkNoticeReadResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitListPublicNoticesResponse は、応答を書く。
func (r authResponse) VisitListPublicNoticesResponse(w http.ResponseWriter) error {
	return r.write(w)
}
