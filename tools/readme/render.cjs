// Draw the README banner and hand-drawn architecture diagram for each language.
// Usage: node tools/readme/render.cjs [output directory]. Uses the fonts bundled with macOS.
const fs = require("fs");
const path = require("path");
const { chromium } = require("playwright");

const root = path.resolve(__dirname, "../..");
const out = path.resolve(process.argv[2] || path.join(root, "assets/readme"));
const text = JSON.parse(fs.readFileSync(path.join(__dirname, "text.json"), "utf8"));
const image = file => "data:image/png;base64," + fs.readFileSync(path.join(root, file)).toString("base64");
const mascot = image("assets/brand/kotolia.png");
const shots = ["library", "bilingual"].map(name => image(`assets/screenshots/${name}.png`));
const ink = "#123f73";
const escape = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;");

function pen(seed) {
  const random = () => {
    seed = (seed * 1664525 + 1013904223) % 4294967296;
    return seed / 4294967296;
  };
  const shake = n => (random() - 0.5) * 2 * n;
  const line = (x1, y1, x2, y2, n = 2.2) => {
    const bow = shake(Math.min(5, Math.hypot(x2 - x1, y2 - y1) / 60));
    return `M${x1 + shake(n)} ${y1 + shake(n)} Q${(x1 + x2) / 2 + bow} ${(y1 + y2) / 2 + bow} ${x2 + shake(n)} ${y2 + shake(n)}`;
  };
  const stroke = (d, color = ink, width = 3, more = "") =>
    `<path d="${d}" fill="none" stroke="${color}" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round" ${more}/>`;
  const box = (x, y, w, h, fill, more = "") => {
    let art = `<rect x="${x + 5}" y="${y + 6}" width="${w}" height="${h}" rx="10" fill="${fill}"/>`;
    let hatch = "";
    for (let i = 14; i < w + h; i += 17) {
      const a = [x + Math.min(i, w), y + Math.max(0, i - w)];
      const b = [x + Math.max(0, i - h), y + Math.min(i, h)];
      hatch += line(a[0], a[1], b[0], b[1], 1.5);
    }
    art += stroke(hatch, "#ffffff", 3, 'opacity=".42"');
    for (let pass = 0; pass < 2; pass++) {
      art += stroke(line(x, y, x + w, y) + line(x + w, y, x + w, y + h) +
        line(x + w, y + h, x, y + h) + line(x, y + h, x, y), ink, pass ? 1.8 : 3.2, more);
    }
    return art;
  };
  const arrow = (points, color = ink, more = "") => {
    const [a, c, b] = points;
    const turn = Math.atan2(b[1] - c[1], b[0] - c[0]);
    const head = [2.6, -2.6].map(t => `M${b[0]} ${b[1]} L${b[0] + 20 * Math.cos(turn + t)} ${b[1] + 20 * Math.sin(turn + t)}`).join("");
    return stroke(`M${a} Q${c} ${b}`, color, 4, more) + stroke(head, color, 4);
  };
  return { shake, line, stroke, box, arrow };
}

function label(x, y, value, size, more = "") {
  return `<text x="${x}" y="${y}" font-size="${size}" text-anchor="middle" ${more}>${escape(value)}</text>`;
}

// Full-width characters take about one em, Latin letters a little over half.
function fit(value, width, size) {
  const ems = Array.from(value).reduce((sum, c) => sum + (c.charCodeAt(0) > 255 ? 1 : 0.6), 0);
  return Math.min(size, Math.floor(width / ems));
}

function diagram(t) {
  const p = pen(20261223);
  const pair = (x, y, w, h, [title, note], fill, more) =>
    p.box(x, y, w, h, fill, more) +
    label(x + w / 2, y + h / 2 - 4, title, fit(title, w - 30, 31), 'font-weight="700"') +
    label(x + w / 2, y + h / 2 + 34, note, fit(note, w - 24, 23), 'fill="#3f6286"');
  let art = "";
  for (let x = 40; x < 1600; x += 40) art += `<path d="M${x} 0V1060" stroke="#dcebf7" stroke-width="1"/>`;
  for (let y = 40; y < 1060; y += 40) art += `<path d="M0 ${y}H1600" stroke="#dcebf7" stroke-width="1"/>`;
  art += label(800, 88, t.title, 50, 'font-weight="700"');
  art += p.stroke(p.line(470, 112, 1130, 108, 4), "#ff9d8a", 7);
  t.sources.forEach((row, i) => { art += pair(50, 180 + i * 165, 300, 125, row, ["#cfe8ff", "#d9f3e4", "#ffe6c7"][i]); });
  art += `<rect x="440" y="170" width="710" height="700" rx="26" fill="#eef7ff"/>`;
  art += p.stroke(p.line(440, 170, 1150, 170) + p.line(1150, 170, 1150, 870) + p.line(1150, 870, 440, 870) + p.line(440, 870, 440, 170), "#4a9df0", 5, 'stroke-dasharray="20 13"');
  art += label(795, 222, t.core, 36, 'font-weight="700" fill="#1f6fc4"') + label(795, 255, t.coreNote, 23, 'fill="#3f6286"');
  const spots = [[480, 285], [820, 285], [820, 475], [480, 475]];
  t.steps.forEach((row, i) => { art += pair(...spots[i], 290, 125, row, ["#d6e4ff", "#d6e4ff", "#ffd9d2", "#ffd9d2"][i]); });
  art += pair(480, 665, 630, 115, t.store, "#fff0b3");
  art += label(795, 838, "★ " + t.seek, 28, 'font-weight="700" fill="#d9573f"');
  art += pair(50, 745, 300, 125, t.cloud, "#f1f1f4", 'stroke-dasharray="13 10"');
  t.outputs.forEach((row, i) => { art += pair(1240, 180 + i * 165, 310, 125, row, ["#cfe8ff", "#d9f3e4", "#fff0b3"][i]); });
  [[242, 325], [407, 347], [572, 369]].forEach(([from, to]) => { art += p.arrow([[362, from], [425, from], [470, to]]); });
  art += p.arrow([[778, 348], [795, 342], [811, 348]]);
  art += p.arrow([[965, 418], [972, 442], [965, 466]]);
  art += p.arrow([[814, 538], [797, 532], [780, 538]]);
  art += p.arrow([[625, 608], [632, 632], [625, 656]]);
  art += p.arrow([[474, 590], [405, 640], [345, 738]], "#7b8794", 'stroke-dasharray="11 11"');
  [[700, 242], [722, 407], [744, 572]].forEach(([from, to]) => { art += p.arrow([[1120, from], [1178, to], [1228, to]]); });
  art += `<image href="${mascot}" x="1235" y="722" width="330" height="320"/>`;
  art += `<path d="M770 912 h370 q28 0 28 28 v4 l62 -8 l-62 40 v22 q0 28 -28 28 h-370 q-28 0 -28 -28 v-58 q0 -28 28 -28z" fill="#fff" stroke="${ink}" stroke-width="4" stroke-linejoin="round"/>`;
  art += label(955, 958, t.bubble[0], 31, 'font-weight="700"') + label(955, 1002, t.bubble[1], 31, 'font-weight="700"');
  return `<style>body{margin:0}svg{display:block;font-family:${t.font}}</style>
    <svg xmlns="http://www.w3.org/2000/svg" fill="${ink}" width="1600" height="1060" viewBox="0 0 1600 1060"><rect width="1600" height="1060" fill="#fffdf7"/>${art}</svg>`;
}

function hero(t) {
  const p = pen(77);
  let wave = "";
  for (let i = 0; i < 118; i++) {
    const h = 6 + Math.abs(Math.sin(i / 5.3) * Math.sin(i / 1.7)) * 46 + Math.abs(p.shake(7));
    wave += `<rect x="${i * 13.6}" y="${32 - h / 2}" width="6" height="${h}" rx="3"/>`;
  }
  const cues = t.hero.cues.map((cue, i) => `<div class="cue c${i}"><small>00:00:0${i * 3 + 1},000</small>${escape(cue)}</div>`).join("");
  return `<style>
    *{box-sizing:border-box}body{margin:0;width:1600px;height:760px;overflow:hidden;position:relative;color:${ink};
      font-family:"SF Pro Rounded","Hiragino Maru Gothic ProN","Yuanti SC",sans-serif;background:#bfe0ff}
    .dots{position:absolute;inset:0;background:radial-gradient(circle,#fff 0 5px,transparent 5.6px) 0 0/26px 26px;
      -webkit-mask:linear-gradient(115deg,#000,transparent 58%);opacity:.75}
    .sun{position:absolute;left:-90px;top:-70px;width:760px;height:760px;border-radius:50%;background:#e6f3ff}
    .girl{position:absolute;left:34px;top:34px;width:560px;filter:drop-shadow(0 0 0 #fff) drop-shadow(0 16px 0 #12407322)}
    .copy{position:absolute;left:590px;top:92px;width:560px}
    h1{margin:0;font:900 150px/1 "SF Pro Rounded","Arial Rounded MT Bold",sans-serif;letter-spacing:-5px;color:#fff;
      -webkit-text-stroke:22px ${ink};paint-order:stroke fill}
    .tag{font:700 34px/1.4 "Hiragino Maru Gothic ProN","Yuanti SC",sans-serif;font-family:"SF Pro Rounded","Yuanti SC","Hiragino Maru Gothic ProN";margin-top:34px}
    .sub{display:inline-block;margin-top:20px;padding:10px 22px;border-radius:99px;background:${ink};color:#fff;font-size:24px;font-weight:600;white-space:nowrap}
    .phone{position:absolute;width:262px;border-radius:42px;border:9px solid ${ink};box-shadow:14px 16px 0 #12407330;background:#fff}
    .p0{left:1106px;top:62px;transform:rotate(-6deg)}.p1{left:1308px;top:26px;transform:rotate(5deg)}
    .track{position:absolute;left:0;right:0;bottom:0;height:196px;background:${ink};border-top:7px solid #fff}
    .wave{position:absolute;left:0;top:14px;fill:#6fb8ff;opacity:.8}
    .cue{position:absolute;top:84px;height:88px;border-radius:16px;padding:9px 20px;font-size:32px;font-weight:700;line-height:1.25;background:#fff;color:${ink};white-space:nowrap;overflow:hidden}
    .cue small{display:block;font:600 17px/1.3 "SF Mono",Menlo,monospace;color:#4a86c5}
    .c0{left:36px;width:372px}.c1{left:424px;width:420px;background:#ffd9d2}.c2{left:860px;width:704px;background:#d6ebff}
    .head{position:absolute;left:770px;top:-14px;bottom:0;width:6px;background:#ff7d66}
    .head:before{content:"";position:absolute;left:-13px;top:-6px;border:16px solid transparent;border-top:22px solid #ff7d66}
  </style><div class="dots"></div><div class="sun"></div><img class="girl" src="${mascot}">
  <img class="phone p0" src="${shots[0]}"><img class="phone p1" src="${shots[1]}">
  <div class="copy"><h1>Kotolia</h1><div class="tag">${escape(t.hero.tag)}</div><div class="sub">${escape(t.hero.sub)}</div></div>
  <div class="track"><svg class="wave" width="1600" height="64">${wave}</svg>${cues}<i class="head"></i></div>`;
}

(async () => {
  fs.mkdirSync(out, { recursive: true });
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_BIN || undefined });
  await Promise.all(Object.entries(text).flatMap(([lang, t]) =>
    [["hero", hero(t), 760], ["how", diagram(t), 1060]].map(async ([name, html, height]) => {
      const page = await browser.newPage({ viewport: { width: 1600, height } });
      await page.setContent(`<!doctype html><meta charset="utf-8"><html lang="${lang}">${html}`, { waitUntil: "load" });
      await page.screenshot({ path: path.join(out, `${name}-${lang}.png`) });
    })));
  await browser.close();
})().catch(error => { console.error(error); process.exitCode = 1; });
