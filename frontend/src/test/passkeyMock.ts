import { vi } from "vitest";

import type { PasskeyCreationOptions, PasskeyRequestOptions } from "@/lib/api/generated/keirekiProAPI.schemas";

export const passkeyCreationOptions: PasskeyCreationOptions = {
    // base64url だけにある文字(- と _)を含め、base64 との違いを確かめられるようにする
    challenge: "-_8B",
    rp: { id: "localhost", name: "KeirekiPro" },
    user: { id: "AQID", name: "test-user@example.com", displayName: "test-user" },
    pubKeyCredParams: [{ type: "public-key", alg: -7 }],
    timeout: 300000,
    excludeCredentials: [{ type: "public-key", id: "BAUG", transports: ["internal"] }],
    authenticatorSelection: { residentKey: "required", userVerification: "required" },
    attestation: "none",
};

export const passkeyRequestOptions: PasskeyRequestOptions = {
    challenge: "-_8B",
    timeout: 300000,
    rpId: "localhost",
    allowCredentials: [{ type: "public-key", id: "BAUG", transports: ["internal"] }],
    userVerification: "required",
};

const toBuffer = (...bytes: number[]) => new Uint8Array(bytes).buffer;

const createdCredential = {
    id: "-_8",
    rawId: toBuffer(251, 255),
    type: "public-key",
    response: {
        clientDataJSON: toBuffer(1, 2, 3),
        attestationObject: toBuffer(4, 5, 6),
        getTransports: () => ["internal"],
    },
};

const signedCredential = {
    id: "-_8",
    rawId: toBuffer(251, 255),
    type: "public-key",
    response: {
        clientDataJSON: toBuffer(1, 2, 3),
        authenticatorData: toBuffer(4, 5, 6),
        signature: toBuffer(7, 8, 9),
        userHandle: toBuffer(10, 11, 12),
    },
};

/**
 * installPasskeyMock の create が返すパスキーを、backend に送る形に直したもの
 */
export const registrationCredentialJson = {
    id: "-_8",
    rawId: "-_8",
    type: "public-key",
    response: { clientDataJSON: "AQID", attestationObject: "BAUG", transports: ["internal"] },
};

/**
 * installPasskeyMock の get が返す署名を、backend に送る形に直したもの
 */
export const authenticationCredentialJson = {
    id: "-_8",
    rawId: "-_8",
    type: "public-key",
    response: { clientDataJSON: "AQID", authenticatorData: "BAUG", signature: "BwgJ", userHandle: "CgsM" },
};

/**
 * jsdom に無いパスキーの機能を足し、パスキーを使える端末にする。
 * resetStoresAndMocks は差し替えの返す値も消すので、そのあとに呼ぶ
 */
export const installPasskeyMock = () => {
    const create = vi
        .fn<(options: CredentialCreationOptions) => Promise<unknown>>()
        .mockResolvedValue(createdCredential);
    const get = vi.fn<(options: CredentialRequestOptions) => Promise<unknown>>().mockResolvedValue(signedCredential);
    vi.stubGlobal("PublicKeyCredential", vi.fn());
    Object.defineProperty(navigator, "credentials", { configurable: true, value: { create, get } });
    return { create, get };
};

export const removePasskeyMock = () => {
    vi.unstubAllGlobals();
    Reflect.deleteProperty(navigator, "credentials");
};

/**
 * 利用者が端末の画面でパスキーの操作を取り消したときに、ブラウザが投げる誤り
 */
export const createCancelError = () => new DOMException("The operation was not allowed.", "NotAllowedError");
