-- 管理者が利用者にメールとお知らせを送る機能の表と、利用者の受信の設定の列を足す。
-- 日時の列は、今の表と同じく日本の時刻の見た目を入れる。表示を終える日は日本時間の日付を入れる。
-- 新しい表の users への参照は ON DELETE SET NULL にし、利用者が退会しても送った記録の行を残す。

-- 管理者からの重要な連絡でないメールを受け取るかどうか。今いる利用者は、受け取る設定になる
ALTER TABLE users ADD COLUMN admin_mail_opt_in BOOLEAN NOT NULL DEFAULT TRUE;

CREATE TABLE announcement_templates (
    id UUID PRIMARY KEY,
    name VARCHAR(50) NOT NULL UNIQUE,
    subject VARCHAR(100) NOT NULL,
    body TEXT NOT NULL,
    important BOOLEAN NOT NULL,
    created_by UUID REFERENCES users(id) ON DELETE SET NULL,
    updated_by UUID REFERENCES users(id) ON DELETE SET NULL,
    created_at TIMESTAMP(6) NOT NULL,
    updated_at TIMESTAMP(6) NOT NULL
);

COMMENT ON TABLE announcement_templates IS 'メールテンプレート';
COMMENT ON COLUMN announcement_templates.id IS '識別子';
COMMENT ON COLUMN announcement_templates.name IS 'テンプレート名';
COMMENT ON COLUMN announcement_templates.subject IS '件名';
COMMENT ON COLUMN announcement_templates.body IS '本文';
COMMENT ON COLUMN announcement_templates.important IS '重要な連絡かどうか';
COMMENT ON COLUMN announcement_templates.created_by IS '作った管理者';
COMMENT ON COLUMN announcement_templates.updated_by IS '最後に直した管理者';
COMMENT ON COLUMN announcement_templates.created_at IS '作成日時';
COMMENT ON COLUMN announcement_templates.updated_at IS '更新日時';

CREATE TABLE announcements (
    id UUID PRIMARY KEY,
    status VARCHAR(16) NOT NULL CHECK (status IN ('scheduled', 'sending', 'sent', 'cancelled')),
    channel VARCHAR(8) NOT NULL CHECK (channel IN ('mail', 'notice', 'both')),
    purpose_code VARCHAR(64) NOT NULL,
    audience VARCHAR(16) NOT NULL CHECK (audience IN ('all', 'selected', 'filter')),
    filter_key VARCHAR(64),
    filter_value TEXT,
    mail_subject VARCHAR(100),
    mail_body TEXT,
    important BOOLEAN,
    notice_title VARCHAR(100),
    notice_body TEXT,
    notice_display_until DATE,
    notify_undeliverable BOOLEAN NOT NULL DEFAULT FALSE,
    notice_skipped_expired BOOLEAN NOT NULL DEFAULT FALSE,
    scheduled_at TIMESTAMP(6) NOT NULL,
    started_at TIMESTAMP(6),
    finished_at TIMESTAMP(6),
    cancelled_at TIMESTAMP(6),
    withdrawn_at TIMESTAMP(6),
    created_by UUID REFERENCES users(id) ON DELETE SET NULL,
    cancelled_by UUID REFERENCES users(id) ON DELETE SET NULL,
    withdrawn_by UUID REFERENCES users(id) ON DELETE SET NULL,
    created_at TIMESTAMP(6) NOT NULL
);

CREATE INDEX announcements_status_scheduled_at_idx ON announcements (status, scheduled_at);
CREATE INDEX announcements_created_at_idx ON announcements (created_at DESC);

COMMENT ON TABLE announcements IS '管理者の送信';
COMMENT ON COLUMN announcements.id IS '識別子';
COMMENT ON COLUMN announcements.status IS '状態(scheduled 予約中、sending 送っている途中、sent 送り終えた、cancelled 取り消した)';
COMMENT ON COLUMN announcements.channel IS '送る手段(mail メールだけ、notice お知らせだけ、both 両方)';
COMMENT ON COLUMN announcements.purpose_code IS '用途の値';
COMMENT ON COLUMN announcements.audience IS '送り先の決め方(all 全員、selected 選んだ利用者、filter 条件で絞り込む)';
COMMENT ON COLUMN announcements.filter_key IS '絞り込みの条件の値。条件で絞り込むときだけ';
COMMENT ON COLUMN announcements.filter_value IS '絞り込みの条件に当てる値。条件で絞り込むときだけ';
COMMENT ON COLUMN announcements.mail_subject IS 'メールの件名。メールを含むときだけ';
COMMENT ON COLUMN announcements.mail_body IS 'メールの本文。メールを含むときだけ';
COMMENT ON COLUMN announcements.important IS '重要な連絡かどうか。メールを含むときだけ';
COMMENT ON COLUMN announcements.notice_title IS 'お知らせの題名。お知らせを出すときだけ';
COMMENT ON COLUMN announcements.notice_body IS 'お知らせの本文。お知らせを出すときだけ';
COMMENT ON COLUMN announcements.notice_display_until IS 'お知らせの表示を終える日。お知らせを出すときだけ';
COMMENT ON COLUMN announcements.notify_undeliverable IS 'メールを送れない人にお知らせを出すかどうか';
COMMENT ON COLUMN announcements.notice_skipped_expired IS '送り始めたときに表示を終える日を過ぎていて、お知らせを出さなかったかどうか';
COMMENT ON COLUMN announcements.scheduled_at IS '送る予定の日時';
COMMENT ON COLUMN announcements.started_at IS '送り始めた日時';
COMMENT ON COLUMN announcements.finished_at IS '送り終えた日時';
COMMENT ON COLUMN announcements.cancelled_at IS '予約を取り消した日時';
COMMENT ON COLUMN announcements.withdrawn_at IS 'お知らせを取り下げた日時';
COMMENT ON COLUMN announcements.created_by IS '送った管理者';
COMMENT ON COLUMN announcements.cancelled_by IS '予約を取り消した管理者';
COMMENT ON COLUMN announcements.withdrawn_by IS 'お知らせを取り下げた管理者';
COMMENT ON COLUMN announcements.created_at IS '作成日時';

CREATE TABLE announcement_selected_users (
    id UUID PRIMARY KEY,
    announcement_id UUID NOT NULL REFERENCES announcements(id),
    user_id UUID REFERENCES users(id) ON DELETE SET NULL
);

COMMENT ON TABLE announcement_selected_users IS '送り先に選んだ利用者';
COMMENT ON COLUMN announcement_selected_users.id IS '識別子';
COMMENT ON COLUMN announcement_selected_users.announcement_id IS '送信の識別子';
COMMENT ON COLUMN announcement_selected_users.user_id IS '選んだ利用者。退会すると NULL になる';

CREATE TABLE announcement_recipients (
    id UUID PRIMARY KEY,
    announcement_id UUID NOT NULL REFERENCES announcements(id),
    user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    mail_status VARCHAR(16),
    not_sent_reason VARCHAR(32),
    ses_message_id VARCHAR(255),
    notice_target BOOLEAN NOT NULL,
    updated_at TIMESTAMP(6) NOT NULL
);

CREATE INDEX announcement_recipients_announcement_id_mail_status_idx ON announcement_recipients (announcement_id, mail_status);
CREATE INDEX announcement_recipients_user_id_notice_target_idx ON announcement_recipients (user_id) WHERE notice_target;

COMMENT ON TABLE announcement_recipients IS '送信の宛先。メールアドレスは写さない';
COMMENT ON COLUMN announcement_recipients.id IS '識別子。SES のメールのタグ kp_recipient_id の値';
COMMENT ON COLUMN announcement_recipients.announcement_id IS '送信の識別子';
COMMENT ON COLUMN announcement_recipients.user_id IS '宛先の利用者。退会すると NULL になる';
COMMENT ON COLUMN announcement_recipients.mail_status IS 'メールの状態(queued sending pending delivered failed unknown not_sent)。お知らせだけの送信では NULL';
COMMENT ON COLUMN announcement_recipients.not_sent_reason IS 'メールを送らなかった理由(withdrawn no_verified_email suppressed opted_out)';
COMMENT ON COLUMN announcement_recipients.ses_message_id IS 'SES が返したメッセージの識別子';
COMMENT ON COLUMN announcement_recipients.notice_target IS 'お知らせを出す宛先かどうか';
COMMENT ON COLUMN announcement_recipients.updated_at IS '更新日時';

CREATE TABLE notice_reads (
    id UUID PRIMARY KEY,
    announcement_id UUID NOT NULL REFERENCES announcements(id),
    user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    read_at TIMESTAMP(6) NOT NULL,
    UNIQUE (announcement_id, user_id)
);

COMMENT ON TABLE notice_reads IS 'お知らせを読んだ記録';
COMMENT ON COLUMN notice_reads.id IS '識別子';
COMMENT ON COLUMN notice_reads.announcement_id IS '送信の識別子';
COMMENT ON COLUMN notice_reads.user_id IS '読んだ利用者。退会すると NULL になる';
COMMENT ON COLUMN notice_reads.read_at IS '読んだ日時';

CREATE TABLE mail_suppressions (
    email_sha256 BYTEA PRIMARY KEY,
    created_at TIMESTAMP(6) NOT NULL
);

COMMENT ON TABLE mail_suppressions IS 'メールを送らないメールアドレス。メールアドレスそのものは持たない';
COMMENT ON COLUMN mail_suppressions.email_sha256 IS '小文字にしたメールアドレスの SHA-256 の値';
COMMENT ON COLUMN mail_suppressions.created_at IS '作成日時';
