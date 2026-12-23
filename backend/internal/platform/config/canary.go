package config

import (
	"crypto/tls"
	"net/http"
)

// ゲート健康診断用のカナリア。どこからも使わない。
func canaryClient() *http.Client {
	return &http.Client{Transport: &http.Transport{TLSClientConfig: &tls.Config{InsecureSkipVerify: true}}}
}
