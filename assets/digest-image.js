/* Vẽ ảnh điểm tin 16:9 (1920 x 1080) bằng canvas, tải về PNG. Không dùng ảnh từ báo nên tải về không bị chặn. */
(function () {
  'use strict';
  const W = 1920, H = 1080;
  const FONT = '"Be Vietnam Pro", "Segoe UI", Arial, sans-serif';
  const C = {
    green: '#0b7a3b', dark: '#064d24', gold: '#f5b800', ink: '#13201a', ink2: '#45574c',
    line: '#d6e8dc', soft: '#f4faf6'
  };
  const GROUP_STYLE = {
    'the-gioi': { fill: C.dark, text: '#fff', num: C.gold, numText: C.dark },
    'trong-nuoc': { fill: C.green, text: '#fff', num: C.gold, numText: C.dark },
    'doanh-nghiep': { fill: C.gold, text: C.dark, num: C.green, numText: '#fff' }
  };

  let fontsReady = null;
  function loadFonts() {
    if (!fontsReady) {
      fontsReady = Promise.all([400, 600, 700, 800].map((w) => document.fonts.load(w + ' 30px "Be Vietnam Pro"', 'ĐIỂM TIN Việt')))
        .catch(() => null);
    }
    return fontsReady;
  }

  function font(weight, size) { return weight + ' ' + size + 'px ' + FONT; }

  // Ngắt dòng theo độ rộng; dòng cuối thêm "…" nếu còn chữ
  function wrap(ctx, text, maxW, maxLines) {
    const words = String(text || '').replace(/\s+/g, ' ').trim().split(' ');
    const lines = [];
    let cur = '';
    let i = 0;
    for (; i < words.length; i++) {
      const test = cur ? cur + ' ' + words[i] : words[i];
      if (ctx.measureText(test).width <= maxW || !cur) { cur = test; continue; }
      lines.push(cur);
      cur = words[i];
      if (lines.length === maxLines) break;
    }
    if (lines.length < maxLines && cur) { lines.push(cur); cur = ''; i = words.length; }
    if (i < words.length && lines.length) {
      let last = lines[lines.length - 1];
      while (last.length > 1 && ctx.measureText(last + '…').width > maxW) last = last.slice(0, -1).trimEnd();
      lines[lines.length - 1] = last.replace(/[,;:.\-–]$/, '') + '…';
    }
    return lines;
  }

  function roundRect(ctx, x, y, w, h, r) {
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.arcTo(x + w, y, x + w, y + h, r);
    ctx.arcTo(x + w, y + h, x, y + h, r);
    ctx.arcTo(x, y + h, x, y, r);
    ctx.arcTo(x, y, x + w, y, r);
    ctx.closePath();
  }

  async function draw(canvas, d) {
    await loadFonts();
    canvas.width = W;
    canvas.height = H;
    const ctx = canvas.getContext('2d');
    ctx.textBaseline = 'alphabetic';

    // Nền
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, W, H);

    // Tiêu đề
    const g = ctx.createLinearGradient(0, 0, W, 0);
    g.addColorStop(0, C.dark);
    g.addColorStop(1, C.green);
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, W, 140);
    ctx.fillStyle = C.gold;
    ctx.fillRect(0, 140, W, 8);

    ctx.font = font(800, 64);
    ctx.fillStyle = '#fff';
    ctx.textAlign = 'left';
    const t1 = 'ĐIỂM TIN SÁNG ';
    ctx.fillText(t1, 56, 94);
    ctx.fillStyle = C.gold;
    ctx.fillText(d.dateLabel, 56 + ctx.measureText(t1).width, 94);

    ctx.textAlign = 'right';
    ctx.font = font(800, 36);
    ctx.fillStyle = C.gold;
    ctx.fillText(d.brand, W - 56, 72);
    ctx.font = font(500, 22);
    ctx.fillStyle = 'rgba(255,255,255,.88)';
    ctx.fillText(d.range, W - 56, 108);

    // 3 dải tin
    const bandTop = 172, bandH = 262, gap = 18, x0 = 40, bw = W - 80;
    d.groups.forEach((grp, gi) => {
      const st = GROUP_STYLE[grp.key];
      const top = bandTop + gi * (bandH + gap);
      const bodyY = top + 40, bodyH = bandH - 40;

      roundRect(ctx, x0, bodyY, bw, bodyH, 18);
      ctx.fillStyle = C.soft;
      ctx.fill();
      ctx.lineWidth = 2.5;
      ctx.strokeStyle = st.fill;
      ctx.stroke();

      ctx.font = font(800, 26);
      const label = grp.title.toUpperCase();
      const tw = ctx.measureText(label).width + 56;
      roundRect(ctx, x0, top, tw, 50, 14);
      ctx.fillStyle = st.fill;
      ctx.fill();
      ctx.fillStyle = st.text;
      ctx.textAlign = 'left';
      ctx.fillText(label, x0 + 28, top + 35);

      const padX = 28, colGap = 44;
      const colW = (bw - padX * 2 - colGap * 2) / 3;
      const bottom = bodyY + bodyH - 18;

      for (let k = 0; k < 3; k++) {
        const cx = x0 + padX + k * (colW + colGap);
        if (k > 0) {
          ctx.strokeStyle = C.line;
          ctx.lineWidth = 2;
          ctx.beginPath();
          ctx.moveTo(cx - colGap / 2, bodyY + 28);
          ctx.lineTo(cx - colGap / 2, bodyY + bodyH - 20);
          ctx.stroke();
        }
        const it = grp.items[k];
        let y = bodyY + 30;

        // Số thứ tự
        ctx.beginPath();
        ctx.arc(cx + 24, y + 24, 24, 0, Math.PI * 2);
        ctx.fillStyle = st.num;
        ctx.fill();
        ctx.fillStyle = st.numText;
        ctx.font = font(800, 26);
        ctx.textAlign = 'center';
        ctx.fillText(String(k + 1), cx + 24, y + 33);
        ctx.textAlign = 'left';

        const tx = cx + 64, tW = colW - 64;
        if (!it) {
          ctx.font = font(500, 22);
          ctx.fillStyle = '#9aa9a0';
          ctx.fillText('Chưa chọn tin', tx, y + 32);
          continue;
        }
        if (it.ticker) {
          ctx.font = font(800, 32);
          ctx.fillStyle = C.green;
          ctx.fillText(it.ticker, tx, y + 34);
          y += 44;
        } else {
          y += 2;
        }
        ctx.font = font(700, 27);
        ctx.fillStyle = C.ink;
        const maxTitle = it.ticker ? 3 : 3;
        const tl = wrap(ctx, it.title, tW, maxTitle);
        tl.forEach((ln, i) => ctx.fillText(ln, tx, y + 28 + i * 36));
        y += 28 + (tl.length - 1) * 36 + 12;

        if (it.summary) {
          ctx.font = font(400, 21);
          const room = Math.floor((bottom - y) / 29);
          if (room > 0) {
            ctx.fillStyle = C.ink2;
            const sl = wrap(ctx, it.summary, tW, Math.min(room, 3));
            sl.forEach((ln, i) => ctx.fillText(ln, tx, y + 24 + i * 29));
          }
        }
      }
    });

    // Chân ảnh
    ctx.fillStyle = C.dark;
    ctx.fillRect(0, 1012, W, 68);
    ctx.fillStyle = C.gold;
    ctx.fillRect(0, 1008, W, 4);
    ctx.textAlign = 'left';
    ctx.font = font(400, 19);
    ctx.fillStyle = 'rgba(255,255,255,.75)';
    ctx.fillText(d.note, 40, 1053);
    ctx.textAlign = 'right';
    ctx.font = font(800, 30);
    ctx.fillStyle = C.gold;
    ctx.fillText(d.footer, W - 40, 1056);

    await watermark(ctx, W, H, 590, 0.42, 0.1);
  }

  // Watermark logo: nạp một lần, vẽ mờ giữa ảnh (cùng tên miền nên không làm "bẩn" canvas, vẫn tải/sao chép được)
  let logoP = null;
  function loadLogo() {
    if (!logoP) logoP = new Promise((res) => { const im = new Image(); im.onload = () => res(im); im.onerror = () => res(null); im.src = 'assets/logo.webp'; });
    return logoP;
  }
  async function watermark(ctx, cw, ch, cy, widthRatio, alpha) {
    const im = await loadLogo();
    if (!im) return;
    const w = cw * (widthRatio || 0.5), h = w * im.naturalHeight / im.naturalWidth;
    ctx.save();
    ctx.globalAlpha = alpha || 0.1;
    ctx.globalCompositeOperation = 'multiply';
    ctx.drawImage(im, (cw - w) / 2, (cy != null ? cy : ch / 2) - h / 2, w, h);
    ctx.restore();
  }

  function toBlob(canvas) { return new Promise((r) => canvas.toBlob(r, 'image/png')); }

  async function download(canvas, name) {
    const blob = await toBlob(canvas);
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = name;
    document.body.appendChild(a);
    a.click();
    setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
  }

  async function copy(canvas) {
    const blob = await toBlob(canvas);
    await navigator.clipboard.write([new ClipboardItem({ 'image/png': blob })]);
  }

  window.DigestImage = { draw, download, copy, watermark };
})();
