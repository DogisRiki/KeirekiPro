package auth

// 認証の操作が断るときに、応答の本文の message に書く文言である。
// 文言は変えない。画面は、この文言をそのまま利用者に見せるためである。
const (
	// MessageInvalidInput は、入力の誤りのときの文言である。
	MessageInvalidInput = "入力エラーがあります。"
	// MessageUnauthenticated は、ログインを続けるための値が無いか無効なときの文言である。
	MessageUnauthenticated = "認証に失敗しました。"
	// MessageEmailNotVerified は、確認の済んでいないメールアドレスのときの文言である。
	MessageEmailNotVerified = "メールアドレスの確認が済んでいません。"
	// MessageUnexpected は、想定外の誤りのときの文言である。internal/httpapi/middleware の MessageUnexpected と同じにする。
	MessageUnexpected = "予期せぬエラーが発生しました。"
	// MessageForbidden は、役割の足りない要求を断るときの文言である。internal/httpapi/middleware の MessageForbidden と同じにする。
	MessageForbidden = "アクセス権限がありません。"

	// MessageLoginFailed は、ログインに失敗したときの文言である。アカウントが無いときも
	// パスワードが違うときも、この1つを使う。ログインと、ログインの画面からの確認のメールの送り直しが使う。
	MessageLoginFailed = "メールアドレスまたはパスワードが正しくありません。"
	// MessageMailBusy は、全体のメールの送信数が上限に達しているときの文言である。
	MessageMailBusy = "ただいま混み合っています。時間を置いてからもう一度お試しください。"
	// MessageMailAddressLimited は、同じ宛先への1時間の送信数が上限に達しているときに、送り直しを求められたときの文言である。
	MessageMailAddressLimited = "同じ宛先には1時間に5通までメールを送れます。少し待ってからもう一度お試しください。"
	// MessageResendRateLimited は、確認のメールを送り直せる間隔の前に送り直しを求められたときの文言である。
	MessageResendRateLimited = "確認のメールは1分に1回まで送れます。少し待ってからもう一度お試しください。"
	// MessagePhraseLocked は、パスワードの誤りの回数が上限に達していて、正しいパスワードでも断るときの、パスワードの項目の文言である。
	MessagePhraseLocked = "パスワードの誤りが上限に達しました。24時間たってからもう一度お試しください。"
	// MessageNotResendable は、送り直しに使えないリンクの値で送り直しを求められたときの文言である。
	MessageNotResendable = "このリンクでは確認のメールを送り直せません。"
	// MessageInvalidVerificationLink は、メールアドレスの確認のリンクが無効なときの文言である。
	MessageInvalidVerificationLink = "確認のリンクが無効です。"
	// MessageInvalidResetLink は、パスワードの再設定の値が無いか期限が切れているときの文言である。
	MessageInvalidResetLink = "リセットリンクが無効または期限切れです。もう一度最初からお試しください。"
	// MessageInvalidAccess は、再設定の値が指す利用者が居ないときの文言である。
	MessageInvalidAccess = "不正なアクセスです。"
	// MessageInvalidTwoFactorSession は、2段階認証の途中の記録が無いか期限が切れているときの文言である。
	MessageInvalidTwoFactorSession = "認証セッションが無効または期限切れです。もう一度最初からお試しください。"
	// MessageInvalidTwoFactorCode は、2段階認証の確認のコードが違うか期限が切れているときの文言である。
	MessageInvalidTwoFactorCode = "認証コードが無効または期限切れです。もう一度最初からお試しください。"
	// MessageTwoFactorAttemptsExceeded は、確認のコードを誤った回数が上限に達したときの文言である。
	MessageTwoFactorAttemptsExceeded = "試行回数の上限に達しました。もう一度最初からお試しください。"
	// MessageTwoFactorLocked は、アカウントごとの確認のコードの誤りが上限に達していて、2段階認証のログインを断るときの文言である。
	MessageTwoFactorLocked = "確認コードの誤りが上限に達したため、ログインできません。24時間たってからログインするか、パスワードを再設定してください。"
	// MessageUserInfoUnavailable は、2段階認証の確認のあとに利用者を読めないときの文言である。
	MessageUserInfoUnavailable = "ユーザー情報の取得に失敗しました。"
	// MessageTwoFactorPrerequisiteMissing は、2段階認証が有効なのにメールアドレスかパスワードが無い利用者を
	// 読んだときの文言である。
	MessageTwoFactorPrerequisiteMissing = "メールアドレスとパスワードが未設定の場合は二段階認証を有効にできません。"
	// MessageAdminNeedsTwoFactor は、2段階認証が無効な管理者を読んだときの文言である。
	MessageAdminNeedsTwoFactor = "管理者の場合は二段階認証が必須です。"
	// MessagePendingEmailMissing は、メールアドレスがすでにある利用者の設定待ちのメールアドレスを、
	// 確認のリンクで付け替えようとしたときの文言である。
	MessagePendingEmailMissing = "設定待ちのメールアドレスが無いため確認できません。"

	// MessageOIDCUnverifiedAccount は、確認の済んでいないアカウントに Google か GitHub のログインを
	// 結び付けようとしたときの文言である。
	MessageOIDCUnverifiedAccount = "メールアドレスの確認が済んでいないアカウントには外部連携を結び付けられません。"
	// MessageOIDCUserInfoFailed は、Google か GitHub から利用者の情報を読めないときに、
	// 失敗の画面に渡す文言である。
	MessageOIDCUserInfoFailed = "ユーザー情報の取得に失敗しました。しばらく時間を置いてから再度お試しください。"
	// MessageOIDCFailed は、Google か GitHub のログインがそのほかの理由で失敗したときに、
	// 失敗の画面に渡す文言である。
	MessageOIDCFailed = "認証に失敗しました。しばらく時間を置いてから再度お試しください。"

	// MessageWebAuthnLoginFailed は、パスキーのログインに失敗したときの文言である。
	MessageWebAuthnLoginFailed = "パスキーでログインできませんでした。もう一度お試しください。"
	// MessageWebAuthnRegistrationFailed は、ブラウザが作ったパスキーの確かめに通らないときの文言である。
	MessageWebAuthnRegistrationFailed = "パスキーを登録できませんでした。もう一度お試しください。"
	// MessageWebAuthnLimit は、登録できるパスキーの数の上限に達しているときの文言である。
	MessageWebAuthnLimit = "登録できるパスキーは10個までです。"
	// MessageWebAuthnNotFound は、消すパスキーが利用者のものでないか、もう無いときの文言である。
	MessageWebAuthnNotFound = "パスキーが見つかりません。画面を読み込み直してください。"
	// MessageLastWebAuthn は、消すとログインする方法が無くなるときの文言である。
	MessageLastWebAuthn = "ほかのログイン方法がないため、最後のパスキーは削除できません。"
	// MessageAdminLastWebAuthn は、管理者が最後のパスキーを消そうとしたときの文言である。
	MessageAdminLastWebAuthn = "管理者は、最後のパスキーを削除できません。"
	// MessageInvalidEnrollmentLink は、パスキーの登録用のトークンが無いか期限が切れているときの文言である。
	MessageInvalidEnrollmentLink = "再登録リンクが無効または期限切れです。もう一度最初からお試しください。"
	// MessageAdminNeedsWebAuthnLogin は、管理者が Google か GitHub でログインしようとしたときの文言である。
	MessageAdminNeedsWebAuthnLogin = "管理者は、パスキーでログインしてください。"
	// MessageReauthenticationRequired は、本人を確かめ直していないときの文言である。
	MessageReauthenticationRequired = "もう一度本人確認をしてください。"
	// MessageReauthenticationFailed は、パスキーでの確かめ直しに失敗したときの文言である。
	MessageReauthenticationFailed = "本人確認ができませんでした。もう一度お試しください。"
	// MessageReauthenticationUnavailable は、利用者が使えない方法で本人を確かめ直そうとしたときの文言である。
	MessageReauthenticationUnavailable = "この方法では本人確認ができません。"
	// MessageReauthenticationLocked は、確かめ直しの確認のコードの誤りが上限に達しているときの文言である。
	MessageReauthenticationLocked = "確認コードの誤りが上限に達しました。24時間たってからもう一度お試しください。"

	// MessageAdminTargetNotFound は、管理者権限を付与か解除する相手の利用者が居ないときの文言である。
	MessageAdminTargetNotFound = "対象のユーザーが見つかりません。"
	// MessageAdminAlready は、すでに管理者の利用者に付与しようとしたときの文言である。
	MessageAdminAlready = "対象のユーザーは既に管理者です。"
	// MessageAdminNeedsWebAuthn は、パスキーを登録していない利用者に付与しようとしたときの文言である。
	MessageAdminNeedsWebAuthn = "管理者権限の付与には、パスキーの登録が必要です。"
	// MessageAdminNeedsVerifiedEmail は、確認済みのメールアドレスが無い利用者に付与しようとしたときの文言である。
	MessageAdminNeedsVerifiedEmail = "管理者権限の付与には、確認済みのメールアドレスが必要です。"
	// MessageAdminEmailMismatch は、確認のために入力したメールアドレスが、付与する利用者のものと違うときに項目 email に足す文言である。
	MessageAdminEmailMismatch = "メールアドレスが一致しません"
	// MessageAdminNotAdmin は、管理者でない利用者の権限を解除しようとしたときの文言である。
	MessageAdminNotAdmin = "対象のユーザーは管理者ではありません。"
	// MessageAdminSelfRevoke は、自分の管理者権限を解除しようとしたときの文言である。
	MessageAdminSelfRevoke = "自分の管理者権限は解除できません。"
	// MessageAdminLastRevoke は、解除すると管理者が居なくなるときの文言である。
	MessageAdminLastRevoke = "管理者が0人になるため、管理者権限を解除できません。"
	// MessageAdminLastWithdraw は、ただ1人の管理者が退会しようとしたときの文言である。
	MessageAdminLastWithdraw = "他に管理者がいないため、退会できません。先に他のユーザーへ管理者権限を付与してください。"
	// MessageAdminQueryRequired は、管理者にする利用者を探す文字が空のときに項目 query に足す文言である。
	MessageAdminQueryRequired = "ユーザー名かメールアドレスを入力してください。"
)

// EmailKind は、確認の済んでいないメールアドレスの種類である。
// 名前は本文の kind に書き、画面が種類を見分けるのに使うので変えない。
type EmailKind string

const (
	// KindUnverifiedAccountEmail は、アカウントはあるが、メールアドレスの確認がまだのときである。
	KindUnverifiedAccountEmail EmailKind = "UNVERIFIED_ACCOUNT_EMAIL"
)

// Error は、認証の操作が断るときの誤りである。認証の受け口は、errors.As でこの型を取り出し、
// 次の状態の番号と本文を書く。
//
//   - 業務の決まりで断るとき: Status 400、Message、Errors(ふつう空)
//   - 確認の済んでいないメールアドレスのとき: Status 409、Message、空の Errors、Kind
//   - 入力の誤りのとき: Status 400、MessageInvalidInput、項目ごとの文言の Errors
//   - ログインを続けるための値が無いか無効なとき: Status 401、MessageUnauthenticated、空の Errors
//   - 本人を確かめ直していないとき: Status 403、MessageReauthenticationRequired、空の Errors
//   - 操作の相手の利用者が居ないとき: Status 401、Message、空の Errors、ClearSession が真
type Error struct {
	// Status は、HTTP の状態の番号である。
	Status int
	// Message は、本文の message に書く文言である。
	Message string
	// Errors は、本文の errors に書く、項目ごとの文言の束である。空でも nil にしない。
	Errors map[string][]string
	// Kind は、確認の済んでいないメールアドレスの種類である。409 のときだけ値を持つ。
	Kind EmailKind
	// ClearSession が真のとき、認証の受け口は、Cookie の accessToken と refreshToken を消す。
	ClearSession bool
}

// Error は、本文の message に書く文言を返す。
func (e *Error) Error() string {
	return e.Message
}

func errBusiness(message string) *Error {
	return &Error{Status: 400, Message: message, Errors: map[string][]string{}}
}

// errInvalidCredentials は、ログインに失敗したときの誤りを作る。アカウントが無いときも
// パスワードが違うときも、この関数で作り、答えから2つを見分けられないようにする。
func errInvalidCredentials() *Error {
	return errBusiness(MessageLoginFailed)
}

func errEmailNotVerified(kind EmailKind) *Error {
	return &Error{Status: 409, Message: MessageEmailNotVerified, Errors: map[string][]string{}, Kind: kind}
}

func errInvalidInput(fields map[string][]string) *Error {
	return &Error{Status: 400, Message: MessageInvalidInput, Errors: fields}
}

func errUnauthenticated() *Error {
	return &Error{Status: 401, Message: MessageUnauthenticated, Errors: map[string][]string{}}
}

func errReauthenticationRequired() *Error {
	return &Error{Status: 403, Message: MessageReauthenticationRequired, Errors: map[string][]string{}}
}

func errCredentialsNotFound(message string) *Error {
	return &Error{Status: 401, Message: message, Errors: map[string][]string{}, ClearSession: true}
}
