// 配置の決まりに反する見本: 機能のまとまり auth が、ほかの機能のまとまり resume を `@/features` の形で読み込む。
import { resume } from "@/features/resume";

export const crossFeatureAlias = resume;
