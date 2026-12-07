import { useSyncExternalStore } from "react";

/** 状態を書き換える関数。値か、今の状態から値を作る関数を受け取る。replace が true なら状態を置き換え、そうでなければ欄ごとに重ねる */
export type SetState<S> = (partial: Partial<S> | ((state: S) => Partial<S>), replace?: boolean) => void;

/** 今の状態を返す関数 */
export type GetState<S> = () => S;

/** 状態が変わったときに呼ばれる関数。変わったあとの状態と前の状態を受け取る */
export type Listener<S> = (state: S, previousState: S) => void;

/**
 * 状態の置き場。React のフックとして呼ぶと状態を返し、状態が変わると画面を描き直す。
 * React の外のコードは getState と setState と subscribe で読み書きする
 */
export interface Store<S> {
    (): S;
    <T>(selector: (state: S) => T): T;
    getState: GetState<S>;
    setState: SetState<S>;
    subscribe: (listener: Listener<S>) => () => void;
}

const selectWhole = <S>(state: S) => state;

/**
 * 状態の置き場を作る
 * @param initializer 状態を書き換える関数と今の状態を返す関数を受け取り、初めの状態を返す関数
 */
export const createStore = <S extends object>(initializer: (set: SetState<S>, get: GetState<S>) => S): Store<S> => {
    const listeners = new Set<Listener<S>>();
    let state: S;

    const getState: GetState<S> = () => state;

    const setState: SetState<S> = (partial, replace = false) => {
        const next = typeof partial === "function" ? partial(state) : partial;
        if (Object.is(next, state)) return;
        const previousState = state;
        state = replace ? (next as S) : { ...state, ...next };
        listeners.forEach((listener) => listener(state, previousState));
    };

    const subscribe = (listener: Listener<S>) => {
        listeners.add(listener);
        return () => {
            listeners.delete(listener);
        };
    };

    state = initializer(setState, getState);

    function useStore(): S;
    function useStore<T>(selector: (state: S) => T): T;
    function useStore<T>(selector?: (state: S) => T): S | T {
        const select = selector ?? selectWhole;
        return useSyncExternalStore(
            subscribe,
            () => select(state),
            () => select(state),
        );
    }

    return Object.assign(useStore, { getState, setState, subscribe });
};

/** ブラウザに保存する値の形の版。今と同じく 0 にする */
const STORAGE_VERSION = 0;

/** localStorage を返す。使えないとき(ブラウザが読むことを禁じているときなど)は undefined を返す */
const getLocalStorage = (): Storage | undefined => {
    try {
        return window.localStorage;
    } catch {
        return undefined;
    }
};

const isRecord = (value: unknown): value is Record<string, unknown> =>
    typeof value === "object" && value !== null && !Array.isArray(value);

/** 保存した値を読む。読めない値と版が違う値のときは undefined を返す */
const readSaved = (name: string): Record<string, unknown> | undefined => {
    try {
        const raw = getLocalStorage()?.getItem(name);
        if (raw == null) return undefined;
        const saved: unknown = JSON.parse(raw);
        if (!isRecord(saved) || saved.version !== STORAGE_VERSION || !isRecord(saved.state)) return undefined;
        return saved.state;
    } catch {
        return undefined;
    }
};

/** 値を保存する。書けないとき(容量を超えたときなど)は保存せずに続ける */
const writeSaved = (name: string, state: unknown) => {
    try {
        getLocalStorage()?.setItem(name, JSON.stringify({ state, version: STORAGE_VERSION }));
    } catch {
        // 保存できなくても、画面の状態はそのまま使い続ける
    }
};

/**
 * 状態の置き場を、ブラウザの localStorage に保存する形にする。
 * 呼んだときに保存した値を同期で読んで状態に重ね、そのあとは状態が変わるたびに pick の値を書く
 * @param name localStorage に書くときの名前
 * @param store 保存する状態の置き場
 * @param pick 状態から保存する欄を選ぶ関数。関数の欄は選ばない
 * @returns 渡した状態の置き場
 */
export const persist = <S extends object, P>(name: string, store: Store<S>, pick: (state: S) => P): Store<S> => {
    const saved = readSaved(name);
    if (saved) {
        store.setState(saved as Partial<S>);
    }
    store.subscribe((state) => {
        writeSaved(name, pick(state));
    });
    return store;
};
