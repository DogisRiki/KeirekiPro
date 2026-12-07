// 配置の決まりに反する見本: 機能のまとまり auth が、ほかの機能のまとまり resume を相対のパスで読み込む。
import { resume } from "../resume";

export const crossFeatureRelative = resume;
