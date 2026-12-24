package httpapi

import (
	"context"
	"net/http"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
)

type adminSummaryBody struct {
	ID         string `json:"id"`
	Username   string `json:"username"`
	Email      string `json:"email"`
	GrantedAt  string `json:"grantedAt"`
	HasPasskey bool   `json:"hasPasskey"`
}

type adminListBody struct {
	Items []adminSummaryBody `json:"items"`
	Total int                `json:"total"`
}

type adminCandidateBody struct {
	ID               string `json:"id"`
	Username         string `json:"username"`
	Email            string `json:"email"`
	CreatedAt        string `json:"createdAt"`
	HasPasskey       bool   `json:"hasPasskey"`
	HasVerifiedEmail bool   `json:"hasVerifiedEmail"`
	IsAdmin          bool   `json:"isAdmin"`
}

type adminCandidatesBody struct {
	Items []adminCandidateBody `json:"items"`
}

type adminChangePersonBody struct {
	Kind     auth.AdminChangePersonKind `json:"kind"`
	Username string                     `json:"username"`
	Email    string                     `json:"email"`
}

type adminRoleChangeBody struct {
	ID        string                `json:"id"`
	Type      auth.AdminChangeType  `json:"type"`
	ChangedAt string                `json:"changedAt"`
	Actor     adminChangePersonBody `json:"actor"`
	Target    adminChangePersonBody `json:"target"`
}

type adminRoleChangeListBody struct {
	Items []adminRoleChangeBody `json:"items"`
	Total int                   `json:"total"`
}

type adminRoleChangeResultBody struct {
	MailSent bool `json:"mailSent"`
}

// ListAdmins は、管理者の一覧の1ページを答える。
func (h *authHandlers) ListAdmins(ctx context.Context, req gen.ListAdminsRequestObject) (gen.ListAdminsResponseObject, error) {
	page, size, ok := pageParams(req.Params.Page, req.Params.Size)
	if !ok {
		return badRequest(), nil
	}
	admins, err := h.svc.ListAdmins(ctx, page, size)
	if err != nil {
		return h.fail(err)
	}
	body := adminListBody{Items: make([]adminSummaryBody, len(admins.Items)), Total: admins.Total}
	for i, a := range admins.Items {
		body.Items[i] = adminSummaryBody{
			ID: a.ID.String(), Username: a.Username, Email: a.Email, GrantedAt: japanDateTime(a.GrantedAt), HasPasskey: a.HasPasskey,
		}
	}
	return authJSON(http.StatusOK, body), nil
}

// SearchAdminCandidates は、管理者にする利用者を探した結果を答える。
func (h *authHandlers) SearchAdminCandidates(
	ctx context.Context, req gen.SearchAdminCandidatesRequestObject,
) (gen.SearchAdminCandidatesResponseObject, error) {
	found, err := h.svc.SearchAdminCandidates(ctx, value(req.Params.Query))
	if err != nil {
		return h.fail(err)
	}
	body := adminCandidatesBody{Items: make([]adminCandidateBody, len(found))}
	for i, c := range found {
		body.Items[i] = adminCandidateBody{
			ID: c.ID.String(), Username: c.Username, Email: c.Email, CreatedAt: japanDateTime(c.CreatedAt),
			HasPasskey: c.HasPasskey, HasVerifiedEmail: c.HasVerifiedEmail, IsAdmin: c.IsAdmin,
		}
	}
	return authJSON(http.StatusOK, body), nil
}

// StartAdminGrant は、管理者権限を付ける前の本人確認を始める。
func (h *authHandlers) StartAdminGrant(ctx context.Context, req gen.StartAdminGrantRequestObject) (gen.StartAdminGrantResponseObject, error) {
	actor, err := loginUser(ctx)
	if err != nil {
		return nil, err
	}
	options, err := h.svc.StartAdminGrant(ctx, actor, req.UserId, req.Body.Email)
	if err != nil {
		return h.fail(err)
	}
	return h.optionsResponse(options), nil
}

// GrantAdmin は、本人確認を終え、管理者権限を付ける。
func (h *authHandlers) GrantAdmin(ctx context.Context, req gen.GrantAdminRequestObject) (gen.GrantAdminResponseObject, error) {
	actor, err := loginUser(ctx)
	if err != nil {
		return nil, err
	}
	sent, err := h.svc.CompleteAdminGrant(ctx, actor, req.UserId, value(req.Params.PasskeyCeremony), *req.Body)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, adminRoleChangeResultBody{MailSent: sent}, h.usedCeremony()), nil
}

// StartAdminRevoke は、管理者権限を解除する前の本人確認を始める。
func (h *authHandlers) StartAdminRevoke(ctx context.Context, req gen.StartAdminRevokeRequestObject) (gen.StartAdminRevokeResponseObject, error) {
	actor, err := loginUser(ctx)
	if err != nil {
		return nil, err
	}
	options, err := h.svc.StartAdminRevoke(ctx, actor, req.UserId)
	if err != nil {
		return h.fail(err)
	}
	return h.optionsResponse(options), nil
}

// RevokeAdmin は、本人確認を終え、管理者権限を解除する。
func (h *authHandlers) RevokeAdmin(ctx context.Context, req gen.RevokeAdminRequestObject) (gen.RevokeAdminResponseObject, error) {
	actor, err := loginUser(ctx)
	if err != nil {
		return nil, err
	}
	sent, err := h.svc.CompleteAdminRevoke(ctx, actor, req.UserId, value(req.Params.PasskeyCeremony), *req.Body)
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, adminRoleChangeResultBody{MailSent: sent}, h.usedCeremony()), nil
}

// ListAdminRoleChanges は、管理者権限の変更履歴の1ページを答える。
func (h *authHandlers) ListAdminRoleChanges(
	ctx context.Context, req gen.ListAdminRoleChangesRequestObject,
) (gen.ListAdminRoleChangesResponseObject, error) {
	page, size, ok := pageParams(req.Params.Page, req.Params.Size)
	if !ok {
		return badRequest(), nil
	}
	changes, err := h.svc.ListAdminRoleChanges(ctx, page, size)
	if err != nil {
		return h.fail(err)
	}
	body := adminRoleChangeListBody{Items: make([]adminRoleChangeBody, len(changes.Items)), Total: changes.Total}
	for i, c := range changes.Items {
		body.Items[i] = adminRoleChangeBody{
			ID: c.ID.String(), Type: c.Type, ChangedAt: japanDateTime(c.ChangedAt),
			Actor: adminChangePersonBody(c.Actor), Target: adminChangePersonBody(c.Target),
		}
	}
	return authJSON(http.StatusOK, body), nil
}

// VisitListAdminsResponse は、応答を書く。
func (r authResponse) VisitListAdminsResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitSearchAdminCandidatesResponse は、応答を書く。
func (r authResponse) VisitSearchAdminCandidatesResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitStartAdminGrantResponse は、応答を書く。
func (r authResponse) VisitStartAdminGrantResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitGrantAdminResponse は、応答を書く。
func (r authResponse) VisitGrantAdminResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitStartAdminRevokeResponse は、応答を書く。
func (r authResponse) VisitStartAdminRevokeResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitRevokeAdminResponse は、応答を書く。
func (r authResponse) VisitRevokeAdminResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitListAdminRoleChangesResponse は、応答を書く。
func (r authResponse) VisitListAdminRoleChangesResponse(w http.ResponseWriter) error {
	return r.write(w)
}
