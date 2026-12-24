package auth

import (
	"context"
	"fmt"
	"io/fs"
	"strings"
	"text/template"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/service/ses"
	"github.com/aws/aws-sdk-go-v2/service/ses/types"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
)

const (
	mailCharset    = "UTF-8"
	mailTimeFormat = "2006/01/02 15:04"
)

type mail struct {
	template string
	subject  string
	values   map[string]string
}

// link は確認のリンクで、lifetime は「24時間」や「10分」のようなリンクの有効な時間の文である。
func emailVerificationMail(app config.App, link, lifetime string) mail {
	return mail{
		template: "email-verification.txt",
		subject:  "【" + app.SiteName + "】メールアドレスの確認",
		values: map[string]string{
			"verificationLink": link,
			"linkLifetime":     lifetime,
			"siteName":         app.SiteName,
			"siteUrl":          app.FrontendBaseURL,
		},
	}
}

func accountExistsMail(app config.App) mail {
	return mail{
		template: "account-exists.txt",
		subject:  "【" + app.SiteName + "】アカウント登録済みのお知らせ",
		values: map[string]string{
			"loginUrl":         app.FrontendBaseURL + "/login",
			"passwordResetUrl": app.FrontendBaseURL + "/password/reset",
			"siteName":         app.SiteName,
			"siteUrl":          app.FrontendBaseURL,
		},
	}
}

func emailNotSettableMail(app config.App) mail {
	return mail{
		template: "email-not-settable.txt",
		subject:  "【" + app.SiteName + "】メールアドレスを設定できないお知らせ",
		values: map[string]string{
			"loginUrl": app.FrontendBaseURL + "/login",
			"siteName": app.SiteName,
			"siteUrl":  app.FrontendBaseURL,
		},
	}
}

func passwordResetMail(app config.App, link string) mail {
	return mail{
		template: "password-reset.txt",
		subject:  "【" + app.SiteName + "】パスワードリセットのご案内",
		values: map[string]string{
			"resetLink": link,
			"siteName":  app.SiteName,
			"siteUrl":   app.FrontendBaseURL,
		},
	}
}

func twoFactorCodeMail(app config.App, code string) mail {
	return mail{
		template: "two-factor-auth.txt",
		subject:  "【" + app.SiteName + "】2段階認証コードのお知らせ",
		values: map[string]string{
			"code":     code,
			"siteName": app.SiteName,
			"siteUrl":  app.SiteURL,
		},
	}
}

func userRegisteredMail(app config.App, username string) mail {
	return mail{
		template: "user-registered.txt",
		subject:  "【" + app.SiteName + "】新規登録完了のお知らせ",
		values: map[string]string{
			"username": username,
			"siteName": app.SiteName,
			"siteUrl":  app.SiteURL,
		},
	}
}

func passkeyEnrollmentMail(app config.App, link string) mail {
	return mail{
		template: "passkey-enrollment.txt",
		subject:  "【" + app.SiteName + "】パスキー再登録のご案内",
		values: map[string]string{
			"enrollmentLink": link,
			"siteName":       app.SiteName,
			"siteUrl":        app.FrontendBaseURL,
		},
	}
}

// at は、日本の時刻の見た目の値である。
func passkeyRegisteredMail(app config.App, username, passkey string, at time.Time) mail {
	return mail{
		template: "passkey-registered.txt",
		subject:  "【" + app.SiteName + "】パスキー登録のお知らせ",
		values: map[string]string{
			"username":     username,
			"passkeyName":  passkey,
			"registeredAt": at.Format(mailTimeFormat),
			"siteName":     app.SiteName,
			"siteUrl":      app.SiteURL,
		},
	}
}

// at は、日本の時刻の見た目の値である。
func passkeyDeletedMail(app config.App, username, passkey string, at time.Time) mail {
	return mail{
		template: "passkey-deleted.txt",
		subject:  "【" + app.SiteName + "】パスキー削除のお知らせ",
		values: map[string]string{
			"username":    username,
			"passkeyName": passkey,
			"deletedAt":   at.Format(mailTimeFormat),
			"siteName":    app.SiteName,
			"siteUrl":     app.SiteURL,
		},
	}
}

// at は、日本の時刻の見た目の値である。
func adminGrantedMail(app config.App, username string, at time.Time) mail {
	return mail{
		template: "admin-granted.txt",
		subject:  "【" + app.SiteName + "】管理者権限付与のお知らせ",
		values: map[string]string{
			"username":  username,
			"grantedAt": at.Format(mailTimeFormat),
			"siteName":  app.SiteName,
			"siteUrl":   app.SiteURL,
		},
	}
}

// at は、日本の時刻の見た目の値である。
func adminRevokedMail(app config.App, username string, at time.Time) mail {
	return mail{
		template: "admin-revoked.txt",
		subject:  "【" + app.SiteName + "】管理者権限解除のお知らせ",
		values: map[string]string{
			"username":  username,
			"revokedAt": at.Format(mailTimeFormat),
			"siteName":  app.SiteName,
			"siteUrl":   app.SiteURL,
		},
	}
}

func userDeletedMail(app config.App, username string) mail {
	return mail{
		template: "user-deleted.txt",
		subject:  "【" + app.SiteName + "】退会手続き完了のお知らせ",
		values: map[string]string{
			"username": username,
			"siteName": app.SiteName,
			"siteUrl":  app.SiteURL,
		},
	}
}

// 送り出しを再試行しない。
func (s *Service) sendMail(ctx context.Context, to string, m mail) error {
	body, err := renderMail(s.deps.MailTemplates, m)
	if err != nil {
		return err
	}
	_, err = s.deps.SES.SendEmail(ctx, &ses.SendEmailInput{
		Source:      aws.String(s.deps.App.SESFromAddress),
		Destination: &types.Destination{ToAddresses: []string{to}},
		Message: &types.Message{
			Subject: &types.Content{Data: aws.String(m.subject), Charset: aws.String(mailCharset)},
			Body: &types.Body{
				Text: &types.Content{Data: aws.String(body), Charset: aws.String(mailCharset)},
			},
		},
	})
	if err != nil {
		return fmt.Errorf("メール %s を送れない: %w", m.template, err)
	}
	return nil
}

func renderMail(fsys fs.FS, m mail) (string, error) {
	tmpl, err := loadMailTemplate(fsys, m.template)
	if err != nil {
		return "", err
	}
	var b strings.Builder
	if err := tmpl.Execute(&b, m.values); err != nil {
		return "", fmt.Errorf("メールのひな形 %s に値を差し込めない: %w", m.template, err)
	}
	return b.String(), nil
}

// 差し込む値が無い {{.名前}} は、空の文字にせず、差し込むときの誤りにする。
func loadMailTemplate(fsys fs.FS, name string) (*template.Template, error) {
	src, err := fs.ReadFile(fsys, name)
	if err != nil {
		return nil, fmt.Errorf("メールのひな形 %s を読めない: %w", name, err)
	}
	tmpl, err := template.New(name).Option("missingkey=error").Parse(string(src))
	if err != nil {
		return nil, fmt.Errorf("メールのひな形 %s を組み立てられない: %w", name, err)
	}
	return tmpl, nil
}
