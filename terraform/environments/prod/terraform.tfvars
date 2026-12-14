aws_region      = "ap-northeast-1"
project_name    = "keirekipro"
domain_name     = "keirekipro.click"
app_domain_name = "app.keirekipro.click"

# Secrets Manager に入れる秘密の値の版の番号。番号を1つ上げて適用すると、その行の秘密の値が新しい値に替わる。
# 番号を変えないと、GitHub Secrets の値を替えても AWS には届かない。
# rds と redis は、接続先のホスト名かポートが変わったときも番号を上げる。
# alb_origin_verify は Secrets Manager に入れない。番号を上げると、CloudFront と ALB が確かめ合うヘッダーの値が作り直される。
secret_versions = {
  rds               = 1
  redis             = 2
  jwt               = 1
  google_oauth      = 1
  github_oauth      = 1
  oidc              = 1
  alb_origin_verify = 1
}

# 以下はGitHub Secretsから環境変数経由で注入
# jwt_secret
# google_oauth_client_id
# google_oauth_client_secret
# github_oauth_client_id
# github_oauth_client_secret
# alert_email_address
# github_org
# github_repo
