// Command keirekipro は、backend の起動の入口である。
//
// 引数が無いとき、入口は、設定を読み、データベースと Redis と AWS と PDF の部品をつなぎ、
// HTTP の受け口を 8080 で開き、管理者のメールを送る裏の処理と、問い合わせ先に届いたメールを転送する裏の処理を動かす。引数が migrate のとき、入口は、データベースの管理者でつなぎ、
// マイグレーションを適用し、アプリの利用者の権限を付けて終わる。引数が grant-admin とメールアドレスのとき、入口は、
// アプリの利用者でつなぎ、そのメールアドレスの利用者に役割 ADMIN を付け、本人にメールで知らせて終わる。引数が revoke-admin とメールアドレスのとき、
// 入口は、その利用者から役割 ADMIN とパスキーを外し、本人にメールで知らせて終わる。業務の処理は持たない。
package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"sync"
	"syscall"
	"time"

	"github.com/redis/go-redis/v9"

	"github.com/DogisRiki/KeirekiPro/backend"
	"github.com/DogisRiki/KeirekiPro/backend/internal/announcement"
	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/contact"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/awsclient"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/logging"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/migrate"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/pdf"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
	"github.com/DogisRiki/KeirekiPro/backend/internal/resume"
	"github.com/DogisRiki/KeirekiPro/backend/internal/users"
)

// version は、動かしているイメージの版である。本番のイメージは、組み立てのときに -X main.version で git のコミットを入れる。
var version = "dev"

const (
	migrateCommand     = "migrate"
	grantAdminCommand  = "grant-admin"
	revokeAdminCommand = "revoke-admin"
	// serviceName は、ログの service.name に書く名前である。
	serviceName = "keirekipro"
	// listenAddr は、HTTP の受け口を開く場所である。コンテナの外から届くように、すべての宛先で 8080 を開く。
	listenAddr = ":8080"
	// shutdownTimeout は、SIGTERM を受けてから、受けている要求が終わるのを待つ最大の時間である。
	// ECS は、SIGTERM のあと stopTimeout の120秒でコンテナを強制的に止めるので、120秒より短くする。
	shutdownTimeout = 90 * time.Second
	// readHeaderTimeout は、要求のヘッダを読み終えるまでの最大の時間である。
	// ヘッダを少しずつ送って接続を持ち続ける要求で、受け口が埋まらないようにする。
	readHeaderTimeout = 20 * time.Second
	// readTimeout は、要求のヘッダと本文を読み終えるまでの最大の時間である。net/http は、本文を読み終えると期限を消すので、
	// 読み終えたあとの処理の時間は、この時間に入らない。CloudFront がアプリの答えを待つ30秒に合わせる。
	readTimeout = 30 * time.Second
	// idleTimeout は、次の要求を待つ接続を、入口が閉じるまでの時間である。ALB が通信の無い接続を保つ60秒より長くし、
	// ALB が使い回す接続を、入口が先に閉じないようにする。置かないと、net/http は readTimeout を使う。
	idleTimeout = 75 * time.Second
)

// deps は、入口が使う外とのつなぎ方である。テストは、つなぎ方の一部を替えて、失敗する場合を確かめる。
type deps struct {
	lookup        config.Lookup
	stdout        io.Writer
	listen        func() (net.Listener, error)
	migrations    func() (fs.FS, error)
	mailTemplates func() (fs.FS, error)
	newRedis      func(redisstore.Options) redis.UniversalClient
	newAWS        func(context.Context, awsclient.Options) (awsclient.Clients, error)
	newPDF        func(pdf.Options) (*pdf.Engine, error)
	// workers は、HTTP の受け口と同じ文脈で動かす裏の処理を返す。
	workers         func(*announcement.Service) []func(context.Context)
	shutdownTimeout time.Duration
}

func announcementWorkers(s *announcement.Service) []func(context.Context) {
	return []func(context.Context){announcement.NewDispatcher(s).Run, announcement.NewEventConsumer(s).Run}
}

func main() {
	os.Exit(start(os.Args[1:]))
}

func start(args []string) int {
	ctx, stop := signalContext()
	defer stop()
	return dispatch(ctx, args, deps{
		lookup: os.LookupEnv,
		stdout: os.Stdout,
		listen: func() (net.Listener, error) {
			var lc net.ListenConfig
			return lc.Listen(context.Background(), "tcp", listenAddr)
		},
		migrations:      backend.Migrations,
		mailTemplates:   backend.MailTemplates,
		newRedis:        redisstore.New,
		newAWS:          awsclient.New,
		newPDF:          pdf.New,
		workers:         announcementWorkers,
		shutdownTimeout: shutdownTimeout,
	})
}

func signalContext() (context.Context, context.CancelFunc) {
	return signal.NotifyContext(context.Background(), syscall.SIGTERM, os.Interrupt)
}

// dispatch は、引数 args が選ぶ動きを動かす。知らない引数のときは、何も動かさずに、理由をログに書いて1を返す。
// 引数にはメールアドレスが入ることがあるので、知らない引数の値はログに書かない。
func dispatch(ctx context.Context, args []string, d deps) int {
	switch {
	case len(args) == 0:
		return run(ctx, d)
	case len(args) == 1 && args[0] == migrateCommand:
		return runMigrate(ctx, d)
	case len(args) == 2 && args[0] == grantAdminCommand:
		return runGrantAdmin(ctx, d, args[1])
	case len(args) == 2 && args[0] == revokeAdminCommand:
		return runRevokeAdmin(ctx, d, args[1])
	default:
		return fail(newLogger(d.stdout, ""), "startup_failed", "引数を読めません",
			fmt.Errorf("引数は、無しか、%s の1つか、%s か %s とメールアドレスの2つにしてください(渡された引数は%d個)",
				migrateCommand, grantAdminCommand, revokeAdminCommand, len(args)))
	}
}

// runGrantAdmin は、メールアドレスが email の利用者に役割 ADMIN を付け、本人にメールで知らせて0を返す。
// すでに ADMIN を持つ利用者のときも、何も変えずに0を返す。利用者が居ないとき、利用者がパスキーを登録していないとき、
// 役割を付けられないときは、理由をログに書いて1を返す。メールを送れないときは、役割を付けたまま、ログの mail_sent を偽にして0を返す。
// メールアドレスはログに書かない。
func runGrantAdmin(ctx context.Context, d deps, email string) int {
	return withAdminCommand(ctx, d, "grant_admin_failed", func(logger *slog.Logger, service *auth.Service) (string, error) {
		result, err := service.GrantAdmin(ctx, email)
		if err != nil {
			return "管理者の役割を付けられません", err
		}
		logger.Info("admin_granted", slog.String("user.id", result.UserID.String()),
			slog.Bool("granted", result.Granted), slog.Bool("mail_sent", result.MailSent))
		return "", nil
	})
}

// runRevokeAdmin は、メールアドレスが email の利用者から役割 ADMIN とパスキーを外し、本人にメールで知らせて0を返す。
// ADMIN を持たない利用者のときも、何も変えずに0を返す。利用者が居ないときと、役割を外せないときは、何も変えずに、理由をログに書いて
// 1を返す。メールを送れないときと、メールアドレスの扱いは、runGrantAdmin と同じである。
func runRevokeAdmin(ctx context.Context, d deps, email string) int {
	return withAdminCommand(ctx, d, "revoke_admin_failed", func(logger *slog.Logger, service *auth.Service) (string, error) {
		result, err := service.RevokeAdmin(ctx, email)
		if err != nil {
			return "管理者の役割を外せません", err
		}
		logger.Info("admin_revoked", slog.String("user.id", result.UserID.String()),
			slog.Bool("revoked", result.Revoked), slog.Bool("mail_sent", result.MailSent))
		return "", nil
	})
}

// change は、失敗したときに、ログに書く文と誤りを返す。failure は、失敗をログに書くときの出来事の名前である。
func withAdminCommand(ctx context.Context, d deps, failure string, change func(*slog.Logger, *auth.Service) (string, error)) int {
	logger := newLogger(d.stdout, "")
	cfg, err := config.Load(ctx, d.lookup)
	if err != nil {
		return fail(logger, failure, "設定を読めません", err)
	}
	logger = newLogger(d.stdout, string(cfg.Env))

	pool, err := database.Open(ctx, cfg.Database)
	if err != nil {
		return fail(logger, failure, "データベースにつなげません", err)
	}
	defer pool.Close()
	clients, err := d.newAWS(ctx, cfg.AWS)
	if err != nil {
		return fail(logger, failure, "AWS のクライアントを作れません", err)
	}
	templates, err := d.mailTemplates()
	if err != nil {
		return fail(logger, failure, "メールのひな形のファイルを読めません", err)
	}

	service := auth.New(auth.Deps{
		Pool: pool, SES: clients.SES, App: cfg.App, MailTemplates: templates, Logger: logging.Named(logger, "auth"),
	})
	if message, err := change(logger, service); err != nil {
		return fail(logger, failure, message, err)
	}
	return 0
}

// runMigrate は、データベースの管理者でつなぎ、表の形の履歴を確かめ、まだ当てていないマイグレーションを版の順に当て、
// アプリの利用者の権限を付けて0を返す。どこかが失敗したときは、理由をログに書いて1を返す。
func runMigrate(ctx context.Context, d deps) int {
	logger := newLogger(d.stdout, "")
	cfg, err := config.LoadMigration(ctx, d.lookup)
	if err != nil {
		return fail(logger, "migration_failed", "設定を読めません", err)
	}
	logger = newLogger(d.stdout, string(cfg.Env))

	pool, err := database.Open(ctx, cfg.Admin)
	if err != nil {
		return fail(logger, "migration_failed", "データベースにつなげません", err)
	}
	defer pool.Close()

	files, err := d.migrations()
	if err != nil {
		return fail(logger, "migration_failed", "マイグレーションのファイルを読めません", err)
	}
	result, err := migrate.Run(ctx, pool, files, migrate.Apply)
	if err != nil {
		return fail(logger, "migration_failed", "表の形の履歴を確かめられません", err)
	}
	if err := migrate.GrantApp(ctx, pool, cfg.App.User, cfg.App.Password); err != nil {
		return fail(logger, "migration_failed", "アプリの利用者の権限を付けられません", err)
	}
	logger.Info("migration_applied",
		slog.Int("validated", len(result.Validated)), slog.Int("applied", len(result.Applied)))
	return 0
}

// run は、部品をつないで HTTP の受け口を開き、裏の処理を動かし、ctx が終わるまで要求を受ける。
// ctx が終わったら、新しい接続を断り、受けている要求が終わり、裏の処理と、要求に答えたあとの認証の処理が終わるのを待ってから、
// 部品を閉じて0を返す。
// 起動のどこかが失敗したときと、待つ時間を過ぎたときは、理由をログに書いて1を返す。
func run(ctx context.Context, d deps) int {
	logger := newLogger(d.stdout, "")
	cfg, err := config.Load(ctx, d.lookup)
	if err != nil {
		return fail(logger, "startup_failed", "設定を読めません", err)
	}
	logger = newLogger(d.stdout, string(cfg.Env))

	pool, err := database.Open(ctx, cfg.Database)
	if err != nil {
		return fail(logger, "startup_failed", "データベースにつなげません", err)
	}
	defer pool.Close()

	// AWS のクライアントは、本番の Redis につなぐトークンも作るので、Redis より先に作る
	clients, err := d.newAWS(ctx, cfg.AWS)
	if err != nil {
		return fail(logger, "startup_failed", "AWS のクライアントを作れません", err)
	}

	cfg.Redis.Tokens = clients.CacheTokens
	store := d.newRedis(cfg.Redis)
	defer func() {
		if err := store.Close(); err != nil {
			logger.LogAttrs(context.Background(), slog.LevelWarn, "redis_close_failed", logging.ErrorAttr(err, nil))
		}
	}()
	if err := store.Ping(ctx).Err(); err != nil {
		return fail(logger, "startup_failed", "Redis につなげません", err)
	}

	templates, err := d.mailTemplates()
	if err != nil {
		return fail(logger, "startup_failed", "メールのひな形のファイルを読めません", err)
	}
	authService := auth.New(auth.Deps{
		Pool:          pool,
		Redis:         store,
		SES:           clients.SES,
		App:           cfg.App,
		JWT:           cfg.JWT,
		OIDC:          cfg.OIDC,
		MailTemplates: templates,
		Logger:        logging.Named(logger, "auth"),
	})
	usersService := users.New(users.Deps{
		Pool:   pool,
		Redis:  store,
		Auth:   authService,
		S3:     clients.S3,
		Bucket: cfg.App.S3Bucket,
		// dev では、画面を開くブラウザが引けるように、署名付きの URL のホストを localhost にする
		RewritePresignHost: cfg.Env == config.EnvDev,
		AWSEndpoint:        cfg.AWS.Endpoint,
	})

	engine, err := d.newPDF(pdf.Options{Logger: logging.Named(logger, "pdf")})
	if err != nil {
		return fail(logger, "startup_failed", "PDF を作る部品を起動できません", err)
	}
	defer engine.Close()
	resumeService := resume.New(resume.Deps{
		Pool: pool, Now: time.Now, PDF: engine, Redis: store, Logger: logging.Named(logger, "resume"),
	})

	announcementService := announcement.New(announcement.Deps{
		Pool:            pool,
		Catalog:         announcement.DefaultCatalog(),
		Mailer:          announcement.NewSESMailer(clients.SES, cfg.App.SESFromAddress),
		Settings:        cfg.Announcement,
		FrontendBaseURL: cfg.App.FrontendBaseURL,
		Logger:          logging.Named(logger, "announcement"),
		Queue:           clients.SQS,
	})

	contactForwarder := contact.NewForwarder(contact.Deps{
		Queue:    clients.SQS,
		Objects:  clients.S3,
		Mail:     clients.SES,
		Bucket:   cfg.App.S3Bucket,
		From:     cfg.App.SESFromAddress,
		Settings: cfg.Contact,
		Logger:   logging.Named(logger, "contact"),
	})

	listener, err := d.listen()
	if err != nil {
		return fail(logger, "startup_failed", "HTTP の受け口を開けません", err)
	}
	server := newServer(httpapi.New(httpapi.Options{
		Logger:               logger,
		DB:                   pool,
		CORSAllowedOrigins:   cfg.App.CORSAllowedOrigins,
		Identify:             auth.Identify(authService),
		Auth:                 auth.RequireLogin(),
		AuthHandlers:         authService,
		UserHandlers:         usersService,
		ResumeHandlers:       resumeService,
		AnnouncementHandlers: announcementService,
		CookieSecure:         cfg.App.CookieSecure,
		APIBaseURL:           cfg.App.APIBaseURL,
	}), readTimeout, logger)
	served := make(chan error, 1)
	go func() { served <- server.Serve(listener) }()
	// 裏の処理は ctx が終わると止まる。HTTP の受け口が先に止まったときも止まるように、ここで止める合図を置く。
	// 止める合図は、データベースの接続を閉じるより先に送る。Dispatcher が借りた接続を返すまで、接続を閉じる処理が待つためである
	workCtx, stopWorkers := context.WithCancel(ctx)
	defer stopWorkers()
	var workers sync.WaitGroup
	for _, work := range append(d.workers(announcementService), contactForwarder.Run) {
		workers.Go(func() { work(workCtx) })
	}
	logger.Info("started", slog.String("addr", listener.Addr().String()), slog.String("version", version))

	select {
	case err := <-served:
		return fail(logger, "serve_failed", "HTTP の受け口が止まりました", err)
	case <-ctx.Done():
	}

	logger.Info("shutdown_started")
	waitCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), d.shutdownTimeout)
	defer cancel()
	if err := server.Shutdown(waitCtx); err != nil {
		err = errors.Join(err, server.Close())
		return fail(logger, "shutdown_timeout", fmt.Sprintf("受けている要求が %s のあいだに終わりません", d.shutdownTimeout), err)
	}
	// 裏の処理は、HTTP の受け口と同じ待つ時間の中で待つ
	finished := make(chan struct{})
	go func() {
		workers.Wait()
		authService.Wait()
		close(finished)
	}()
	select {
	case <-finished:
	case <-waitCtx.Done():
		return fail(logger, "shutdown_timeout", fmt.Sprintf("裏の処理が %s のあいだに終わりません", d.shutdownTimeout), waitCtx.Err())
	}
	logger.Info("stopped")
	return 0
}

// newServer は、handler で要求に答える HTTP の受け口を作る。要求のヘッダと本文を read の時間で読み終えなければ、
// 受け取りを打ち切る。
func newServer(handler http.Handler, read time.Duration, logger *slog.Logger) *http.Server {
	return &http.Server{
		Handler:           handler,
		ReadHeaderTimeout: readHeaderTimeout,
		ReadTimeout:       read,
		IdleTimeout:       idleTimeout,
		ErrorLog:          slog.NewLogLogger(logging.Named(logger, "http").Handler(), slog.LevelWarn),
	}
}

func newLogger(w io.Writer, env string) *slog.Logger {
	logger := logging.New(w, logging.Options{
		Service: logging.Service{Name: serviceName, Environment: env, Version: version},
	})
	return logging.Named(logger, "main")
}

func fail(logger *slog.Logger, event, reason string, err error) int {
	logger.LogAttrs(context.Background(), slog.LevelError, event,
		logging.ErrorAttr(fmt.Errorf("%s: %w", reason, err), nil))
	return 1
}
