-- 既定の値を 23:59 にし、この列ができる前に作った送信と、この列を知らない版のアプリが作る送信を、
-- 今までどおり notice_display_until の日の終わりまで掲載する。

ALTER TABLE announcements ADD COLUMN notice_display_until_time TIME(0) NOT NULL DEFAULT '23:59';

COMMENT ON COLUMN announcements.notice_display_until_time IS 'お知らせの表示を終える時刻。notice_display_until の日の中の時刻で、この時刻になるとお知らせを出さない。お知らせを出さない送信では使わない';
