// 入口のファイルを通さない読み込みの見本: 機能のまとまりの外のファイルが、機能のまとまり beta の中のファイルを直接読み込む。
import { beta } from "@/features/beta/beta";

export const deepImport = beta;
