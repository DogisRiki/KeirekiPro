// Package config は、起動時に1回だけ、環境変数と Secrets Manager から設定を読む。
// 既定の値は、prod と dev と test の環境ごとに決める。test の既定の値は dev と同じである。
package config

import (
	"context"
	"encoding/json"
	"fmt"
	"net"
	"strconv"
	"strings"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/service/secretsmanager"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/awsclient"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

// Env は、動かす環境の名前である。
type Env string

// 環境の名前の3つの値である。
const (
	EnvProd Env = "prod"
	EnvDev  Env = "dev"
	EnvTest Env = "test"
)

// Lookup は、環境変数を1つ読む関数である。起動の入口は os.LookupEnv を渡す。
type Lookup func(key string) (string, bool)

// App は、サイトと画面と Cookie と送り先の設定である。
type App struct {
	// ApplicationName は、アプリケーションの名前である。メールアドレスの確認とパスワードの再設定のメールの siteName に使う
	ApplicationName string
	SiteName        string
	SiteURL         string
	// APIBaseURL は、本番で API の URL を組み立てる元である。dev と test では空にし、要求から組み立てる。
	APIBaseURL         string
	FrontendBaseURL    string
	CORSAllowedOrigins []string
	CookieSecure       bool
	SESFromAddress     string
	S3Bucket           string
}

// JWT は、ログインの状態を表すトークンの設定である。
type JWT struct {
	Secret               string
	AccessTokenValidity  time.Duration
	RefreshTokenValidity time.Duration
}

// Provider は、外部のログインの1つの提供元の設定である。
type Provider struct {
	AuthURL      string
	TokenURL     string
	UserInfoURL  string
	Scopes       string
	ClientID     string
	ClientSecret string
}

// OIDC は、外部のログインの2つの提供元の設定である。
type OIDC struct {
	Google Provider
	GitHub Provider
}

// Migration は、マイグレーションと、アプリの利用者の権限の付与に使う設定である。
type Migration struct {
	Env Env
	// Admin は、表の持ち主である管理者でのつなぎ先である。
	Admin database.Options
	// App は、アプリの利用者でのつなぎ先である。
	App database.Options
}

// Announcement は、管理者が送るメールとお知らせを送る処理と、SES の送った結果を受け取る処理の設定である。
type Announcement struct {
	// ConfigurationSetName は、送るメールに付ける SES の configuration set の名前である。
	// 空なら付けない(dev と test)。
	ConfigurationSetName string
	// EventsQueueName は、SES の送った結果が届く SQS のキューの名前である。
	// 空なら結果を受け取らない(dev と test)。
	EventsQueueName string
	// SendRatePerSecond は、1秒に送るメールの数の上限である。
	SendRatePerSecond int
	// PollInterval は、予約の日時を過ぎた送信を確かめる間隔である。
	PollInterval time.Duration
}

// Config は、Go 版の設定のすべてである。
type Config struct {
	Env          Env
	App          App
	JWT          JWT
	OIDC         OIDC
	Database     database.Options
	Redis        redisstore.Options
	AWS          awsclient.Options
	Announcement Announcement
}

// region は、AWS のリージョンである。
const region = "ap-northeast-1"

// localstackEndpoint は、dev と test で AWS の代わりにつなぐ localstack の URL である。
const localstackEndpoint = "http://localstack:4566"

// 秘密の値の名前である。terraform の Secrets Manager の秘密の値と同じ名前にする。
// 管理者の利用者名とパスワードを持つ keirekipro/rds は、アプリから読めないので、ここに書かない。
const (
	nameRDSApp = "keirekipro/rds-app"
	nameJWT    = "keirekipro/jwt"
	nameOIDC   = "keirekipro/oidc"
)

// 本番の管理者の利用者名とパスワードを、マイグレーションを流すコンテナだけに渡す環境変数の名前である。
// terraform の ECS のタスクの定義と同じ名前にする。
const (
	envDBAdminUser  = "KEIREKIPRO_DB_ADMIN_USERNAME"
	envDBAdminValue = "KEIREKIPRO_DB_ADMIN_PASSWORD"
)

// 本番の Redis のつなぎ先を渡す環境変数の名前である。terraform の ECS のタスクの定義と同じ名前にする。
const (
	envRedisHost      = "KEIREKIPRO_REDIS_HOST"
	envRedisPort      = "KEIREKIPRO_REDIS_PORT"
	envRedisUsername  = "KEIREKIPRO_REDIS_USERNAME"
	envRedisCacheName = "KEIREKIPRO_REDIS_CACHE_NAME"
)

// defaultAWSEndpoint は、KEIREKIPRO_AWS_ENDPOINT が無いときの AWS の接続先である。本番は空にし、本当の AWS につなぐ。
func defaultAWSEndpoint(env Env) string {
	if env == EnvProd {
		return ""
	}
	return localstackEndpoint
}

// Load は、環境変数と Secrets Manager から設定を読む。
// 足りない値と読めない秘密の値は、値を書かずに、名前だけでエラーにする。
func Load(ctx context.Context, lookup Lookup) (Config, error) {
	env, err := loadEnv(lookup)
	if err != nil {
		return Config{}, err
	}
	cfg := Config{
		Env:          env,
		App:          defaultApp(env),
		JWT:          JWT{AccessTokenValidity: 10 * time.Minute, RefreshTokenValidity: 7 * 24 * time.Hour},
		OIDC:         defaultOIDC(lookup),
		AWS:          awsOptions(lookup, env),
		Announcement: defaultAnnouncement(env),
	}

	secrets, err := newSecretReader(ctx, cfg.AWS)
	if err != nil {
		return Config{}, err
	}

	if env == EnvProd {
		err = loadProdConnections(ctx, secrets, lookup, &cfg)
	} else {
		err = loadDevConnections(lookup, &cfg)
	}
	if err != nil {
		return Config{}, err
	}

	// 外部のログインの秘密の値は、どの環境でも Secrets Manager から読む
	if err := loadOIDCClients(ctx, secrets, &cfg.OIDC); err != nil {
		return Config{}, err
	}
	return cfg, nil
}

// LoadMigration は、マイグレーションと、アプリの利用者の権限の付与に使う設定だけを読む。
// 足りない値と読めない秘密の値は、値を書かずに、名前だけでエラーにする。
func LoadMigration(ctx context.Context, lookup Lookup) (Migration, error) {
	env, err := loadEnv(lookup)
	if err != nil {
		return Migration{}, err
	}
	if env != EnvProd {
		app, err := loadDevDatabase(lookup)
		if err != nil {
			return Migration{}, err
		}
		admin := app
		admin.User = getenv(lookup, "DB_ADMIN_USERNAME", "postgres")
		admin.Password = getenv(lookup, "DB_ADMIN_PASSWORD", "postgres")
		return Migration{Env: env, Admin: admin, App: app}, nil
	}

	values, err := requireEnv(lookup, envDBAdminUser, envDBAdminValue)
	if err != nil {
		return Migration{}, err
	}
	secrets, err := newSecretReader(ctx, awsOptions(lookup, env))
	if err != nil {
		return Migration{}, err
	}
	app, err := loadProdDatabase(ctx, secrets)
	if err != nil {
		return Migration{}, err
	}
	admin := app
	admin.User, admin.Password = values[envDBAdminUser], values[envDBAdminValue]
	return Migration{Env: env, Admin: admin, App: app}, nil
}

// LoadDatabase は、アプリの利用者でデータベースにつなぐ設定だけを読む。本番では秘密の値 keirekipro/rds-app から、
// dev と test では環境変数から読む。足りない値と読めない秘密の値は、値を書かずに、名前だけでエラーにする。
func LoadDatabase(ctx context.Context, lookup Lookup) (Env, database.Options, error) {
	env, err := loadEnv(lookup)
	if err != nil {
		return "", database.Options{}, err
	}
	var db database.Options
	if env != EnvProd {
		db, err = loadDevDatabase(lookup)
	} else {
		var secrets secretReader
		if secrets, err = newSecretReader(ctx, awsOptions(lookup, env)); err == nil {
			db, err = loadProdDatabase(ctx, secrets)
		}
	}
	if err != nil {
		return "", database.Options{}, err
	}
	return env, db, nil
}

// awsOptions は、環境ごとの AWS のつなぎ先を返す。
func awsOptions(lookup Lookup, env Env) awsclient.Options {
	return awsclient.Options{Region: region, Endpoint: getenv(lookup, "KEIREKIPRO_AWS_ENDPOINT", defaultAWSEndpoint(env))}
}

func loadEnv(lookup Lookup) (Env, error) {
	value, ok := lookup("KEIREKIPRO_ENV")
	if !ok || value == "" {
		return EnvDev, nil
	}
	switch env := Env(value); env {
	case EnvProd, EnvDev, EnvTest:
		return env, nil
	default:
		return "", fmt.Errorf("config: KEIREKIPRO_ENV は %s %s %s のどれかにしてください", EnvProd, EnvDev, EnvTest)
	}
}

// defaultApp は、環境ごとの既定の値を返す。test は dev と同じにする。
func defaultApp(env Env) App {
	// dev と test の CORS の許す送り元は、画面に加えて、API の説明画面も許す。開発者が説明画面の「Try it out」で API を呼べるようにするためである
	app := App{
		ApplicationName:    "keirekipro",
		SiteName:           "KeirekiPro",
		SiteURL:            "https://app.keirekipro.click",
		FrontendBaseURL:    "http://localhost:5173",
		CORSAllowedOrigins: []string{"http://localhost:5173", "http://localhost:8082"},
		SESFromAddress:     "no-reply@keirekipro.click",
		S3Bucket:           "keirekipro-storage",
	}
	if env == EnvProd {
		app.APIBaseURL = "https://app.keirekipro.click"
		app.FrontendBaseURL = "https://app.keirekipro.click"
		app.CORSAllowedOrigins = []string{"https://app.keirekipro.click"}
		app.CookieSecure = true
		app.SESFromAddress = "info@keirekipro.click"
	}
	return app
}

// defaultAnnouncement は、環境ごとの送る処理の既定の値を返す。test は dev と同じにする。
// dev と test には SES の configuration set と結果のキューが無いので、名前を空にする。
func defaultAnnouncement(env Env) Announcement {
	announcement := Announcement{SendRatePerSecond: 2, PollInterval: 60 * time.Second}
	if env == EnvProd {
		announcement.ConfigurationSetName = "keirekipro-config-set"
		announcement.EventsQueueName = "keirekipro-ses-events"
	}
	return announcement
}

// defaultOIDC は、外部のログインの2つの提供元の接続先の URL と scope の既定の値を返す。
// 接続先の URL は KEIREKIPRO_OIDC_* で替えられる。
func defaultOIDC(lookup Lookup) OIDC {
	return OIDC{
		Google: Provider{
			AuthURL:     getenv(lookup, "KEIREKIPRO_OIDC_GOOGLE_AUTH_URL", "https://accounts.google.com/o/oauth2/v2/auth"),
			TokenURL:    getenv(lookup, "KEIREKIPRO_OIDC_GOOGLE_TOKEN_URL", "https://oauth2.googleapis.com/token"),
			UserInfoURL: getenv(lookup, "KEIREKIPRO_OIDC_GOOGLE_USERINFO_URL", "https://openidconnect.googleapis.com/v1/userinfo"),
			Scopes:      "openid email profile",
		},
		GitHub: Provider{
			AuthURL:     getenv(lookup, "KEIREKIPRO_OIDC_GITHUB_AUTH_URL", "https://github.com/login/oauth/authorize"),
			TokenURL:    getenv(lookup, "KEIREKIPRO_OIDC_GITHUB_TOKEN_URL", "https://github.com/login/oauth/access_token"),
			UserInfoURL: getenv(lookup, "KEIREKIPRO_OIDC_GITHUB_USERINFO_URL", "https://api.github.com/user"),
			Scopes:      "read:user user:email",
		},
	}
}

// loadProdConnections は、本番のデータベースと JWT の値を秘密の値から、Redis のつなぎ先を環境変数から読む。
func loadProdConnections(ctx context.Context, secrets secretReader, lookup Lookup, cfg *Config) error {
	var err error
	if cfg.Database, err = loadProdDatabase(ctx, secrets); err != nil {
		return err
	}

	if cfg.Redis, err = loadProdRedis(lookup); err != nil {
		return err
	}

	jwt, err := secrets.read(ctx, nameJWT, "jwt-secret")
	if err != nil {
		return err
	}
	cfg.JWT.Secret = jwt["jwt-secret"]
	return nil
}

// loadProdDatabase は、本番のデータベースに、アプリの利用者でつなぐためのつなぎ先を、秘密の値から読む。
func loadProdDatabase(ctx context.Context, secrets secretReader) (database.Options, error) {
	rds, err := secrets.read(ctx, nameRDSApp, "host", "port", "database", "username", "password")
	if err != nil {
		return database.Options{}, err
	}
	port, err := parsePort(rds["port"], nameRDSApp+" の port")
	if err != nil {
		return database.Options{}, err
	}
	return database.Options{
		Host: rds["host"], Port: port, Database: rds["database"], User: rds["username"], Password: rds["password"],
		RootCAs: database.RDSRootCAs,
	}, nil
}

// loadProdRedis は、本番の Redis のつなぎ先を、ECS のタスクの定義(terraform/modules/ecs)が渡す環境変数から読む。
// 本番は IAM の認証でつなぐので、パスワードを持たない。
func loadProdRedis(lookup Lookup) (redisstore.Options, error) {
	values, err := requireEnv(lookup, envRedisHost, envRedisPort, envRedisUsername, envRedisCacheName)
	if err != nil {
		return redisstore.Options{}, err
	}
	if _, err := parsePort(values[envRedisPort], envRedisPort); err != nil {
		return redisstore.Options{}, err
	}
	return redisstore.Options{
		Addr:      net.JoinHostPort(values[envRedisHost], values[envRedisPort]),
		Username:  values[envRedisUsername],
		CacheName: values[envRedisCacheName],
		Cluster:   true,
		TLS:       true,
	}, nil
}

// loadDevConnections は、dev と test のデータベースと Redis と JWT の値を、DB_ と REDIS_ で始まる環境変数と JWT_SECRET から読む。
// 開発環境の compose.yaml は、この名前の環境変数で接続先を渡す。
func loadDevConnections(lookup Lookup, cfg *Config) error {
	var err error
	if cfg.Database, err = loadDevDatabase(lookup); err != nil {
		return err
	}
	redisPort := getenv(lookup, "REDIS_PORT", "6379")
	if _, err := parsePort(redisPort, "REDIS_PORT"); err != nil {
		return err
	}
	cfg.Redis = redisstore.Options{
		Addr:     net.JoinHostPort(getenv(lookup, "REDIS_HOST", "localhost"), redisPort),
		Password: getenv(lookup, "REDIS_PASSWORD", ""),
	}
	cfg.JWT.Secret = getenv(lookup, "JWT_SECRET", "default-jwt-secret-for-development")
	loadDevApp(lookup, &cfg.App)
	return nil
}

// loadDevDatabase は、dev と test のデータベースに、アプリの利用者でつなぐためのつなぎ先を、環境変数から読む。
func loadDevDatabase(lookup Lookup) (database.Options, error) {
	port, err := parsePort(getenv(lookup, "DB_PORT", "5432"), "DB_PORT")
	if err != nil {
		return database.Options{}, err
	}
	return database.Options{
		Host:     getenv(lookup, "DB_HOST", "localhost"),
		Port:     port,
		Database: getenv(lookup, "DB_NAME", "keireki_pro"),
		User:     getenv(lookup, "DB_USERNAME", "keirekipro_app"),
		Password: getenv(lookup, "DB_PASSWORD", "keirekipro_app"),
	}, nil
}

// loadDevApp は、dev と test の画面の URL と CORS の許す送り元を、KEIREKIPRO_FRONTEND_BASE_URL と
// KEIREKIPRO_CORS_ALLOWED_ORIGINS(「,」で区切った一覧)で替える。
// 画面確認の開発サーバ(.claude/scripts/parallel/ui.sh)は、枠ごとに別のポートで画面を開き、そこから Go 版を呼ぶためである。
// 本番では読まない。本番の値は defaultApp のとおりに決める。
func loadDevApp(lookup Lookup, app *App) {
	app.FrontendBaseURL = getenv(lookup, "KEIREKIPRO_FRONTEND_BASE_URL", app.FrontendBaseURL)
	var origins []string
	for _, origin := range strings.Split(getenv(lookup, "KEIREKIPRO_CORS_ALLOWED_ORIGINS", ""), ",") {
		if origin = strings.TrimSpace(origin); origin != "" {
			origins = append(origins, origin)
		}
	}
	if len(origins) > 0 {
		app.CORSAllowedOrigins = origins
	}
}

// loadOIDCClients は、外部のログインの2つの提供元のクライアントの値を、1つの秘密の値から読む。
func loadOIDCClients(ctx context.Context, secrets secretReader, oidc *OIDC) error {
	values, err := secrets.read(ctx, nameOIDC, "google_client_id", "google_client_secret", "github_client_id", "github_client_secret")
	if err != nil {
		return err
	}
	oidc.Google.ClientID, oidc.Google.ClientSecret = values["google_client_id"], values["google_client_secret"]
	oidc.GitHub.ClientID, oidc.GitHub.ClientSecret = values["github_client_id"], values["github_client_secret"]
	return nil
}

// getenv は、環境変数を読み、無いか空なら既定の値を返す。
// 空の値を渡す使い方が無いので、空の値は無いものと同じに扱う。
func getenv(lookup Lookup, key, fallback string) string {
	if value, ok := lookup(key); ok && value != "" {
		return value
	}
	return fallback
}

// requireEnv は、keys の環境変数をすべて読む。無いか空の値があれば、その名前を書いた誤りを返す。
func requireEnv(lookup Lookup, keys ...string) (map[string]string, error) {
	values := make(map[string]string, len(keys))
	for _, key := range keys {
		if values[key] = getenv(lookup, key, ""); values[key] == "" {
			return nil, fmt.Errorf("config: 環境変数 %s の値がありません", key)
		}
	}
	return values, nil
}

// parsePort は、ポートの番号を読む。誤りには、値を書かずに name だけを書く。
func parsePort(value, name string) (int, error) {
	port, err := strconv.Atoi(value)
	if err != nil || port < 1 || port > 65535 {
		return 0, fmt.Errorf("config: %s をポートの番号として読めません", name)
	}
	return port, nil
}

// secretReader は、Secrets Manager の秘密の値を JSON として読む。
type secretReader struct {
	client *secretsmanager.Client
}

func newSecretReader(ctx context.Context, opts awsclient.Options) (secretReader, error) {
	clients, err := awsclient.New(ctx, opts)
	if err != nil {
		return secretReader{}, fmt.Errorf("config: %w", err)
	}
	return secretReader{client: clients.SecretsManager}, nil
}

// read は、秘密の値 name を読み、keys のすべてが空でない値を持つことを確かめる。
// 誤りには、秘密の値の中身を書かない。
func (r secretReader) read(ctx context.Context, name string, keys ...string) (map[string]string, error) {
	out, err := r.client.GetSecretValue(ctx, &secretsmanager.GetSecretValueInput{SecretId: aws.String(name)})
	if err != nil {
		// Secrets Manager の誤りは、要求と応答の識別子と誤りの種類だけを持ち、秘密の値の中身を持たない
		return nil, fmt.Errorf("config: 秘密の値 %s を読めません: %w", name, err)
	}
	var values map[string]string
	if err := json.Unmarshal([]byte(aws.ToString(out.SecretString)), &values); err != nil {
		// JSON の誤りは中身の一部を含むので、誤りの中身を返さない
		return nil, fmt.Errorf("config: 秘密の値 %s の中身を、文字列の値の JSON として読めません", name)
	}
	for _, key := range keys {
		if values[key] == "" {
			return nil, fmt.Errorf("config: 秘密の値 %s にキー %s の値がありません", name, key)
		}
	}
	return values, nil
}
