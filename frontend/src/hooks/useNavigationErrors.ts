import { useEffect, useRef } from "react";
import { useLocation, useNavigate } from "react-router";

import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { useErrorMessageStore } from "@/stores";

interface NavigationErrorState {
    errorResponse?: ErrorResponse;
}

/**
 * 画面を移ったときに前の画面の誤りを消し、移る操作が state の errorResponse で渡した誤りを出す
 */
export const useNavigationErrors = () => {
    const { clearErrors, setErrors } = useErrorMessageStore();
    const { pathname, search, hash, state } = useLocation();
    const navigate = useNavigate();
    const navigationError = (state as NavigationErrorState | null)?.errorResponse;
    const currentLocation = `${pathname}${search}${hash}`;
    const consumedErrorLocationRef = useRef<string | null>(null);

    useEffect(() => {
        if (navigationError) {
            clearErrors();
            setErrors(navigationError);
            consumedErrorLocationRef.current = currentLocation;
            navigate({ pathname, search, hash }, { replace: true, state: null });
            return;
        }
        if (consumedErrorLocationRef.current === currentLocation) {
            consumedErrorLocationRef.current = null;
            return;
        }
        clearErrors();
    }, [currentLocation, navigationError, pathname, search, hash, clearErrors, navigate, setErrors]);
};
