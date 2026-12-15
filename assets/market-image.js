/* Vẽ ảnh "Tổng hợp thị trường" khổ dọc 1200 x 1700 bằng canvas. */
(function () {
  'use strict';
  const W = 1200, H = 1700;
  const FONT = '"Be Vietnam Pro", "Segoe UI", Arial, sans-serif';
  const C = { green: '#0b7a3b', dark: '#064d24', gold: '#f5b800', ink: '#13201a', ink2: '#56665c', line: '#dbe8df', soft: '#f4faf6', up: '#12893f', down: '#d12c2c', flat: '#a07a00' };
  const f = (w, s) => w + ' ' + s + 'px ' + FONT;
  const num = (v, d) => (v == null || isNaN(v)) ? '–' : Number(v).toLocaleString('vi-VN', { minimumFractionDigits: d || 0, maximumFractionDigits: d || 0 });
  const sgn = (v, d) => (v == null ? '–' : (v > 0 ? '+' : '') + num(v, d));
  const col = (v) => (v > 0 ? C.up : v < 0 ? C.down : C.flat);

  function rr(ctx, x, y, w, h, r) {
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.arcTo(x + w, y, x + w, y + h, r);
    ctx.arcTo(x + w, y + h, x, y + h, r);
    ctx.arcTo(x, y + h, x, y, r);
    ctx.arcTo(x, y, x + w, y, r);
    ctx.closePath();
  }
  function card(ctx, x, y, w, h, title) {
    rr(ctx, x, y, w, h, 18);
    ctx.fillStyle = '#fff'; ctx.fill();
    ctx.lineWidth = 2; ctx.strokeStyle = C.line; ctx.stroke();
    if (title) {
      ctx.fillStyle = C.green;
      ctx.fillRect(x + 24, y + 26, 6, 26);
      ctx.font = f(800, 26); ctx.fillStyle = C.dark; ctx.textAlign = 'left';
      ctx.fillText(title, x + 42, y + 48);
    }
  }
  function text(ctx, s, x, y, font, color, align) {
    ctx.font = font; ctx.fillStyle = color; ctx.textAlign = align || 'left';
    ctx.fillText(s, x, y);
  }
  function fit(ctx, s, maxW) {
    s = String(s || '');
    if (ctx.measureText(s).width <= maxW) return s;
    while (s.length > 1 && ctx.measureText(s + '…').width > maxW) s = s.slice(0, -1);
    return s + '…';
  }

  function flowCard(ctx, x, y, w, h, title, fl) {
    card(ctx, x, y, w, h, title);
    if (fl && fl.net != null) text(ctx, sgn(fl.net) + ' tỷ', x + w - 24, y + 48, f(800, 26), col(fl.net), 'right');
    const hist = ((fl && fl.history) || []).slice(-10);
    const cx = x + 30, cy = y + 76, cw = w - 60, ch = 150;
    if (hist.length) {
      const maxAbs = Math.max(1, ...hist.map((p) => Math.abs(p.v)));
      const zero = cy + ch / 2;
      ctx.strokeStyle = C.line; ctx.lineWidth = 2;
      ctx.beginPath(); ctx.moveTo(cx, zero); ctx.lineTo(cx + cw, zero); ctx.stroke();
      const bw = cw / 10;
      hist.forEach((p, k) => {
        const bh = Math.max(2, Math.abs(p.v) / maxAbs * (ch / 2 - 4));
        const bx = cx + (10 - hist.length + k) * bw + bw * 0.18;
        ctx.fillStyle = p.v >= 0 ? C.up : C.down;
        rr(ctx, bx, p.v >= 0 ? zero - bh : zero, bw * 0.64, bh, 4); ctx.fill();
        text(ctx, p.t, bx + bw * 0.32, cy + ch + 22, f(500, 15), C.ink2, 'center');
      });
    } else {
      text(ctx, 'Chưa có số liệu mua bán ròng theo phiên', x + w / 2, cy + ch / 2, f(500, 18), '#9aa9a0', 'center');
    }
    // Bảng top mua / bán ròng (nếu không có theo mã thì ghi tổng mua / bán)
    const ty = cy + ch + 46;
    if (fl && !(fl.topBuy || []).length && !(fl.topSell || []).length) {
      if (fl.buy != null) {
        text(ctx, 'Mua ' + num(fl.buy, 1) + ' tỷ', x + 36, ty + 60, f(700, 24), C.up);
        text(ctx, 'Bán ' + num(fl.sell, 1) + ' tỷ', x + w - 36, ty + 60, f(700, 24), C.down, 'right');
      }
      return;
    }
    ctx.fillStyle = C.soft; rr(ctx, x + 20, ty, w - 40, 38, 8); ctx.fill();
    text(ctx, 'MUA RÒNG', x + 36, ty + 26, f(700, 16), C.up);
    text(ctx, 'BÁN RÒNG', x + w / 2 + 16, ty + 26, f(700, 16), C.down);
    const buy = (fl && fl.topBuy) || [], sell = (fl && fl.topSell) || [];
    for (let i = 0; i < 3; i++) {
      const ry = ty + 74 + i * 38;
      if (buy[i]) { text(ctx, buy[i].code, x + 36, ry, f(700, 22), C.ink); if (buy[i].v != null) text(ctx, sgn(buy[i].v), x + w / 2 - 24, ry, f(700, 22), C.up, 'right'); }
      if (sell[i]) { text(ctx, sell[i].code, x + w / 2 + 16, ry, f(700, 22), C.ink); if (sell[i].v != null) text(ctx, sgn(sell[i].v), x + w - 36, ry, f(700, 22), C.down, 'right'); }
    }
  }

  function sectorCard(ctx, x, y, w, h, title, list, up) {
    card(ctx, x, y, w, h, title);
    text(ctx, '% · GTGD (tỷ)', x + w - 24, y + 48, f(500, 16), C.ink2, 'right');
    const max = Math.max(0.01, ...list.map((s) => Math.abs(s.pct)));
    list.forEach((s, i) => {
      const ry = y + 88 + i * 40;
      if (i > 0) { ctx.strokeStyle = C.line; ctx.lineWidth = 1; ctx.beginPath(); ctx.moveTo(x + 24, ry - 27); ctx.lineTo(x + w - 24, ry - 27); ctx.stroke(); }
      ctx.font = f(600, 19);
      text(ctx, fit(ctx, s.name, 190), x + 24, ry, f(600, 19), C.ink);
      const bx = x + 222, bw = w - 222 - 170;
      ctx.fillStyle = '#edf2ee'; rr(ctx, bx, ry - 14, bw, 12, 6); ctx.fill();
      ctx.fillStyle = up ? C.up : C.down; rr(ctx, bx, ry - 14, Math.max(6, Math.abs(s.pct) / max * bw), 12, 6); ctx.fill();
      text(ctx, sgn(s.pct, 2) + '%', x + w - 92, ry, f(700, 19), col(s.pct), 'right');
      text(ctx, num(s.value, 1), x + w - 24, ry, f(400, 17), C.ink2, 'right');
    });
    if (!list.length) text(ctx, 'Chưa có số liệu', x + w / 2, y + h / 2, f(500, 18), '#9aa9a0', 'center');
  }

  async function draw(canvas, d) {
    try { await Promise.all([500, 600, 700, 800].map((w) => document.fonts.load(w + ' 30px "Be Vietnam Pro"', 'Tổng hợp'))); } catch (e) { /* dùng phông dự phòng */ }
    canvas.width = W; canvas.height = H;
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = '#f3f7f4'; ctx.fillRect(0, 0, W, H);

    // Tiêu đề
    const g = ctx.createLinearGradient(0, 0, W, 0);
    g.addColorStop(0, C.dark); g.addColorStop(1, C.green);
    ctx.fillStyle = g; ctx.fillRect(0, 0, W, 150);
    ctx.fillStyle = C.gold; ctx.fillRect(0, 150, W, 8);
    text(ctx, 'TỔNG HỢP THỊ TRƯỜNG', 40, 78, f(800, 52), '#fff');
    text(ctx, 'Phiên ' + d.date, 40, 124, f(600, 28), C.gold);
    text(ctx, d.brand, W - 40, 78, f(800, 28), C.gold, 'right');

    // Chỉ số chính
    const m = d.main;
    card(ctx, 40, 182, 540, 250);
    text(ctx, m.name.toUpperCase(), 64, 228, f(700, 22), C.ink2);
    text(ctx, num(m.value, 2), 64, 306, f(800, 72), col(m.pct));
    text(ctx, (m.change != null ? sgn(m.change, 2) + ' / ' : '') + sgn(m.pct, 2) + '%', 64, 350, f(700, 28), col(m.pct));
    ctx.font = f(600, 19);
    text(ctx, 'Kéo chỉ số: ', 64, 394, f(600, 19), C.ink2);
    let w1 = ctx.measureText('Kéo chỉ số: ').width;
    const cList = (pts, codes) => (pts && pts.length ? pts.map((p) => p.code + ' ' + sgn(p.v, 2)).join(' · ') : (codes || []).join(', ')) || '–';
    text(ctx, cList(d.contributors.upPts, d.contributors.up), 64 + w1, 394, f(700, 19), C.up);
    text(ctx, 'Đè chỉ số: ', 64, 420, f(600, 19), C.ink2);
    w1 = ctx.measureText('Đè chỉ số: ').width;
    text(ctx, cList(d.contributors.downPts, d.contributors.down), 64 + w1, 420, f(700, 19), C.down);

    // Các chỉ số khác 2x2
    d.others.slice(0, 4).forEach((i, k) => {
      const x = 620 + (k % 2) * 280, y = 182 + Math.floor(k / 2) * 130;
      card(ctx, x, y, 260, 120);
      text(ctx, i.name, x + 22, y + 38, f(700, 20), C.ink2);
      text(ctx, num(i.value, 2), x + 22, y + 78, f(800, 30), C.ink);
      text(ctx, (i.pct > 0 ? '▲ ' : i.pct < 0 ? '▼ ' : '■ ') + sgn(i.pct, 2) + '%', x + 22, y + 106, f(700, 19), col(i.pct));
    });

    // Thanh khoản
    const L = d.liquidity || {};
    card(ctx, 40, 452, 540, 200, 'Thanh khoản HOSE');
    text(ctx, num(L.value), 64, 546, f(800, 50), C.green);
    ctx.font = f(800, 50);
    text(ctx, 'tỷ đồng', 64 + ctx.measureText(num(L.value)).width + 12, 546, f(600, 22), C.ink2);
    if (L.vsPrev != null) text(ctx, sgn(L.vsPrev) + '% so với phiên trước', 64, 590, f(700, 21), col(L.vsPrev));
    if (L.putThrough != null) text(ctx, (L.match != null ? 'Khớp lệnh ' + num(L.match) + ' · ' : '') + 'Thỏa thuận ' + (L.putThroughExchange || 'HSX') + ': ' + num(L.putThrough) + ' tỷ', 64, 626, f(500, 19), C.ink2);

    // Độ rộng
    card(ctx, 620, 452, 540, 200, 'Độ rộng');
    if (d.breadth) {
      ctx.font = f(700, 17);
      const parts = [['▲ ' + d.breadth.up, C.up], ['▼ ' + d.breadth.down, C.down], ['■ ' + d.breadth.flat, C.flat]];
      let bx = 1136;
      parts.reverse().forEach(([s, c]) => { text(ctx, s, bx, 48 + 452, f(700, 17), c, 'right'); bx -= ctx.measureText(s).width + 14; });
    }
    (d.ma || []).slice(0, 3).forEach((x, k) => {
      const y = 512 + k * 44;
      text(ctx, x.name, 644, y + 18, f(700, 20), C.ink);
      ctx.fillStyle = '#edf2ee'; rr(ctx, 734, y + 2, 320, 18, 9); ctx.fill();
      ctx.fillStyle = C.gold; rr(ctx, 734, y + 2, Math.max(10, Math.min(100, x.pct) / 100 * 320), 18, 9); ctx.fill();
      text(ctx, num(x.pct) + '%', 1136, y + 19, f(800, 21), C.dark, 'right');
    });

    // Dòng tiền
    flowCard(ctx, 40, 672, 540, 430, 'Khối ngoại', d.foreign);
    const pd = d.prop && d.prop.date && d.sessionDate && d.prop.date !== d.sessionDate ? ' (phiên ' + d.prop.date.slice(8, 10) + '/' + d.prop.date.slice(5, 7) + ')' : '';
    flowCard(ctx, 620, 672, 540, 430, 'Tự doanh' + pd, d.prop);

    // Ngành
    const rows = Math.max(d.sectorsUp.length, d.sectorsDown.length, 1);
    const sh = 76 + rows * 40;
    sectorCard(ctx, 40, 1122, 540, sh, 'Ngành tăng', d.sectorsUp, true);
    sectorCard(ctx, 620, 1122, 540, sh, 'Ngành giảm', d.sectorsDown, false);

    // Chân ảnh
    ctx.fillStyle = C.gold; ctx.fillRect(0, H - 84, W, 4);
    ctx.fillStyle = C.dark; ctx.fillRect(0, H - 80, W, 80);
    text(ctx, 'Thông tin tham khảo, không phải khuyến nghị đầu tư', 40, H - 34, f(400, 17), 'rgba(255,255,255,.75)');
    text(ctx, d.footer, W - 40, H - 30, f(800, 28), C.gold, 'right');

    if (window.DigestImage && DigestImage.watermark) await DigestImage.watermark(ctx, W, H, 900, 0.62, 0.09);
  }

  window.MarketImage = { draw };
})();
