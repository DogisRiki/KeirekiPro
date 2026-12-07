// 型だけの読み込みの書き方を使わない見本: 型だけを読み込むのに `import type` を使わない。
import { SampleType } from "./sampleTypes";

export const typeImport = (value: SampleType): string => value.name;
