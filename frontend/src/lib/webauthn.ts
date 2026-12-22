import type {
    PasskeyAuthenticationCredential,
    PasskeyCreationOptions,
    PasskeyCredentialDescriptor,
    PasskeyRegistrationCredential,
    PasskeyRequestOptions,
} from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * ブラウザでのパスキーの作成か署名が終わらなかったときに投げる誤り。
 * 利用者の取り消しと時間切れと端末の失敗は、ブラウザが同じ NotAllowedError で知らせるので見分けられない
 */
export class PasskeyCeremonyError extends Error {
    readonly cause: unknown;

    constructor(cause: unknown) {
        super("Passkey ceremony failed");
        this.name = "PasskeyCeremonyError";
        this.cause = cause;
    }
}

/**
 * localhost のほかの暗号化されていない接続では、対応しているブラウザでも PublicKeyCredential が無い
 */
export const isPasskeySupported = (): boolean =>
    typeof window.PublicKeyCredential === "function" && "credentials" in navigator;

const fromBase64Url = (value: string) =>
    Uint8Array.from(atob(value.replace(/-/g, "+").replace(/_/g, "/")), (character) => character.charCodeAt(0));

const toBase64Url = (buffer: ArrayBuffer): string =>
    btoa(Array.from(new Uint8Array(buffer), (byte) => String.fromCharCode(byte)).join(""))
        .replace(/\+/g, "-")
        .replace(/\//g, "_")
        .replace(/=+$/, "");

const toDescriptor = ({ type, id, transports }: PasskeyCredentialDescriptor): PublicKeyCredentialDescriptor => ({
    type,
    id: fromBase64Url(id),
    ...(transports && { transports: transports as AuthenticatorTransport[] }),
});

const runCeremony = async (ceremony: () => Promise<Credential | null>): Promise<PublicKeyCredential> => {
    let credential: Credential | null;
    try {
        credential = await ceremony();
    } catch (error) {
        throw new PasskeyCeremonyError(error);
    }
    if (!credential) {
        throw new PasskeyCeremonyError(null);
    }
    return credential as PublicKeyCredential;
};

export const createPasskey = async (options: PasskeyCreationOptions): Promise<PasskeyRegistrationCredential> => {
    const credential = await runCeremony(() =>
        navigator.credentials.create({
            publicKey: {
                ...options,
                challenge: fromBase64Url(options.challenge),
                user: { ...options.user, id: fromBase64Url(options.user.id) },
                excludeCredentials: options.excludeCredentials?.map(toDescriptor),
            },
        }),
    );
    const response = credential.response as AuthenticatorAttestationResponse;
    return {
        id: credential.id,
        rawId: toBase64Url(credential.rawId),
        type: credential.type,
        response: {
            clientDataJSON: toBase64Url(response.clientDataJSON),
            attestationObject: toBase64Url(response.attestationObject),
            // 古いブラウザには getTransports が無い
            transports: response.getTransports?.(),
        },
    };
};

export const getPasskey = async (options: PasskeyRequestOptions): Promise<PasskeyAuthenticationCredential> => {
    const credential = await runCeremony(() =>
        navigator.credentials.get({
            publicKey: {
                ...options,
                challenge: fromBase64Url(options.challenge),
                allowCredentials: options.allowCredentials?.map(toDescriptor),
            },
        }),
    );
    const response = credential.response as AuthenticatorAssertionResponse;
    return {
        id: credential.id,
        rawId: toBase64Url(credential.rawId),
        type: credential.type,
        response: {
            clientDataJSON: toBase64Url(response.clientDataJSON),
            authenticatorData: toBase64Url(response.authenticatorData),
            signature: toBase64Url(response.signature),
            ...(response.userHandle && { userHandle: toBase64Url(response.userHandle) }),
        },
    };
};
