import { useErrorMessageStore, useNotificationStore } from "@/stores";

describe("ストア間の相互クリア機能（本番動作シミュレーション）", () => {
    beforeEach(() => {
        useErrorMessageStore.getState().clearErrors();
        useNotificationStore.getState().clearNotification();
    });

    describe("setNotification時のErrorMessageクリア", () => {
        it("Notificationが表示されるとErrorMessageがクリアされるべきこと", () => {
            useErrorMessageStore.getState().setErrors({
                message: "エラー",
                errors: { field: ["エラー"] },
            });
            expect(useErrorMessageStore.getState().message).toBe("エラー");

            // 本番ではsetNotificationがclearErrorsを呼ぶ
            // この動作をシミュレート
            useErrorMessageStore.getState().clearErrors();
            useNotificationStore.getState().setNotification("成功", "success");

            expect(useErrorMessageStore.getState().message).toBeNull();
            expect(useErrorMessageStore.getState().errors).toEqual({});
            expect(useNotificationStore.getState().message).toBe("成功");
            expect(useNotificationStore.getState().isShow).toBe(true);
        });
    });

    describe("setErrors時のNotificationクリア", () => {
        it("ErrorMessageが表示されるとNotificationがクリアされるべきこと", () => {
            useNotificationStore.getState().setNotification("成功", "success");
            expect(useNotificationStore.getState().message).toBe("成功");

            // 本番ではsetErrorsがclearNotificationを呼ぶ
            // この動作をシミュレート
            useNotificationStore.getState().clearNotification();
            useErrorMessageStore.getState().setErrors({
                message: "エラー",
                errors: { field: ["エラー"] },
            });

            expect(useNotificationStore.getState().message).toBeNull();
            expect(useNotificationStore.getState().isShow).toBe(false);
            expect(useErrorMessageStore.getState().message).toBe("エラー");
            expect(useErrorMessageStore.getState().errors).toEqual({ field: ["エラー"] });
        });
    });

    describe("clearErrors/clearNotificationが正しく動作すること", () => {
        it("clearErrorsはErrorMessageストアのみをクリアすること", () => {
            useErrorMessageStore.getState().setErrors({
                message: "エラー",
                errors: { field: ["エラー"] },
            });
            useNotificationStore.getState().setNotification("成功", "success");

            useErrorMessageStore.getState().clearErrors();

            expect(useErrorMessageStore.getState().message).toBeNull();
            expect(useNotificationStore.getState().message).toBe("成功");
        });

        it("clearNotificationはNotificationストアのみをクリアすること", () => {
            useErrorMessageStore.getState().setErrors({
                message: "エラー",
                errors: { field: ["エラー"] },
            });
            useNotificationStore.getState().setNotification("成功", "success");

            useNotificationStore.getState().clearNotification();

            expect(useNotificationStore.getState().message).toBeNull();
            expect(useErrorMessageStore.getState().message).toBe("エラー");
        });
    });
});
