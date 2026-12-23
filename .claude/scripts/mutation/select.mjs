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
// 見た目の指定とみなし、その中の変異をすべて外す。Stryker は、中身のあるオブジェクトを必ず変異させるので、
// 報告の変異の範囲が、sx などに渡した値の範囲になるためである。文言も同じように見分ける。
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

const LOGIN_AND_USER =
    /^src\/(?:features\/(?:auth|user)\/|(?:pages|hooks|stores|components)\/.*(?:Login|Logout|Password|Passkey|Register|TwoFactor|SetEmail|VerifyEmail|SettingUser|UserInfo|[aA]uth|Protected))/;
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
    const isStyle = (m) => {
        const original = source.slice(m.from, m.to);
        return (
            STYLE_BEFORE.test(before(m.from)) ||
            STYLE_VALUE.test(original) ||
            (/^\{\s*\w/.test(original) && !leaves(original, STYLE_PARTS))
        );
    };
    const isText = (m) => {
        const original = source.slice(m.from, m.to);
        if (m.mutatorName === 'StringLiteral') {
            return JAPANESE.test(original) || TEXT_BEFORE.test(before(m.from));
        }
        return /^[{[]/.test(original) && /["']/.test(original) && !leaves(original, TEXT_PARTS);
    };
    const skipped = mutants.filter((m) => isStyle(m) || isText(m));
    const isSkipped = (m) => skipped.some((s) => s.from <= m.from && m.to <= s.to);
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
        if (isSkipped(m) || isEmptyDeps(m, original)) {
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
writeFileSync(
    join(dir, 'picked.json'),
    JSON.stringify({ spots: picked, counts: { candidates: tally(rest), picked: tally(picked), moved } }),
);
