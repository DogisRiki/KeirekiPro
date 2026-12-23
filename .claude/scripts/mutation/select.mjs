#!/usr/bin/env node
// 変異テストの報告から、テストを足す箇所を選ぶ(mutation-tests.pl の pick が、frontend のコンテナの中で動かす)
//
// 使い方: node select.mjs <作業のフォルダ>   (frontend/ で動かす)
//   読むファイル: reports/*/mutation/mutation.json(Stryker の報告。組の数だけある)、
//                 request.json {"limit":20,"changed":{"src/a.ts":[[3,5]]},"handled":["<箇所の ID>"]}
//   書くファイル: picked.json {"spots":[…],"counts":{…}}
//
// 箇所は、ファイルと行の1組である。同じ行の生き残った変異は、1つの箇所にまとめる。
// 位置は、今のファイルの位置に直して書く。測ったあとに変わったファイルでは、変異のある行の中身が、測ったときの
// ファイルにも今のファイルにも1か所だけあるときに、位置を直せる。直せない変異は選ばない。
//
// 見た目の指定と画面の文言は、構文木を作らずに見分ける。見た目を表す名前(sx など)のすぐあとから始まる変異の範囲を
// 見た目の指定とみなし、その中の変異をすべて外す。文言も同じように見分ける。sx={…} のように、値の全部が見た目の指定に
// なる書き方では、括弧の対応から値の終わりまでを読み、条件で切り替える値や関数に渡した値の中の変異も外す。
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const STYLE_NAMES =
    'sx|style|className|slotProps|MenuProps|anchorOrigin|transformOrigin|variant|color|bgcolor|backgroundColor|borderColor|' +
    'size|fontSize|fontWeight|elevation|underline|severity|align|spacing|gap|width|height|minWidth|maxWidth|minHeight|maxHeight|' +
    'margin|padding|display|position|flexDirection|flexWrap|justifyContent|alignItems|textAlign|overflow|whiteSpace|wordBreak|' +
    'letterSpacing|lineHeight|borderRadius|inset|zIndex|cursor|styleOverrides|palette|typography';
// 名前の付いた値(属性、オブジェクトの欄)、見た目の型か名前の変数、テーマを作る関数の引数
const STYLE_BEFORE = new RegExp(
    `(?:(?<![\\w$.-])(?:${STYLE_NAMES})["']?\\s*(?:=\\s*\\{|:)\\s*(?:\\([^()]*\\)\\s*=>\\s*)?\\(?\\s*` +
        '|:\\s*(?:SxProps(?:<\\w+>)?|(?:React\\.)?CSSProperties)\\s*=\\s*' +
        '|\\bconst\\s+(?:\\w*(?:Sx|Styles?)|sx|styles?|slotProps)\\s*(?::[^=;]+)?=\\s*(?:\\([^()]*\\)\\s*=>\\s*)?\\(?\\s*' +
        '|\\b(?:createTheme|extendTheme|alpha|keyframes)\\(\\s*)$',
);
// テーマの色の名前と、画面の幅ごとの値だけのオブジェクト
const STYLE_VALUE =
    /^(?:["'](?:grey|common|action|text|primary|secondary|error|warning|info|success|divider|background)\.\w+["']|\{(?:\s*(?:xs|sm|md|lg|xl)\s*:[^:{}]*)+\})$/;

// 見た目を表す名前と、文字列と数だけのオブジェクトから取り除くと、何も残らないもの
const STYLE_PARTS = new RegExp(`"[^"]*"|'[^']*'|\\b(?:${STYLE_NAMES})\\s*:|-?[\\d.]+|[\\s{},]`, 'g');

const TEXT_NAMES = 'label|title|placeholder|alt|aria-label|ariaLabel|helperText|message|description|text|category';
// 文言を表す名前の値、要素の中に書いた文字列、エラーの文
const TEXT_BEFORE = new RegExp(
    `(?:(?<![\\w$.-])["']?(?:${TEXT_NAMES})["']?\\s*(?:=\\s*\\{|:)|\\b\\w*(?:LABEL|MESSAGE|TITLE)\\s*=|[^=]>\\s*\\{|\\bError\\()\\s*$`,
);
const JAPANESE = /[\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Han}]/u;
// 文言のオブジェクトと配列から取り除くと、何も残らないもの(要素、文字列、文言を表す名前、記号)
const TEXT_PARTS = new RegExp(`<[^>]*>|"[^"]*"|'[^']*'|\\b(?:${TEXT_NAMES}|error|items|icon)\\s*:|[\\s{}[\\],]`, 'g');

// 値の全部が見た目の指定になる書き方の始まり。値は、この一致のすぐあとから始まる
const STYLE_VALUES = new RegExp(
    `(?<![\\w$.-])(?:${STYLE_NAMES})=\\{` +
        '|:\\s*(?:SxProps(?:<\\w+>)?|(?:React\\.)?CSSProperties)\\s*=(?!>)' +
        '|\\bconst\\s+(?:\\w*(?:Sx|Styles?)|sx|styles?|\\w+Theme(?=\\s*(?::[^=;]+)?=\\s*\\{))\\s*(?::[^=;]+)?=(?!>)' +
        '|\\b(?:\\w+Sx|createTheme|extendTheme)\\(',
    'g',
);
// 文言を渡す属性の始まり。値の中の文字列だけが文言で、切り替える条件はアプリの動きである
const TEXT_VALUES = new RegExp(`(?<![\\w$.-])(?:${TEXT_NAMES})=\\{`, 'g');

// features の外は、ファイルの名前で見分ける。名前で分からないものは、ログインの状態で画面を振り分ける routes、
// ログインの期限が切れたときに取り直す apiClient、ログアウトでデータを消す AppProvider である
const LOGIN_AND_USER = new RegExp(
    '^src/(?:features/(?:auth|user)/|routes/|lib/(?:apiClient|csrf)\\.|providers/AppProvider\\.|' +
        '(?!features/|lib/api/).*(?:login|logout|password|passkey|webauthn|register|twofactor|otp|email|user|auth|protected|returnpath))',
    'i',
);
const LOGIC = new Set([
    'ConditionalExpression',
    'EqualityOperator',
    'LogicalOperator',
    'BooleanLiteral',
    'UnaryOperator',
    'UpdateOperator',
    'ArithmeticOperator',
    'AssignmentOperator',
    'BlockStatement',
    'CallExpression',
    'ArrowFunction',
    'MethodExpression',
    'Regex',
]);
// 位置を直せなかった変異の数
let moved = 0;
const LAYERS = ['changed', 'login-and-user', 'rest'];

const dir = process.argv[2];
if (!dir) {
    console.error('使い方: node select.mjs <作業のフォルダ>');
    process.exit(64);
}
const readJson = (path) => JSON.parse(readFileSync(path, 'utf8'));
const request = readJson(join(dir, 'request.json'));
const handled = new Set(request.handled);

function lineStarts(source) {
    const starts = [0];
    for (let i = source.indexOf('\n'); i >= 0; i = source.indexOf('\n', i + 1)) {
        starts.push(i + 1);
    }
    return starts;
}

// from から始まる値の終わりの位置。値は、始まりの括弧に対応する閉じ括弧か、括弧の外の「;」で終わる
function valueEnd(source, from) {
    // 中にいる括弧。「`」は、テンプレートの文字列の中にいることを表す
    const open = [];
    for (let i = from; i < source.length; i += 1) {
        const c = source[i];
        if (open.at(-1) === '`') {
            if (c === '\\') {
                i += 1;
            } else if (c === '`') {
                open.pop();
            } else if (c === '$' && source[i + 1] === '{') {
                open.push('{');
                i += 1;
            }
        } else if (c === '"' || c === "'") {
            while (source[i + 1] !== c && i + 1 < source.length) {
                i += source[i + 1] === '\\' ? 2 : 1;
            }
            i += 1;
        } else if (c === '/' && source[i + 1] === '/') {
            i = source.indexOf('\n', i);
            if (i < 0) {
                return source.length;
            }
        } else if (c === '/' && source[i + 1] === '*') {
            i = source.indexOf('*/', i) + 1;
        } else if ('({[`'.includes(c)) {
            open.push(c);
        } else if (open.length === 0 && ')}];'.includes(c)) {
            return i;
        } else if (')}]'.includes(c)) {
            open.pop();
        }
    }
    return source.length;
}

const valuesOf = (source, start) =>
    [...source.matchAll(start)].map((m) => {
        const from = m.index + m[0].length;
        return { from, to: valueEnd(source, from) };
    });

// 見た目の指定の中でだけ使う変数と関数の、値の範囲(枠の色を選ぶ関数など)。
// slotProps と MenuProps の中には、押したときの動きなども書けるので、そこで使う名前は当てはめない
function onlyForStyle(source, styleValues) {
    const mixed = /\b(?:slotProps|MenuProps)\b[^;]*$/;
    const ranges = styleValues.filter((r) => !mixed.test(source.slice(source.lastIndexOf('\n', r.from) + 1, r.from)));
    const left = [...source.matchAll(/(?<!\bexport\s+)\bconst\s+(\w+)\s*(?::[^=;]+)?=(?!>)/g)].map((m) => {
        const from = m.index + m[0].length;
        return { name: m[1], at: m.index + m[0].indexOf(m[1], 5), from, to: valueEnd(source, from) };
    });
    const found = [];
    const isStyleUse = (at) => {
        const text = source.slice(Math.max(0, at - 200), at);
        const match = text.match(STYLE_BEFORE);
        return ranges.some((r) => r.from <= at && at < r.to) || (match !== null && !mixed.test(match[0]));
    };
    // 見た目だけの値の中で使う名前も見た目だけになるので、増えなくなるまで繰り返す
    for (let i = 0; i < left.length; i += 1) {
        const d = left[i];
        const uses = [...source.matchAll(new RegExp(`(?<![\\w$.])${d.name}(?![\\w$])`, 'g'))]
            .map((m) => m.index)
            .filter((at) => at !== d.at);
        if (uses.length > 0 && uses.every(isStyleUse)) {
            found.push(d);
            ranges.push(d);
            left.splice(i, 1);
            i = -1;
        }
    }
    return found;
}

// 測ったときのファイルの位置を、今のファイルの位置に直す量。直せなければ undefined
function shiftOf(old, current, m) {
    if (old === current) {
        return 0;
    }
    const start = old.lastIndexOf('\n', m.from - 1) + 1;
    const end = old.indexOf('\n', m.to);
    const lines = old.slice(start, end < 0 ? old.length : end);
    const at = (text) => (text.indexOf(lines) === text.lastIndexOf(lines) ? text.indexOf(lines) : -1);
    return at(old) >= 0 && at(current) >= 0 ? at(current) - start : undefined;
}

function spotsOf(file, report, current) {
    const { source } = report;
    const starts = lineStarts(source);
    const offset = ({ line, column }) => starts[line - 1] + column - 1;
    const before = (at) => source.slice(Math.max(0, at - 200), at);
    const mutants = report.mutants.map((m) => ({ ...m, from: offset(m.location.start), to: offset(m.location.end) }));
    const leaves = (original, parts) => original.replace(parts, '') !== '';
    const within = (m, ranges) => ranges.some((r) => r.from <= m.from && m.to <= r.to);
    const styleValues = valuesOf(source, STYLE_VALUES);
    styleValues.push(...onlyForStyle(source, styleValues));
    const textValues = valuesOf(source, TEXT_VALUES);
    const isStyle = (m) => {
        const original = source.slice(m.from, m.to);
        return (
            within(m, styleValues) ||
            STYLE_BEFORE.test(before(m.from)) ||
            STYLE_VALUE.test(original) ||
            (/^\{\s*\w/.test(original) && !leaves(original, STYLE_PARTS))
        );
    };
    const isText = (m) => {
        const original = source.slice(m.from, m.to);
        if (m.mutatorName === 'StringLiteral') {
            return JAPANESE.test(original) || TEXT_BEFORE.test(before(m.from)) || within(m, textValues);
        }
        return /^[{[]/.test(original) && /["']/.test(original) && !leaves(original, TEXT_PARTS);
    };
    const skipped = mutants.filter((m) => isStyle(m) || isText(m));
    // 中身の無い依存の配列に、変わらない文字列を1つ入れても、アプリの動きは変わらない
    const isEmptyDeps = (m, original) =>
        original === '[]' && /\},\s*$/.test(before(m.from)) && /^\s*,?\s*\)/.test(source.slice(m.to));

    const lines = current.split('\n').map((l) => l.trim());
    const changed = request.changed[file] ?? [];
    const spots = new Map();
    for (const m of mutants) {
        if (m.status !== 'Survived' && m.status !== 'NoCoverage') {
            continue;
        }
        const original = source.slice(m.from, m.to);
        if (within(m, skipped) || isEmptyDeps(m, original)) {
            continue;
        }
        const shift = shiftOf(source, current, m);
        if (shift === undefined) {
            moved += 1;
            continue;
        }
        const measuredLine = m.location.start.line;
        const line = current.slice(0, m.from + shift).split('\n').length;
        if (!spots.has(line)) {
            // 行の番号は、上の行が増えると変わる。調べた箇所を次の週に選び直さないよう、行の中身と、
            // 同じ中身の行の中での順番で ID を作る
            const text = lines[line - 1];
            const order = lines.slice(0, line - 1).filter((l) => l === text).length;
            const id = createHash('sha256').update(`${file}\n${text}\n${order}`).digest('hex').slice(0, 12);
            const layer = changed.some(([a, b]) => a <= measuredLine && measuredLine <= b)
                ? 'changed'
                : LOGIN_AND_USER.test(file)
                  ? 'login-and-user'
                  : 'rest';
            spots.set(line, { id, file, line, code: text, layer, mutants: [] });
        }
        const spot = spots.get(line);
        spot.mutants.push({
            n: spot.mutants.length + 1,
            mutator: m.mutatorName,
            status: m.status,
            from: m.from + shift,
            to: m.to + shift,
            original,
            replacement: m.replacement,
        });
    }
    return [...spots.values()];
}

const all = [];
let measured = 0;
for (const name of readdirSync(join(dir, 'reports')).sort()) {
    const { files } = readJson(join(dir, 'reports', name, 'mutation', 'mutation.json'));
    for (const [file, report] of Object.entries(files)) {
        measured += 1;
        if (existsSync(file)) {
            // Windows の作業フォルダでは改行が CRLF のことがある。測定は LF のファイルで動く
            all.push(...spotsOf(file, report, readFileSync(file, 'utf8').replaceAll('\r\n', '\n')));
        }
    }
}
if (measured === 0) {
    console.error('select.mjs: 測ったファイルが1つもありません');
    process.exit(1);
}

const rest = all.filter((s) => !handled.has(s.id));
const perFile = new Map();
for (const s of rest) {
    perFile.set(s.file, (perFile.get(s.file) ?? 0) + 1);
}
const isLogic = (s) => s.mutants.some((m) => LOGIC.has(m.mutator));
// 同じ層の中では、文字列などの書き換えより、処理の分かれ目の書き換えを先にする。
// 続けて、残りの多いファイルから、ファイルごとにまとめる。テストのファイルが少ない数で済むためである
rest.sort(
    (a, b) =>
        LAYERS.indexOf(a.layer) - LAYERS.indexOf(b.layer) ||
        Number(isLogic(b)) - Number(isLogic(a)) ||
        perFile.get(b.file) - perFile.get(a.file) ||
        (a.file < b.file ? -1 : a.file > b.file ? 1 : a.line - b.line),
);
const picked = rest.slice(0, request.limit);
const tally = (spots) => Object.fromEntries(LAYERS.map((l) => [l, spots.filter((s) => s.layer === l).length]));
// 見た目か文言だけと分かった箇所の代わりを、mutation-tests.pl の look が、この並びから選ぶ
writeFileSync(join(dir, 'candidates.json'), JSON.stringify({ spots: rest }));
writeFileSync(
    join(dir, 'picked.json'),
    JSON.stringify({ spots: picked, counts: { candidates: tally(rest), picked: tally(picked), moved } }),
);
