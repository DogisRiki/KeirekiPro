import { createPasskey, getPasskey, isPasskeySupported, PasskeyCeremonyError } from "@/lib/webauthn";
import {
    authenticationCredentialJson,
    createCancelError,
    installPasskeyMock,
    passkeyCreationOptions,
    passkeyRequestOptions,
    registrationCredentialJson,
    removePasskeyMock,
} from "@/test";

describe("webauthn", () => {
    let passkey: ReturnType<typeof installPasskeyMock>;

    beforeEach(() => {
        passkey = installPasskeyMock();
    });

    afterEach(removePasskeyMock);

    it("ブラウザにパスキーの機能があるときだけ、対応していると判定する", () => {
        expect(isPasskeySupported()).toBe(true);
        removePasskeyMock();
        expect(isPasskeySupported()).toBe(false);
    });

    it("登録では、backend の設定の base64url の値をバイト列に直してブラウザに渡し、結果を base64url に戻す", async () => {
        await expect(createPasskey(passkeyCreationOptions)).resolves.toEqual(registrationCredentialJson);

        expect(passkey.create).toHaveBeenCalledWith({
            publicKey: {
                ...passkeyCreationOptions,
                challenge: new Uint8Array([251, 255, 1]),
                user: { ...passkeyCreationOptions.user, id: new Uint8Array([1, 2, 3]) },
                excludeCredentials: [{ type: "public-key", id: new Uint8Array([4, 5, 6]), transports: ["internal"] }],
            },
        });
    });

    it("署名でも、base64url の値をバイト列に直してブラウザに渡し、結果を base64url に戻す", async () => {
        await expect(getPasskey(passkeyRequestOptions)).resolves.toEqual(authenticationCredentialJson);

        expect(passkey.get).toHaveBeenCalledWith({
            publicKey: {
                ...passkeyRequestOptions,
                challenge: new Uint8Array([251, 255, 1]),
                allowCredentials: [{ type: "public-key", id: new Uint8Array([4, 5, 6]), transports: ["internal"] }],
            },
        });
    });

    it("userHandle の無い署名では、userHandle を送らない", async () => {
        const buffer = new Uint8Array([1]).buffer;
        passkey.get.mockResolvedValue({
            id: "AQ",
            rawId: buffer,
            type: "public-key",
            response: { clientDataJSON: buffer, authenticatorData: buffer, signature: buffer, userHandle: null },
        });

        const credential = await getPasskey(passkeyRequestOptions);

        expect(Object.keys(credential.response)).not.toContain("userHandle");
    });

    it("利用者が取り消したときと、ブラウザが何も返さないときは、PasskeyCeremonyError を投げる", async () => {
        const cancelError = createCancelError();
        passkey.create.mockRejectedValue(cancelError);
        passkey.get.mockResolvedValue(null);

        await expect(createPasskey(passkeyCreationOptions)).rejects.toMatchObject({
            name: "PasskeyCeremonyError",
            cause: cancelError,
        });
        await expect(getPasskey(passkeyRequestOptions)).rejects.toBeInstanceOf(PasskeyCeremonyError);
    });
});
