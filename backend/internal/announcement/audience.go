package announcement

import (
	"context"
	"crypto/sha256"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// AudienceSpec は、送信の送り先の決め方である。
type AudienceSpec struct {
	// Kind は、送り先の決め方である。
	Kind AudienceKind
	// SelectedUserIDs は、Kind が selected のときの、選んだ利用者の ID である。退会して ID が消えた利用者は uuid.Nil である。
	SelectedUserIDs []uuid.UUID
	// FilterKey は、Kind が filter のときの、Catalog の条件のキーである。
	FilterKey string
	// FilterValue は、条件の値である。値を持たない条件では空である。
	FilterValue string
}

// Classified は、宛先1人の、メールを送るかどうかと、お知らせを出すかどうかの判定である。
type Classified struct {
	// Recipient は、宛先の利用者である。退会した利用者は UserID だけを持ち、ID が消えていれば uuid.Nil である。
	Recipient Recipient
	// SendMail が真なら、この宛先にメールを送る。メールを含まない送信では常に偽である。
	SendMail bool
	// Reason は、メールを含む送信で、この宛先にメールを送らない理由である。送るときと、メールを含まない送信では空である。
	Reason NotSentReason
	// NoticeTarget が真なら、この宛先にお知らせを出す。
	NoticeTarget bool
}

// Audience は、送り先の決め方から宛先の利用者を決め、宛先ごとにメールを送るか、送らない理由を決める。
type Audience struct {
	// Catalog は、条件で絞るときに使う条件の一覧である。
	Catalog Catalog
}

// Resolve は、spec の宛先の利用者を決め、宛先ごとにメールを送るかとお知らせを出すかを決める。送らない理由は、
// 退会、確認を済ませたメールアドレスが無い、届かないと分かったメールアドレス、受信を止めている(重要な連絡でないとき)
// の順に、最初に当てはまったものにする。お知らせは、お知らせを含む送信では退会していないすべての宛先に出し、
// 「メールだけ」で notifyUndeliverable が真の送信では、確認を済ませたメールアドレスが無いか届かないと分かった宛先に出す。
// 受信の設定は、お知らせを出す相手の判定に使わない。
func (a Audience) Resolve(ctx context.Context, q *sqlcgen.Queries, spec AudienceSpec, important bool, channel Channel,
	notifyUndeliverable bool,
) ([]Classified, error) {
	rows, missing, err := a.users(ctx, q, spec)
	if err != nil {
		return nil, err
	}
	suppressed, err := suppressedEmails(ctx, q, rows)
	if err != nil {
		return nil, err
	}
	withMail := channel != ChannelNotice
	out := make([]Classified, 0, len(rows)+len(missing))
	for _, r := range rows {
		rcpt := Recipient{UserID: uuid.UUID(r.ID.Bytes), Username: r.Username.String, Email: r.Email.String}
		var reason NotSentReason
		switch {
		case rcpt.Email == "" || !r.EmailVerifiedAt.Valid:
			reason = ReasonNoVerifiedEmail
		case suppressed[emailSHA256(rcpt.Email)]:
			reason = ReasonSuppressed
		case !important && !r.AdminMailOptIn:
			reason = ReasonOptedOut
		}
		c := Classified{Recipient: rcpt}
		if withMail {
			c.SendMail = reason == ""
			c.Reason = reason
		}
		if channel == ChannelMail {
			c.NoticeTarget = notifyUndeliverable && (reason == ReasonNoVerifiedEmail || reason == ReasonSuppressed)
		} else {
			c.NoticeTarget = true
		}
		out = append(out, c)
	}
	for _, id := range missing {
		c := Classified{Recipient: Recipient{UserID: id}}
		if withMail {
			c.Reason = ReasonWithdrawn
		}
		out = append(out, c)
	}
	return out, nil
}

// users は、spec の宛先の、退会していない利用者の行を返す。選んだ利用者のうち退会していた利用者の ID は missing に返す。
func (a Audience) users(ctx context.Context, q *sqlcgen.Queries, spec AudienceSpec) (rows []sqlcgen.ListAudienceUsersRow, missing []uuid.UUID, err error) {
	var ids []uuid.UUID
	switch spec.Kind {
	case AudienceAll:
		rows, err = q.ListAudienceUsers(ctx)
		if err != nil {
			return nil, nil, fmt.Errorf("全員の宛先を読めない: %w", err)
		}
		return rows, nil, nil
	case AudienceSelected:
		ids = spec.SelectedUserIDs
	case AudienceFilter:
		f, ok := a.Catalog.filter(spec.FilterKey)
		if !ok {
			return nil, nil, fmt.Errorf("条件 %q が一覧に無い", spec.FilterKey)
		}
		if ids, err = f.Match(ctx, q, spec.FilterValue); err != nil {
			return nil, nil, fmt.Errorf("条件 %s で宛先を絞れない: %w", spec.FilterKey, err)
		}
	default:
		return nil, nil, fmt.Errorf("送り先の決め方 %q を扱えない", spec.Kind)
	}
	params := make([]pgtype.UUID, 0, len(ids))
	for _, id := range ids {
		params = append(params, pgtype.UUID{Bytes: id, Valid: true})
	}
	found, err := q.ListAudienceUsersByIDs(ctx, params)
	if err != nil {
		return nil, nil, fmt.Errorf("宛先の利用者を読めない: %w", err)
	}
	byID := make(map[uuid.UUID]sqlcgen.ListAudienceUsersRow, len(found))
	for _, r := range found {
		byID[uuid.UUID(r.ID.Bytes)] = sqlcgen.ListAudienceUsersRow(r)
	}
	seen := make(map[uuid.UUID]bool, len(ids))
	for _, id := range ids {
		if id != uuid.Nil && seen[id] {
			continue
		}
		seen[id] = true
		if r, ok := byID[id]; ok {
			rows = append(rows, r)
		} else if spec.Kind == AudienceSelected {
			missing = append(missing, id)
		}
	}
	return rows, missing, nil
}

// suppressedEmails は、rows のメールアドレスのうち、届かないと分かったメールアドレスの表にあるものの SHA-256 の値を返す。
// 表は、小文字にしたメールアドレスの SHA-256 の値を持つ。
func suppressedEmails(ctx context.Context, q *sqlcgen.Queries, rows []sqlcgen.ListAudienceUsersRow) (map[[sha256.Size]byte]bool, error) {
	hashes := make([][]byte, 0, len(rows))
	for _, r := range rows {
		if r.Email.String != "" {
			h := emailSHA256(r.Email.String)
			hashes = append(hashes, h[:])
		}
	}
	out := map[[sha256.Size]byte]bool{}
	if len(hashes) == 0 {
		return out, nil
	}
	found, err := q.ListSuppressedEmailHashes(ctx, hashes)
	if err != nil {
		return nil, fmt.Errorf("届かないメールアドレスの表を読めない: %w", err)
	}
	for _, h := range found {
		out[[sha256.Size]byte(h)] = true
	}
	return out, nil
}

// emailSHA256 は、メールアドレスを小文字にした SHA-256 の値を返す。
func emailSHA256(email string) [sha256.Size]byte {
	return sha256.Sum256([]byte(strings.ToLower(email)))
}

// UserSummary は、送り先の利用者を探した結果の1人である。
type UserSummary struct {
	ID        uuid.UUID
	Username  string
	Email     string
	CreatedAt time.Time
}

// searchUsersEscaper は、ILIKE の % と _ と \ を文字として探すように、前に \ を付ける。
var searchUsersEscaper = strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`)

// SearchUsers は、名前かメールアドレスに query を含む利用者を、名前の順に最大50件返す。大文字と小文字は区別しない。
// query が空白だけのときは 400 の誤りを返す。
func (s *Service) SearchUsers(ctx context.Context, query string) ([]UserSummary, error) {
	query = strings.TrimSpace(query)
	if query == "" {
		return nil, invalidInput(map[string][]string{"query": {"検索する文字を入力してください。"}})
	}
	rows, err := sqlcgen.New(s.deps.Pool).SearchUsers(ctx, searchUsersEscaper.Replace(query))
	if err != nil {
		return nil, fmt.Errorf("利用者を探せない: %w", err)
	}
	out := make([]UserSummary, 0, len(rows))
	for _, r := range rows {
		out = append(out, UserSummary{ID: uuid.UUID(r.ID.Bytes), Username: r.Username.String, Email: r.Email.String, CreatedAt: r.CreatedAt.Time})
	}
	return out, nil
}
