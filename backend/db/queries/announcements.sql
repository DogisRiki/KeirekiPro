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
