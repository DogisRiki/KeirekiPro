import { type Page } from "@playwright/test";

/**
 * パスキーの登録とログインを、Chromium の仮想の認証器で動かすための部品
 *
 * 画面を開く宛先が localhost のときに使う。RP ID が画面のホスト名と合わないと、ブラウザがパスキーを作らない。
 */

const RP_ID = "localhost";

/** "challenge" を base64url にした値。仮想の認証器は値の中身を見ない */
export const CHALLENGE = "Y2hhbGxlbmdl";

/** 利用者の ID 11111111-1111-1111-1111-111111111111 の16バイトを base64url にした値 */
const USER_HANDLE = "EREREREREREREREREREREQ";

/** backend が登録の始めに返す答えのうち、publicKey の部分と同じ形の値 */
export const creationOptions = {
    challenge: CHALLENGE,
    rp: { id: RP_ID, name: "KeirekiPro" },
    user: { id: USER_HANDLE, name: "テスト利用者", displayName: "テスト利用者" },
    // -7 は ES256 である
    pubKeyCredParams: [{ type: "public-key", alg: -7 }],
    timeout: 300000,
    authenticatorSelection: { residentKey: "required", requireResidentKey: true, userVerification: "required" },
    attestation: "none",
};

/** backend がログインの始めに返す答えと同じ形の値 */
export const requestOptions = {
    challenge: CHALLENGE,
    rpId: RP_ID,
    timeout: 300000,
    userVerification: "required",
};

/** 指紋認証などの本人の確かめにいつも成功する、端末に内蔵の認証器を足す */
export const addAuthenticator = async (page: Page): Promise<void> => {
    const cdp = await page.context().newCDPSession(page);
    await cdp.send("WebAuthn.enable");
    await cdp.send("WebAuthn.addVirtualAuthenticator", {
        options: {
            protocol: "ctap2",
            transport: "internal",
            hasResidentKey: true,
            hasUserVerification: true,
            isUserVerified: true,
            automaticPresenceSimulation: true,
        },
    });
};

/** clientDataJSON から、ブラウザが署名の対象にしたチャレンジと画面の宛先を読む */
export const readClientData = (clientDataJSON: string): { type: string; challenge: string; origin: string } =>
    JSON.parse(Buffer.from(clientDataJSON, "base64url").toString("utf8")) as {
        type: string;
        challenge: string;
        origin: string;
    };
