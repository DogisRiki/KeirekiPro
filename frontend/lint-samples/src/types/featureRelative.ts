// 配置の決まりに反する見本: 型の置き場 types が、機能のまとまりを相対のパスで読み込む。
import type { auth } from "../features/auth";

export type FeatureRelative = typeof auth;
