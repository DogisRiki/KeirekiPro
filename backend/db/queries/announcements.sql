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

-- name: InsertAnnouncement :exec
-- 予約の状態の送信の行を作る。手段や決め方で使わない列には NULL を渡す。テンプレートの ID は残さない。
INSERT INTO announcements (
    id, status, channel, purpose_code, audience, filter_key, filter_value,
    mail_subject, mail_body, important, notice_title, notice_body, notice_display_until,
    notify_undeliverable, scheduled_at, created_by, created_at
) VALUES (
    @id, 'scheduled', @channel, @purpose_code, @audience, sqlc.narg(filter_key), sqlc.narg(filter_value),
    sqlc.narg(mail_subject), sqlc.narg(mail_body), sqlc.narg(important), sqlc.narg(notice_title), sqlc.narg(notice_body),
    sqlc.narg(notice_display_until), @notify_undeliverable, @scheduled_at, @created_by, @created_at
);

-- name: InsertAnnouncementSelectedUsers :exec
-- 送信の送り先に選んだ利用者の行を、ids と user_ids の同じ位置の組ごとに作る。
INSERT INTO announcement_selected_users (id, announcement_id, user_id)
SELECT unnest(@ids::uuid[]), @announcement_id::uuid, unnest(@user_ids::uuid[]);

-- name: GetAnnouncement :one
-- 送信の行を1件返す。
SELECT *
FROM announcements
WHERE id = $1;

-- name: ListAnnouncementSelectedUserIDs :many
-- 送信の送り先に選んだ利用者の ID を、行の ID の順(行の ID は UUIDv7 なので選んだ順)に返す。退会した利用者は NULL である。
SELECT user_id
FROM announcement_selected_users
WHERE announcement_id = $1
ORDER BY id;

-- name: CancelAnnouncement :execrows
-- 予約の状態の送信を取り消す。予約の状態でない送信と、無い送信では0件を返す。
UPDATE announcements
SET status = 'cancelled', cancelled_at = @cancelled_at, cancelled_by = @cancelled_by
WHERE id = @id AND status = 'scheduled';

-- name: WithdrawAnnouncementNotice :execrows
-- 送り始めた送信のお知らせを取り下げる。お知らせを持たない送信、取り下げた送信、
-- 表示を終える日を過ぎていてお知らせを出さなかった送信、送り始めていない送信と、無い送信では0件を返す。
UPDATE announcements
SET withdrawn_at = @withdrawn_at, withdrawn_by = @withdrawn_by
WHERE id = @id
  AND status IN ('sending', 'sent')
  AND notice_title IS NOT NULL
  AND withdrawn_at IS NULL
  AND NOT notice_skipped_expired;

-- name: ListAnnouncementTemplates :many
-- テンプレートの一覧の1ページを、名前の順(同じ名前は無いが、念のため ID の順を足す)に返す。
SELECT id, name, important, updated_at
FROM announcement_templates
ORDER BY name, id
LIMIT @page_size::bigint OFFSET @page_offset::bigint;

-- name: CountAnnouncementTemplates :one
-- テンプレートの数を返す。
SELECT count(*)
FROM announcement_templates;

-- name: ListAnnouncementTemplateOptions :many
-- 送る画面の選択肢に出すテンプレートの ID と名前を、名前の順にすべて返す。
SELECT id, name
FROM announcement_templates
ORDER BY name, id;

-- name: InsertAnnouncementTemplate :exec
-- テンプレートの行を作る。作った管理者を最後に直した管理者にも入れる。
INSERT INTO announcement_templates (id, name, subject, body, important, created_by, updated_by, created_at, updated_at)
VALUES (@id, @name, @subject, @body, @important, @admin_id, @admin_id, @now, @now);

-- name: GetAnnouncementTemplate :one
-- テンプレートの行を1件返す。
SELECT *
FROM announcement_templates
WHERE id = $1;

-- name: UpdateAnnouncementTemplate :execrows
-- テンプレートの名前と件名と本文と重要な連絡かどうかを書き換え、直した管理者と日時を残す。
UPDATE announcement_templates
SET name = @name, subject = @subject, body = @body, important = @important, updated_by = @admin_id, updated_at = @now
WHERE id = @id;

-- name: DeleteAnnouncementTemplate :execrows
-- テンプレートの行を消す。送信の行はテンプレートの ID を持たないので、送信の行は変わらない。
DELETE FROM announcement_templates
WHERE id = $1;

-- name: TryLockDispatcher :one
-- 送る処理の勧告ロックを、この接続で取ろうとする。ほかの接続が持っていれば偽を返す。
-- 鍵の値は、表の形の履歴が使う 4450700001 と重ならないように選んだ。
SELECT pg_try_advisory_lock(4450700002);

-- name: UnlockDispatcher :one
-- この接続が持つ送る処理の勧告ロックを返す。
SELECT pg_advisory_unlock(4450700002);

-- name: MarkInterruptedRecipientsUnknown :execrows
-- 送っている途中の送信で、sending のまま残った宛先の行を unknown にする。送る処理のロックを取った直後に呼ぶ。
-- 行を sending にするのはロックを持つ接続だけなので、ほかの接続が送っている途中の行は無い。
UPDATE announcement_recipients
SET mail_status = 'unknown', updated_at = @now
WHERE mail_status = 'sending'
  AND announcement_id IN (SELECT id FROM announcements WHERE status = 'sending');

-- name: ListDueAnnouncementIDs :many
-- 予約の日時が @now を過ぎた、予約の状態の送信の ID を、予約の日時の古い順に返す。
SELECT id
FROM announcements
WHERE status = 'scheduled' AND scheduled_at <= @now
ORDER BY scheduled_at, id;

-- name: StartAnnouncement :one
-- 予約の状態で予約の日時を過ぎた送信を、送っている途中にする。表示を終える日が @today より前なら、
-- notice_skipped_expired を真にする。予約の取り消しも status = 'scheduled' を条件に行を変えるので、
-- 取り消しと送り始めのどちらか一方だけが成り立つ。成り立たなかったときは行を返さない。
UPDATE announcements
SET status = 'sending',
    started_at = @now,
    notice_skipped_expired = (notice_display_until IS NOT NULL AND notice_display_until < @today::date)
WHERE id = @id AND status = 'scheduled' AND scheduled_at <= @now
RETURNING *;

-- name: InsertAnnouncementRecipients :exec
-- 送信の宛先の行を、並びの同じ位置の組ごとに作る。user_ids の NULL は退会した利用者である。
-- mail_statuses と not_sent_reasons の空の文字列は NULL にする。
INSERT INTO announcement_recipients (id, announcement_id, user_id, mail_status, not_sent_reason, notice_target, updated_at)
SELECT unnest(@ids::uuid[]), @announcement_id::uuid, unnest(@user_ids::uuid[]),
       NULLIF(unnest(@mail_statuses::text[]), ''), NULLIF(unnest(@not_sent_reasons::text[]), ''),
       unnest(@notice_targets::boolean[]), @now::timestamp;

-- name: FinishAnnouncement :execrows
-- 送っている途中の送信で、queued と sending の宛先の行が無いものを、送り終えた状態にする。
UPDATE announcements
SET status = 'sent', finished_at = @now
WHERE announcements.id = @id
  AND announcements.status = 'sending'
  AND NOT EXISTS (
      SELECT 1
      FROM announcement_recipients
      WHERE announcement_recipients.announcement_id = announcements.id
        AND announcement_recipients.mail_status IN ('queued', 'sending')
  );

-- name: FinishDrainedAnnouncements :execrows
-- 送っている途中の送信のうち、queued と sending の宛先の行が無いものを、すべて送り終えた状態にする。
UPDATE announcements
SET status = 'sent', finished_at = @now
WHERE announcements.status = 'sending'
  AND NOT EXISTS (
      SELECT 1
      FROM announcement_recipients
      WHERE announcement_recipients.announcement_id = announcements.id
        AND announcement_recipients.mail_status IN ('queued', 'sending')
  );

-- name: NextQueuedRecipient :one
-- 次にメールを送る queued の宛先の行を1件返す。送り始めた日時の古い送信から順に、送信の中では行の ID の順に選ぶ。
-- 宛先の利用者の名前とメールアドレスと確認を済ませた日時を引き直す。退会した利用者の列は NULL になる。
SELECT announcement_recipients.id, announcement_recipients.announcement_id,
       users.id AS user_id, users.username, users.email, users.email_verified_at,
       announcements.mail_subject, announcements.mail_body, announcements.important
FROM announcement_recipients
JOIN announcements ON announcements.id = announcement_recipients.announcement_id
LEFT JOIN users ON users.id = announcement_recipients.user_id
WHERE announcement_recipients.mail_status = 'queued'
  AND announcements.status = 'sending'
ORDER BY announcements.started_at, announcements.id, announcement_recipients.id
LIMIT 1;

-- name: MarkRecipientNotSent :execrows
-- queued の宛先の行を、理由 @reason を付けて not_sent にする。
UPDATE announcement_recipients
SET mail_status = 'not_sent', not_sent_reason = @reason, updated_at = @now
WHERE id = @id AND mail_status = 'queued';

-- name: MarkRecipientSending :execrows
-- queued の宛先の行を sending にする。変わった行が無ければ、その宛先に送らない。
UPDATE announcement_recipients
SET mail_status = 'sending', updated_at = @now
WHERE id = @id AND mail_status = 'queued';

-- name: MarkRecipientAccepted :exec
-- SES が受け取った宛先の行に、メッセージの ID を記録する。行が sending のときだけ pending にし、先に結果が届いて
-- delivered か failed になった行の状態は変えない。
UPDATE announcement_recipients
SET mail_status = CASE WHEN mail_status = 'sending' THEN 'pending' ELSE mail_status END,
    ses_message_id = @ses_message_id, updated_at = @now
WHERE id = @id;

-- name: SetSendingRecipientStatus :execrows
-- sending の宛先の行を @mail_status(queued、failed、unknown)にする。
UPDATE announcement_recipients
SET mail_status = @mail_status, updated_at = @now
WHERE id = @id AND mail_status = 'sending';

-- name: ApplyRecipientEvent :execrows
-- SES の結果を宛先の行に当てはめ、@mail_status(delivered か failed)にする。sending と pending と unknown の行だけを変える。
UPDATE announcement_recipients
SET mail_status = @mail_status, updated_at = @now
WHERE id = @id AND mail_status IN ('sending', 'pending', 'unknown');

-- name: InsertMailSuppression :exec
-- 届かないと分かったメールアドレスの SHA-256 の値を記録する。値がすでにあれば何もしない。
INSERT INTO mail_suppressions (email_sha256, created_at)
VALUES (@email_sha256, @now)
ON CONFLICT (email_sha256) DO NOTHING;

-- 利用者 user_id に出すお知らせは、送り始めていて、お知らせを取り下げておらず、表示を終える日を過ぎずに出したもので、
-- 表示を終える日が today か today より後の送信のうち、次のどちらかのものである。
-- 送る手段がお知らせを含み送り先の決め方が「全員」の送信。または、利用者の宛先の行の notice_target が真の送信。
-- 次の4つの問い合わせは、この条件を同じに書く。

-- name: ListUserNotices :many
-- 利用者 user_id に出すお知らせの1ページを、送り始めた日時の新しい順に、読んだかどうかを付けて返す。
SELECT a.id, a.notice_title, a.started_at, a.purpose_code,
       EXISTS (SELECT 1 FROM notice_reads nr WHERE nr.announcement_id = a.id AND nr.user_id = @user_id) AS is_read
FROM announcements a
WHERE a.status IN ('sending', 'sent')
  AND a.notice_title IS NOT NULL
  AND a.withdrawn_at IS NULL
  AND NOT a.notice_skipped_expired
  AND a.notice_display_until >= @today
  AND ((a.channel IN ('notice', 'both') AND a.audience = 'all')
       OR EXISTS (SELECT 1 FROM announcement_recipients ar
                  WHERE ar.announcement_id = a.id AND ar.user_id = @user_id AND ar.notice_target))
ORDER BY a.started_at DESC, a.id DESC
LIMIT @page_size::bigint OFFSET @page_offset::bigint;

-- name: CountUserNotices :one
-- 利用者 user_id に出すお知らせの数を返す。
SELECT count(*)
FROM announcements a
WHERE a.status IN ('sending', 'sent')
  AND a.notice_title IS NOT NULL
  AND a.withdrawn_at IS NULL
  AND NOT a.notice_skipped_expired
  AND a.notice_display_until >= @today
  AND ((a.channel IN ('notice', 'both') AND a.audience = 'all')
       OR EXISTS (SELECT 1 FROM announcement_recipients ar
                  WHERE ar.announcement_id = a.id AND ar.user_id = @user_id AND ar.notice_target));

-- name: CountUnreadUserNotices :one
-- 利用者 user_id に出すお知らせのうち、利用者が読んでいないものの数を返す。
SELECT count(*)
FROM announcements a
WHERE a.status IN ('sending', 'sent')
  AND a.notice_title IS NOT NULL
  AND a.withdrawn_at IS NULL
  AND NOT a.notice_skipped_expired
  AND a.notice_display_until >= @today
  AND ((a.channel IN ('notice', 'both') AND a.audience = 'all')
       OR EXISTS (SELECT 1 FROM announcement_recipients ar
                  WHERE ar.announcement_id = a.id AND ar.user_id = @user_id AND ar.notice_target))
  AND NOT EXISTS (SELECT 1 FROM notice_reads nr WHERE nr.announcement_id = a.id AND nr.user_id = @user_id);

-- name: GetUserNotice :one
-- 利用者 user_id に出すお知らせのうち、送信 id のものを返す。出せないお知らせと、無い送信では行を返さない。
SELECT a.id, a.notice_title, a.notice_body, a.started_at, a.purpose_code
FROM announcements a
WHERE a.id = @id
  AND a.status IN ('sending', 'sent')
  AND a.notice_title IS NOT NULL
  AND a.withdrawn_at IS NULL
  AND NOT a.notice_skipped_expired
  AND a.notice_display_until >= @today
  AND ((a.channel IN ('notice', 'both') AND a.audience = 'all')
       OR EXISTS (SELECT 1 FROM announcement_recipients ar
                  WHERE ar.announcement_id = a.id AND ar.user_id = @user_id AND ar.notice_target));

-- name: ListPublicNotices :many
-- ログインしていない人に出すお知らせを、送り始めた日時の新しい順に返す。
-- 利用者に出すお知らせの条件のうち、送る手段がお知らせを含み送り先の決め方が「全員」の送信だけである。
SELECT a.id, a.notice_title, a.notice_body, a.started_at, a.purpose_code
FROM announcements a
WHERE a.status IN ('sending', 'sent')
  AND a.notice_title IS NOT NULL
  AND a.withdrawn_at IS NULL
  AND NOT a.notice_skipped_expired
  AND a.notice_display_until >= @today
  AND a.channel IN ('notice', 'both')
  AND a.audience = 'all'
ORDER BY a.started_at DESC, a.id DESC;

-- name: InsertNoticeRead :exec
-- 利用者 user_id が送信 announcement_id のお知らせを読んだ記録を残す。すでに読んだ記録があれば何もしない。
INSERT INTO notice_reads (id, announcement_id, user_id, read_at)
VALUES (@id, @announcement_id, @user_id, @read_at)
ON CONFLICT (announcement_id, user_id) DO NOTHING;

-- name: GetNoticeUser :one
-- お知らせの差し込みに使う、利用者 id の名前とメールアドレスを返す。
SELECT id, username, email
FROM users
WHERE id = @id;

-- 送った記録の問い合わせ。管理者で絞らずに、すべての送信を返す。送信と宛先の行と既読の記録を消す問い合わせは作らない。
-- メールの数は、届いたを delivered、届かなかったを failed、結果待ちを queued と sending と pending、
-- 送れたかどうか分からないを unknown、送らなかったを not_sent で数える。
-- 進み具合は、送り終えたを pending と delivered と failed と unknown と not_sent、残りを queued と sending で数える。
-- 宛先の行と既読の記録は、利用者が退会しても user_id が NULL になるだけで残るので、数は減らない。

-- name: ListAnnouncementHistory :many
-- 送信を、作った日時の新しい順に、page_offset 件を飛ばして page_size 件返す。作った管理者の名前と、
-- 送り終えた宛先の数と残りの数を付ける。作った管理者が退会していれば created_by が NULL である。
SELECT a.id, a.status, a.channel, a.purpose_code, a.mail_subject, a.notice_title,
       a.scheduled_at, a.started_at, a.created_by, cu.username AS created_by_username,
       p.done, p.remaining
FROM announcements a
LEFT JOIN users cu ON cu.id = a.created_by
CROSS JOIN LATERAL (
    SELECT count(*) FILTER (WHERE ar.mail_status IN ('pending', 'delivered', 'failed', 'unknown', 'not_sent')) AS done,
           count(*) FILTER (WHERE ar.mail_status IN ('queued', 'sending')) AS remaining
    FROM announcement_recipients ar
    WHERE ar.announcement_id = a.id
) p
ORDER BY a.created_at DESC, a.id DESC
LIMIT @page_size::bigint OFFSET @page_offset::bigint;

-- name: CountAnnouncements :one
-- 送信の数を返す。
SELECT count(*)
FROM announcements;

-- name: GetAnnouncementHistory :one
-- 送信 id の行と、作った管理者、取り消した管理者、取り下げた管理者の名前を返す。
SELECT a.*, cu.username AS created_by_username, xu.username AS cancelled_by_username, wu.username AS withdrawn_by_username
FROM announcements a
LEFT JOIN users cu ON cu.id = a.created_by
LEFT JOIN users xu ON xu.id = a.cancelled_by
LEFT JOIN users wu ON wu.id = a.withdrawn_by
WHERE a.id = @id;

-- name: CountAnnouncementMail :one
-- 送信 id の宛先の行を、メールの結果ごとと、送り終えたか残りかで数える。
SELECT count(*) FILTER (WHERE mail_status = 'delivered') AS delivered,
       count(*) FILTER (WHERE mail_status = 'failed') AS failed,
       count(*) FILTER (WHERE mail_status IN ('queued', 'sending', 'pending')) AS pending,
       count(*) FILTER (WHERE mail_status = 'unknown') AS unknown,
       count(*) FILTER (WHERE mail_status = 'not_sent') AS not_sent,
       count(*) FILTER (WHERE mail_status IN ('pending', 'delivered', 'failed', 'unknown', 'not_sent')) AS done,
       count(*) FILTER (WHERE mail_status IN ('queued', 'sending')) AS remaining
FROM announcement_recipients
WHERE announcement_id = @id;

-- name: CountNoticeReads :one
-- 送信 id のお知らせを読んだ記録の数を返す。
SELECT count(*)
FROM notice_reads
WHERE announcement_id = @id;

-- name: ListAnnouncementSelectedUsers :many
-- 送信 id の送り先に選んだ利用者を、選んだ順に、今の名前とメールアドレスで返す。退会した利用者は user_id が NULL である。
SELECT s.user_id, u.username, u.email
FROM announcement_selected_users s
LEFT JOIN users u ON u.id = s.user_id
WHERE s.announcement_id = @id
ORDER BY s.id;

-- name: ListAnnouncementRecipients :many
-- 送信 id の宛先を、行の ID の順に、page_offset 件を飛ばして page_size 件返す。名前とメールアドレスは、利用者の今の値である。
-- 退会した利用者は user_id が NULL である。
SELECT ar.user_id, u.username, u.email, ar.mail_status, ar.not_sent_reason
FROM announcement_recipients ar
LEFT JOIN users u ON u.id = ar.user_id
WHERE ar.announcement_id = @id
ORDER BY ar.id
LIMIT @page_size::bigint OFFSET @page_offset::bigint;

-- name: CountAnnouncementRecipients :one
-- 送信 id の宛先の行の数を返す。
SELECT count(*)
FROM announcement_recipients
WHERE announcement_id = @id;
