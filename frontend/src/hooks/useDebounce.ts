import { useEffect, useMemo, useRef, useState } from "react";

/** 待ってから動く関数。待っている呼び出しを捨てる cancel を持つ */
export type DebouncedFunction<A extends unknown[]> = ((...args: A) => void) & { cancel: () => void };

/**
 * 呼ばれるたびに待ち直し、最後の呼び出しから delayMs が経ったら、最新の callback を1回だけ動かす関数を返す。
 * 返す関数は delayMs が変わらない間は同じものなので、useEffect の依存に入れても効果を動かし直さない。
 * 画面が消えたときは、待っている呼び出しを捨てる
 * @param callback 待ってから動かす関数。描き直すたびに最新のものを使う
 * @param delayMs 最後の呼び出しから動かすまでに待つ時間(ミリ秒)
 */
export const useDebouncedCallback = <A extends unknown[]>(
    callback: (...args: A) => void,
    delayMs: number,
): DebouncedFunction<A> => {
    const callbackRef = useRef(callback);
    const timerRef = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);

    useEffect(() => {
        callbackRef.current = callback;
    });

    const debounced = useMemo(() => {
        const cancel = () => {
            if (timerRef.current !== undefined) {
                clearTimeout(timerRef.current);
                timerRef.current = undefined;
            }
        };
        const run = (...args: A) => {
            cancel();
            timerRef.current = setTimeout(() => {
                timerRef.current = undefined;
                callbackRef.current(...args);
            }, delayMs);
        };
        run.cancel = cancel;
        return run;
    }, [delayMs]);

    useEffect(() => debounced.cancel, [debounced]);

    return debounced;
};

/**
 * 値が変わらなくなってから delayMs が経ったときの値を返す。最初の描画では渡した値をそのまま返す
 * @param value 待ってから返す値
 * @param delayMs 値が最後に変わってから返す値を替えるまでに待つ時間(ミリ秒)
 */
export const useDebouncedValue = <T>(value: T, delayMs: number): T => {
    const [debouncedValue, setDebouncedValue] = useState(value);
    const update = useDebouncedCallback((next: T) => {
        setDebouncedValue(() => next);
    }, delayMs);

    useEffect(() => {
        update(value);
    }, [update, value]);

    return debouncedValue;
};
