// Світло 5.1 (Волиньобленерго) — Winter Widget for iPhone (Scriptable)
// Адреса: Дружби Народів 9 • Черга 5.1
const GROUP = "5.1";
const ADDRESS = "Дружби Народів 9";
const BASE_URL = "https://api-voe-poweron.inneti.net";
const OPTIONS_URL = BASE_URL + "/api/options?option_key[]=pw_gpv_image_today&option_key[]=pw_gpv_image_tomorrow";
const ARCHIVE_URL = BASE_URL + "/api/archive_gpv_graphs?dateGraph[after]=";
const GROUPS = ["1.1","1.2","2.1","2.2","3.1","3.2","4.1","4.2","5.1","5.2","6.1","6.2"];

const fm = FileManager.local();
const CACHE_PATH = fm.joinPath(fm.documentsDirectory(), "svitlo51_data.json");

function loadCache() {
  try {
    if (fm.fileExists(CACHE_PATH)) {
      return JSON.parse(fm.readString(CACHE_PATH));
    }
  } catch (e) {}
  return { days: {}, updatedAt: "", offline: false };
}

function saveCache(cache) {
  try {
    fm.writeString(CACHE_PATH, JSON.stringify(cache));
  } catch (e) {}
}

function kyivParts(date) {
  const fmt = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Europe/Kyiv",
    year: "numeric", month: "2-digit", day: "2-digit",
    hour: "2-digit", minute: "2-digit", hour12: false
  });
  const p = {};
  for (const x of fmt.formatToParts(date)) p[x.type] = x.value;
  const h = p.hour === "24" ? 0 : parseInt(p.hour, 10);
  const m = parseInt(p.minute, 10);
  return {
    ymd: `${p.year}-${p.month}-${p.day}`,
    hm: `${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}`,
    hour: h,
    minute: m
  };
}

function kyivYmdOffset(days) {
  return kyivParts(new Date(Date.now() + days * 86400000)).ymd;
}

async function fetchJson(url) {
  const req = new Request(url);
  req.timeoutInterval = 12;
  req.headers = { "Accept": "application/ld+json", "User-Agent": "VolynSvitloScriptable/1.0" };
  return await req.loadJSON();
}

function getMembers(json) {
  if (Array.isArray(json)) return json;
  if (json && Array.isArray(json["hydra:member"])) return json["hydra:member"];
  return [];
}

async function decodePngViaWebView(base64Png) {
  const wv = new WebView();
  const html = `<!doctype html><html><body><canvas id="c"></canvas></body></html>`;
  await wv.loadHTML(html);
  const js = `
    (async () => {
      const img = new Image();
      img.src = "data:image/png;base64,${base64Png}";
      await new Promise((res, rej) => { img.onload = res; img.onerror = rej; });
      const w = 875, h = 1125;
      const c = document.getElementById("c");
      c.width = w; c.height = h;
      const ctx = c.getContext("2d");
      ctx.drawImage(img, 0, 0, w, h);
      const data = ctx.getImageData(0, 0, w, h).data;

      const ink = new Uint8Array(w * h);
      const colCounts = new Int32Array(w);
      let maxCol = 0;
      for (let y = 0; y < h; y++) {
        const ro = y * w;
        for (let x = 0; x < w; x++) {
          const p = (ro + x) * 4;
          const lum = (299 * data[p] + 587 * data[p+1] + 114 * data[p+2]) / 1000;
          if (lum < 236) {
            ink[ro + x] = 1;
            colCounts[x]++;
          }
        }
      }
      for (let x = 0; x < w; x++) if (colCounts[x] > maxCol) maxCol = colCounts[x];

      function runs(flags) {
        const out = [];
        let s = -1;
        for (let i = 0; i < flags.length; i++) {
          if (flags[i]) { if (s < 0) s = i; }
          else if (s >= 0) { out.push([s, i]); s = -1; }
        }
        if (s >= 0) out.push([s, flags.length]);
        return out;
      }

      const thr = maxCol / 2;
      const colFlags = new Array(w);
      for (let x = 0; x < w; x++) colFlags[x] = colCounts[x] > thr;
      const allCols = runs(colFlags);
      if (allCols.length !== 26) return JSON.stringify({ err: "cols:" + allCols.length });
      const labelCol = allCols[1];
      const timeCols = allCols.slice(2);

      const xs = [labelCol[0] + 2, ...timeCols.map(c => c[0] + 2)];
      const rowFlags = new Array(h);
      for (let y = 0; y < h; y++) {
        const ro = y * w;
        let ok = true;
        for (let i = 0; i < xs.length; i++) {
          if (ink[ro + xs[i]] === 0) { ok = false; break; }
        }
        rowFlags[y] = ok;
      }
      const bands = runs(rowFlags);
      if (bands.length !== 26) return JSON.stringify({ err: "rows:" + bands.length });
      const halves = [bands.slice(1, 13), bands.slice(14, 26)];

      function near(r, g, b, tr, tg, tb) {
        return Math.abs(r - tr) <= 28 && Math.abs(g - tg) <= 28 && Math.abs(b - tb) <= 28;
      }

      const groups = ${JSON.stringify(GROUPS)};
      const res = {};
      for (let g = 0; g < groups.length; g++) {
        let mask = "";
        for (let hi = 0; hi < 2; hi++) {
          const row = halves[hi][g];
          for (let ci = 0; ci < 24; ci++) {
            const col = timeCols[ci];
            let onC = 0, offC = 0;
            for (let y = row[0] + 3; y < row[1] - 3; y++) {
              const ro = y * w;
              for (let x = col[0] + 3; x < col[1] - 3; x++) {
                const p = (ro + x) * 4;
                const r = data[p], gg = data[p+1], b = data[p+2];
                if (near(r, gg, b, 185, 200, 215)) onC++;
                else if (near(r, gg, b, 68, 110, 155)) offC++;
              }
            }
            mask += (onC >= offC) ? "1" : "0";
          }
        }
        res[groups[g]] = mask;
      }
      return JSON.stringify({ ok: res });
    })().then(completion);
  `;
  const raw = await wv.evaluateJavaScript(js, true);
  const parsed = JSON.parse(raw);
  if (!parsed.ok) throw new Error(parsed.err || "parse_fail");
  return parsed.ok;
}

async function refreshData() {
  const cache = loadCache();
  const nowInfo = kyivParts(new Date());
  const todayYmd = nowInfo.ymd;
  const tomorrowYmd = kyivYmdOffset(1);
  const yesterdayYmd = kyivYmdOffset(-1);

  try {
    const optJson = await fetchJson(OPTIONS_URL);
    const members = getMembers(optJson);
    let pToday = null, pTomorrow = null;
    for (const m of members) {
      if (m.option_key === "pw_gpv_image_today" && typeof m.value === "string" && m.value.startsWith("/")) pToday = m.value;
      if (m.option_key === "pw_gpv_image_tomorrow" && typeof m.value === "string" && m.value.startsWith("/")) pTomorrow = m.value;
    }
    const paths = [];
    if (pToday) paths.push(pToday);
    if (pTomorrow && pTomorrow !== pToday) paths.push(pTomorrow);

    if (paths.length > 0) {
      const archJson = await fetchJson(ARCHIVE_URL + yesterdayYmd);
      const archMap = {};
      for (const m of getMembers(archJson)) {
        const p = m.imageUrl && m.imageUrl.contentUrl;
        const dg = m.dateGraph;
        if (typeof p === "string" && typeof dg === "string" && dg.length >= 10) {
          archMap[p] = { id: m.id || 0, day: dg.slice(0, 10) };
        }
      }

      const dayToPath = {}, dayToId = {};
      paths.forEach((p, idx) => {
        const a = archMap[p];
        const day = a ? a.day : (idx === 0 ? todayYmd : tomorrowYmd);
        const id = a ? a.id : (9999999 - idx);
        if (dayToId[day] === undefined || id > dayToId[day]) {
          dayToId[day] = id;
          dayToPath[day] = p;
        }
      });

      for (const d of [todayYmd, tomorrowYmd]) {
        const path = dayToPath[d];
        if (!path) continue;
        if (cache.days[d] && cache.days[d].path === path) continue;
        const imgReq = new Request(BASE_URL + path);
        imgReq.timeoutInterval = 15;
        const data = await imgReq.load();
        const masks = await decodePngViaWebView(data.toBase64String());
        cache.days[d] = { path, masks, syncedHm: nowInfo.hm };
      }
    }

    // Keep last 7 days
    const keys = Object.keys(cache.days).sort();
    while (keys.length > 7) delete cache.days[keys.shift()];

    cache.updatedAt = nowInfo.hm;
    cache.offline = false;
    saveCache(cache);
  } catch (e) {
    cache.offline = true;
    saveCache(cache);
  }
  return cache;
}

function slotTime(i) {
  const m = i * 30;
  return `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`;
}

function fmtDur(min) {
  if (min <= 0) return "<1хв";
  const h = Math.floor(min / 60), m = min % 60;
  if (h === 0) return `${m}хв`;
  if (m === 0) return `${h}г`;
  return `${h}г ${m}хв`;
}

function fmtOutages(slots) {
  if (!slots) return "немає даних";
  const out = [];
  let s = -1;
  for (let i = 0; i <= 48; i++) {
    const off = i < 48 && !slots[i];
    if (off) { if (s < 0) s = i; }
    else if (s >= 0) { out.push(`${slotTime(s)}–${slotTime(i)}`); s = -1; }
  }
  return out.length ? out.join(", ") : "без відключень";
}

function computeStatus(cache) {
  const now = new Date();
  const info = kyivParts(now);
  const todayYmd = info.ymd;
  const tomorrowYmd = kyivYmdOffset(1);

  let todayRec = cache.days[todayYmd];
  let stale = false;
  if (!todayRec) {
    const ks = Object.keys(cache.days).sort();
    if (ks.length) { todayRec = cache.days[ks[ks.length - 1]]; stale = true; }
  }
  const tomorrowRec = cache.days[tomorrowYmd];

  const tMask = todayRec && todayRec.masks && todayRec.masks[GROUP];
  const tmMask = tomorrowRec && tomorrowRec.masks && tomorrowRec.masks[GROUP];
  const tSlots = tMask && tMask.length === 48 ? [...tMask].map(c => c === "1") : null;
  const tmSlots = tmMask && tmMask.length === 48 ? [...tmMask].map(c => c === "1") : null;

  const nowMin = info.hour * 60 + info.minute;
  const curSlot = Math.min(47, Math.floor(nowMin / 30));

  if (!tSlots) {
    const tiles = Array.from({ length: 6 }, (_, i) => ({
      label: String((info.hour + i) % 24).padStart(2, "0"),
      isNow: i === 0, isOn: true, isHalf: false
    }));
    return {
      powerOn: true, offline: cache.offline,
      heroTime: cache.offline ? "⚠ Без мережі" : "❄ Очікування",
      heroSub: cache.offline ? "Увімкніть інтернет" : "Графік ще не опубліковано",
      footer: cache.offline ? "⚠ Немає інтернету" : `❄ ${GROUP} • ${ADDRESS}`,
      tiles, upcoming: []
    };
  }

  const maxSlots = tmSlots ? 96 : 48;
  const slotAt = i => i < 48 ? tSlots[i] : tmSlots[i - 48];
  const nowOn = tSlots[curSlot];

  const tiles = Array.from({ length: 6 }, (_, i) => {
    const s0 = (info.hour + i) * 2;
    const on0 = s0 < maxSlots ? slotAt(s0) : true;
    const on1 = s0 + 1 < maxSlots ? slotAt(s0 + 1) : true;
    return {
      label: String((info.hour + i) % 24).padStart(2, "0"),
      isNow: i === 0,
      isOn: on0 && on1,
      isHalf: on0 !== on1
    };
  });

  let changeSlot = -1;
  for (let s = curSlot + 1; s < maxSlots; s++) {
    if (slotAt(s) !== nowOn) { changeSlot = s; break; }
  }

  const upcoming = [];
  let s = curSlot + 1;
  while (s < maxSlots) {
    if (!slotAt(s) && (s === 0 || slotAt(s - 1))) {
      let e = s + 1;
      while (e < maxSlots && !slotAt(e)) e++;
      const minUntil = s * 30 - nowMin;
      upcoming.push({
        fireDate: new Date(now.getTime() + (minUntil - 15) * 60000),
        durMin: (e - s) * 30,
        range: `${slotTime(s % 48)}–${slotTime(e % 48 === 0 ? 48 : e % 48)}`
      });
      s = e;
    } else s++;
  }

  let heroTime, heroSub;
  if (changeSlot < 0) {
    heroTime = nowOn ? "⚡ Світло є" : "🕯 Немає";
    heroSub = nowOn ? "Без відключень до кінця доби" : "До кінця графіка";
  } else {
    const diff = changeSlot * 30 - nowMin;
    const left = fmtDur(diff);
    const tStr = slotTime(changeSlot % 48);
    const dayP = changeSlot >= 48 ? "завтра о " : "о ";
    if (nowOn) {
      const offLen = fmtDur(upcoming[0] ? upcoming[0].durMin : 180);
      heroTime = `⚡ ${left}`;
      heroSub = `до вимкнення • на ${offLen}`;
    } else {
      heroTime = `🕯 ${left}`;
      heroSub = `до світла (${dayP}${tStr})`;
    }
  }

  const footer = (cache.offline || stale)
    ? "⚠ Немає інтернету • дані можуть бути неточні"
    : `❄ ${GROUP} • ${fmtOutages(tSlots)}`;

  return { powerOn: nowOn, offline: cache.offline || stale, heroTime, heroSub, footer, tiles, upcoming };
}

async function scheduleNotifications(st) {
  try {
    const pending = await Notification.allPending();
    for (const n of pending) {
      if (n.identifier && n.identifier.startsWith("svitlo51_")) await n.remove();
    }
    const now = Date.now();
    for (let i = 0; i < Math.min(4, st.upcoming.length); i++) {
      const ev = st.upcoming[i];
      if (ev.fireDate.getTime() <= now + 10000) continue;
      const n = new Notification();
      n.identifier = `svitlo51_${i}`;
      n.title = "⚡ До вимкнення світла: 15хв";
      n.body = `Черга ${GROUP} • Вимкнуть ${ev.range} (на ${fmtDur(ev.durMin)})`;
      n.sound = "default";
      n.setTriggerDate(ev.fireDate);
      await n.schedule();
    }
  } catch (e) {}
}

function buildWidget(st) {
  const w = new ListWidget();
  const grad = new LinearGradient();
  grad.locations = [0, 1];
  grad.colors = [new Color("#273142"), new Color("#1A202C")];
  grad.startPoint = new Point(0, 0);
  grad.endPoint = new Point(1, 1);
  w.backgroundGradient = grad;
  w.setPadding(12, 12, 12, 12);
  w.refreshAfterDate = new Date(Date.now() + 5 * 60 * 1000);

  const main = w.addStack();
  main.layoutHorizontally();
  main.centerAlignContent();

  // Left Winter Chess.com-style badge
  const left = main.addStack();
  left.layoutVertically();
  left.centerAlignContent();
  left.size = new Size(82, 114);
  left.cornerRadius = 18;
  left.backgroundColor = new Color(st.powerOn ? "#2F4159" : "#4A222D");

  const snow = left.addText("❄");
  snow.font = Font.systemFont(12);
  snow.textColor = new Color("#BAE6FD", 0.85);
  left.addSpacer(4);

  const sym = SFSymbol.named(st.powerOn ? "bolt.circle.fill" : "bolt.slash.circle.fill");
  sym.applyFont(Font.systemFont(44));
  const img = left.addImage(sym.image);
  img.imageSize = new Size(48, 48);
  img.tintColor = new Color(st.powerOn ? "#34D399" : "#F43F5E");

  main.addSpacer(12);

  // Right column
  const right = main.addStack();
  right.layoutVertically();

  const hero = right.addText(st.heroTime);
  hero.font = Font.boldSystemFont(22);
  hero.textColor = Color.white();
  hero.lineLimit = 1;

  const sub = right.addText(st.heroSub);
  sub.font = Font.semiboldSystemFont(12);
  sub.textColor = new Color("#E0F2FE");
  sub.lineLimit = 1;

  right.addSpacer(8);

  // 6-hour tiles
  const row = right.addStack();
  row.layoutHorizontally();
  row.spacing = 5;

  for (const t of st.tiles) {
    const col = row.addStack();
    col.layoutVertically();
    col.centerAlignContent();

    const lbl = col.addText(t.label);
    lbl.font = Font.boldSystemFont(10);
    lbl.textColor = new Color("#94A3B8");

    col.addSpacer(3);

    const box = col.addStack();
    box.size = new Size(27, 22);
    box.cornerRadius = 7;
    box.centerAlignContent();
    if (t.isNow) {
      box.backgroundColor = new Color(st.powerOn ? "#10B981" : "#E11D48");
      box.borderColor = new Color("#E0F2FE");
      box.borderWidth = 1.8;
    } else {
      box.backgroundColor = new Color(t.isOn ? "#34D399" : "#F43F5E", 0.22);
      box.borderColor = new Color(t.isOn ? "#34D399" : "#F43F5E");
      box.borderWidth = 1.2;
    }

    const mark = t.isNow ? (st.powerOn ? "⚡" : "✕") : (t.isHalf ? "½" : (t.isOn ? "" : "✕"));
    const mt = box.addText(mark);
    mt.font = Font.boldSystemFont(10);
    mt.textColor = Color.white();
  }

  right.addSpacer(6);

  const foot = right.addText(st.footer);
  foot.font = Font.mediumSystemFont(10);
  foot.textColor = new Color(st.offline ? "#FBBF24" : "#93C5FD");
  foot.lineLimit = 1;

  return w;
}

const cache = await refreshData();
const st = computeStatus(cache);
await scheduleNotifications(st);
const widget = buildWidget(st);

if (config.runsInWidget) {
  Script.setWidget(widget);
} else {
  await widget.presentMedium();
}
Script.complete();
