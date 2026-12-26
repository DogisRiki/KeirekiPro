// 画面の操作を録画し、スマホで再生できる MP4 と、内容を確認する静止画の一覧を作成する。
// record-ui.sh がコンテナの中で実行する。操作のファイルの書き方は、record-ui.sh の冒頭にある。
//
// 終了コード: 0 = すべての動画を作成した、1 = 操作か変換に失敗した
const { execFile } = require("child_process");
const fs = require("fs");
const net = require("net");
const path = require("path");
const { promisify } = require("util");
const { chromium } = require("/app/node_modules/playwright");

const run = promisify(execFile);
const { RECORD_WEB_PORT, RECORD_API_PORT, RECORD_USER_EMAIL, RECORD_ADMIN_EMAIL, RECORD_LOGIN_VALUE, RECORD_ONLY } = process.env;
const ORIGIN = `http://localhost:${RECORD_WEB_PORT}`;
const LOCALE = { locale: "ja-JP", timezoneId: "Asia/Tokyo", baseURL: ORIGIN };
const OUT = "/out";
const WORK = path.join(OUT, ".work");

// args は、Chromium の起動の引数。deviceScaleFactor だけでは録画の解像度が2倍にならず、スマホの幅の文字がぼやける。
// font と line は、説明文の文字と行の高さ(動画の px)。sheet は、静止画の一覧の1枚の幅と列の数
const DEVICES = {
    pc: {
        args: [],
        context: { viewport: { width: 1280, height: 720 } },
        size: { width: 1280, height: 720 },
        font: 28,
        line: 40,
        sheet: { width: 480, columns: 4 },
    },
    phone: {
        args: ["--force-device-scale-factor=2"],
        context: { viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true },
        size: { width: 780, height: 1688 },
        font: 38,
        line: 54,
        sheet: { width: 240, columns: 8 },
    },
};

// 押した位置に丸を表示する。ページを移動しても表示するため、ページを開くたびに実行する
const showPointer = () => {
    const mount = () => {
        if (document.getElementById("record-ui-pointer")) return;
        const dot = document.createElement("div");
        dot.id = "record-ui-pointer";
        dot.style.cssText =
            "position:fixed;left:-60px;top:-60px;width:26px;height:26px;margin:-13px 0 0 -13px;border-radius:50%;" +
            "background:rgba(230,60,60,.45);border:2px solid #e33;box-sizing:border-box;z-index:2147483647;" +
            "pointer-events:none;transition:transform .15s";
        document.documentElement.append(dot);
        const place = (x, y) => {
            dot.style.left = `${x}px`;
            dot.style.top = `${y}px`;
        };
        const pulse = () => {
            dot.style.transform = "scale(1.7)";
            setTimeout(() => (dot.style.transform = ""), 250);
        };
        addEventListener("mousemove", (e) => place(e.clientX, e.clientY), true);
        addEventListener("mousedown", pulse, true);
        addEventListener(
            "touchstart",
            (e) => {
                place(e.touches[0].clientX, e.touches[0].clientY);
                pulse();
                setTimeout(() => place(-60, -60), 900);
            },
            true,
        );
    };
    if (document.documentElement) mount();
    addEventListener("DOMContentLoaded", mount);
};

// 説明文を、動画の幅に収まる行に分ける。半角の文字は、全角の半分の幅として数える
const wrap = (text, device) => {
    const limit = Math.floor((device.size.width * 0.94) / device.font);
    const lines = [""];
    let width = 0;
    for (const char of text) {
        const w = /[\x20-\x7e]/.test(char) ? 0.5 : 1;
        if (width + w > limit) {
            lines.push("");
            width = 0;
        }
        lines[lines.length - 1] += char;
        width += w;
    }
    return lines;
};

// 秒を、字幕のファイルの時刻(時:分:秒.100分の1秒)にする
const assTime = (seconds) => {
    const cs = Math.max(0, Math.round(seconds * 100));
    const pad = (n) => String(n).padStart(2, "0");
    return `${Math.floor(cs / 360000)}:${pad(Math.floor(cs / 6000) % 60)}:${pad(Math.floor(cs / 100) % 60)}.${pad(cs % 100)}`;
};

// { } と \ は字幕のファイル(ASS)の制御文字なので、全角に置き換える
const FULL_WIDTH = { "{": "｛", "}": "｝", "\\": "＼" };

const subtitles = (captions, end, device, bar) => {
    const { width, height } = device.size;
    const events = captions.map((c, i) => {
        const text = wrap(c.text, device)
            .map((line) => line.replace(/[{}\\]/g, (char) => FULL_WIDTH[char]))
            .join("\\N");
        const until = captions[i + 1]?.at ?? end;
        return `Dialogue: 0,${assTime(c.at)},${assTime(until)},Default,,0,0,0,,{\\pos(${width / 2},${bar / 2})}${text}`;
    });
    return [
        "[Script Info]",
        "ScriptType: v4.00+",
        `PlayResX: ${width}`,
        `PlayResY: ${height + bar}`,
        "WrapStyle: 2",
        "",
        "[V4+ Styles]",
        "Format: Name, Fontname, Fontsize, PrimaryColour, BorderStyle, Outline, Shadow, Alignment, Encoding",
        `Style: Default,IPAGothic,${device.font},&H00FFFFFF,1,0,0,5,1`,
        "",
        "[Events]",
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text",
        ...events,
        "",
    ].join("\n");
};

const ffmpeg = (...args) => run("ffmpeg", ["-v", "error", "-y", ...args]);

const duration = async (file) => {
    const { stdout } = await run("ffprobe", ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", file]);
    return Number(stdout);
};

// 画面の上に説明文の領域を追加し、説明文がアプリの画面に重ならないようにする。動画の長さ(秒)を返す
const convert = async (scene, device, bar) => {
    const end = await duration(scene.webm);
    fs.writeFileSync(scene.ass, subtitles(scene.captions, end, device, bar));
    const { width, height } = device.size;
    const filter = `scale=${width}:${height},pad=iw:ih+${bar}:0:${bar}:color=0x111111,ass=${scene.ass},fps=25`;
    const codec = ["-an", "-c:v", "libx264", "-preset", "veryfast", "-crf", "23", "-pix_fmt", "yuv420p"];
    await ffmpeg("-i", scene.webm, "-vf", filter, ...codec, scene.mp4);
    // 説明文ごとに、次の説明文に切り替わる直前の画面を1枚ずつ書き出す
    await Promise.all(
        scene.captions.map((c, i) => {
            const at = Math.max(c.at, (scene.captions[i + 1]?.at ?? end) - 0.25);
            const size = `scale=${device.sheet.width}:-2`;
            return ffmpeg("-ss", at.toFixed(2), "-i", scene.mp4, "-frames:v", "1", "-vf", size, `${scene.mp4}-${i}.png`);
        }),
    );
    return end;
};

const login = async (browser, email) => {
    const context = await browser.newContext(LOCALE);
    const page = await context.newPage();
    page.setDefaultTimeout(20000);
    await page.goto("/login", { waitUntil: "domcontentloaded" });
    await page.getByRole("button", { name: "パスワードでログイン" }).click();
    await page.getByLabel("メールアドレス", { exact: true }).fill(email);
    await page.getByLabel("パスワード", { exact: true }).fill(RECORD_LOGIN_VALUE);
    await page.getByRole("button", { name: "ログイン", exact: true }).click();
    await page.waitForURL((url) => url.pathname !== "/login");
    const state = await context.storageState();
    await context.close();
    return state;
};

const helpers = (page, phone, captions, startedAt) => {
    const wait = (ms) => page.waitForTimeout(ms);
    const press = async (locator) => {
        await locator.scrollIntoViewIfNeeded();
        if (phone) {
            await wait(300);
            await locator.tap();
        } else {
            const box = await locator.boundingBox();
            if (box) await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2, { steps: 20 });
            await wait(300);
            await locator.click();
        }
        await wait(700);
    };
    return {
        wait,
        press,
        // ms を省略すると、文の長さに合わせて、読み終わるまで待つ
        say: async (text, ms = Math.max(1800, text.length * 90)) => {
            // 字幕のファイルでは、改行のあとの文が表示されない
            captions.push({ at: (Date.now() - startedAt) / 1000, text: text.replace(/\s+/g, " ") });
            await wait(ms);
        },
        type: async (locator, text) => {
            await press(locator);
            await locator.pressSequentially(text, { delay: 60 });
            await wait(500);
        },
        scrollTo: async (locator) => {
            await locator.evaluate((e) => e.scrollIntoView({ block: "center", behavior: "smooth" }));
            await wait(1000);
        },
    };
};

const recordScene = async (browser, scene, name, state, problems) => {
    const device = DEVICES[name];
    const phone = name === "phone";
    const context = await browser.newContext({ ...LOCALE, ...device.context, storageState: state });
    await context.addInitScript(showPointer);
    const page = await context.newPage();
    page.setDefaultTimeout(15000);
    const label = `${name} の「${scene.name}」`;
    const note = (text) => problems.add(`${label}: ${text.slice(0, 300)}`);
    page.on("console", (m) => ["error", "warning"].includes(m.type()) && note(`${m.type()}: ${m.text()}`));
    page.on("pageerror", (e) => note(`pageerror: ${e.message}`));
    const captions = [];
    const base = path.join(WORK, `${name}-${scene.index}`);
    const webm = `${base}.webm`;
    try {
        await page.goto(scene.path ?? "/");
        if (scene.ready) await scene.ready(page).waitFor();
        await page.waitForTimeout(500);
        await page.screencast.start({ path: webm, size: device.size });
        await scene.run({ page, phone, ...helpers(page, phone, captions, Date.now()) });
        await page.waitForTimeout(800);
        await page.screencast.stop();
        if (captions.length === 0) throw new Error("say を1回も呼んでいないので、動画に説明文が表示されない");
        return { webm, ass: `${base}.ass`, mp4: `${base}.mp4`, captions };
    } catch (error) {
        await page.screenshot({ path: path.join(OUT, "failed.png") }).catch(() => {});
        throw new Error(`${label} の録画に失敗した。失敗したときの画面は failed.png にある。\n${error.message}`);
    } finally {
        await context.close();
    }
};

const launch = (args = []) => chromium.launch({ channel: "chromium", args: ["--no-sandbox", ...args] });

const recordDevice = async (name, scenes, states, problems) => {
    const device = DEVICES[name];
    const recorded = [];
    const browser = await launch(device.args);
    try {
        for (const scene of scenes) {
            recorded.push(await recordScene(browser, scene, name, states[scene.login ?? "user"], problems));
        }
    } finally {
        await browser.close();
    }
    const rows = Math.max(...recorded.flatMap((s) => s.captions.map((c) => wrap(c.text, device).length)));
    // yuv420p の動画は、縦と横が偶数でないと作成できない
    const bar = 2 * Math.ceil((device.line * rows + device.line / 2) / 2);
    const seconds = await Promise.all(recorded.map((s) => convert(s, device, bar)));

    const list = path.join(WORK, `${name}.txt`);
    fs.writeFileSync(list, recorded.map((s) => `file '${s.mp4}'\n`).join(""));
    const joined = ["-f", "concat", "-safe", "0", "-i", list, "-c", "copy", "-movflags", "+faststart"];
    await ffmpeg(...joined, path.join(OUT, `${name}.mp4`));

    const stills = recorded.flatMap((s) => s.captions.map((_, i) => `${s.mp4}-${i}.png`));
    stills.forEach((file, i) => fs.renameSync(file, path.join(WORK, `${name}-still-${String(i).padStart(3, "0")}.png`)));
    const columns = Math.min(device.sheet.columns, stills.length);
    const tile = `tile=${columns}x${Math.ceil(stills.length / columns)}:padding=6:color=white`;
    const sheet = ["-i", path.join(WORK, `${name}-still-%03d.png`), "-frames:v", "1", "-vf", tile];
    await ffmpeg(...sheet, path.join(OUT, `${name}-sheet.png`));
    console.log(`[record] ${name}.mp4 を作成した(${Math.round(seconds.reduce((a, b) => a + b, 0))}秒)`);
};

const main = async () => {
    // 画面の URL を所有者のブラウザと同じ localhost にするため、コンテナの中から PC のポートへ中継する
    for (const port of [RECORD_WEB_PORT, RECORD_API_PORT].map(Number)) {
        net.createServer((from) => {
            const to = net.connect(port, "host.docker.internal");
            from.pipe(to).pipe(from);
            from.on("error", () => to.destroy());
            to.on("error", () => from.destroy());
        }).listen(port, "localhost");
    }

    const { prepare, scenes } = require(path.join("/ops", process.argv[2]));
    if (!Array.isArray(scenes) || scenes.length === 0) throw new Error("操作のファイルに scenes の配列が無い");
    const all = scenes.map((scene, index) => ({ ...scene, index }));
    const targets = Object.keys(DEVICES)
        .filter((name) => !RECORD_ONLY || RECORD_ONLY === name)
        .map((name) => [name, all.filter((scene) => (scene.devices ?? Object.keys(DEVICES)).includes(name))])
        .filter(([, list]) => list.length > 0);
    if (targets.length === 0) throw new Error("録画する操作が無い");

    // 前の録画が途中で強制終了したときの静止画が、今回の一覧に混ざらないようにする
    fs.rmSync(WORK, { recursive: true, force: true });
    fs.mkdirSync(WORK, { recursive: true });
    const browser = await launch();
    const problems = new Set();
    try {
        const [user, admin] = await Promise.all([login(browser, RECORD_USER_EMAIL), login(browser, RECORD_ADMIN_EMAIL)]);
        const states = { user, admin, none: undefined };
        if (prepare) {
            const context = await browser.newContext({ ...LOCALE, storageState: user });
            const page = await context.newPage();
            page.setDefaultTimeout(15000);
            await prepare({ page });
            await context.close();
        }
        // 同じアカウントのデータを操作するので、パソコンの幅とスマホの幅を同時に録画しない
        for (const [name, list] of targets) await recordDevice(name, list, states, problems);
    } finally {
        await browser.close();
        fs.rmSync(WORK, { recursive: true, force: true });
    }
    if (problems.size > 0) console.log(`[record] ブラウザのコンソールのエラーと警告:\n${[...problems].join("\n")}`);
    else console.log("[record] ブラウザのコンソールにエラーと警告は無い");
};

main().then(
    () => process.exit(0),
    (error) => {
        console.error(`[record] ${error.message}`);
        process.exit(1);
    },
);
