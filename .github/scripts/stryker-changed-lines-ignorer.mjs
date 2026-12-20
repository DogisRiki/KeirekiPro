// =====================================================================
// Stryker の Ignorer のプラグイン kp-changed-lines(frontend-mutation-diff.yaml の検査が使う)
//
// Stryker は、構文木のノードごとに shouldIgnore(path) を呼ぶ。このプラグインは、
// ノードの行の範囲が、そのファイルの変えた行の範囲と1行も重ならないときに理由の文字列を返し、
// そのノードの変異を測らずに Ignored にさせる。1行でも重なれば undefined を返して外さない。
// そのため、変えた行を一部に含む複数行の式の変異も測られる。
// 外したノードの子孫は Stryker が外すので、このプラグインは子孫をたどらない。
// 位置を持たないノード(loc が無いノード)は外さない。
//
// 変えた行は、環境変数 KP_CHANGED_LINES_FILE の絶対パスの JSON
// ({"src/a.ts":[[3,5],[10,10]]}。frontend-mutation-diff.sh lines が書く)を、
// 最初の呼び出しのときに1回だけ読む。ファイルの名前は path.hub.file.opts.filename から取り、
// process.cwd()(Stryker を動かす frontend/)からの相対パスに直して JSON のキーと比べる。
// path.hub.file.opts.filename は公開の取り決めでないので、Stryker か Babel の版を上げたときは、
// このプラグインのテストと、検査を通して動かす確認をやり直す。
//
// 環境変数が無いとき、JSON を読めないとき、ファイルの名前を取れないとき、ファイルが JSON に無いときは、
// 例外を投げる。Stryker は例外で止まり、検査は失敗で終わる。全部の行を測ったり、
// 何も測らなかったりする誤りを、成功として残さないためである。
//
// Stryker のパッケージは import せず、Node.js の組み込みのモジュールだけを使う。
// =====================================================================
import { readFileSync } from 'node:fs';
import { relative, sep } from 'node:path';

const NAME = 'kp-changed-lines';
const REASON = `${NAME}: 変えた行に重ならない`;

let changedLines;

function loadChangedLines() {
    if (changedLines !== undefined) {
        return changedLines;
    }
    const file = process.env.KP_CHANGED_LINES_FILE;
    if (!file) {
        throw new Error(`${NAME}: 環境変数 KP_CHANGED_LINES_FILE がありません`);
    }
    let parsed;
    try {
        parsed = JSON.parse(readFileSync(file, 'utf8'));
    } catch (error) {
        throw new Error(`${NAME}: 変えた行の JSON を読めません(${file}): ${error.message}`);
    }
    if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
        throw new Error(`${NAME}: 変えた行の JSON の形が違います(${file})`);
    }
    for (const [key, ranges] of Object.entries(parsed)) {
        const valid =
            Array.isArray(ranges) &&
            ranges.every(
                (range) =>
                    Array.isArray(range) &&
                    range.length === 2 &&
                    Number.isInteger(range[0]) &&
                    Number.isInteger(range[1]) &&
                    range[0] <= range[1],
            );
        if (!valid) {
            throw new Error(`${NAME}: 変えた行の JSON の ${key} の範囲の形が違います(${file})`);
        }
    }
    changedLines = parsed;
    return changedLines;
}

function shouldIgnore(path) {
    const lines = loadChangedLines();
    const filename = path?.hub?.file?.opts?.filename;
    if (typeof filename !== 'string' || filename === '') {
        throw new Error(`${NAME}: ノードのファイルの名前を取れません`);
    }
    const key = relative(process.cwd(), filename).split(sep).join('/');
    if (!Object.hasOwn(lines, key)) {
        throw new Error(`${NAME}: ${key} は変えた行の JSON にありません`);
    }
    const loc = path.node?.loc;
    if (!loc) {
        return undefined;
    }
    const start = loc.start.line;
    const end = loc.end.line;
    const overlaps = lines[key].some(([from, to]) => from <= end && start <= to);
    return overlaps ? undefined : REASON;
}

export const strykerPlugins = [{ kind: 'Ignore', name: NAME, value: { shouldIgnore } }];
