-- 管理者が送るメールとお知らせの処理(internal/announcement)が読み書きする問い合わせ。

-- name: ListUserIDsWithResumes :many
-- 職務経歴書を1件以上持っている利用者の ID を返す。既定の条件 resume_count の値 has が使う。
SELECT u.id
FROM users u
WHERE EXISTS (SELECT 1 FROM resumes r WHERE r.user_id = u.id)
ORDER BY u.id;

-- name: ListUserIDsWithoutResumes :many
-- 職務経歴書を1件も持っていない利用者の ID を返す。既定の条件 resume_count の値 none が使う。
SELECT u.id
FROM users u
WHERE NOT EXISTS (SELECT 1 FROM resumes r WHERE r.user_id = u.id)
ORDER BY u.id;

-- name: ListAudienceUsers :many
-- 送り先の決め方が「全員」の送信のために、すべての利用者の、宛先の判定に使う列を ID の順に返す。
SELECT id, username, email, email_verified_at, admin_mail_opt_in
FROM users
ORDER BY id;

-- name: ListAudienceUsersByIDs :many
-- ids の利用者のうち、退会していない利用者の、宛先の判定に使う列を ID の順に返す。
SELECT id, username, email, email_verified_at, admin_mail_opt_in
FROM users
WHERE id = ANY(@ids::uuid[])
ORDER BY id;

-- name: ListSuppressedEmailHashes :many
-- hashes のうち、届かないと分かったメールアドレスの表にある SHA-256 の値を返す。
SELECT email_sha256
FROM mail_suppressions
WHERE email_sha256 = ANY(@hashes::bytea[]);

-- name: SearchUsers :many
-- 名前かメールアドレスに pattern を含む利用者を、名前の順に最大50件返す。pattern の % と _ と \ は、呼ぶ側が \ を前に付ける。
SELECT id, username, email, created_at
FROM users
WHERE username ILIKE '%' || @pattern::text || '%' ESCAPE '\'
   OR email ILIKE '%' || @pattern::text || '%' ESCAPE '\'
ORDER BY username, id
LIMIT 50;
