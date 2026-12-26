-- どちらの列も NULL を許す。この列ができる前に作った職務経歴書と、この列を知らないバージョンのアプリが作る職務経歴書には、
-- 職務要約も PDF の設定も無いためである。

ALTER TABLE resumes ADD COLUMN summary TEXT;
ALTER TABLE resumes ADD COLUMN pdf_settings JSONB;

COMMENT ON COLUMN resumes.summary IS '職務要約';
COMMENT ON COLUMN resumes.pdf_settings IS 'PDFの設定。NULL のときは初期値を使う';
