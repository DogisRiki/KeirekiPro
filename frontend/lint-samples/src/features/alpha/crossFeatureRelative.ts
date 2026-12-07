// 配置の決まりに反する見本: 機能のまとまり alpha が、ほかの機能のまとまり beta を相対のパスで読み込む。
import { beta } from "../beta";

export const crossFeatureRelative = beta;
