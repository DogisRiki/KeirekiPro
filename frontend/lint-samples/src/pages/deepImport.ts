// 入口のファイルを通さない読み込みの見本: 機能のまとまりの外のファイルが、機能のまとまり resume の中のファイルを直接読み込む。
import { resume } from "@/features/resume/resume";

export const deepImport = resume;
