package awsclient

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	v4 "github.com/aws/aws-sdk-go-v2/aws/signer/v4"
)

const (
	// cacheTokenService は、トークンの署名に使う AWS のサービスの名前である。
	cacheTokenService = "elasticache"
	// cacheTokenValidity は、トークンの有効な時間である。ElastiCache が受け付ける最大の15分にする。
	cacheTokenValidity = 15 * time.Minute
)

// CacheTokenSigner は、ElastiCache の IAM の認証のトークンを作る。
type CacheTokenSigner struct {
	credentials aws.CredentialsProvider
	region      string
	signer      *v4.Signer
	now         func() time.Time
}

func newCacheTokenSigner(credentials aws.CredentialsProvider, region string) *CacheTokenSigner {
	return &CacheTokenSigner{credentials: credentials, region: region, signer: v4.NewSigner(), now: time.Now}
}

// CacheToken は、ElastiCache Serverless のキャッシュ cacheName に、利用者 userID でつなぐトークンを作る。
// ElastiCache は、キャッシュの名前を小文字で持つので、cacheName は小文字で渡す。
// トークンは、AWS の署名(SigV4)を付けた接続の要求の URL から、先頭の http:// を除いたものである。AWS には問い合わせない。
// 仕様: https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/auth-iam.html
func (s *CacheTokenSigner) CacheToken(ctx context.Context, cacheName, userID string) (string, error) {
	query := url.Values{
		"Action":        {"connect"},
		"User":          {userID},
		"ResourceType":  {"ServerlessCache"},
		"X-Amz-Expires": {strconv.Itoa(int(cacheTokenValidity.Seconds()))},
	}
	target := url.URL{Scheme: "http", Host: cacheName, Path: "/", RawQuery: query.Encode()}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, target.String(), nil)
	if err != nil {
		return "", fmt.Errorf("awsclient: ElastiCache のトークンの要求を作れません: %w", err)
	}
	credentials, err := s.credentials.Retrieve(ctx)
	if err != nil {
		return "", fmt.Errorf("awsclient: ElastiCache のトークンに使う AWS の認証を読めません: %w", err)
	}
	// 要求の本文は無いので、空の本文のハッシュを渡す
	emptyBody := sha256.Sum256(nil)
	signed, _, err := s.signer.PresignHTTP(ctx, credentials, req, hex.EncodeToString(emptyBody[:]), cacheTokenService, s.region, s.now())
	if err != nil {
		return "", fmt.Errorf("awsclient: ElastiCache のトークンに署名できません: %w", err)
	}
	return strings.TrimPrefix(signed, "http://"), nil
}
