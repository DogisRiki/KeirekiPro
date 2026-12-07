// 配置の決まりに反する見本: 共通の部分 components が、機能のまとまりを相対のパスで読み込む。
import { auth } from "../features/auth";

export const featureRelative = auth;
