locals {
  common_tags = {
    Project     = var.project_name
    Environment = "prod"
    ManagedBy   = "Terraform"
  }

  # 問い合わせ先に届いたメールを保存する場所。プロフィール画像のキーは /profile/ で始まるので重ならない
  contact_mail_prefix = "contact-mail/"
}
