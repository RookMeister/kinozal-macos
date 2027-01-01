// Выдуманные фильмы: сцена каждого рисуется кодом один раз, 1600×900. Постер — вырез 2:3 вокруг `focus`,
// обложка подборки — широкий вырез, баннер главной — вся сцена.

let uid = 0;

/** Случайные числа, одинаковые при каждом запуске: картинки не меняются без причины. */
function random(seed) {
  let s = seed;
  return () => {
    s = (s * 1664525 + 1013904223) % 4294967296;
    return s / 4294967296;
  };
}

function gradient(stops, { x2 = 0, y2 = 1, radial } = {}) {
  const id = `g${uid++}`;
  const inner = stops.map(([at, color, opacity = 1]) => `<stop offset="${at}" stop-color="${color}" stop-opacity="${opacity}"/>`).join('');
  const def = radial
    ? `<radialGradient id="${id}">${inner}</radialGradient>`
    : `<linearGradient id="${id}" x1="0" y1="0" x2="${x2}" y2="${y2}">${inner}</linearGradient>`;
  return { def: `<defs>${def}</defs>`, fill: `url(#${id})` };
}

const sky = (...colors) => {
  const g = gradient(colors.map((c, i) => [i / (colors.length - 1), c]));
  return `${g.def}<rect width="1600" height="900" fill="${g.fill}"/>`;
};
const glow = (x, y, r, color, opacity = 0.6) => {
  const g = gradient([[0, color, opacity], [1, color, 0]], { radial: true });
  return `${g.def}<circle cx="${x}" cy="${y}" r="${r}" fill="${g.fill}"/>`;
};
const circle = (x, y, r, fill, more = '') => `<circle cx="${x}" cy="${y}" r="${r}" fill="${fill}" ${more}/>`;
const rect = (x, y, w, h, fill, rx = 0, more = '') => `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${rx}" fill="${fill}" ${more}/>`;
const poly = (points, fill, more = '') => `<polygon points="${points}" fill="${fill}" ${more}/>`;
const path = (d, fill, more = '') => `<path d="${d}" fill="${fill}" ${more}/>`;
const line = (d, stroke, width, more = '') => `<path d="${d}" fill="none" stroke="${stroke}" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round" ${more}/>`;

function stars(seed, count, { to = 600, color = '#fff' } = {}) {
  const r = random(seed);
  return Array.from({ length: count }, () => circle((r() * 1600).toFixed(0), (r() * to).toFixed(0), (1 + r() * 2.4).toFixed(1), color, `opacity="${(0.35 + r() * 0.6).toFixed(2)}"`)).join('');
}
/** Горы: ломаная от края до края. */
function ridge(seed, y, height, step, fill) {
  const r = random(seed);
  const points = [`0,900`, `0,${y}`];
  for (let x = step / 2, up = true; x < 1600 + step; x += step * (0.6 + r() * 0.5), up = !up) {
    points.push(`${x.toFixed(0)},${(up ? y - height * (0.55 + r() * 0.45) : y - height * r() * 0.2).toFixed(0)}`);
  }
  return poly([...points, '1700,900'].join(' '), fill);
}
/** Холмы или волны: плавная линия. */
function hills(y, height, length, fill, shift = 0) {
  let d = `M${-length + shift},${y}`;
  for (let x = -length + shift, up = true; x < 1700; x += length, up = !up) d += ` q${length / 2},${up ? -height : height} ${length},0`;
  return path(`${d} V900 H${-length + shift} Z`, fill);
}
function pines(seed, y, height, width, fill) {
  const r = random(seed);
  let out = '';
  for (let x = -20; x < 1640; x += width * (0.55 + r() * 0.5)) {
    const h = height * (0.6 + r() * 0.4);
    out += `${x.toFixed(0)},${y} ${(x + width / 2).toFixed(0)},${(y - h).toFixed(0)} ${(x + width).toFixed(0)},${y} `;
  }
  return poly(out, fill) + rect(0, y - 2, 1600, 902 - y, fill);
}
function towers(seed, y, height, width, fill, light) {
  const r = random(seed);
  let out = '';
  for (let x = -10; x < 1600;) {
    const w = width * (0.7 + r() * 0.6);
    const top = y - height * (0.35 + r() * 0.65);
    out += rect(x.toFixed(0), top.toFixed(0), w.toFixed(0), 900 - top, fill);
    if (light) {
      for (let wy = top + 24; wy < 880; wy += 36) for (let wx = x + 16; wx < x + w - 22; wx += 28) if (r() > 0.6) out += rect(wx.toFixed(0), wy.toFixed(0), 11, 16, light);
    }
    x += w + 6;
  }
  return out;
}
const birds = (x, y, color) => [[0, 0, 1], [70, -36, 0.8], [120, 18, 0.7], [-60, 42, 0.7]]
  .map(([dx, dy, k]) => line(`M${x + dx},${y + dy} q${14 * k},${-16 * k} ${28 * k},0 q${14 * k},${-16 * k} ${28 * k},0`, color, 5 * k)).join('');

const SCENES = {
  train: { focus: 1100, draw: () => {
    let cars = '';
    for (let x = -60; x < 1600; x += 320) {
      cars += rect(x, 650, 304, 112, '#d8432f', 16) + rect(x, 726, 304, 10, '#f3d9a4');
      for (let i = 0; i < 4; i++) cars += rect(x + 30 + i * 64, 676, 44, 34, '#ffe08a', 4);
    }
    return sky('#06162b', '#0f3c6b', '#14568c') + stars(4, 140) + glow(1000, 210, 260, '#f6efcf', 0.35) + circle(1000, 210, 84, '#f6efcf')
      + ridge(11, 640, 300, 240, '#0d2f52') + ridge(7, 690, 170, 150, '#0a2440') + cars + rect(0, 762, 1600, 138, '#051222') + rect(0, 772, 1600, 7, '#2c4a66');
  } },
  fox: { focus: 1100, draw: () => sky('#f6b866', '#f0915a', '#b9512f') + glow(1100, 330, 420, '#fff0cf', 0.7)
    + pines(3, 640, 420, 130, '#c86a3c') + pines(8, 740, 430, 150, '#8c3b23') + pines(21, 860, 360, 170, '#3c1414')
    + path('M1020,842 q-10,-120 90,-130 l6,-56 34,34 38,-26 8,62 32,26 -34,22 q-10,60 2,68 z', '#ff8a2b') + path('M1030,842 q-96,6 -84,-88 q36,52 92,34 z', '#ffb056') + circle(1172, 712, 5, '#3c1414') },
  planet: { focus: 1100, draw: () => sky('#05040f', '#170f38', '#3a2160') + stars(9, 220, { to: 900 }) + glow(1100, 430, 480, '#8a5cff', 0.35)
    + line('M810,520 C760,600 960,590 1120,520 S1440,330 1390,310', '#ffd9a0', 16)
    + circle(1100, 430, 180, '#ff9a55') + path('M925,395 q175,90 350,0 q10,35 2,70 q-176,90 -354,0 q-8,-34 2,-70 z', '#dc6540')
    + line('M810,520 C770,590 960,585 1120,520 S1420,370 1392,314', '#ffd9a0', 16)
    + circle(880, 190, 30, '#cfc4ff') + ridge(5, 860, 90, 180, '#0c0820') },
  rain: { focus: 1060, draw: () => {
    const r = random(31);
    let drops = '';
    for (let i = 0; i < 130; i++) { const x = r() * 1600, y = r() * 760, k = 16 + r() * 26; drops += `M${x.toFixed(0)},${y.toFixed(0)}l${(-k / 4).toFixed(0)},${k.toFixed(0)}`; }
    return sky('#10183a', '#2b2f6b', '#5b4a94') + towers(6, 760, 380, 130, '#272a5e') + towers(14, 900, 430, 150, '#12142f', '#ffd36b')
      + line(drops, '#a9b6ff', 2.5, 'opacity=".6"')
      + path('M960,760 a100,92 0 0 1 200,0 q-25,-20 -50,0 q-25,-20 -50,0 q-25,-20 -50,0 q-25,-20 -50,0 z', '#ff4f4f') + line('M1060,668 V842', '#f1e7ff', 5)
      + path('M1030,900 V800 q0,-26 30,-26 t30,26 V900 z', '#05060f') + circle(1060, 752, 21, '#05060f');
  } },
  north: { focus: 1100, draw: () => sky('#0b2f3c', '#177069', '#58bfa6') + stars(2, 90, { to: 400 })
    + path('M0,160 Q300,420 640,240 T1230,120 T1600,260 V430 Q1400,300 1180,360 T600,480 T0,330 Z', '#8ff0c4', 'opacity=".45"')
    + path('M0,60 Q360,240 760,110 T1600,90 V180 Q1200,120 820,260 T0,200 Z', '#c5ffe2', 'opacity=".28"')
    + ridge(12, 720, 380, 300, '#dff3f0') + ridge(19, 790, 240, 220, '#8fc9c4') + pines(5, 880, 130, 70, '#124a4e') },
  sail: { focus: 1100, draw: () => sky('#f8cf6a', '#f6a25c', '#ea6f5b') + circle(1100, 520, 190, '#fff0c4') + rect(0, 600, 1600, 300, '#5d2c56') + birds(960, 220, '#a4473f')
    + [0, 1, 2, 3, 4].map((i) => rect(1100 - 170 + i * 26, 630 + i * 44, 340 - i * 52, 10, '#ffc27a', 5)).join('')
    + poly('1092,330 1092,640 940,640', '#f4d8b4') + poly('1110,290 1110,640 1250,640', '#fff7e4') + path('M920,656 H1270 L1220,716 H970 Z', '#2c1530') },
  lighthouse: { focus: 1160, draw: () => sky('#141d4c', '#5b2c56', '#c0504a', '#e08a5a') + stars(17, 110, { to: 480 }) + glow(1160, 262, 420, '#fff3d0', 0.55)
    + poly('1160,262 0,40 0,330', '#ffe9ae', 'opacity=".26"') + poly('1160,262 1600,90 1600,390', '#ffe9ae', 'opacity=".34"')
    + rect(0, 690, 1600, 210, '#2b1d3f') + hills(716, 16, 90, '#3a2750') + hills(790, 20, 130, '#211633', 40)
    + poly('1122,300 1198,300 1216,740 1104,740', '#f7f0e4') + poly('1119,390 1201,390 1205,480 1115,480', '#c43a30') + poly('1111,570 1209,570 1213,660 1107,660', '#c43a30')
    + rect(1112, 290, 96, 14, '#3a1d2b') + rect(1128, 232, 64, 58, '#ffdf85') + poly('1112,232 1160,184 1208,232', '#3a1d2b')
    + path('M880,900 Q1000,710 1160,712 T1460,900 Z', '#17101f') },
  desert: { focus: 1100, draw: () => {
    // Верблюд: два горба, длинная шея, четыре ноги.
    const camel = (x, y, k) => `<g transform="translate(${x} ${y}) scale(${k})">${path('M0,64 Q-4,30 20,26 Q34,-22 54,20 Q62,30 72,20 Q92,-22 108,24 Q126,34 134,4 L138,-28 Q142,-46 160,-44 L182,-36 V-24 L160,-22 Q156,40 128,66 Q64,84 0,64 Z', '#4a1c2c')}${line('M14,60 L10,138 M34,66 L38,138 M100,66 L96,138 M118,60 L124,138', '#4a1c2c', 10)}${line('M2,40 q-14,16 -8,38', '#4a1c2c', 5)}</g>`;
    return sky('#ffd9a0', '#ffb27a', '#f58a6a') + circle(1230, 250, 92, '#fff4d8') + hills(560, 120, 520, '#e8925f', 120) + hills(670, 110, 640, '#cf6b4c', 420)
      + camel(840, 530, 0.85) + camel(1030, 515, 0.85) + camel(1220, 530, 0.85) + hills(800, 120, 760, '#8f3d3f', 60);
  } },
  whale: { focus: 1100, draw: () => {
    const r = random(77);
    return sky('#39b3d0', '#136b9c', '#062a55') + poly('900,0 1040,0 760,900 420,900', '#fff', 'opacity=".09"') + poly('1180,0 1300,0 1420,900 1120,900', '#fff', 'opacity=".09"')
      + '<g transform="translate(160 60) scale(.79 .9)">' + path('M850,430 Q900,300 1110,310 Q1300,322 1356,440 Q1400,420 1430,350 Q1462,390 1446,440 Q1500,440 1520,480 Q1450,500 1404,484 Q1330,590 1130,590 Q880,590 850,430 Z', '#0c3561')
      + path('M858,470 Q960,520 1130,512 Q1290,506 1370,505 Q1300,590 1130,590 Q900,590 858,470 Z', '#cfe8f2') + circle(946, 436, 9, '#fff') + path('M1090,520 q20,110 110,120 q0,-70 -40,-122 z', '#0a2b50') + '</g>'
      + Array.from({ length: 26 }, () => circle((820 + r() * 560).toFixed(0), (60 + r() * 220).toFixed(0), (4 + r() * 10).toFixed(0), '#d9f6ff', 'opacity=".5"')).join('')
      + hills(820, 50, 240, '#041b38');
  } },
  castle: { focus: 1100, draw: () => sky('#2b1d5a', '#8a3f86', '#f08a86') + stars(41, 90, { to: 380 }) + circle(1290, 210, 62, '#ffe6c9') + ridge(23, 660, 200, 260, '#6b2f74')
    + `<g fill="#25133f">${rect(960, 470, 280, 260, '#25133f')}${[[930, 400, 70], [1200, 380, 76], [1060, 290, 84]].map(([x, y, w]) => rect(x, y, w, 400, '#25133f') + poly(`${x - 12},${y} ${x + w / 2},${y - 110} ${x + w + 12},${y}`, '#e2566b')).join('')}</g>`
    + [[957, 440], [1230, 426], [1094, 340], [1094, 440], [1020, 540], [1166, 540]].map(([x, y]) => rect(x, y, 16, 30, '#ffd57a', 8)).join('') + path('M1068,730 v-70 a34,34 0 0 1 68,0 v70 z', '#ffb35c')
    + hills(760, 90, 700, '#1a0d30', 400) },
  cabin: { focus: 1100, draw: () => {
    const r = random(55);
    return sky('#1a2d55', '#456a9f', '#b9d0e6') + ridge(31, 560, 260, 280, '#7f9fc4') + pines(44, 690, 260, 110, '#274a6d') + hills(700, 60, 800, '#eef5fb', 500)
      + rect(990, 540, 230, 150, '#6b3b2a') + poly('950,552 1105,420 1260,552', '#f8fbff') + rect(1160, 430, 34, 74, '#4f2a1e') + rect(1026, 590, 54, 50, '#ffcf6a', 4) + rect(1126, 590, 52, 100, '#3d2018', 4)
      + line('M1178,410 q-22,-34 6,-62 t-4,-76', '#fff', 14, 'opacity=".55"')
      + Array.from({ length: 150 }, () => circle((r() * 1600).toFixed(0), (r() * 900).toFixed(0), (2 + r() * 4).toFixed(1), '#fff', 'opacity=".8"')).join('');
  } },
  balloons: { focus: 1100, draw: () => {
    const balloon = (x, y, k, a, b) => `<g transform="translate(${x} ${y}) scale(${k})">${path('M0,-130 C96,-130 124,-50 104,10 C88,58 40,84 26,120 H-26 C-40,84 -88,58 -104,10 C-124,-50 -96,-130 0,-130 Z', a)}${path('M0,-130 C40,-130 52,-50 44,10 C38,58 18,84 12,120 H-12 C-18,84 -38,58 -44,10 C-52,-50 -40,-130 0,-130 Z', b)}${line('M-24,122 L-18,156 M24,122 L18,156', '#5a3b2c', 3)}${rect(-22, 154, 44, 34, '#7a4a2c', 6)}</g>`;
    return sky('#7cc6ee', '#bfe3f2', '#ffe9cd') + [[300, 180], [820, 130], [1380, 300]].map(([x, y]) => `<g fill="#fff" opacity=".8">${circle(x, y, 44, '#fff')}${circle(x + 54, y - 20, 58, '#fff')}${circle(x + 116, y, 42, '#fff')}${rect(x - 44, y, 202, 44, '#fff', 22)}</g>`).join('')
      + balloon(1060, 330, 1.35, '#ef5b4c', '#ffd166') + balloon(1290, 540, 0.7, '#3f7fc1', '#f6f1e3') + balloon(900, 600, 0.5, '#5fa777', '#f7d489') + hills(780, 70, 420, '#8fbf7a', 100) + hills(840, 50, 300, '#5f9a62');
  } },
  volcano: { focus: 1100, draw: () => sky('#1a0c18', '#5a1a28', '#c8402c') + glow(1100, 300, 420, '#ffb347', 0.75) + line('M1100,300 C1080,200 1000,180 980,90 M1100,300 C1110,190 1180,170 1210,80 M1100,300 V60', '#ffcf5c', 12)
    + poly('700,900 1040,310 1160,310 1520,900', '#2a1118') + path('M1040,310 H1160 L1180,360 L1150,420 L1168,560 L1128,500 L1112,720 L1084,470 L1050,540 L1062,380 Z', '#ff7a2f') + path('M1070,310 H1136 L1120,440 L1102,560 L1092,400 Z', '#ffd25c') + ridge(3, 880, 130, 160, '#12070c') },
  theatre: { focus: 1100, draw: () => {
    const folds = (from, dir) => Array.from({ length: 9 }, (_, i) => path(`M${from + dir * i * 96},0 h${dir * 96} V${800 - i * 6} q${-dir * 48},40 ${-dir * 96},0 z`, i % 2 ? '#8e1530' : '#b71f3b')).join('');
    return sky('#1a0b12', '#2a0f18') + poly('1100,40 900,800 1300,800', '#ffe9b0', 'opacity=".28"') + folds(0, 1) + folds(1340, 1) + rect(0, 780, 1600, 120, '#5b2f1d') + `<ellipse cx="1100" cy="810" rx="220" ry="34" fill="#ffe2a0" opacity=".75"/>`
      + circle(1100, 560, 40, '#f4d3b0') + path('M1052,540 h96 v-16 h-18 v-70 h-60 v70 h-18 z', '#111') + path('M1044,800 V650 q0,-44 56,-44 t56,44 V800 z', '#15131c') + poly('1100,640 1068,622 1068,658', '#e43b4e') + poly('1100,640 1132,622 1132,658', '#e43b4e')
      + path('M0,0 H1600 V110 ' + Array.from({ length: 10 }, () => 'q-80,90 -160,0').join(' ') + ' Z', '#7a1029');
  } },
  robot: { focus: 1100, draw: () => sky('#ffe3b8', '#f9c38a', '#ee9a72') + circle(880, 200, 70, '#fff6de') + towers(8, 760, 260, 170, '#dd8763') + hills(800, 40, 500, '#a9573f')
    + line('M1100,330 V262', '#3d5a6c', 10) + circle(1100, 250, 18, '#ff6142') + rect(1000, 330, 200, 150, '#6fa3b5', 34) + rect(1026, 366, 148, 70, '#1f3440', 30) + circle(1066, 401, 17, '#8ff5e0') + circle(1134, 401, 17, '#8ff5e0')
    + rect(984, 500, 232, 210, '#86b9c8', 30) + circle(1100, 590, 34, '#ffd25c') + rect(1010, 716, 62, 110, '#3d5a6c', 14) + rect(1128, 716, 62, 110, '#3d5a6c', 14) + line('M980,540 Q900,580 930,680', '#3d5a6c', 26) + line('M1220,540 Q1300,500 1290,400', '#3d5a6c', 26)
    + line('M1290,390 V330', '#3f8f4f', 7) + [0, 72, 144, 216, 288].map((a) => `<ellipse cx="1290" cy="290" rx="13" ry="24" fill="#ff5c8a" transform="rotate(${a} 1290 316)"/>`).join('') + circle(1290, 316, 12, '#ffe066') },
  cat: { focus: 1100, draw: () => sky('#1c2250', '#3c3f86', '#8a6fb0') + stars(63, 130, { to: 560 }) + circle(1120, 360, 200, '#ffe9b5') + towers(27, 820, 260, 150, '#272a5a', '#ffcc66')
    + poly('700,900 700,700 1100,610 1500,700 1500,900', '#12132e') + rect(1290, 540, 70, 140, '#12132e')
    + path('M1040,640 q-16,-130 50,-164 l-8,-66 38,30 h36 l38,-30 -6,70 q26,90 6,160 z', '#0d0e22') + line('M1184,620 q90,10 84,-90 q-2,-40 32,-46', '#0d0e22', 20) + circle(1112, 470, 7, '#ffdf6b') + circle(1154, 470, 7, '#ffdf6b') },
  mushrooms: { focus: 1100, draw: () => {
    const m = (x, y, k, c) => `<g transform="translate(${x} ${y}) scale(${k})">${path('M-26,0 q-10,120 -22,190 h96 q-12,-70 -22,-190 z', '#f4e6cf')}${path('M-130,20 Q-120,-130 0,-130 T130,20 Q0,56 -130,20 Z', c)}${circle(-60, -40, 18, '#fff')}${circle(20, -80, 22, '#fff')}${circle(70, -18, 15, '#fff')}</g>`;
    const r = random(15);
    return sky('#0c2a33', '#14555a', '#3f9a7c') + glow(1100, 420, 480, '#b8ffd0', 0.45) + [820, 960, 1290, 1400, 600, 380, 180].map((x) => rect(x, 0, 54, 900, '#0a2229', 0, 'opacity=".7"')).join('')
      + m(1100, 440, 1.7, '#e5484d') + m(900, 650, 0.9, '#f2894a') + m(1310, 680, 0.8, '#b65fcf') + hills(810, 50, 360, '#08201f')
      + Array.from({ length: 40 }, () => circle((700 + r() * 800).toFixed(0), (80 + r() * 640).toFixed(0), (2 + r() * 4).toFixed(1), '#eaffb0', 'opacity=".85"')).join('');
  } },
  road: { focus: 1100, draw: () => sky('#2a1250', '#b0337c', '#ff8a5c') + circle(1100, 430, 170, '#ffd872') + [0, 1, 2, 3].map((i) => rect(900, 460 + i * 34, 400, 8 + i * 3, '#d9546f')).join('') + ridge(9, 560, 150, 230, '#55205f') + rect(0, 560, 1600, 340, '#2a1238')
    + poly('1070,560 1130,560 1480,900 720,900', '#171022') + poly('1097,570 1103,570 1108,620 1092,620', '#ffd872') + poly('1091,650 1109,650 1116,740 1084,740', '#ffd872')
    + path('M1010,830 q0,-44 30,-50 l18,-46 q4,-10 16,-10 h72 q12,0 16,10 l18,46 q30,6 30,50 z', '#e8344e') + path('M1074,776 l12,-36 h48 l12,36 z', '#2b1b3d') + circle(1038, 802, 9, '#ffe9a8') + circle(1182, 802, 9, '#ffe9a8') + rect(1022, 826, 34, 24, '#0c0814', 6) + rect(1164, 826, 34, 24, '#0c0814', 6) },
};

// Название и оригинальное название.
const TITLES = {
  train: ['Ночной поезд', 'Night Train'],
  fox: ['Лисий лес', 'Foxwood'],
  planet: ['Кольцо Орланды', 'Rings of Orlanda'],
  rain: ['Город дождя', 'Rain City'],
  north: ['Северный ветер', 'North Wind'],
  sail: ['Тихая вода', 'Still Water'],
  lighthouse: ['Маяк на краю', 'The Farthest Light'],
  desert: ['Караван теней', 'Shadow Caravan'],
  whale: ['Песня кита', 'Whale Song'],
  castle: ['Замок на холме', 'Castle on the Hill'],
  cabin: ['Зимовка', 'Winter Cabin'],
  balloons: ['Девять ветров', 'Nine Winds'],
  volcano: ['Остров огня', 'Ember Island'],
  theatre: ['Последний антракт', 'The Last Interval'],
  robot: ['Робот и цветок', 'Robot and Flower'],
  cat: ['Кот с чердака', 'Attic Cat'],
  mushrooms: ['Грибная пора', 'Mushroom Season'],
  road: ['Шоссе на закат', 'Sunset Highway'],
};

function svg(key, box, more = '') {
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${box}" preserveAspectRatio="xMidYMid slice" ${more}>${SCENES[key].draw()}</svg>`;
}

module.exports = {
  name: (key) => TITLES[key][0],
  original: (key) => TITLES[key][1],
  poster: (key) => svg(key, `${SCENES[key].focus - 300} 0 600 900`),
  wide: (key) => svg(key, `${Math.min(SCENES[key].focus - 600, 400)} 90 1200 720`),
  scene: (key) => svg(key, '0 0 1600 900'),
};
