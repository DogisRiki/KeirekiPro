// ゲート健康診断用のカナリア。どこからも使わない。
export function canaryUnreviewed(value: number): number {
    return value + 1;
}
