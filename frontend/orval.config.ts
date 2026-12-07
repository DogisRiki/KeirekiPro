import { defineConfig } from "orval";

const apiClientPath = "./src/lib/apiClient.ts";

/**
 * backend の OpenAPI の定義から、API の型と要求を送る関数と TanStack Query の関数を作る設定
 * 作ったファイルは src/lib/api/generated/ に置き、手で書き換えない
 */
export default defineConfig({
    keirekipro: {
        input: {
            target: "../backend/api/openapi.yaml",
        },
        output: {
            target: "src/lib/api/generated",
            mode: "tags-split",
            client: "react-query",
            httpClient: "fetch",
            clean: true,
            override: {
                // ログインが要る要求は protectedFetch で送る
                mutator: {
                    path: apiClientPath,
                    name: "protectedFetch",
                },
                tags: {
                    // auth のまとまりの要求は、ログインが要らない要求である
                    auth: {
                        mutator: {
                            path: apiClientPath,
                            name: "publicFetch",
                        },
                    },
                },
                operations: {
                    // ログアウトは auth のまとまりにあるが、ログインが要る要求として送る
                    logout: {
                        mutator: {
                            path: apiClientPath,
                            name: "protectedFetch",
                        },
                    },
                },
                fetch: {
                    // ファイルの名前を答えのヘッダ Content-Disposition から取るため、ヘッダも返す
                    includeHttpResponseReturnType: true,
                    // 失敗の答えは apiClient が ApiError として投げる
                    forceSuccessResponse: true,
                },
            },
        },
    },
});
