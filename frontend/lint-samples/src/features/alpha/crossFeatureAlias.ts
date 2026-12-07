// 配置の決まりに反する見本: 機能のまとまり alpha が、ほかの機能のまとまり beta を `@/features` の形で読み込む。
import { beta } from "@/features/beta";

export const crossFeatureAlias = beta;
