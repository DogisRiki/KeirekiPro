// 配置の決まりに反する見本: 型の置き場 types が、機能のまとまりを `@/features` の形で読み込む。
import type { alpha } from "@/features/alpha";

export type FeatureAlias = typeof alpha;
