/** 保存させたあとに、Blob の URL を解放するまでの時間(ミリ秒)。ブラウザが保存を始める前に解放しないよう、間を空ける */
const REVOKE_DELAY_MS = 40_000;

/**
 * Blob を、名前を付けて利用者に保存させる
 * @param blob 保存させる中身
 * @param fileName 保存させるファイルの名前
 */
export const saveFile = (blob: Blob, fileName: string): void => {
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = fileName;
    link.rel = "noopener";
    link.click();
    setTimeout(() => {
        URL.revokeObjectURL(url);
    }, REVOKE_DELAY_MS);
};
