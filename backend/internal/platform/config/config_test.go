package config

import (
	"encoding/json"
	"maps"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

// テストで環境変数に渡す値である。
// gosec は、PASSWORD や TOKEN を名前に含むキーに文字列をじかに書くと秘密の値の書き込みとみなすので、名前付きの定数にする。
const (
	valueDevDB      = "dev-password"
	valueDefaultApp = "keirekipro_app"
	valueDevAdmin   = "dev-admin-password"
	valueProdAdmin  = "admin-password-value"
	valueDevRedis   = "dev-redis-password"
	valueDevJWT     = "dev-jwt-secret"
	urlGoogleAuth   = "http://fakeoidc/google/auth"
	urlGitHubAccess = "http://fakeoidc/github/token"
	urlGitHubUser   = "http://fakeoidc/github/user"
	urlGoogleAccess = "https://oauth2.googleapis.com/token"
	valueGoogle     = "google-secret-value"
	valueGitHub     = "github-secret-value"
)

// fakeSecretsManager は、Secrets Manager の GetSecretValue だけに答えるサーバである。
// secrets に無い名前には、AWS と同じ ResourceNotFoundException を返す。
func fakeSecretsManager(t *testing.T, secrets map[string]string) *httptest.Server {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if target := r.Header.Get("X-Amz-Target"); target != "secretsmanager.GetSecretValue" {
			t.Errorf("想定しない要求 %q", target)
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		var input struct{ SecretId string }
		if err := json.NewDecoder(r.Body).Decode(&input); err != nil {
			t.Errorf("要求の本文を読めません: %v", err)
		}
		w.Header().Set("Content-Type", "application/x-amz-json-1.1")
		value, ok := secrets[input.SecretId]
		if !ok {
			w.Header().Set("X-Amzn-ErrorType", "ResourceNotFoundException")
			w.WriteHeader(http.StatusBadRequest)
			_, _ = w.Write([]byte(`{"__type":"ResourceNotFoundException","message":"Secrets Manager can't find the specified secret."}`))
			return
		}
		body, err := json.Marshal(map[string]string{"Name": input.SecretId, "SecretString": value})
		if err != nil {
			t.Errorf("応答を作れません: %v", err)
		}
		_, _ = w.Write(body)
	}))
	t.Cleanup(server.Close)
	return server
}

// oidcSecrets は、dev と test でも Secrets Manager から読む、外部のログインの秘密の値である。
func oidcSecrets() map[string]string {
	return map[string]string{
		"keirekipro/oidc": `{"google_client_id":"google-id","google_client_secret":"` + valueGoogle + `",` +
			`"github_client_id":"github-id","github_client_secret":"` + valueGitHub + `"}`,
	}
}

// prodSecrets は、本番の3つの秘密の値である。キーの名前は terraform/main.tf と同じである。
func prodSecrets() map[string]string {
	secrets := oidcSecrets()
	secrets["keirekipro/rds-app"] = `{"host":"rds.example","port":"5433","database":"keireki","username":"app","password":"rds-password-value"}`
	secrets["keirekipro/jwt"] = `{"jwt-secret":"jwt-secret-value"}`
	return secrets
}

// prodEnv は、本番の ECS のタスクの定義が渡す環境変数に、Secrets Manager の代わりの接続先を足したものである。
// KEIREKIPRO_REDIS_ で始まる名前は terraform/modules/ecs/main.tf と同じである。
func prodEnv(endpoint string) map[string]string {
	return map[string]string{
		"KEIREKIPRO_ENV":              "prod",
		"KEIREKIPRO_AWS_ENDPOINT":     endpoint,
		"KEIREKIPRO_REDIS_HOST":       "redis.example",
		"KEIREKIPRO_REDIS_PORT":       "6380",
		"KEIREKIPRO_REDIS_USERNAME":   "app-user",
		"KEIREKIPRO_REDIS_CACHE_NAME": "app-cache",
	}
}

// envOf は、渡した組だけを持つ環境変数の読み手を作る。
func envOf(values map[string]string) Lookup {
	return func(key string) (string, bool) {
		value, ok := values[key]
		return value, ok
	}
}

// 本番では、3つの秘密の値の決まったキーと、Redis のつなぎ先の環境変数を読み、本番の既定の値を持つことを確かめる。
func TestLoad_ProdReadsSecretKeys(t *testing.T) {
	server := fakeSecretsManager(t, prodSecrets())
	env := prodEnv(server.URL)
	// 本番では、dev と test の環境変数を読まない
	env["DB_HOST"], env["REDIS_HOST"], env["JWT_SECRET"] = "ignored", "ignored", "ignored"
	cfg, err := Load(t.Context(), envOf(env))
	if err != nil {
		t.Fatalf("Load: %v", err)
	}

	if cfg.Env != EnvProd {
		t.Errorf("Env = %q, want prod", cfg.Env)
	}
	wantDB := database.Options{Host: "rds.example", Port: 5433, Database: "keireki", User: "app", Password: "rds-password-value", RootCAs: database.RDSRootCAs}
	if cfg.Database != wantDB {
		t.Errorf("Database = %+v, want %+v", cfg.Database, wantDB)
	}
	wantRedis := redisstore.Options{Addr: "redis.example:6380", Username: "app-user", CacheName: "app-cache", Cluster: true, TLS: true}
	if cfg.Redis != wantRedis {
		t.Errorf("Redis = %+v, want %+v", cfg.Redis, wantRedis)
	}
	if cfg.JWT.Secret != "jwt-secret-value" {
		t.Errorf("JWT.Secret = %q, want jwt-secret-value", cfg.JWT.Secret)
	}
	if cfg.OIDC.Google.ClientID != "google-id" || cfg.OIDC.Google.ClientSecret != "google-secret-value" {
		t.Errorf("OIDC.Google = %+v", cfg.OIDC.Google)
	}
	if cfg.OIDC.GitHub.ClientID != "github-id" || cfg.OIDC.GitHub.ClientSecret != "github-secret-value" {
		t.Errorf("OIDC.GitHub = %+v", cfg.OIDC.GitHub)
	}
	if cfg.AWS.Region != "ap-northeast-1" || cfg.AWS.Endpoint != server.URL {
		t.Errorf("AWS = %+v", cfg.AWS)
	}

	wantApp := App{
		ApplicationName:    "keirekipro",
		SiteName:           "KeirekiPro",
		SiteURL:            "https://app.keirekipro.click",
		APIBaseURL:         "https://app.keirekipro.click",
		FrontendBaseURL:    "https://app.keirekipro.click",
		CORSAllowedOrigins: []string{"https://app.keirekipro.click"},
		CookieSecure:       true,
		SESFromAddress:     "info@keirekipro.click",
		S3Bucket:           "keirekipro-storage",
	}
	assertApp(t, cfg.App, wantApp)
	assertTokenValidity(t, cfg.JWT)
}

// 足りないキーと読めない秘密の値を、値を書かずに、秘密の値の名前とキーの名前でエラーにすることを確かめる。
func TestLoad_MissingKeyErrorHasNoValue(t *testing.T) {
	values := []string{"rds-password-value", "jwt-secret-value", "google-secret-value", "github-secret-value", "rds.example", "not-a-port"}
	cases := []struct {
		name   string
		change func(secrets map[string]string)
		want   []string
	}{
		{
			name: "キーが無い",
			change: func(s map[string]string) {
				s["keirekipro/rds-app"] = `{"host":"rds.example","port":"5433","database":"keireki","username":"app"}`
			},
			want: []string{"keirekipro/rds-app", "password"},
		},
		{
			name: "キーの値が空",
			change: func(s map[string]string) {
				s["keirekipro/jwt"] = `{"jwt-secret":""}`
			},
			want: []string{"keirekipro/jwt", "jwt-secret"},
		},
		{
			name: "ポートが数でない",
			change: func(s map[string]string) {
				s["keirekipro/rds-app"] = `{"host":"rds.example","port":"not-a-port","database":"keireki","username":"app","password":"rds-password-value"}`
			},
			want: []string{"keirekipro/rds-app", "port"},
		},
		{
			name: "中身が JSON でない",
			change: func(s map[string]string) {
				s["keirekipro/oidc"] = `github_client_secret=github-secret-value`
			},
			want: []string{"keirekipro/oidc"},
		},
		{
			name: "秘密の値が無い",
			change: func(s map[string]string) {
				delete(s, "keirekipro/oidc")
			},
			want: []string{"keirekipro/oidc"},
		},
		{
			name: "外部のログインの片方の提供元の値が無い",
			change: func(s map[string]string) {
				s["keirekipro/oidc"] = `{"google_client_id":"google-id","google_client_secret":"google-secret-value","github_client_id":"github-id"}`
			},
			want: []string{"keirekipro/oidc", "github_client_secret"},
		},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			secrets := prodSecrets()
			tc.change(secrets)
			server := fakeSecretsManager(t, secrets)
			_, err := Load(t.Context(), envOf(prodEnv(server.URL)))
			if err == nil {
				t.Fatal("Load の誤り = nil, want 誤り")
			}
			for _, want := range tc.want {
				if !strings.Contains(err.Error(), want) {
					t.Errorf("誤り %q に %q がありません", err, want)
				}
			}
			for _, value := range values {
				if strings.Contains(err.Error(), value) {
					t.Errorf("誤り %q に値 %q が書かれています", err, value)
				}
			}
		})
	}
}

// 本番の Redis のつなぎ先の環境変数が足りないか、ポートが数でないときに、その環境変数の名前でエラーにすることを確かめる。
func TestLoad_ProdRejectsBadRedisEnv(t *testing.T) {
	server := fakeSecretsManager(t, prodSecrets())
	for _, tc := range []struct{ key, value string }{
		{"KEIREKIPRO_REDIS_HOST", ""},
		{"KEIREKIPRO_REDIS_PORT", ""},
		{"KEIREKIPRO_REDIS_USERNAME", ""},
		{"KEIREKIPRO_REDIS_CACHE_NAME", ""},
		{"KEIREKIPRO_REDIS_PORT", "not-a-port"},
	} {
		t.Run(tc.key+"="+tc.value, func(t *testing.T) {
			env := prodEnv(server.URL)
			env[tc.key] = tc.value
			_, err := Load(t.Context(), envOf(env))
			if err == nil || !strings.Contains(err.Error(), tc.key) {
				t.Errorf("Load の誤り = %v, want %s の誤り", err, tc.key)
			}
		})
	}
}

// dev では、DB_ と REDIS_ で始まる環境変数と JWT_SECRET を読み、外部のログインの秘密の値を Secrets Manager から読むことを確かめる。
func TestLoad_DevReadsJavaEnvNames(t *testing.T) {
	server := fakeSecretsManager(t, oidcSecrets())
	cfg, err := Load(t.Context(), envOf(map[string]string{
		"KEIREKIPRO_ENV":          "dev",
		"KEIREKIPRO_AWS_ENDPOINT": server.URL,
		"DB_HOST":                 "db",
		"DB_PORT":                 "15432",
		"DB_NAME":                 "keireki_dev",
		"DB_USERNAME":             "dev-user",
		"DB_PASSWORD":             valueDevDB,
		"REDIS_HOST":              "redis",
		"REDIS_PORT":              "16379",
		"REDIS_PASSWORD":          valueDevRedis,
		"JWT_SECRET":              valueDevJWT,
	}))
	if err != nil {
		t.Fatalf("Load: %v", err)
	}
	wantDB := database.Options{Host: "db", Port: 15432, Database: "keireki_dev", User: "dev-user", Password: valueDevDB}
	if cfg.Database != wantDB {
		t.Errorf("Database = %+v, want %+v", cfg.Database, wantDB)
	}
	wantRedis := redisstore.Options{Addr: "redis:16379", Password: valueDevRedis}
	if cfg.Redis != wantRedis {
		t.Errorf("Redis = %+v, want %+v", cfg.Redis, wantRedis)
	}
	if cfg.JWT.Secret != valueDevJWT {
		t.Errorf("JWT.Secret = %q, want %q", cfg.JWT.Secret, valueDevJWT)
	}
	if cfg.OIDC.Google.ClientID != "google-id" || cfg.OIDC.GitHub.ClientSecret != "github-secret-value" {
		t.Errorf("OIDC = %+v", cfg.OIDC)
	}
	if cfg.AWS.Endpoint != server.URL {
		t.Errorf("AWS.Endpoint = %q, want %q", cfg.AWS.Endpoint, server.URL)
	}

	t.Run("ポートが数でない", func(t *testing.T) {
		_, err := Load(t.Context(), envOf(map[string]string{"KEIREKIPRO_AWS_ENDPOINT": server.URL, "REDIS_PORT": "not-a-port"}))
		if err == nil || !strings.Contains(err.Error(), "REDIS_PORT") || strings.Contains(err.Error(), "not-a-port") {
			t.Errorf("Load の誤り = %v, want REDIS_PORT の名前だけを書いた誤り", err)
		}
	})
}

// KEIREKIPRO_ENV が無ければ dev になり、dev の既定の値を持つことを確かめる。
// test の既定の値は dev と同じである。
func TestLoad_DefaultEnvIsDev(t *testing.T) {
	server := fakeSecretsManager(t, oidcSecrets())
	for _, tc := range []struct {
		name    string
		env     map[string]string
		wantEnv Env
	}{
		{name: "KEIREKIPRO_ENV が無い", env: map[string]string{}, wantEnv: EnvDev},
		{name: "KEIREKIPRO_ENV が test", env: map[string]string{"KEIREKIPRO_ENV": "test"}, wantEnv: EnvTest},
	} {
		t.Run(tc.name, func(t *testing.T) {
			tc.env["KEIREKIPRO_AWS_ENDPOINT"] = server.URL
			cfg, err := Load(t.Context(), envOf(tc.env))
			if err != nil {
				t.Fatalf("Load: %v", err)
			}
			if cfg.Env != tc.wantEnv {
				t.Errorf("Env = %q, want %q", cfg.Env, tc.wantEnv)
			}
			wantDB := database.Options{Host: "localhost", Port: 5432, Database: "keireki_pro", User: "keirekipro_app", Password: valueDefaultApp}
			if cfg.Database != wantDB {
				t.Errorf("Database = %+v, want %+v", cfg.Database, wantDB)
			}
			wantRedis := redisstore.Options{Addr: "localhost:6379"}
			if cfg.Redis != wantRedis {
				t.Errorf("Redis = %+v, want %+v", cfg.Redis, wantRedis)
			}
			if cfg.JWT.Secret != "default-jwt-secret-for-development" {
				t.Errorf("JWT.Secret = %q", cfg.JWT.Secret)
			}
			wantApp := App{
				ApplicationName:    "keirekipro",
				SiteName:           "KeirekiPro",
				SiteURL:            "https://app.keirekipro.click",
				FrontendBaseURL:    "http://localhost:5173",
				CORSAllowedOrigins: []string{"http://localhost:5173", "http://localhost:8082"},
				SESFromAddress:     "no-reply@keirekipro.click",
				S3Bucket:           "keirekipro-storage",
			}
			assertApp(t, cfg.App, wantApp)
			assertTokenValidity(t, cfg.JWT)
		})
	}

	t.Run("dev と test の AWS の接続先の既定は localstack", func(t *testing.T) {
		if got := defaultAWSEndpoint(EnvDev); got != "http://localstack:4566" {
			t.Errorf("dev の接続先 = %q, want http://localstack:4566", got)
		}
		if got := defaultAWSEndpoint(EnvTest); got != "http://localstack:4566" {
			t.Errorf("test の接続先 = %q, want http://localstack:4566", got)
		}
		if got := defaultAWSEndpoint(EnvProd); got != "" {
			t.Errorf("prod の接続先 = %q, want 空", got)
		}
	})

	t.Run("KEIREKIPRO_ENV が決まった値でない", func(t *testing.T) {
		_, err := Load(t.Context(), envOf(map[string]string{"KEIREKIPRO_ENV": "staging"}))
		if err == nil || !strings.Contains(err.Error(), "KEIREKIPRO_ENV") {
			t.Errorf("Load の誤り = %v, want KEIREKIPRO_ENV の誤り", err)
		}
	})
}

// CORS の許す送り元が、prod では画面の送り元の1つだけで、dev と test では画面と API の説明画面の2つであることを確かめる。
// dev と test で API の説明画面の送り元を許すのは、開発者が説明画面の「Try it out」で API を呼べるようにするためである。
func TestLoad_CORSAllowedOriginsByEnv(t *testing.T) {
	devOrigins := []string{"http://localhost:5173", "http://localhost:8082"}
	for _, tc := range []struct {
		env     string
		secrets map[string]string
		want    []string
	}{
		{env: "prod", secrets: prodSecrets(), want: []string{"https://app.keirekipro.click"}},
		{env: "dev", secrets: oidcSecrets(), want: devOrigins},
		{env: "test", secrets: oidcSecrets(), want: devOrigins},
	} {
		t.Run(tc.env, func(t *testing.T) {
			server := fakeSecretsManager(t, tc.secrets)
			env := prodEnv(server.URL)
			env["KEIREKIPRO_ENV"] = tc.env
			cfg, err := Load(t.Context(), envOf(env))
			if err != nil {
				t.Fatalf("Load: %v", err)
			}
			if !reflect.DeepEqual(cfg.App.CORSAllowedOrigins, tc.want) {
				t.Errorf("CORSAllowedOrigins = %v, want %v", cfg.App.CORSAllowedOrigins, tc.want)
			}
		})
	}
}

// 本番の Announcement の既定の値を確かめる。本番は60秒ごとに予約を確かめ、毎秒2通の速さで送り、SES の結果を決まったキューから受け取る。
func TestLoad_ProdAnnouncementDefaults(t *testing.T) {
	server := fakeSecretsManager(t, prodSecrets())
	cfg, err := Load(t.Context(), envOf(prodEnv(server.URL)))
	if err != nil {
		t.Fatalf("Load: %v", err)
	}
	want := Announcement{
		ConfigurationSetName: "keirekipro-config-set",
		EventsQueueName:      "keirekipro-ses-events",
		SendRatePerSecond:    2,
		PollInterval:         60 * time.Second,
	}
	if cfg.Announcement != want {
		t.Errorf("Announcement = %+v, want %+v", cfg.Announcement, want)
	}
}

// dev と test では、configuration set とキューの名前が空で、送る速さと確かめる間隔は本番と同じであることを確かめる。
func TestLoad_DevAnnouncementHasNoSESEvents(t *testing.T) {
	for _, env := range []string{"dev", "test"} {
		t.Run(env, func(t *testing.T) {
			server := fakeSecretsManager(t, oidcSecrets())
			cfg, err := Load(t.Context(), envOf(map[string]string{"KEIREKIPRO_ENV": env, "KEIREKIPRO_AWS_ENDPOINT": server.URL}))
			if err != nil {
				t.Fatalf("Load: %v", err)
			}
			want := Announcement{SendRatePerSecond: 2, PollInterval: 60 * time.Second}
			if cfg.Announcement != want {
				t.Errorf("Announcement = %+v, want %+v", cfg.Announcement, want)
			}
		})
	}
}

// 外部のログインの接続先の URL を KEIREKIPRO_OIDC_* で替えられ、替えない URL は既定のままであることを確かめる。
func TestLoad_OIDCEndpointOverride(t *testing.T) {
	server := fakeSecretsManager(t, oidcSecrets())
	cfg, err := Load(t.Context(), envOf(map[string]string{
		"KEIREKIPRO_AWS_ENDPOINT":             server.URL,
		"KEIREKIPRO_OIDC_GOOGLE_AUTH_URL":     urlGoogleAuth,
		"KEIREKIPRO_OIDC_GITHUB_TOKEN_URL":    urlGitHubAccess,
		"KEIREKIPRO_OIDC_GITHUB_USERINFO_URL": urlGitHubUser,
	}))
	if err != nil {
		t.Fatalf("Load: %v", err)
	}
	wantGoogle := Provider{
		AuthURL:      urlGoogleAuth,
		TokenURL:     urlGoogleAccess,
		UserInfoURL:  "https://openidconnect.googleapis.com/v1/userinfo",
		Scopes:       "openid email profile",
		ClientID:     "google-id",
		ClientSecret: valueGoogle,
	}
	if cfg.OIDC.Google != wantGoogle {
		t.Errorf("OIDC.Google = %+v, want %+v", cfg.OIDC.Google, wantGoogle)
	}
	wantGitHub := Provider{
		AuthURL:      "https://github.com/login/oauth/authorize",
		TokenURL:     urlGitHubAccess,
		UserInfoURL:  urlGitHubUser,
		Scopes:       "read:user user:email",
		ClientID:     "github-id",
		ClientSecret: valueGitHub,
	}
	if cfg.OIDC.GitHub != wantGitHub {
		t.Errorf("OIDC.GitHub = %+v, want %+v", cfg.OIDC.GitHub, wantGitHub)
	}
}

// dev と test では、画面の URL と CORS の許す送り元を KEIREKIPRO_FRONTEND_BASE_URL と KEIREKIPRO_CORS_ALLOWED_ORIGINS で替えられ、
// 本番では替えられないことを確かめる。画面確認の開発サーバ(ui.sh)は、枠ごとに別のポートの画面から Go 版を呼ぶためである。
func TestLoad_DevAppOverride(t *testing.T) {
	override := map[string]string{
		"KEIREKIPRO_FRONTEND_BASE_URL":    "http://localhost:25174",
		"KEIREKIPRO_CORS_ALLOWED_ORIGINS": "http://host.docker.internal:15174, http://localhost:25174,",
	}
	for _, tc := range []struct {
		env         string
		secrets     map[string]string
		wantBaseURL string
		wantOrigins []string
	}{
		{env: "dev", secrets: oidcSecrets(), wantBaseURL: "http://localhost:25174", wantOrigins: []string{"http://host.docker.internal:15174", "http://localhost:25174"}},
		{env: "test", secrets: oidcSecrets(), wantBaseURL: "http://localhost:25174", wantOrigins: []string{"http://host.docker.internal:15174", "http://localhost:25174"}},
		{env: "prod", secrets: prodSecrets(), wantBaseURL: "https://app.keirekipro.click", wantOrigins: []string{"https://app.keirekipro.click"}},
	} {
		t.Run(tc.env, func(t *testing.T) {
			server := fakeSecretsManager(t, tc.secrets)
			values := prodEnv(server.URL)
			values["KEIREKIPRO_ENV"] = tc.env
			for k, v := range override {
				values[k] = v
			}
			cfg, err := Load(t.Context(), envOf(values))
			if err != nil {
				t.Fatalf("Load: %v", err)
			}
			if cfg.App.FrontendBaseURL != tc.wantBaseURL {
				t.Errorf("FrontendBaseURL = %q, want %q", cfg.App.FrontendBaseURL, tc.wantBaseURL)
			}
			if !reflect.DeepEqual(cfg.App.CORSAllowedOrigins, tc.wantOrigins) {
				t.Errorf("CORSAllowedOrigins = %v, want %v", cfg.App.CORSAllowedOrigins, tc.wantOrigins)
			}
		})
	}

	t.Run("値が区切りだけなら既定のまま", func(t *testing.T) {
		server := fakeSecretsManager(t, oidcSecrets())
		cfg, err := Load(t.Context(), envOf(map[string]string{"KEIREKIPRO_AWS_ENDPOINT": server.URL, "KEIREKIPRO_CORS_ALLOWED_ORIGINS": " , "}))
		if err != nil {
			t.Fatalf("Load: %v", err)
		}
		want := []string{"http://localhost:5173", "http://localhost:8082"}
		if !reflect.DeepEqual(cfg.App.CORSAllowedOrigins, want) {
			t.Errorf("CORSAllowedOrigins = %v, want %v", cfg.App.CORSAllowedOrigins, want)
		}
	})
}

func assertApp(t *testing.T, got, want App) {
	t.Helper()
	if !reflect.DeepEqual(got, want) {
		t.Errorf("App = %+v, want %+v", got, want)
	}
}

func assertTokenValidity(t *testing.T, jwt JWT) {
	t.Helper()
	if jwt.AccessTokenValidity != 10*time.Minute || jwt.RefreshTokenValidity != 7*24*time.Hour {
		t.Errorf("トークンの有効な時間 = (%v, %v), want (10m, 168h)", jwt.AccessTokenValidity, jwt.RefreshTokenValidity)
	}
}

// 本番では、つなぎ先とアプリの利用者を秘密の値 keirekipro/rds-app から、管理者の名前とパスワードを環境変数から読み、
// どちらも RDS の証明書を確かめる設定になることを確かめる。JWT と外部のログインの秘密の値と Redis のつなぎ先が無くても読める。
func TestLoadMigration_Prod(t *testing.T) {
	server := fakeSecretsManager(t, map[string]string{"keirekipro/rds-app": prodSecrets()["keirekipro/rds-app"]})
	env := map[string]string{
		"KEIREKIPRO_ENV":               "prod",
		"KEIREKIPRO_AWS_ENDPOINT":      server.URL,
		"KEIREKIPRO_DB_ADMIN_USERNAME": "owner",
		"KEIREKIPRO_DB_ADMIN_PASSWORD": valueProdAdmin,
	}
	cfg, err := LoadMigration(t.Context(), envOf(env))
	if err != nil {
		t.Fatalf("LoadMigration: %v", err)
	}
	app := database.Options{Host: "rds.example", Port: 5433, Database: "keireki", User: "app", Password: "rds-password-value", RootCAs: database.RDSRootCAs}
	admin := app
	admin.User, admin.Password = "owner", valueProdAdmin
	if want := (Migration{Env: EnvProd, Admin: admin, App: app}); cfg != want {
		t.Errorf("LoadMigration = %+v, want %+v", cfg, want)
	}

	for _, key := range []string{"KEIREKIPRO_DB_ADMIN_USERNAME", "KEIREKIPRO_DB_ADMIN_PASSWORD"} {
		t.Run(key+" が無い", func(t *testing.T) {
			missing := maps.Clone(env)
			delete(missing, key)
			_, err := LoadMigration(t.Context(), envOf(missing))
			if err == nil || !strings.Contains(err.Error(), key) || strings.Contains(err.Error(), valueProdAdmin) {
				t.Errorf("LoadMigration の誤り = %v, want %s の値が無いことの、値を書かない誤り", err, key)
			}
		})
	}

	t.Run("秘密の値が無い", func(t *testing.T) {
		broken := maps.Clone(env)
		broken["KEIREKIPRO_AWS_ENDPOINT"] = fakeSecretsManager(t, map[string]string{}).URL
		if _, err := LoadMigration(t.Context(), envOf(broken)); err == nil || !strings.Contains(err.Error(), "keirekipro/rds-app") {
			t.Errorf("LoadMigration の誤り = %v, want keirekipro/rds-app を読めない誤り", err)
		}
	})
}

// dev と test では、管理者とアプリの利用者を環境変数から読み、無ければ別々の既定の値にすることを確かめる。
func TestLoadMigration_Dev(t *testing.T) {
	app := database.Options{Host: "localhost", Port: 5432, Database: "keireki_pro", User: "keirekipro_app", Password: valueDefaultApp}
	admin := app
	admin.User, admin.Password = "postgres", "postgres"
	cfg, err := LoadMigration(t.Context(), envOf(nil))
	if err != nil {
		t.Fatalf("LoadMigration: %v", err)
	}
	if want := (Migration{Env: EnvDev, Admin: admin, App: app}); cfg != want {
		t.Errorf("既定の値 = %+v, want %+v", cfg, want)
	}

	cfg, err = LoadMigration(t.Context(), envOf(map[string]string{
		"KEIREKIPRO_ENV": "test", "DB_HOST": "db", "DB_PORT": "15432", "DB_NAME": "other", "DB_USERNAME": "dev-user",
		"DB_PASSWORD": valueDevDB, "DB_ADMIN_USERNAME": "dev-admin", "DB_ADMIN_PASSWORD": valueDevAdmin,
	}))
	if err != nil {
		t.Fatalf("LoadMigration: %v", err)
	}
	app = database.Options{Host: "db", Port: 15432, Database: "other", User: "dev-user", Password: valueDevDB}
	admin = app
	admin.User, admin.Password = "dev-admin", valueDevAdmin
	if want := (Migration{Env: EnvTest, Admin: admin, App: app}); cfg != want {
		t.Errorf("環境変数の値 = %+v, want %+v", cfg, want)
	}

	for key, value := range map[string]string{"KEIREKIPRO_ENV": "staging", "DB_PORT": "not-a-port"} {
		if _, err := LoadMigration(t.Context(), envOf(map[string]string{key: value})); err == nil || !strings.Contains(err.Error(), key) {
			t.Errorf("%s=%s の誤り = %v, want %s の誤り", key, value, err, key)
		}
	}
}

// 本番では、アプリの利用者のつなぎ先を秘密の値 keirekipro/rds-app だけから読み、RDS の証明書を確かめる設定になることを確かめる。
// 管理者の名前とパスワード、JWT と外部のログインの秘密の値、Redis のつなぎ先が無くても読める。
func TestLoadDatabase_Prod(t *testing.T) {
	server := fakeSecretsManager(t, map[string]string{"keirekipro/rds-app": prodSecrets()["keirekipro/rds-app"]})
	env := map[string]string{"KEIREKIPRO_ENV": "prod", "KEIREKIPRO_AWS_ENDPOINT": server.URL}
	gotEnv, db, err := LoadDatabase(t.Context(), envOf(env))
	if err != nil {
		t.Fatalf("LoadDatabase: %v", err)
	}
	want := database.Options{Host: "rds.example", Port: 5433, Database: "keireki", User: "app", Password: "rds-password-value", RootCAs: database.RDSRootCAs}
	if gotEnv != EnvProd || db != want {
		t.Errorf("LoadDatabase = %s, %+v, want %s, %+v", gotEnv, db, EnvProd, want)
	}

	t.Run("秘密の値が無い", func(t *testing.T) {
		broken := maps.Clone(env)
		broken["KEIREKIPRO_AWS_ENDPOINT"] = fakeSecretsManager(t, map[string]string{}).URL
		gotEnv, db, err := LoadDatabase(t.Context(), envOf(broken))
		if err == nil || !strings.Contains(err.Error(), "keirekipro/rds-app") || gotEnv != "" || db != (database.Options{}) {
			t.Errorf("LoadDatabase = %q, %+v, %v, want 空の値と keirekipro/rds-app を読めない誤り", gotEnv, db, err)
		}
	})
}

// dev と test では、アプリの利用者のつなぎ先を環境変数から読み、無ければ既定の値にすることを確かめる。
func TestLoadDatabase_Dev(t *testing.T) {
	gotEnv, db, err := LoadDatabase(t.Context(), envOf(nil))
	want := database.Options{Host: "localhost", Port: 5432, Database: "keireki_pro", User: "keirekipro_app", Password: valueDefaultApp}
	if err != nil || gotEnv != EnvDev || db != want {
		t.Errorf("既定の値 = %s, %+v, %v, want %s, %+v", gotEnv, db, err, EnvDev, want)
	}

	gotEnv, db, err = LoadDatabase(t.Context(), envOf(map[string]string{
		"KEIREKIPRO_ENV": "test", "DB_HOST": "db", "DB_PORT": "15432", "DB_NAME": "other", "DB_USERNAME": "dev-user", "DB_PASSWORD": valueDevDB,
	}))
	want = database.Options{Host: "db", Port: 15432, Database: "other", User: "dev-user", Password: valueDevDB}
	if err != nil || gotEnv != EnvTest || db != want {
		t.Errorf("環境変数の値 = %s, %+v, %v, want %s, %+v", gotEnv, db, err, EnvTest, want)
	}

	for key, value := range map[string]string{"KEIREKIPRO_ENV": "staging", "DB_PORT": "not-a-port"} {
		gotEnv, db, err := LoadDatabase(t.Context(), envOf(map[string]string{key: value}))
		if err == nil || !strings.Contains(err.Error(), key) || gotEnv != "" || db != (database.Options{}) {
			t.Errorf("%s=%s の結果 = %q, %+v, %v, want 空の値と %s の誤り", key, value, gotEnv, db, err, key)
		}
	}
}
