package resume

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/logging"
)

// ExportFormat は、出力の形式である。
type ExportFormat string

// 出力の形式。値は、設定を付けた出力の本文の format の値と同じである。
const (
	ExportPDF      ExportFormat = "pdf"
	ExportMarkdown ExportFormat = "markdown"
)

// 出力の結果の Content-Type である。Markdown にだけ charset を付ける。
const (
	contentTypePDF      = "application/pdf"
	contentTypeMarkdown = "text/markdown;charset=utf-8"
)

// pdfExportTimeout は、PDF の出力で、順番を待つ時間と作る時間を合わせた上限である。
// CloudFront が答えを待つ30秒より短くし、利用者に文言で答える時間を残す。
const pdfExportTimeout = 25 * time.Second

// PDFRenderer は、PDF の HTML から PDF を作る部品である。internal/platform/pdf の *Engine が満たす。
type PDFRenderer interface {
	Render(ctx context.Context, html string) ([]byte, error)
}

// Export は、出力の結果である。HTTP の受け口は、この値から答えのヘッダと本文を書く。
type Export struct {
	// Body は、PDF か Markdown かバックアップのファイルのバイトである。
	Body []byte
	// ContentType は、答えの Content-Type である。
	ContentType string
	// FileName は、経歴書の名前から作った名前に、.pdf か .md か _backup.json を付けたファイル名である。
	FileName string
	// Inline は、設定を付けた出力で出し方が inline のとき真である。
	Inline bool
}

var (
	// errPDFRendererMissing は、Deps の PDF が nil のときに PDF を求められた、組み立ての誤りである。
	errPDFRendererMissing = errors.New("resume: PDF を作る部品が渡されていない")
	// errExportFormatUnknown は、知らない出力の形式を求められた、呼び出し方の誤りである。
	errExportFormatUnknown = errors.New("resume: 知らない出力の形式")
)

// ExportResume は、設定を付けずに経歴書を出力する。PDF は既定の設定で作り、出し方は attachment にする。
func (s *Service) ExportResume(ctx context.Context, userID uuid.UUID, resumeID string, format ExportFormat) (Export, error) {
	return s.export(ctx, userID, resumeID, format, func() (pdfSettings, error) { return defaultPDFSettings(), nil }, false)
}

// ExportResumeWithSettings は、本文の設定を付けて経歴書を出力する。body は読まずに受け取った本文のバイトの並びである。
// 経歴書を読む前に本文を断る条件で確かめ、断る本文には経歴書によらず本文の誤りで答える。
// 形式が markdown のときは、本文に PDF の設定があっても使わず、直さない。
func (s *Service) ExportResumeWithSettings(ctx context.Context, userID uuid.UUID, resumeID string, body []byte) (Export, error) {
	req, err := decodeExportBody(body)
	if err != nil {
		return Export{}, err
	}
	settings := func() (pdfSettings, error) { return normalizePDFSettings(*req.PDFSettings) }
	return s.export(ctx, userID, resumeID, ExportFormat(req.Format), settings, req.Disposition == "inline")
}

// export は、経歴書を読み、出力の前提を確かめてから、出力を作る。PDF の部品が無いときは、データベースを読む前に誤りを返す。
// 経歴書の ID が読めないとき、経歴書が無いとき、ほかの利用者の経歴書のときは、どれも 404 の誤りを返す。
// PDF は、経歴書の ID を読めたら、データベースを読む前に1件数える(countPDF)。上限に達していれば、PDF を作らずに
// MessagePDFLimited の誤りを返す。
// PDF は、利用者の順番が来てから経歴書を読む。待つ要求に、経歴書の中身とデータベースの接続を持たせないためである。
func (s *Service) export(ctx context.Context, userID uuid.UUID, resumeID string, format ExportFormat,
	settings func() (pdfSettings, error), inline bool,
) (Export, error) {
	if format == ExportPDF && s.deps.PDF == nil {
		return Export{}, errPDFRendererMissing
	}
	id, ok := parseID(resumeID)
	if !ok {
		return Export{}, errResumeNotFound()
	}
	if format == ExportPDF {
		counted, err := s.countPDF(ctx, userID)
		if err != nil {
			return Export{}, err
		}
		if !counted {
			return Export{}, auth.ErrBusiness(MessagePDFLimited)
		}
	}
	build := func(ctx context.Context) (Export, error) {
		r, found, err := poolStore(s.deps.Pool).findResume(ctx, userID, id)
		if err != nil {
			return Export{}, err
		}
		if !found {
			return Export{}, errResumeNotFound()
		}
		if e := checkExportRule(&r, inline); e != nil {
			return Export{}, e
		}
		return s.buildExport(ctx, r, format, settings, inline)
	}
	if format == ExportPDF {
		return s.inPDFTurn(ctx, userID, build)
	}
	return build(ctx)
}

// inPDFTurn は、利用者 userID の PDF の順番を待ってから、build で PDF の出力を作る。
// 順番を待ち始めてから pdfExportTimeout で作り終わらなければ打ち切り、ログを書いて MessagePDFTimeout の誤りを返す。
// 要求が先に終わったときと、そのほかの失敗は、誤りをそのまま返す。
func (s *Service) inPDFTurn(ctx context.Context, userID uuid.UUID, build func(ctx context.Context) (Export, error)) (Export, error) {
	limited, cancel := context.WithTimeout(ctx, pdfExportTimeout)
	defer cancel()
	e, err := func() (Export, error) {
		done, err := s.pdfTurns.Wait(limited, userID)
		if err != nil {
			return Export{}, err
		}
		defer done()
		return build(limited)
	}()
	if err != nil && limited.Err() != nil && ctx.Err() == nil {
		s.deps.Logger.LogAttrs(ctx, slog.LevelWarn, "pdf_export_timeout", logging.ErrorAttr(err, nil))
		return Export{}, auth.ErrBusiness(MessagePDFTimeout)
	}
	return e, err
}

// buildExport は、出力の前提を満たす経歴書から、形式ごとの本文と Content-Type とファイル名を作る。
// PDF の設定は、PDF を作るときだけ settings で求める。PDF の部品の誤りと時間切れは、そのまま返す。
func (s *Service) buildExport(ctx context.Context, r Resume, format ExportFormat,
	settings func() (pdfSettings, error), inline bool,
) (Export, error) {
	m := buildExportModel(r)
	name := sanitizeFileName(r.Name)
	switch format {
	case ExportMarkdown:
		body, err := renderMarkdown(m)
		if err != nil {
			return Export{}, err
		}
		return Export{Body: body, ContentType: contentTypeMarkdown, FileName: name + ".md", Inline: inline}, nil
	case ExportPDF:
		ps, err := settings()
		if err != nil {
			return Export{}, err
		}
		html, err := renderPDFHTML(m, ps)
		if err != nil {
			return Export{}, err
		}
		body, err := s.deps.PDF.Render(ctx, html)
		if err != nil {
			return Export{}, err
		}
		return Export{Body: body, ContentType: contentTypePDF, FileName: name + ".pdf", Inline: inline}, nil
	}
	return Export{}, errExportFormatUnknown
}
