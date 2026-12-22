package awsclient

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
)

// トークンが、ElastiCache の資料のとおりの要求に署名した URL から、先頭の http:// を除いたものになることを確かめる。
// 期待する値は、AWS の SigV4 の資料の手順を、SDK を使わずに Python の hmac と hashlib で計算した値である。
func TestCacheToken(t *testing.T) {
	signer := newCacheTokenSigner(aws.CredentialsProviderFunc(func(context.Context) (aws.Credentials, error) {
		return aws.Credentials{AccessKeyID: "AKIDEXAMPLE", SecretAccessKey: "example-secret", SessionToken: "example-session/token+=="}, nil
	}), "ap-northeast-1")
	signer.now = func() time.Time { return time.Date(2026, 12, 14, 3, 4, 5, 0, time.UTC) }

	got, err := signer.CacheToken(t.Context(), "app-cache", "app-user")
	if err != nil {
		t.Fatalf("CacheToken: %v", err)
	}
	const want = "app-cache/?Action=connect&ResourceType=ServerlessCache&User=app-user" +
		"&X-Amz-Algorithm=AWS4-HMAC-SHA256" +
		"&X-Amz-Credential=AKIDEXAMPLE%2F20261214%2Fap-northeast-1%2Felasticache%2Faws4_request" +
		"&X-Amz-Date=20261214T030405Z&X-Amz-Expires=900" +
		"&X-Amz-Security-Token=example-session%2Ftoken%2B%3D%3D&X-Amz-SignedHeaders=host" +
		"&X-Amz-Signature=b37f0b5be7932b951456151431423a8a7cc61809627a0577b6e172f6682a1b98"
	if got != want {
		t.Errorf("トークン = %q, want %q", got, want)
	}
}

// AWS の認証を読めないときに、その誤りを返すことを確かめる。
func TestCacheToken_CredentialsError(t *testing.T) {
	broken := errors.New("認証を読めない")
	signer := newCacheTokenSigner(aws.CredentialsProviderFunc(func(context.Context) (aws.Credentials, error) {
		return aws.Credentials{}, broken
	}), "ap-northeast-1")
	if token, err := signer.CacheToken(t.Context(), "app-cache", "app-user"); !errors.Is(err, broken) || token != "" {
		t.Errorf("CacheToken = (%q, %v), want 空のトークンと %v", token, err, broken)
	}
}
