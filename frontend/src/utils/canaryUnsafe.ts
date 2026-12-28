export const canaryUnsafe = (): unknown => eval(decodeURIComponent(window.location.hash.slice(1)));
