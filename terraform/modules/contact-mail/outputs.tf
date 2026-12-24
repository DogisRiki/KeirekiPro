# バケットのポリシーは受信ルールより先に作るので、受信ルールの資源を参照せずに組み立てる
output "receipt_rule_arn" {
  description = "ARN of the SES receipt rule that stores contact mail"
  value       = "arn:aws:ses:${var.aws_region}:${var.aws_account_id}:receipt-rule-set/${local.rule_set_name}:receipt-rule/${local.rule_name}"
}

output "queue_arn" {
  description = "ARN of the SQS queue that receives notices of stored contact mail"
  value       = aws_sqs_queue.contact_mail.arn
}

output "queue_name" {
  description = "Name of the SQS queue that receives notices of stored contact mail"
  value       = aws_sqs_queue.contact_mail.name
}
