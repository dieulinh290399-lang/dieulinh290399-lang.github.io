/* Diệu Linh Tài Chính — trang tĩnh, không cần máy chủ riêng.
   Dữ liệu trong thư mục data/:
   - news.json      tin tức (tự cập nhật mỗi 30 phút, đã chấm điểm quan trọng)
   - diem-tin.json  Điểm tin sáng (tự soạn, chốt lúc 7h mỗi ngày)
   - thi-truong.json, vi-mo.json, hang-hoa.json, bai-viet.json */
(function () {
  'use strict';

  const app = document.getElementById('app');
  const TZ = 'Asia/Ho_Chi_Minh';
  const CATS = {
    'the-gioi': 'Thế giới',
    'trong-nuoc': 'Trong nước',
    'doanh-nghiep': 'Doanh nghiệp'
  };
  const NEWS_REFRESH_MS = 5 * 60 * 1000;
  const cache = {};
  const newsState = { cat: 'all', q: '', source: 'all', limit: 60 };
  let refreshTimer = null;

  // ---------- tiện ích ----------
  // Sao chép chữ: thử cách mới của trình duyệt, không được thì dùng cách cũ (chọn chữ rồi copy),
  // vì nhiều trình duyệt (trình duyệt trong Zalo, khung xem trong ứng dụng, Safari cũ) chặn cách mới.
  async function copyText(text) {
    try {
      if (navigator.clipboard && window.isSecureContext) { await navigator.clipboard.writeText(text); return true; }
    } catch (e) { /* chuyển sang cách cũ */ }
    const ta = document.createElement('textarea');
    ta.value = text; ta.setAttribute('readonly', '');
    ta.style.cssText = 'position:fixed;top:0;left:0;width:1px;height:1px;opacity:0;';
    document.body.appendChild(ta);
    ta.focus(); ta.select(); ta.setSelectionRange(0, text.length);
    let ok = false;
    try { ok = document.execCommand('copy'); } catch (e) { ok = false; }
    ta.remove();
    return ok;
  }
  const esc = (s) => String(s == null ? '' : s)
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;').replace(/'/g, '&#39;');

  // ---------- Đăng nhập Google qua Supabase, duyệt thành viên ----------
  const SB_URL = 'https://mevspwhlqaammatdcicx.supabase.co';
  const SB_KEY = 'sb_publishable_-VYfbapUo4rEhz9IHvJFOQ_k2oAgyMY';   // khoá công khai, không phải bí mật
  const SESSION_KEY = 'dl-sb-session';
  // Số liệu bị khoá: lấy từ Supabase, chỉ thành viên đã duyệt đọc được
  const isProtectedData = (name) => name === 'vi-mo' || name.startsWith('vi-mo/') || name === 'gia-cp';
  // Trang chỉ dành cho thành viên đã duyệt
  const LOCKED_ROUTES = { 'vi-mo': 'Vĩ mô', 'hang-hoa': 'Hàng hóa', 'danh-muc': 'Danh mục' };
  const auth = { session: null, member: null, ready: null };
  const jwtPayload = (t) => { try { return JSON.parse(atob(t.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))); } catch (e) { return {}; } };
  function readSession() { try { return JSON.parse(localStorage.getItem(SESSION_KEY)); } catch (e) { return null; } }
  function saveSession(s) { auth.session = s; if (s) localStorage.setItem(SESSION_KEY, JSON.stringify(s)); else localStorage.removeItem(SESSION_KEY); }
  function sessionFrom(o) {
    const p = jwtPayload(o.access_token);
    return { access_token: o.access_token, refresh_token: o.refresh_token, expires_at: Number(o.expires_at) || (p.exp || 0),
      user: { id: p.sub, email: p.email || (p.user_metadata || {}).email || '', name: (p.user_metadata || {}).full_name || '', avatar: (p.user_metadata || {}).avatar_url || '' } };
  }
  async function sbRefresh() {
    const s = auth.session; if (!s) return null;
    if (s.expires_at * 1000 > Date.now() + 60000) return s;
    try {
      const r = await fetch(SB_URL + '/auth/v1/token?grant_type=refresh_token', { method: 'POST', headers: { apikey: SB_KEY, 'Content-Type': 'application/json' }, body: JSON.stringify({ refresh_token: s.refresh_token }) });
      if (!r.ok) throw new Error('refresh');
      saveSession(sessionFrom(await r.json()));
    } catch (e) { saveSession(null); }
    return auth.session;
  }
  async function sbFetch(path, opts) {
    await sbRefresh();
    const h = Object.assign({ apikey: SB_KEY }, (opts && opts.headers) || {});
    if (auth.session) h.Authorization = 'Bearer ' + auth.session.access_token;
    return fetch(SB_URL + path, Object.assign({}, opts, { headers: h }));
  }
  function signIn() {
    lsSet('dl-return', location.hash || '#/');
    location.href = SB_URL + '/auth/v1/authorize?provider=google&redirect_to=' + encodeURIComponent(location.origin + location.pathname);
  }
  async function signOut() {
    try { await sbFetch('/auth/v1/logout', { method: 'POST' }); } catch (e) { /* bỏ qua */ }
    saveSession(null); auth.member = null; Object.keys(cache).forEach((k) => { if (isProtectedData(k)) delete cache[k]; });
    applyAuthUI(); router();
  }
  async function loadMember() {
    auth.member = null;
    if (!auth.session) return null;
    try {
      const r = await sbFetch('/rest/v1/members?select=*&user_id=eq.' + encodeURIComponent(auth.session.user.id));
      if (r.ok) { const rows = await r.json(); auth.member = rows[0] || null; }
    } catch (e) { /* mạng lỗi */ }
    return auth.member;
  }
  const isApproved = () => !!(auth.member && auth.member.status === 'approved');
  const isAdmin = () => !!(auth.member && auth.member.role === 'admin' && auth.member.status === 'approved');
  // Nhận phiên đăng nhập Google trả về (#access_token=...) rồi quay lại trang đang xem
  async function initAuth() {
    const h = location.hash;
    if (/access_token=/.test(h)) {
      const q = new URLSearchParams(h.replace(/^#/, ''));
      const exp = Math.floor(Date.now() / 1000) + Number(q.get('expires_in') || 3600);
      saveSession(sessionFrom({ access_token: q.get('access_token'), refresh_token: q.get('refresh_token'), expires_at: exp }));
      history.replaceState(null, '', location.pathname + (lsGet('dl-return') || '#/'));
    } else if (/error_description=/.test(h)) {
      const q = new URLSearchParams(h.replace(/^#/, ''));
      history.replaceState(null, '', location.pathname + (lsGet('dl-return') || '#/'));
      setTimeout(() => toast('Đăng nhập chưa thành công: ' + (q.get('error_description') || '')), 300);
    } else auth.session = readSession();
    await loadMember();
    applyAuthUI();
  }
  // Nút đăng nhập ở thanh trên + ẩn/hiện công cụ của quản trị
  function applyAuthUI() {
    document.body.classList.toggle('is-admin', isAdmin());
    document.body.classList.toggle('is-member', isApproved());
    let box = document.getElementById('authBox');
    if (!box) {
      box = document.createElement('div'); box.id = 'authBox'; box.className = 'auth-box';
      document.querySelector('.topbar-inner').appendChild(box);
    }
    if (!auth.session) { box.innerHTML = '<button class="btn btn-primary auth-btn" id="authIn">Đăng nhập</button>'; document.getElementById('authIn').onclick = signIn; return; }
    const u = auth.session.user, st = auth.member ? auth.member.status : 'pending';
    const badge = isAdmin() ? 'Quản trị' : st === 'approved' ? 'Thành viên' : st === 'rejected' ? 'Chưa được duyệt' : 'Chờ duyệt';
    box.innerHTML = `<button class="auth-me" id="authMe" aria-haspopup="true">${u.avatar ? `<img src="${esc(u.avatar)}" alt="" referrerpolicy="no-referrer">` : '<span class="auth-ava">' + esc((u.name || u.email || '?').slice(0, 1).toUpperCase()) + '</span>'}<span class="auth-st ${esc(st)}">${badge}</span></button>
      <div class="auth-menu" id="authMenu" hidden><div class="auth-mail">${esc(u.email)}</div>${isAdmin() ? '<a href="#/thanh-vien">Duyệt thành viên</a>' : ''}<button id="authOut">Đăng xuất</button></div>`;
    document.getElementById('authMe').onclick = (e) => { e.stopPropagation(); const m = document.getElementById('authMenu'); m.hidden = !m.hidden; };
    document.getElementById('authOut').onclick = signOut;
    document.addEventListener('click', () => { const m = document.getElementById('authMenu'); if (m) m.hidden = true; });
  }
  // Màn hình khoá cho trang dành riêng thành viên
  function renderLocked(title) {
    setTitle(title);
    const st = auth.session ? (auth.member ? auth.member.status : 'pending') : 'guest';
    const msg = {
      guest: ['Trang dành cho thành viên', 'Đăng nhập bằng tài khoản Google để gửi yêu cầu xem. Sau khi được duyệt, bạn xem được các mục Vĩ mô, Hàng hóa, Danh mục.'],
      pending: ['Đang chờ duyệt', 'Tài khoản ' + esc(auth.session ? auth.session.user.email : '') + ' đã gửi yêu cầu. Khi được chấp nhận, bạn tải lại trang là xem được.'],
      rejected: ['Chưa được cấp quyền', 'Tài khoản ' + esc(auth.session ? auth.session.user.email : '') + ' chưa được duyệt xem mục này. Liên hệ Diệu Linh (ID MBS: B225) nếu cần hỗ trợ.']
    }[st];
    app.innerHTML = `<section class="card locked">
      <div class="locked-icon" aria-hidden="true">🔒</div>
      <h1>${msg[0]}</h1><p>${msg[1]}</p>
      ${st === 'guest' ? '<button class="btn btn-primary" id="lkIn"><span class="g-logo">G</span> Đăng nhập với Google</button>' : st === 'pending' ? '<button class="btn btn-outline" id="lkReload">Kiểm tra lại</button>' : ''}
      <p class="muted" style="font-size:12.5px;margin-top:14px">Mục ${esc(title)} chỉ hiển thị cho thành viên đã được duyệt.</p>
    </section>`;
    const b = document.getElementById('lkIn'); if (b) b.onclick = signIn;
    const rl = document.getElementById('lkReload'); if (rl) rl.onclick = async () => { await loadMember(); applyAuthUI(); router(); };
  }

  async function load(name, fresh) {
    if (!fresh && cache[name]) return cache[name];
    if (isProtectedData(name)) {
      if (!isApproved()) throw new Error('Mục này dành cho thành viên đã được duyệt');
      const r = await sbFetch('/rest/v1/data_files?select=content&name=eq.' + encodeURIComponent(name));
      if (!r.ok) throw new Error('Không tải được ' + name);
      const rows = await r.json();
      if (!rows.length) throw new Error('Chưa có dữ liệu ' + name);
      cache[name] = rows[0].content;
      return cache[name];
    }
    const url = 'data/' + name + '.json' + (fresh ? '?t=' + Date.now() : '');
    const res = await fetch(url, { cache: fresh ? 'no-store' : 'default' });
    if (!res.ok) throw new Error('Không tải được ' + name);
    cache[name] = await res.json();
    return cache[name];
  }

  const fmtTime = (iso) => new Intl.DateTimeFormat('vi-VN', { timeZone: TZ, hour: '2-digit', minute: '2-digit', hour12: false }).format(new Date(iso));
  const dayKey = (iso) => new Intl.DateTimeFormat('en-CA', { timeZone: TZ }).format(new Date(iso));
  const fmtDay = (iso) => {
    const k = dayKey(iso);
    const today = dayKey(new Date().toISOString());
    const y = dayKey(new Date(Date.now() - 864e5).toISOString());
    const label = new Intl.DateTimeFormat('vi-VN', { timeZone: TZ, weekday: 'long', day: '2-digit', month: '2-digit', year: 'numeric' }).format(new Date(iso));
    if (k === today) return 'Hôm nay · ' + label;
    if (k === y) return 'Hôm qua · ' + label;
    return label;
  };
  const fmtDateShort = (ymd) => { const [y, m, d] = ymd.split('-'); return d + '/' + m + '/' + y; };
  const ddmm = (ymd) => { const [, m, d] = ymd.split('-'); return d + '/' + m; };
  const addDays = (ymd, n) => { const [y, m, d] = ymd.split('-').map(Number); return new Date(Date.UTC(y, m - 1, d + n)).toISOString().slice(0, 10); };
  const ago = (iso) => {
    const m = Math.round((Date.now() - new Date(iso).getTime()) / 60000);
    if (m < 1) return 'vừa xong';
    if (m < 60) return m + ' phút trước';
    const h = Math.round(m / 60);
    if (h < 24) return h + ' giờ trước';
    return Math.round(h / 24) + ' ngày trước';
  };
  const fmtNum = (v, d) => Number(v).toLocaleString('vi-VN', { minimumFractionDigits: d || 0, maximumFractionDigits: d || 0 });
  const signed = (v, d) => (v > 0 ? '+' : '') + fmtNum(v, d);
  const cls = (v) => (v > 0 ? 'up' : v < 0 ? 'down' : 'flat');
  const norm = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/đ/g, 'd');

  // Điểm quan trọng (score, important, alsoIn, dup) đã được tính sẵn trong scripts/fetch_news.ps1
  function prepNews(data) {
    if (data._prep) return data;
    data.items.forEach((n) => { n._t = new Date(n.date).getTime(); n.alsoIn = n.alsoIn || []; n.tickers = n.tickers || []; if (n.category === 'vi-mo' || n.category === 'thi-truong') { n.feed = n.feed || n.category; n.category = 'trong-nuoc'; } });
    data._prep = true;
    return data;
  }
  const isImportant = (n) => n.important === true;
  async function loadNews(fresh) { return prepNews(await load('news', fresh)); }

  function toast(msg) {
    const t = document.createElement('div');
    t.className = 'toast';
    t.textContent = msg;
    document.body.appendChild(t);
    setTimeout(() => t.remove(), 2200);
  }

  function setTitle(t) { document.title = (t ? t + ' — ' : '') + 'Diệu Linh Tài Chính'; }

  // ---------- router ----------
  const routes = {
    '': renderHome,
    'tin-tuc': renderNews,
    'thi-truong': renderMarket,
    'diem-tin': renderBulletins,
    'anh-tin': renderDigest,
    'vi-mo': (args) => renderIndicators('vi-mo', args),
    'hang-hoa': (args) => renderCommodities(args),
    'danh-muc': renderPortfolio,
    'bao-cao': renderReports,
    'thanh-vien': renderMembers,
    'bai-viet': renderPosts
  };

  async function router() {
    clearInterval(refreshTimer);
    app.classList.remove("wrap-wide");
    const parts = location.hash.replace(/^#\/?/, '').split('/');
    const key = parts[0] || '';
    const navKey = key === 'anh-tin' ? 'diem-tin' : key;
    document.querySelectorAll('.nav a').forEach((a) => a.classList.toggle('active', a.dataset.route === navKey));
    document.querySelector('.nav').classList.remove('open');
    const fn = routes[key];
    try {
      if (!fn) { app.innerHTML = '<div class="empty">Không tìm thấy trang. <a href="#/">Về trang chủ</a></div>'; return; }
      if (auth.ready) await auth.ready;
      if (LOCKED_ROUTES[key] && !isApproved()) { renderLocked(LOCKED_ROUTES[key]); return; }
      if ((key === 'thanh-vien' || key === 'anh-tin') && !isAdmin()) { renderLocked(key === 'anh-tin' ? 'Chỉnh ảnh điểm tin' : 'Duyệt thành viên'); return; }
      await fn(parts.slice(1));
    } catch (e) {
      console.error(e);
      app.innerHTML = '<div class="empty">Có lỗi khi tải dữ liệu: ' + esc(e.message) + '</div>';
    }
    window.scrollTo(0, 0);
  }

  // ---------- trang chủ ----------
  async function renderHome() {
    setTitle('');
    const [news, bul, macro, com, posts] = await Promise.all([
      loadNews(), load('diem-tin'), load('vi-mo').catch(() => ({ items: [] })), load('hang-hoa'), load('bai-viet')
    ]);
    const imp = news.items.filter(isImportant);
    // Mỗi nguồn tối đa `per` tin để các báo không lấn át nhau
    const diverse = (list, n, per) => {
      const used = {};
      return list.filter((x) => { used[x.source] = (used[x.source] || 0) + 1; return used[x.source] <= per; }).slice(0, n);
    };
    const latest = diverse(imp, 5, 2);
    const byCat = (c) => diverse(imp.filter((n) => n.category === c), 5, 2);
    const b = bul.items[0];
    const keyStats = []
      .concat(macro.items.filter((i) => i.key).slice(0, 3))
      .concat(['vang-sjc-ban', 'brent', 'heo-hoi'].map((id) => (com.items || []).find((i) => i.id === id)).filter(Boolean)
        .map((i) => ({ id: i.id, name: i.name, unit: i.unit, decimals: i.decimals, changeType: 'pct', history: i.history.slice(-24).map((p) => ({ t: ddmm(p.d), v: p.v })) })));

    app.innerHTML = `
      <section class="hero">
        <div>
          <div class="eyebrow">Tin tức · Dữ liệu · Góc nhìn</div>
          <h1>Theo dõi thị trường chứng khoán mỗi ngày, gọn trong một trang</h1>
          <p>Tin tức tài chính trong nước và quốc tế cập nhật liên tục, điểm tin sáng trước giờ giao dịch, diễn biến thị trường, số liệu vĩ mô và giá hàng hóa.</p>
          <a class="btn btn-light" href="#/diem-tin">Điểm tin sáng</a>
          <a class="btn btn-ghost" href="#/thi-truong">Cập nhật thị trường</a>
        </div>
        <div class="hero-ticker">
          <h3>Vừa cập nhật</h3>
          ${latest.map((n) => `<a href="${esc(n.link)}" target="_blank" rel="noopener">${esc(n.title)}<span>${esc(n.source)} · ${ago(n.date)}</span></a>`).join('')}
        </div>
      </section>

      ${b ? `
      <h2 class="section">Điểm tin sáng ${ddmm(b.date)}${b.draft ? ' <span class="badge-src">đang cập nhật</span>' : ''} <a href="#/diem-tin/${b.date}">Đọc đầy đủ →</a></h2>
      <div class="grid grid-2">
        <div class="card col-card">
          ${b.sections.map((s) => `
            <h3 class="cat-${s.key === 'trong-nuoc' ? 'vi-mo' : esc(s.key)}">${esc(s.title)}</h3>
            <div class="mini-news" style="margin-bottom:14px">
              ${s.items.slice(0, 3).map((it) => `<a href="${esc(it.link)}" target="_blank" rel="noopener"><div class="t" style="font-weight:500">${bulletItemHTML(it)}</div></a>`).join('') || '<p class="muted">Chưa có tin.</p>'}
            </div>`).join('')}
        </div>
        <a class="card admin-only" href="#/diem-tin/${b.date}" style="overflow:hidden;display:block;padding:10px;align-self:start"><canvas id="homeDigest" width="1920" height="1080" style="width:100%;height:auto;display:block;border-radius:8px"></canvas></a>
      </div>` : ''}

      <h2 class="section">Số liệu đáng chú ý <a href="#/vi-mo">Vĩ mô →</a></h2>
      ${com.sample ? '<div class="notice">Giá <b>hàng hóa</b> đang là dữ liệu minh hoạ. Số liệu vĩ mô lấy từ <a href="https://dulieukinhte.com" target="_blank" rel="noopener">Dữ Liệu Kinh Tế</a>.</div>' : ''}
      <div class="strip">${keyStats.map((i) => tileHTML(i, false)).join('')}</div>

      <h2 class="section">Tin tức theo mục <a href="#/tin-tuc">Tất cả tin →</a></h2>
      <div class="grid grid-3">
        ${Object.keys(CATS).map((c) => `
          <div class="card col-card">
            <h3 class="cat-${c}">${CATS[c]}</h3>
            <div class="mini-news">
              ${byCat(c).map((n) => `<a href="${esc(n.link)}" target="_blank" rel="noopener"><div class="t">${esc(n.title)}</div><div class="m">${esc(n.source)} · ${ago(n.date)}</div></a>`).join('') || '<p class="muted">Chưa có tin.</p>'}
            </div>
          </div>`).join('')}
      </div>

      <h2 class="section">Bài viết mới <a href="#/bai-viet">Tất cả →</a></h2>
      <div class="grid grid-3">${posts.items.slice(0, 3).map(postCardHTML).join('')}</div>
    `;
    if (b) {
      const st = digestState(b, news);
      await DigestImage.draw(document.getElementById('homeDigest'), digestPayload(st, digestWindow(b.date)));
    }
  }

  // ---------- tin tức ----------
  // ---------- Lịch chia cổ tức, phát hành thêm theo tuần (data/co-tuc.json, nguồn Vietstock) ----------
  async function drawDividendCalendar() {
    const box = document.getElementById('divCal');
    if (!box) return;
    let data;
    try { data = await load('co-tuc', true); } catch (e) { box.remove(); return; }
    const weeks = Object.values(data.weeks || {}).sort((a, b) => a.from.localeCompare(b.from));
    if (!weeks.length) { box.remove(); return; }
    const today = dayKey(new Date().toISOString());
    // Mặc định: tuần đang diễn ra; nếu cuối tuần thì tuần sắp tới; không có thì tuần gần nhất
    let idx = weeks.findIndex((w) => today >= w.from && today <= w.to);
    if (idx < 0) idx = weeks.findIndex((w) => w.from > today);
    if (idx < 0) idx = weeks.length - 1;
    const dmy = (d) => (d ? `${Number(d.slice(8, 10))}/${Number(d.slice(5, 7))}/${d.slice(0, 4)}` : '');
    const draw = () => {
      const w = weeks[idx];
      box.innerHTML = `
        <div class="dc-head">
          <div><h2>Lịch chia cổ tức, phát hành thêm</h2>
            <div class="muted dc-sub">Tuần ${dmy(w.from)} – ${dmy(w.to)} (thứ 2 – thứ ${new Date(w.to + 'T00:00:00Z').getUTCDay() + 1}) · ${w.rows.length} sự kiện</div></div>
          <div class="dc-nav">
            <button class="btn btn-outline pf-sm" id="dcPrev" ${idx === 0 ? 'disabled' : ''}>‹ Tuần trước</button>
            <button class="btn btn-outline pf-sm" id="dcNext" ${idx === weeks.length - 1 ? 'disabled' : ''}>Tuần sau ›</button>
            <button class="btn btn-primary pf-sm admin-only" id="dcCopy">Sao chép bảng</button>
          </div>
        </div>
        <div class="table-wrap"><table class="dc-table">
          <thead><tr><th>Mã CK</th><th>Ngày GDKHQ</th><th>Ngày thực hiện</th><th>Nội dung sự kiện</th></tr></thead>
          <tbody>${w.rows.map((r) => `<tr class="k-${r.kind}"><td class="dc-sym">${esc(r.sym)}</td><td>${dmy(r.ex)}</td><td>${dmy(r.pay)}</td><td>${esc(r.text)}</td></tr>`).join('')}</tbody>
        </table></div>
        <div class="src-note">Nguồn: Vietstock (bài <a href="${esc(w.link)}" target="_blank" rel="noopener">${esc(w.title)}</a>). Ngày GDKHQ: ngày giao dịch không hưởng quyền.</div>`;
      document.getElementById('dcPrev').addEventListener('click', () => { if (idx > 0) { idx--; draw(); } });
      document.getElementById('dcNext').addEventListener('click', () => { if (idx < weeks.length - 1) { idx++; draw(); } });
      document.getElementById('dcCopy').addEventListener('click', async () => {
        const txt = `LỊCH CHIA CỔ TỨC, PHÁT HÀNH THÊM TUẦN ${dmy(w.from)} - ${dmy(w.to)}\n` + w.rows.map((r) => `* ${r.sym} (GDKHQ ${dmy(r.ex)}${r.pay ? ', thực hiện ' + dmy(r.pay) : ''}): ${r.text}`).join('\n');
        toast(await copyText(txt) ? 'Đã sao chép lịch tuần này' : 'Trình duyệt chặn sao chép');
      });
    };
    draw();
  }

  async function renderNews() {
    setTitle('Tin tức thị trường');
    await loadNews(true);
    app.innerHTML = `
      <div class="page-head">
        <div>
          <h1>Tin tức thị trường</h1>
          <p>Chỉ giữ tin quan trọng về chứng khoán, kinh tế tài chính, chính trị (lọc tự động từ CafeF, Vietstock, VnExpress, VnEconomy, Tuổi Trẻ, Báo Chính phủ, Investing). Bấm vào tiêu đề để đọc bài gốc.</p>
        </div>
        <div class="update-info"><span class="live-dot"></span><span id="upd"></span></div>
      </div>
      <section class="card div-cal" id="divCal"></section>
      <div class="news-layout">
        <div>
          <div class="toolbar">
            <div class="tabs" id="tabs"></div>
            <div class="search-row">
              <input class="search" id="q" type="search" placeholder="Tìm theo mã cổ phiếu hoặc từ khoá, ví dụ: HPG, lãi suất, Fed…" value="${esc(newsState.q)}">
              <select class="select" id="src" aria-label="Lọc theo nguồn"></select>
            </div>
          </div>
          <div id="list"></div>
        </div>
        <aside>
          <div class="card side-box">
            <h3>Mã được nhắc nhiều (24 giờ)</h3>
            <div class="tickers" id="hot"></div>
          </div>
          <div class="card side-box admin-only">
            <h3>Sao chép nhanh</h3>
            <p class="muted" style="margin:0 0 10px;font-size:14px">Lọc tin theo mục, rồi bấm để sao chép danh sách tiêu đề đang hiển thị (dán thẳng vào Zalo).</p>
            <button class="btn btn-outline" id="copyList">Sao chép tiêu đề</button>
          </div>
        </aside>
      </div>`;

    const q = document.getElementById('q');
    let t;
    q.addEventListener('input', () => { clearTimeout(t); t = setTimeout(() => { newsState.q = q.value; newsState.limit = 60; drawNews(); }, 150); });
    document.getElementById('src').addEventListener('change', (e) => { newsState.source = e.target.value; newsState.limit = 60; drawNews(); });
    document.getElementById('copyList').addEventListener('click', copyNewsList);
    drawNews();
    drawDividendCalendar();

    refreshTimer = setInterval(async () => {
      try { await loadNews(true); drawNews(); } catch (e) { /* thử lại lần sau */ }
    }, NEWS_REFRESH_MS);
  }

  function onTickerClick(e) {
    const b = e.target.closest('[data-ticker]');
    if (!b) return;
    e.preventDefault();
    const q = document.getElementById('q');
    newsState.q = b.dataset.ticker;
    newsState.limit = 60;
    if (!q) { location.hash = '#/tin-tuc'; return; }
    q.value = newsState.q;
    drawNews();
    q.scrollIntoView({ block: 'nearest' });
  }

  function filteredNews() {
    const data = cache.news;
    const nq = norm(newsState.q.trim());
    return data.items.filter((n) => {
      if (!isImportant(n)) return false;
      if (newsState.cat !== 'all' && n.category !== newsState.cat) return false;
      if (newsState.source !== 'all' && n.source !== newsState.source) return false;
      if (nq) {
        const isCode = /^[a-z0-9]{3}$/.test(nq);
        const hay = norm(n.title + ' ' + n.summary);
        if (isCode) {
          if (!n.tickers.map(norm).includes(nq) && !new RegExp('\\b' + nq + '\\b').test(hay)) return false;
        } else if (!hay.includes(nq)) return false;
      }
      return true;
    });
  }

  function drawNews() {
    const data = prepNews(cache.news);
    const upd = document.getElementById('upd');
    if (!upd) return;
    upd.textContent = 'Cập nhật ' + fmtTime(data.updated) + ' · ' + fmtDateShort(dayKey(data.updated)) + ' (' + ago(data.updated) + ')';

    const base = data.items.filter((n) => isImportant(n) && (newsState.source === 'all' || n.source === newsState.source));
    const counts = { all: base.length };
    Object.keys(CATS).forEach((c) => { counts[c] = base.filter((n) => n.category === c).length; });
    const tabs = document.getElementById('tabs');
    tabs.innerHTML = [['all', 'Tất cả']].concat(Object.entries(CATS)).map(([k, v]) =>
      `<button class="tab ${newsState.cat === k ? 'active' : ''}" data-cat="${k}">${v}<span class="n">${counts[k]}</span></button>`).join('');
    tabs.querySelectorAll('.tab').forEach((b) => b.addEventListener('click', () => { newsState.cat = b.dataset.cat; newsState.limit = 60; drawNews(); }));

    const src = document.getElementById('src');
    const sources = [...new Set(data.items.map((n) => n.source))].sort();
    src.innerHTML = '<option value="all">Tất cả nguồn</option>' + sources.map((s) => `<option ${s === newsState.source ? 'selected' : ''}>${esc(s)}</option>`).join('');

    const since = Date.now() - 864e5;
    const freq = {};
    data.items.filter((n) => n._t > since).forEach((n) => n.tickers.forEach((t) => { freq[t] = (freq[t] || 0) + 1; }));
    const hot = Object.entries(freq).sort((a, b) => b[1] - a[1]).slice(0, 18);
    document.getElementById('hot').innerHTML = hot.length
      ? hot.map(([t, c]) => `<button class="ticker" data-ticker="${esc(t)}" title="${c} tin">${esc(t)} <span style="opacity:.6;font-weight:500">${c}</span></button>`).join('')
      : '<span class="muted">Chưa có dữ liệu.</span>';

    const items = filteredNews();
    const shown = items.slice(0, newsState.limit);
    const list = document.getElementById('list');
    if (!shown.length) { list.innerHTML = '<div class="empty">Không có tin phù hợp. Thử từ khoá khác hoặc chọn "Tất cả".</div>'; return; }
    let html = '';
    let cur = null;
    shown.forEach((n) => {
      const k = dayKey(n.date);
      if (k !== cur) {
        if (cur) html += '</div>';
        html += `<div class="day-label">${esc(fmtDay(n.date))}</div><div class="news-list">`;
        cur = k;
      }
      html += newsItemHTML(n);
    });
    html += '</div>';
    if (items.length > shown.length) html += `<button class="btn btn-outline more" id="more">Xem thêm (${items.length - shown.length} tin)</button>`;
    list.innerHTML = html;
    const more = document.getElementById('more');
    if (more) more.addEventListener('click', () => { newsState.limit += 60; drawNews(); });
  }

  function newsItemHTML(n) {
    return `
      <article class="news-item">
        <div class="news-time">${fmtTime(n.date)}</div>
        <div>
          <div class="news-meta"><span class="cat cat-${esc(n.category)}">${esc(CATS[n.category] || '')}</span><span class="news-source">${esc(n.source)}</span>${n.alsoIn.length ? `<span class="badge-src" title="Cùng đưa tin: ${esc(n.alsoIn.join(', '))}">+${n.alsoIn.length} báo cùng đưa</span>` : ''}</div>
          <a class="news-title" href="${esc(n.link)}" target="_blank" rel="noopener">${esc(n.title)}</a>
          ${n.summary ? `<p class="news-summary">${esc(n.summary)}</p>` : ''}
          ${n.tickers.length ? `<div class="tickers">${n.tickers.map((t) => `<button class="ticker" data-ticker="${esc(t)}">${esc(t)}</button>`).join('')}</div>` : ''}
        </div>
        ${n.image ? `<img class="news-thumb" src="${esc(n.image)}" alt="" loading="lazy" referrerpolicy="no-referrer" onerror="this.style.visibility='hidden'">` : '<span></span>'}
      </article>`;
  }

  async function copyNewsList() {
    const items = filteredNews().slice(0, newsState.limit);
    const text = items.map((n) => '* ' + n.title).join('\n');
    toast(await copyText(text) ? 'Đã sao chép ' + items.length + ' tiêu đề' : 'Trình duyệt chặn sao chép');
  }

  // ---------- cập nhật thị trường ----------
  function flowBarsSVG(hist) {
    const W = 560, H = 210, pl = 46, pr = 8, pt = 10, pb = 26;
    const maxAbs = Math.max(1, ...hist.map((p) => Math.abs(p.v)));
    const zero = pt + (H - pt - pb) / 2;
    const scale = (H - pt - pb) / 2 / maxAbs;
    const bw = (W - pl - pr) / hist.length;
    return `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Giá trị mua bán ròng 10 phiên">
      <line x1="${pl}" x2="${W - pr}" y1="${zero}" y2="${zero}" stroke="#c9d6cd"/>
      <text x="${pl - 6}" y="${pt + 8}" text-anchor="end">${fmtNum(maxAbs)}</text>
      <text x="${pl - 6}" y="${zero + 4}" text-anchor="end">0</text>
      <text x="${pl - 6}" y="${H - pb}" text-anchor="end">-${fmtNum(maxAbs)}</text>
      ${hist.map((p, k) => {
        const h = Math.abs(p.v) * scale;
        const x = pl + k * bw + bw * 0.18;
        const y = p.v >= 0 ? zero - h : zero;
        return `<rect x="${x.toFixed(1)}" y="${y.toFixed(1)}" width="${(bw * 0.64).toFixed(1)}" height="${Math.max(h, 1.5).toFixed(1)}" rx="3" fill="${p.v >= 0 ? 'var(--up)' : 'var(--down)'}"><title>${esc(p.t)}: ${signed(p.v)} tỷ</title></rect>
          <text x="${(pl + k * bw + bw / 2).toFixed(1)}" y="${H - 8}" text-anchor="middle">${esc(p.t)}</text>`;
      }).join('')}
    </svg>`;
  }

  // 3 mã kéo và 3 mã đè VN-Index, cột theo số điểm đóng góp
  function contribSVG(up, down) {
    const items = [...up.slice(0, 3), ...down.slice(0, 3).reverse()];
    const W = 560, H = 220, pl = 10, pr = 10, pt = 26, pb = 30;
    // Đường 0 đặt theo tỷ lệ bên tăng / bên giảm để cột lớn nhất dùng hết chiều cao
    const maxUp = Math.max(0, ...items.map((p) => p.v)), maxDn = Math.max(0, ...items.map((p) => -p.v));
    const range = Math.max(0.01, maxUp + maxDn);
    const scale = (H - pt - pb) / range;
    const zero = pt + maxUp * scale;
    const bw = (W - pl - pr) / items.length;
    return `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Mã kéo và đè VN-Index (điểm)">
      <line x1="${pl}" x2="${W - pr}" y1="${zero}" y2="${zero}" stroke="#c9d6cd"/>
      ${items.map((p, k) => {
        const h = Math.max(Math.abs(p.v) * scale, 2);
        const x = pl + k * bw + bw * 0.2, cx = pl + k * bw + bw / 2;
        const y = p.v >= 0 ? zero - h : zero;
        const col = p.v >= 0 ? 'var(--up)' : 'var(--down)';
        const lab = p.v >= 0 ? y - 7 : y + h + 15;
        const code = p.v >= 0 ? zero + 18 : zero - 8;
        return `<rect x="${x.toFixed(1)}" y="${y.toFixed(1)}" width="${(bw * 0.6).toFixed(1)}" height="${h.toFixed(1)}" rx="4" fill="${col}"><title>${esc(p.code)}: ${signed(p.v, 2)} điểm</title></rect>
          <text x="${cx.toFixed(1)}" y="${lab.toFixed(1)}" text-anchor="middle" style="font-weight:700;fill:${col}">${signed(p.v, 2)}</text>
          <text x="${cx.toFixed(1)}" y="${code.toFixed(1)}" text-anchor="middle" style="font-weight:700;font-size:13px;fill:#1f2d24">${esc(p.code)}</text>`;
      }).join('')}
    </svg>`;
  }

  // ---------- đoạn cập nhật thị trường gửi Zalo ----------
  const lsGet = (k) => { try { return JSON.parse(localStorage.getItem(k)); } catch (e) { return null; } };
  const lsSet = (k, v) => { try { localStorage.setItem(k, JSON.stringify(v)); } catch (e) { /* bỏ qua */ } };
  const codesOf = (s) => String(s || '').toUpperCase().split(/[^A-Z0-9]+/).filter(Boolean).slice(0, 3);
  const joinVi = (a) => a.length <= 1 ? (a[0] || '') : a.slice(0, -1).join(', ') + ' và ' + a[a.length - 1];
  const capName = (n) => String(n).replace(/^(Large|Mid|Small)cap$/i, '$1 Cap');

  // Tự doanh: tổng từ SSI; nếu bài CafeF của phiên đã có (data/tu-doanh.json) thì dùng tổng và top mã của bài đó.
  let propAuto = null;
  function propAutoFor(m) {
    const s = propAuto && propAuto.sessions;
    return s ? (s[m.date] || s[m.prop.date] || null) : null;
  }
  function propWithManual(m) {
    const p = Object.assign({}, m.prop);
    const a = propAutoFor(m);
    if (a) {
      if (a.date !== p.date) {
        p.date = a.date; p.buy = null; p.sell = null;
        if (a.net != null) {
          p.net = a.net;
          const h = (m.prop.history || []).filter((x) => x.date < a.date);
          p.history = [...h, { date: a.date, t: ddmm(a.date), v: a.net }].slice(-10);
        }
      }
      p.topBuy = (a.topBuy || []).slice(0, 3); p.topSell = (a.topSell || []).slice(0, 3);
      p.auto = { source: a.source || 'CafeF', link: a.link };
    }
    // Số tự doanh theo mã bạn dán vào (từ SSStock), lưu trên trình duyệt theo ngày phiên: ưu tiên hơn số tự lấy
    const man = lsGet('td-paste-' + m.date);
    if (man && ((man.buy || []).length || (man.sell || []).length)) {
      p.topBuy = (man.buy || []).slice(0, 3); p.topSell = (man.sell || []).slice(0, 3);
      if (p.date !== m.date && man.net != null) { p.date = m.date; p.net = man.net; p.buy = null; p.sell = null; }
      p.auto = { source: 'SSStock (nhập tay)', link: '' };
      p.pasted = true;
    }
    return p;
  }
  // Đọc chuỗi dán: "GEX 305, NT2 5.03, HDB 3.91 / MWG -202, FRT -188, TCB -91.2" (có thể kèm "Tổng -293")
  function parsePropPaste(txt) {
    const s = String(txt || '').replace(/−/g, '-');
    const [left, right] = s.includes('/') ? s.split('/') : [s, ''];
    const read = (part, side) => {
      const out = [];
      const rx = /([A-Za-z][A-Za-z0-9]{2,9})\s*[:=]?\s*([+-]?\d+(?:[.,]\d+)*)/g;
      let mm;
      while ((mm = rx.exec(part))) {
        const code = mm[1].toUpperCase();
        if (/^(TONG|TỔNG|NET|RONG)$/i.test(code)) continue;
        let v = Number(mm[2].replace(/\.(?=\d{3}(\D|$))/g, '').replace(',', '.'));
        if (!isFinite(v)) continue;
        if (side === 'sell') v = -Math.abs(v);
        out.push({ code, v: Math.round(v * 100) / 100 });
      }
      return out;
    };
    const all = right ? read(left, 'auto').concat(read(right, 'sell')) : read(left, 'auto');
    const tm = s.match(/t[ổo]ng\s*[:=]?\s*([+-]?\d+(?:[.,]\d+)*)/i);
    const net = tm ? Number(tm[1].replace(/\.(?=\d{3}(\D|$))/g, '').replace(',', '.')) : null;
    const buy = all.filter((x) => x.v > 0).sort((a, b) => b.v - a.v);
    const sell = all.filter((x) => x.v < 0).sort((a, b) => a.v - b.v);
    return { buy, sell, net: isFinite(net) ? net : null };
  }

  function introSuggestion(m, main) {
    const pct = main.pct || 0, c = m.contributors || {}, b = m.breadth;
    const dir = pct >= 1 ? 'tăng mạnh' : pct > 0.3 ? 'tăng điểm' : pct > 0 ? 'tăng nhẹ' : pct === 0 ? 'đi ngang' : pct > -0.3 ? 'giảm nhẹ' : pct > -1 ? 'giảm điểm' : 'giảm mạnh';
    let s = 'Thị trường có phiên ' + dir;
    const top = pct < 0 ? (c.downPts || []).slice(0, 1) : (c.upPts || []).slice(0, 1);
    if (top.length) s += pct < 0 ? ', VN-Index chịu áp lực chủ yếu từ ' + top[0].code : ', VN-Index được nâng đỡ chủ yếu bởi ' + top[0].code;
    if (b) {
      const lean = b.up > b.down * 1.2 ? 'nghiêng về bên tăng' : b.down > b.up * 1.2 ? 'nghiêng về bên giảm' : 'khá cân bằng';
      s += '; độ rộng ' + lean + ' với ' + b.up + ' mã tăng và ' + b.down + ' mã giảm';
    }
    return s + '.';
  }

  function marketZaloText(m, main, others, intro, prop) {
    const L = m.liquidity || {}, c = m.contributors || {}, si = m.sectorImpact || {};
    const d = m.date.split('-').reverse().join('/');
    const lines = [];
    lines.push('[ID MBS: B225] - THỊ TRƯỜNG ' + d);
    lines.push((intro || '').trim() + ' Kết phiên:');
    lines.push('');
    lines.push('* VNIndex: ' + fmtNum(main.value, 2) + ' điểm, tương ứng ' + (main.change != null ? signed(main.change, 2) + '/ ' : '') + signed(main.pct, 2) + '%');
    lines.push('* ' + others.map((i) => capName(i.name) + ' (' + signed(i.pct, 2) + '%)').join('; '));
    lines.push('');
    const up = c.upPts || [], dn = c.downPts || [];
    if (up.length || dn.length) {
      const sum = (a) => a.reduce((t, p) => t + p.v, 0);
      let s = '';
      if (up.length) s += joinVi(up.map((p) => p.code)) + ' là nhóm cổ phiếu hỗ trợ VN-Index, đóng góp ' + signed(sum(up), 2) + ' điểm';
      if (dn.length) s += (s ? '; ở chiều ngược lại, ' : '') + joinVi(dn.map((p) => p.code)) + ' lấy đi ' + fmtNum(-sum(dn), 2) + ' điểm';
      lines.push(s + '.');
    }
    if (L.value != null) {
      const v = L.vsPrev;
      lines.push('⏩ Thanh khoản: ' + (v == null ? '' : v > 0 ? 'tăng với ' : v < 0 ? 'giảm với ' : 'đi ngang với ') + fmtNum(L.value) + ' tỷ đồng' + (v != null ? ' (' + signed(v, 0) + '%)' : '') + (L.putThrough != null ? ' (trong đó thỏa thuận: ' + fmtNum(L.putThrough) + ' tỷ đồng)' : ''));
    }
    const sec = (a) => joinVi(a.map((x) => x.name.charAt(0).toLowerCase() + x.name.slice(1) + ((x.codes || []).length ? ' (' + x.codes.join(', ') + ')' : '')));
    let secTxt = '';
    if ((si.up || []).length) secTxt += 'Nhóm ngành chính nâng đỡ thị trường hôm nay gồm ' + sec(si.up) + '. ';
    if ((si.down || []).length) secTxt += 'Ở chiều ngược lại, các ngành gây áp lực lên thị trường tập trung tại ' + sec(si.down) + '. ';
    const kn = m.foreign.net, td = prop.net;
    const act = (v) => (v >= 0 ? 'mua ròng' : 'bán ròng');
    const flowTxt = kn != null && td != null ? ((kn >= 0) === (td >= 0) ? 'Cả khối ngoại và tự doanh cùng ' + act(kn) + '.' : 'Khối ngoại ' + act(kn) + ' trong khi tự doanh ' + act(td) + '.') : '';
    lines.push('⏩ Biến động nhóm ngành:');
    lines.push(secTxt.trim());
    if (flowTxt) lines.push('⏩ ' + flowTxt);
    const flow = (title, f, note) => {
      lines.push('⭐ ' + title + ': ' + act(f.net) + ' ' + fmtNum(Math.abs(f.net)) + ' tỷ' + (note || ''));
      lines.push('');
      lines.push('* Mua ròng: ' + ((f.topBuy || []).map((x) => x.code).join(', ') || '…'));
      lines.push('* Bán ròng: ' + ((f.topSell || []).map((x) => x.code).join(', ') || '…'));
      lines.push('');
    };
    flow('Khối ngoại', m.foreign);
    flow('Tự doanh', prop, prop.date && prop.date !== m.date ? ' (số liệu phiên ' + ddmm(prop.date) + ')' : '');
    return lines.join('\n').trim();
  }

  function flowCardHTML(title, f, extra) {
    const row = (a, b) => `<tr><td><b>${esc(a ? a.code : '')}</b></td><td class="up num">${a && a.v != null ? signed(a.v) : ''}</td><td><b>${esc(b ? b.code : '')}</b></td><td class="down num">${b && b.v != null ? signed(b.v) : ''}</td></tr>`;
    const n = Math.max(f.topBuy.length, f.topSell.length);
    let rows = '';
    for (let i = 0; i < n; i++) rows += row(f.topBuy[i], f.topSell[i]);
    const hist = (f.history || []).slice(-10);
    const net = f.net != null ? f.net : null;
    return `<div class="card chart-card">
      <h3>${esc(title)} ${net != null ? `<span class="${cls(net)}" style="font-size:15px">${signed(net)} tỷ</span>` : ''}</h3>
      <div class="sub">Mua bán ròng ${hist.length > 1 ? hist.length + ' phiên gần nhất' : 'theo phiên'} (tỷ đồng)</div>
      ${hist.length ? `<div class="chart">${flowBarsSVG(hist)}</div>` : '<div class="muted" style="font-size:13px;margin:10px 0">Chưa có số liệu mua bán ròng theo phiên.</div>'}
      ${f.buy != null ? `<div class="muted" style="font-size:13px;margin-top:6px">Mua ${fmtNum(f.buy, 1)} tỷ · Bán ${fmtNum(f.sell, 1)} tỷ</div>` : ''}
      ${n ? `<table class="mtable"><thead><tr><th colspan="2">Mua ròng</th><th colspan="2">Bán ròng</th></tr></thead><tbody>${rows}</tbody></table>` : extra ? '' : '<div class="muted" style="font-size:13px;margin-top:8px">SSI không cung cấp top mua/bán ròng theo từng mã cho mục này.</div>'}
      ${extra || ''}
    </div>`;
  }

  function sectorListHTML(title, list, up) {
    const max = Math.max(...list.map((s) => Math.abs(s.pct)), 0.01);
    return `<div class="card chart-card">
      <h3>${esc(title)}</h3>
      <div class="sub">% thay đổi · thanh khoản (tỷ đồng)</div>
      <div class="sectors">
        ${list.map((s) => `<div class="sec-row">
          <span class="sec-name">${esc(s.name)}</span>
          <span class="sec-bar"><i style="width:${(Math.abs(s.pct) / max * 100).toFixed(0)}%;background:${up ? 'var(--up)' : 'var(--down)'}"></i></span>
          <span class="sec-pct ${cls(s.pct)}">${signed(s.pct, 2)}%</span>
          <span class="sec-val">${fmtNum(s.value, 1)}</span>
        </div>`).join('')}
      </div>
    </div>`;
  }

  async function renderMarket() {
    setTitle('Cập nhật thị trường');
    const [m, news, cs, td] = await Promise.all([load('thi-truong', true), loadNews(true), load('chi-so', true).catch(() => null), load('tu-doanh', true).catch(() => null)]);
    propAuto = td;
    const p0 = propWithManual(m);
    // Chỉ số lấy tự động từ Vietstock (data/chi-so.json); nếu chưa có thì dùng số nhập tay
    const auto = cs && cs.indices && cs.indices.length;
    const indices = auto ? cs.indices : m.indices;
    const main = indices.find((i) => i.code === 'VNIndex' || i.main) || indices[0];
    const others = indices.filter((i) => i !== main);
    const hist = auto ? (cs.history || []).filter((h) => h.values && h.values.VNIndex) : [];
    const srcBadge = (txt, isAuto) => `<span class="src-badge ${isAuto ? 'auto' : ''}">${esc(txt)}</span>`;
    const isSsi = m.source === 'SSI FastConnect';
    const manualTxt = (isSsi ? 'SSI' : m.source === 'Google Sheets' ? 'Google Sheets' : 'Nhập tay') + ' · phiên ' + fmtDateShort(m.date);
    // Ngày của chỉ số (phiên gần nhất đã lưu) phải khớp ngày phiên trong bảng, nếu không ảnh sẽ trộn 2 phiên
    const idxDate = hist.length ? hist[hist.length - 1].date : (auto ? dayKey(cs.updated) : m.date);
    const mismatch = auto && idxDate !== m.date;
    const since = Date.now() - 30 * 3600e3;
    const session = news.items.filter((n) => isImportant(n) && (n.topic ? n.topic === 'chung-khoan' : n.feed === 'thi-truong') && n._t > since).slice(0, 8);

    app.innerHTML = `
      <div class="page-head">
        <div><h1>Cập nhật thị trường</h1><p>Chỉ số, thanh khoản, độ rộng, dòng tiền khối ngoại, tự doanh và nhóm ngành.</p></div>
        ${auto ? `<div class="update-info"><span class="live-dot"></span>Chỉ số cập nhật ${fmtTime(cs.updated)} · ${fmtDateShort(dayKey(cs.updated))}</div>` : ''}
      </div>
      ${mismatch ? `<div class="notice" style="background:#fdecec;border-color:#f1b5b5;color:#8a1f1f"><b>Chưa khớp phiên:</b> chỉ số là phiên ${fmtDateShort(idxDate)}, còn số liệu dòng tiền đang là phiên ${fmtDateShort(m.date)}. ${isSsi ? 'Số liệu SSI sẽ tự cập nhật sau 15h05.' : 'Hãy nhập số của phiên ' + fmtDateShort(idxDate) + ' vào bảng trước khi tải ảnh.'}</div>` : ''}
      <section class="card img-card admin-only">
        <div>
          <h2>Ảnh Tổng hợp thị trường phiên ${ddmm(m.date)}</h2>
          <p>Tự vẽ từ chỉ số Vietstock và số liệu ${isSsi ? 'SSI FastConnect' : 'bảng Google Sheets'}. Tải ảnh là đăng Zalo được ngay.</p>
          <div class="img-actions">
            <button class="btn btn-primary" id="mDl">Tải ảnh PNG</button>
            <button class="btn btn-outline" id="mCopy">Sao chép ảnh</button>
          </div>
        </div>
        <canvas id="mCanvas" width="1200" height="1700" aria-label="Ảnh tổng hợp thị trường"></canvas>
      </section>
      <section class="card zalo-card admin-only">
        <h2>Bản tin thị trường gửi Zalo</h2>
        <p class="muted">Tự soạn từ số liệu phiên ${ddmm(m.date)}${p0.auto ? ', tự doanh theo <a href="' + esc(p0.auto.link) + '" target="_blank" rel="noopener">' + esc(p0.auto.source) + '</a>' : ''}. Bạn sửa thẳng trong ô rồi bấm sao chép.</p>
        <textarea id="zOut" class="zalo-out" rows="22" spellcheck="false"></textarea>
        <div class="img-actions">
          <button class="btn btn-primary" id="zCopy">Sao chép để gửi Zalo</button>
          <button class="btn btn-outline" id="zReset">Soạn lại từ số liệu</button>
        </div>
      </section>
      ${isSsi ? (m.intraday ? '<div class="notice">Đang trong phiên: thanh khoản, khối ngoại, tự doanh cập nhật mỗi 30 phút; độ rộng MA và nhóm ngành là của phiên trước, tự tính lại sau 15h05.</div>' : '') : '<div class="notice"><b>Thanh khoản, độ rộng, dòng tiền, nhóm ngành</b> đang lấy từ bảng Google Sheets / số nhập tay.</div>'}

      <div class="market-top">
        <div class="card idx-main">
          <div class="name">${esc(main.name)} ${srcBadge(auto ? 'Vietstock' : manualTxt, auto)}</div>
          <div class="big ${cls(main.pct)}">${fmtNum(main.value, 2)}</div>
          <div class="chg ${cls(main.pct)}">${main.change != null ? signed(main.change, 2) + ' / ' : ''}${signed(main.pct, 2)}%</div>
          <div class="name" style="margin-top:14px">Mã tác động tới chỉ số ${srcBadge(m.contributors.estimated ? 'ước tính · SSI · phiên ' + fmtDateShort(m.date) : manualTxt, isSsi)}</div>
          ${(m.contributors.upPts || []).length || (m.contributors.downPts || []).length
            ? `<div class="chart">${contribSVG(m.contributors.upPts || [], m.contributors.downPts || [])}</div>`
            : `<div class="muted" style="font-size:13px;margin-top:8px">Kéo chỉ số: <b class="up">${esc(m.contributors.up.join(', '))}</b><br>Đè chỉ số: <b class="down">${esc(m.contributors.down.join(', '))}</b></div>`}
        </div>
        <div class="idx-grid">
          ${others.map((i) => `<div class="card tile" style="cursor:default"><div class="name">${esc(i.name)}</div><div class="val">${fmtNum(i.value, 2)}</div><div class="chg ${cls(i.pct)}">${i.pct > 0 ? '▲' : i.pct < 0 ? '▼' : '■'} ${signed(i.pct, 2)}%</div></div>`).join('')}
        </div>
        <div class="card side-stats">
          <div class="name">Thanh khoản HOSE ${srcBadge(manualTxt, isSsi)}</div>
          <div class="val">${fmtNum(m.liquidity.value)} <small>tỷ đồng</small></div>
          ${m.liquidity.vsPrev != null ? `<div class="chg ${cls(m.liquidity.vsPrev)}">${signed(m.liquidity.vsPrev)}% so với phiên trước</div>` : ''}
          <div class="muted" style="font-size:13px;margin:4px 0 14px">${m.liquidity.match != null ? `Khớp lệnh ${fmtNum(m.liquidity.match)} tỷ · ` : ''}${m.liquidity.putThrough != null ? `Thỏa thuận ${esc(m.liquidity.putThroughExchange)}: ${fmtNum(m.liquidity.putThrough)} tỷ` : ''}${m.breadth ? `<br><span class="up">▲ ${m.breadth.up}</span> (trần ${m.breadth.ceiling}) · <span class="down">▼ ${m.breadth.down}</span> (sàn ${m.breadth.floor}) · ■ ${m.breadth.flat}` : ''}</div>
          <div class="name">% mã nằm trên đường MA</div>
          ${m.ma.map((x) => `<div class="ma-row"><span>${esc(x.name)}</span><span class="sec-bar"><i style="width:${x.pct}%;background:var(--gold)"></i></span><b>${x.pct}%</b></div>`).join('')}
        </div>
      </div>

      <h2 class="section">Dòng tiền ${srcBadge(manualTxt, isSsi)}</h2>
      <div class="grid grid-2">${flowCardHTML('Khối ngoại', m.foreign)}<div id="propCard"></div></div>
      <details class="card td-paste admin-only" ${lsGet('td-paste-' + m.date) ? 'open' : ''}>
        <summary>Dán số tự doanh theo mã (từ SSStock) cho phiên ${ddmm(m.date)}</summary>
        <p class="muted">Gõ hoặc dán theo mẫu: <code>GEX 305, NT2 5.03, HDB 3.91 / MWG -202, FRT -188, TCB -91.2</code> (bên trái dấu / là mua ròng, bên phải là bán ròng, đơn vị tỷ đồng). Có thể thêm <code>Tổng -293</code>. Số dán vào sẽ thay số tự lấy trong bảng Tự doanh, ảnh tổng hợp và đoạn gửi Zalo; chỉ lưu trên trình duyệt này.</p>
        <div class="td-row"><input id="tdPaste" class="search" autocomplete="off" placeholder="GEX 305, NT2 5.03, HDB 3.91 / MWG -202, FRT -188, TCB -91.2">
          <button class="btn btn-primary" id="tdSave">Lưu</button><button class="btn btn-outline" id="tdClear">Xoá, dùng số tự lấy</button></div>
        <div class="td-preview muted" id="tdPrev"></div>
      </details>

      <h2 class="section">Biến động nhóm ngành ${srcBadge(isSsi ? (m.sectorScheme === 'SSStock' ? 'nhóm kiểu SSStock' : 'ngành ICB') + ' · SSI · phiên ' + fmtDateShort(m.date) : manualTxt, isSsi)}</h2>
      <div class="grid grid-2">${sectorListHTML('Ngành tăng mạnh', m.sectorsUp, true)}${sectorListHTML('Ngành giảm mạnh', m.sectorsDown, false)}</div>

      <h2 class="section">Diễn biến phiên <a href="#/tin-tuc">Tất cả tin →</a></h2>
      ${session.length ? `<div class="news-list">${session.map(newsItemHTML).join('')}</div>` : '<div class="empty">Chưa có tin thị trường trong 30 giờ qua.</div>'}
    `;

    const canvas = document.getElementById('mCanvas');
    document.getElementById('mDl').addEventListener('click', () => DigestImage.download(canvas, 'tong-hop-thi-truong-' + m.date + '.png'));
    document.getElementById('mCopy').addEventListener('click', async () => {
      try { await DigestImage.copy(canvas); toast('Đã sao chép ảnh, dán thẳng vào Zalo được'); }
      catch (err) { toast('Trình duyệt chưa cho sao chép ảnh, hãy dùng Tải ảnh PNG'); }
    });
    // Bản tin Zalo: tự soạn từ số liệu, sửa thẳng trong ô rồi sao chép
    const zOut = document.getElementById('zOut');
    const drawImage = () => MarketImage.draw(canvas, {
      date: fmtDateShort(auto ? idxDate : m.date) + (mismatch ? '  (bảng số liệu: ' + ddmm(m.date) + ')' : ''), main, others, liquidity: m.liquidity, ma: m.ma || [], breadth: m.breadth, contributors: m.contributors || { up: [], down: [] },
      foreign: m.foreign, prop: propWithManual(m), sessionDate: m.date, sectorsUp: (m.sectorsUp || []).slice(0, 10), sectorsDown: (m.sectorsDown || []).slice(0, 10),
      brand: 'DIỆU LINH TÀI CHÍNH', footer: 'Diệu Linh - ID MBS: B225'
    });
    const p = propWithManual(m);
    document.getElementById('propCard').outerHTML = '<div id="propCard">' + flowCardHTML('Tự doanh' + (p.date && p.date !== m.date ? ' (phiên ' + ddmm(p.date) + ')' : ''), p, p.auto ? '<div class="muted" style="font-size:12px;margin-top:8px">Top mã tự doanh theo <a href="' + esc(p.auto.link) + '" target="_blank" rel="noopener">' + esc(p.auto.source) + '</a></div>' : '') + '</div>';
    const compose = () => { zOut.value = marketZaloText(m, main, others, introSuggestion(m, main), p); };
    document.getElementById('zReset').addEventListener('click', compose);
    document.getElementById('zCopy').addEventListener('click', async () => {
      if (await copyText(zOut.value)) toast('Đã sao chép, dán vào Zalo được ngay');
      else { zOut.focus(); zOut.select(); toast('Đã bôi đen đoạn văn, bấm Ctrl+C (hoặc giữ tay chọn Sao chép) để copy'); }
    });
    // Ô dán số tự doanh (SSStock)
    const tdKey = 'td-paste-' + m.date, tdIn = document.getElementById('tdPaste'), tdPrev = document.getElementById('tdPrev');
    const tdSaved = lsGet(tdKey);
    if (tdSaved && tdSaved.raw) tdIn.value = tdSaved.raw;
    const tdShow = () => {
      const r = parsePropPaste(tdIn.value);
      const f = (l) => l.map((x) => `${x.code} ${signed(x.v, 2)}`).join(', ') || '–';
      tdPrev.innerHTML = tdIn.value.trim() ? `Mua ròng: <b class="up">${esc(f(r.buy))}</b> · Bán ròng: <b class="down">${esc(f(r.sell))}</b>${r.net != null ? ' · Tổng: <b>' + signed(r.net, 1) + ' tỷ</b>' : ''}` : (tdSaved ? 'Đang dùng số đã dán.' : 'Chưa dán số, trang đang dùng số tự lấy.');
    };
    tdIn.addEventListener('input', tdShow);
    tdIn.addEventListener('keydown', (e) => { if (e.key === 'Enter') document.getElementById('tdSave').click(); });
    document.getElementById('tdSave').addEventListener('click', () => {
      const r = parsePropPaste(tdIn.value);
      if (!r.buy.length && !r.sell.length) { toast('Chưa đọc được mã nào, kiểm tra lại theo mẫu'); return; }
      lsSet(tdKey, { raw: tdIn.value.trim(), buy: r.buy, sell: r.sell, net: r.net, at: Date.now() });
      toast('Đã lưu số tự doanh phiên ' + ddmm(m.date)); renderMarket();
    });
    document.getElementById('tdClear').addEventListener('click', () => { localStorage.removeItem(tdKey); toast('Đã xoá, dùng lại số tự lấy'); renderMarket(); });
    tdShow();
    compose();
    await drawImage();
  }

  // ---------- ảnh điểm tin 16:9 ----------
  const DIGEST_GROUPS = [
    { key: 'the-gioi', title: 'Thế giới', cats: ['the-gioi'] },
    { key: 'trong-nuoc', title: 'Trong nước', cats: ['trong-nuoc'] },
    { key: 'doanh-nghiep', title: 'Doanh nghiệp', cats: ['doanh-nghiep'] }
  ];

  // Khung giờ của ngày đăng D: 7h sáng D-1 đến 7h sáng D (giờ Việt Nam = UTC+7)
  function digestWindow(ymd) {
    const [y, m, d] = ymd.split('-').map(Number);
    const end = Date.UTC(y, m - 1, d, 0, 0);
    return { ymd, start: end - 864e5, end, label: ddmm(ymd), range: 'Tin nổi bật từ 7h ' + ddmm(addDays(ymd, -1)) + ' đến 7h ' + ddmm(ymd) };
  }

  // Ứng viên mỗi mục: tin trong Điểm tin sáng trước, rồi tin quan trọng khác cùng khung giờ
  function digestState(entry, news) {
    const win = digestWindow(entry.date);
    let saved = {};
    try { saved = JSON.parse(localStorage.getItem('digest-' + entry.date) || '{}'); } catch (e) { saved = {}; }
    const st = { ymd: entry.date, sel: {}, edits: saved.edits || {}, cands: {} };
    DIGEST_GROUPS.forEach((g) => {
      const sec = entry.sections.find((s) => s.key === g.key);
      const fromEntry = (sec ? sec.items : []).map((it) => ({ title: it.title, link: it.link, source: it.source, summary: it.summary, ticker: it.ticker, score: it.score }));
      const have = new Set(fromEntry.map((c) => c.link));
      const extra = news ? news.items
        .filter((n) => isImportant(n) && g.cats.includes(n.category) && n._t >= win.start && n._t < win.end && !have.has(n.link))
        .sort((a, b) => (b.score - a.score) || (b._t - a._t))
        .slice(0, 8)
        .map((n) => ({ title: n.title, link: n.link, source: n.source, summary: n.summary, ticker: n.tickers[0] || '', score: n.score, date: n.date })) : [];
      const c = fromEntry.concat(extra);
      st.cands[g.key] = c;
      const keep = (saved.sel && saved.sel[g.key] || []).filter((l) => c.some((n) => n.link === l));
      st.sel[g.key] = keep.length ? keep : c.slice(0, 3).map((n) => n.link);
    });
    return st;
  }
  function saveDigest(st) {
    try { localStorage.setItem('digest-' + st.ymd, JSON.stringify({ sel: st.sel, edits: st.edits })); } catch (e) { /* bỏ qua */ }
  }
  function digestText(n, st) {
    const e = st.edits[n.link] || {};
    const sum = (n.summary || '').replace(/…$/, '');
    return {
      title: e.title != null ? e.title : n.title,
      summary: e.summary != null ? e.summary : (sum.length > 170 ? sum.slice(0, 167).replace(/\s\S*$/, '') + '…' : sum),
      ticker: e.ticker != null ? e.ticker : (n.ticker || '')
    };
  }
  function digestPayload(st, win) {
    return {
      dateLabel: win.label,
      range: win.range,
      brand: 'DIỆU LINH TÀI CHÍNH',
      footer: 'Diệu Linh - ID MBS: B225',
      note: 'Thông tin mang tính tham khảo, không phải khuyến nghị đầu tư · Nguồn: CafeF, Vietstock, VnExpress, VnEconomy, Tuổi Trẻ, Báo Chính phủ, Investing',
      groups: DIGEST_GROUPS.map((g) => ({
        key: g.key,
        title: g.title,
        items: st.sel[g.key].map((l) => st.cands[g.key].find((n) => n.link === l)).filter(Boolean).map((n) => {
          const t = digestText(n, st);
          return { title: t.title, summary: t.summary, ticker: g.key === 'doanh-nghiep' ? t.ticker : '' };
        })
      }))
    };
  }

  async function renderDigest(args) {
    const [bul, news] = await Promise.all([load('diem-tin', true), loadNews(true)]);
    const entry = bul.items.find((x) => x.date === args[0]) || bul.items[0];
    if (!entry) { app.innerHTML = '<div class="empty">Chưa có Điểm tin sáng nào.</div>'; return; }
    const win = digestWindow(entry.date);
    const st = digestState(entry, news);
    setTitle('Ảnh điểm tin ' + win.label);

    app.innerHTML = `
      <p><a href="#/diem-tin/${entry.date}" style="color:var(--brand);text-decoration:none">← Điểm tin sáng ${win.label}</a></p>
      <div class="page-head">
        <div><h1>Ảnh điểm tin ${win.label}</h1><p>${win.range}. Mặc định lấy 3 tin đầu mỗi mục của Điểm tin sáng; bạn đổi tin hoặc sửa chữ bên dưới.</p></div>
        <div class="img-actions">
          <button class="btn btn-primary" id="dDl">Tải ảnh PNG</button>
          <button class="btn btn-gold" id="dCopy">Sao chép ảnh</button>
          <button class="btn btn-outline" id="dReset">Đặt lại</button>
        </div>
      </div>
      <div class="card img-preview"><canvas id="dCanvas" width="1920" height="1080"></canvas></div>
      <div class="picker-cols" id="pickers"></div>`;

    const canvas = document.getElementById('dCanvas');
    let tm;
    const redraw = () => { clearTimeout(tm); tm = setTimeout(() => { saveDigest(st); DigestImage.draw(canvas, digestPayload(st, win)); }, 120); };

    const drawPickers = () => {
      document.getElementById('pickers').innerHTML = DIGEST_GROUPS.map((g) => {
        const c = st.cands[g.key];
        return `<div class="card picker">
          <h3 class="cat-${g.key === 'trong-nuoc' ? 'vi-mo' : g.key}">${g.title}</h3>
          <div class="hint">Đã chọn ${st.sel[g.key].length}/3 · ${c.length} tin ứng viên</div>
          ${c.length ? c.map((n) => {
            const on = st.sel[g.key].includes(n.link);
            const t = digestText(n, st);
            return `<div class="cand ${on ? 'sel' : ''}">
              <label><input type="checkbox" data-g="${g.key}" data-l="${esc(n.link)}" ${on ? 'checked' : ''}><span>${esc(n.title)}</span></label>
              <div class="meta">${esc(n.source)}${n.date ? ' · ' + fmtTime(n.date) + ' ' + ddmm(dayKey(n.date)) : ''} · điểm ${n.score} · <a href="${esc(n.link)}" target="_blank" rel="noopener">đọc</a></div>
              ${on ? `<div class="edit">
                ${g.key === 'doanh-nghiep' ? `<span class="lbl">Mã cổ phiếu</span><input data-e="ticker" data-l="${esc(n.link)}" value="${esc(t.ticker)}" maxlength="6">` : ''}
                <span class="lbl">Tiêu đề trên ảnh</span><textarea rows="2" data-e="title" data-l="${esc(n.link)}">${esc(t.title)}</textarea>
                <span class="lbl">Tóm tắt (để trống nếu không cần)</span><textarea rows="2" data-e="summary" data-l="${esc(n.link)}">${esc(t.summary)}</textarea>
              </div>` : ''}
            </div>`;
          }).join('') : '<div class="empty" style="padding:20px">Chưa có tin trong khung giờ này.</div>'}
        </div>`;
      }).join('');
    };

    const pk = document.getElementById('pickers');
    pk.addEventListener('change', (e) => {
      const cb = e.target.closest('input[type=checkbox][data-g]');
      if (!cb) return;
      const sel = st.sel[cb.dataset.g];
      if (cb.checked) {
        if (sel.length >= 3) { cb.checked = false; toast('Mỗi mục tối đa 3 tin. Bỏ chọn 1 tin trước.'); return; }
        sel.push(cb.dataset.l);
      } else {
        sel.splice(sel.indexOf(cb.dataset.l), 1);
      }
      drawPickers();
      redraw();
    });
    pk.addEventListener('input', (e) => {
      const f = e.target.closest('[data-e]');
      if (!f) return;
      const ed = st.edits[f.dataset.l] = st.edits[f.dataset.l] || {};
      ed[f.dataset.e] = f.dataset.e === 'ticker' ? f.value.toUpperCase() : f.value;
      redraw();
    });
    bindImageButtons(canvas, entry.date, 'dDl', 'dCopy');
    document.getElementById('dReset').addEventListener('click', () => {
      localStorage.removeItem('digest-' + entry.date);
      const fresh = digestState(entry, news);
      st.sel = fresh.sel;
      st.edits = {};
      drawPickers();
      redraw();
    });

    drawPickers();
    await DigestImage.draw(canvas, digestPayload(st, win));
  }

  function bindImageButtons(canvas, ymd, dlId, copyId) {
    document.getElementById(dlId).addEventListener('click', () => DigestImage.download(canvas, 'diem-tin-' + ymd + '.png'));
    document.getElementById(copyId).addEventListener('click', async () => {
      try { await DigestImage.copy(canvas); toast('Đã sao chép ảnh, dán thẳng vào Zalo được'); }
      catch (err) { toast('Trình duyệt chưa cho sao chép ảnh, hãy dùng Tải ảnh PNG'); }
    });
  }

  // ---------- điểm tin sáng ----------
  function bulletItemHTML(it) {
    if (typeof it === 'string') return esc(it);
    return it.ticker && it.text && it.text.indexOf(it.ticker + ':') === 0
      ? `<b>${esc(it.ticker)}</b>: ${esc(it.title)}`
      : esc(it.title || it.text);
  }

  async function renderBulletins(args) {
    const [data, news] = await Promise.all([load('diem-tin', true), loadNews()]);
    if (!data.items.length) { app.innerHTML = '<div class="empty">Chưa có Điểm tin sáng nào.</div>'; return; }
    const b = data.items.find((x) => x.date === args[0]) || data.items[0];
    const win = digestWindow(b.date);
    setTitle('Điểm tin sáng ' + ddmm(b.date));
    app.innerHTML = `
      <div class="page-head">
        <div><h1>Điểm tin sáng</h1><p>Tự động tổng hợp tin quan trọng từ 7h sáng hôm trước đến 7h sáng hôm sau, chốt lúc 7h mỗi ngày.</p></div>
      </div>
      <div class="bulletin-layout">
        <nav class="card date-list" aria-label="Chọn ngày">
          ${data.items.map((x) => `<a href="#/diem-tin/${x.date}" class="${x.date === b.date ? 'active' : ''}">${fmtDateShort(x.date)}${x.draft ? ' <span class="badge-src">nháp</span>' : ''}</a>`).join('')}
        </nav>
        <div>
          <section class="card img-card admin-only">
            <div>
              <h2>Ảnh điểm tin ${win.label}</h2>
              <p>${win.range}: 3 tin thế giới, 3 tin trong nước, 3 tin doanh nghiệp. Ảnh 16:9, tải về là đăng được ngay.</p>
              <div class="img-actions">
                <button class="btn btn-primary" id="bDl">Tải ảnh PNG</button>
                <button class="btn btn-outline" id="bCopy">Sao chép ảnh</button>
                <a class="btn btn-gold" href="#/anh-tin/${b.date}">Chọn lại tin, sửa chữ</a>
              </div>
            </div>
            <canvas id="bCanvas" width="1920" height="1080" aria-label="Ảnh điểm tin ${win.label}"></canvas>
          </section>
          <article class="card bulletin">
            <div class="page-head" style="margin:0">
              <div><h2>${esc(b.title)}</h2>
                <p class="muted" style="margin:0">${b.draft
                  ? `Bản nháp, còn cập nhật đến 7h ${win.label} · lần cập nhật gần nhất ${fmtTime(b.updated)} ${ddmm(dayKey(b.updated))}`
                  : `Đã chốt lúc 7h ${win.label}`}</p></div>
              <div class="bulletin-actions admin-only"><button class="btn btn-primary" id="copyZalo">Sao chép để gửi Zalo</button></div>
            </div>
            ${b.sections.map((s) => `
              <section class="b-section">
                <h3 class="cat-${s.key === 'trong-nuoc' ? 'vi-mo' : esc(s.key)}">${esc(s.icon || '')} ${esc(s.title)}</h3>
                <ul>${s.items.length ? s.items.map((it) => `<li><a href="${esc(it.link)}" target="_blank" rel="noopener" style="text-decoration:none">${bulletItemHTML(it)}</a> <span class="muted" style="font-size:12.5px">· ${esc(it.source || '')}</span></li>`).join('') : '<li class="muted">Chưa có tin quan trọng trong khung giờ này.</li>'}</ul>
              </section>`).join('')}
          </article>
        </div>
      </div>`;

    const canvas = document.getElementById('bCanvas');
    bindImageButtons(canvas, b.date, 'bDl', 'bCopy');
    document.getElementById('copyZalo').addEventListener('click', async () => {
      const text = b.title + '\n' + b.sections.map((s) => (s.icon ? s.icon + ' ' : '') + s.title.toUpperCase() + '\n\n' + s.items.map((it) => '* ' + (typeof it === 'string' ? it : it.text)).join('\n')).join('\n\n');
      toast(await copyText(text) ? 'Đã sao chép bản tin' : 'Trình duyệt chặn sao chép');
    });
    await DigestImage.draw(canvas, digestPayload(digestState(b, news), win));
  }

  // ---------- vĩ mô & hàng hóa ----------
  function lastVals(i) {
    const h = i.history;
    const last = h[h.length - 1];
    const prev = h.length > 1 ? h[h.length - 2] : null;
    let chg = null, chgTxt = '';
    if (prev) {
      if (i.changeType === 'pp') { chg = last.v - prev.v; chgTxt = (chg >= 0 ? '+' : '') + fmtNum(chg, 2) + ' điểm %'; }
      else if (i.changeType === 'abs') { chg = last.v - prev.v; chgTxt = (chg >= 0 ? '+' : '') + fmtNum(chg, i.decimals) + ' ' + i.unit; }
      else { chg = (last.v - prev.v) / prev.v * 100; chgTxt = (chg >= 0 ? '+' : '') + fmtNum(chg, 2) + '%'; }
    }
    return { last, prev, chg, chgTxt };
  }

  function tileHTML(i, clickable) {
    const { last, chg, chgTxt } = lastVals(i);
    const c = chg == null || Math.abs(chg) < 1e-9 ? 'flat' : chg > 0 ? 'up' : 'down';
    const arrow = c === 'up' ? '▲' : c === 'down' ? '▼' : '■';
    const tag = clickable ? 'button' : 'div';
    return `<${tag} class="card tile" ${clickable ? `data-id="${esc(i.id)}"` : ''}>
      <div class="name">${esc(i.name)}</div>
      <div class="val">${fmtNum(last.v, i.decimals)}<small>${esc(i.unit)}</small></div>
      <div class="chg ${c}">${chg == null ? '' : arrow + ' ' + chgTxt}<span class="per">${esc(last.t)}</span></div>
    </${tag}>`;
  }

  function chartSVG(i) {
    const h = i.history;
    const W = 760, H = 240, pl = 48, pr = 16, pt = 16, pb = 28;
    const vals = h.map((p) => p.v);
    let min = Math.min(...vals), max = Math.max(...vals);
    if (min === max) { min -= 1; max += 1; }
    const pad = (max - min) * 0.12;
    min -= pad; max += pad;
    const x = (k) => pl + (h.length === 1 ? 0 : k * (W - pl - pr) / (h.length - 1));
    const y = (v) => pt + (1 - (v - min) / (max - min)) * (H - pt - pb);
    const pts = h.map((p, k) => x(k).toFixed(1) + ',' + y(p.v).toFixed(1)).join(' ');
    const area = `M${x(0)},${H - pb} L` + h.map((p, k) => x(k).toFixed(1) + ',' + y(p.v).toFixed(1)).join(' L') + ` L${x(h.length - 1)},${H - pb} Z`;
    const ticks = [0, 0.25, 0.5, 0.75, 1].map((f) => min + f * (max - min));
    const step = Math.max(1, Math.ceil(h.length / 8));
    // Màu theo xu hướng cả kỳ: tăng xanh lá, giảm đỏ cam
    const upTrend = h[h.length - 1].v >= h[0].v;
    const col = upTrend ? '#12893f' : '#d0472f';
    const gid = 'g' + Math.random().toString(36).slice(2, 8);
    const lx = x(h.length - 1), ly = y(h[h.length - 1].v);
    const label = fmtNum(h[h.length - 1].v, i.decimals);
    const lw = label.length * 7.2 + 14;
    return `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Biểu đồ ${esc(i.name)}">
      <defs><linearGradient id="${gid}" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0%" stop-color="${col}" stop-opacity=".28"/><stop offset="100%" stop-color="${col}" stop-opacity="0"/>
      </linearGradient></defs>
      ${ticks.map((v) => `<line x1="${pl}" x2="${W - pr}" y1="${y(v)}" y2="${y(v)}" stroke="#e6ece8" stroke-dasharray="3 4"/><text x="${pl - 8}" y="${y(v) + 4}" text-anchor="end">${fmtNum(v, i.decimals)}</text>`).join('')}
      <path d="${area}" fill="url(#${gid})"/>
      <polyline points="${pts}" fill="none" stroke="${col}" stroke-width="2.6" stroke-linejoin="round" stroke-linecap="round"/>
      ${h.map((p, k) => `<circle cx="${x(k)}" cy="${y(p.v)}" r="7" fill="transparent"><title>${esc(p.t)}: ${fmtNum(p.v, i.decimals)} ${esc(i.unit)}</title></circle>`).join('')}
      <circle cx="${lx}" cy="${ly}" r="9" fill="var(--gold)" opacity=".25"/>
      <circle cx="${lx}" cy="${ly}" r="4.8" fill="var(--gold)" stroke="#fff" stroke-width="2"/>
      <rect x="${Math.min(lx - lw / 2, W - pr - lw)}" y="${Math.max(ly - 30, 2)}" width="${lw}" height="20" rx="10" fill="${col}"/>
      <text x="${Math.min(lx, W - pr - lw / 2)}" y="${Math.max(ly - 30, 2) + 14}" text-anchor="middle" style="fill:#fff;font-weight:700;font-size:11.5px">${label}</text>
      ${h.map((p, k) => (k % step === 0 || k === h.length - 1) ? `<text x="${x(k)}" y="${H - 8}" text-anchor="middle">${esc(p.t)}</text>` : '').join('')}
    </svg>`;
  }

  // ---------- hàng hóa: bảng trong nước / thế giới, bấm tên để xem biểu đồ ----------
  const DAY = 864e5;
  const ymdMs = (d) => Date.parse(d + 'T00:00:00Z');
  // % thay đổi so với điểm gần nhất ở (hoặc trước) mốc; bỏ nếu điểm gốc cách mốc quá xa
  function comChanges(h) {
    const n = h.length, last = h[n - 1], t = ymdMs(last.d);
    const gap = n > 1 ? (t - ymdMs(h[0].d)) / (n - 1) / DAY : 1;   // khoảng cách trung bình giữa 2 kỳ (ngày)
    const tol = Math.max(4, gap * 1.6);
    const base = (target) => {
      let b = null;
      for (let i = n - 2; i >= 0; i--) { if (ymdMs(h[i].d) <= target) { b = h[i]; break; } }
      return b && (target - ymdMs(b.d)) / DAY <= tol ? b : null;
    };
    const pct = (b) => (b && b.v ? (last.v / b.v - 1) * 100 : null);
    const y = Number(last.d.slice(0, 4));
    let ytd = base(Date.UTC(y - 1, 11, 31));
    if (!ytd) { const first = h.find((p) => p.d.slice(0, 4) === String(y)); if (first && first !== last && (ymdMs(first.d) - Date.UTC(y, 0, 1)) / DAY <= Math.max(7, gap)) ytd = first; }
    return {
      last, day: n > 1 ? pct(h[n - 2]) : null, dayLabel: gap > 2 ? 'kỳ trước' : 'phiên trước',
      week: gap <= 8 ? pct(base(t - 7 * DAY)) : null, month: pct(base(t - 30 * DAY)),
      ytd: pct(ytd), yoy: pct(base(t - 365 * DAY)), gap
    };
  }
  function heatCell(v, note) {
    if (v == null || !isFinite(v)) return '<td class="num hc-na">–</td>';
    const a = Math.min(1, Math.abs(v) / 20) * 0.55 + (Math.abs(v) >= 0.005 ? 0.06 : 0);
    const bg = v > 0 ? `rgba(18,137,63,${a.toFixed(2)})` : v < 0 ? `rgba(209,44,44,${a.toFixed(2)})` : 'transparent';
    return `<td class="num" style="background:${bg}"${note ? ` title="${esc(note)}"` : ''}>${signed(v, 2)}%</td>`;
  }
  // Lấp % từ đầu năm / % cùng kỳ khi lịch sử tự lưu chưa đủ dài:
  // FRED (giá giao ngay hằng ngày) hoặc World Bank (giá bình quân tháng, nên là số ước tính)
  function fillFromBase(it, goc) {
    const c = it._c; if (!goc) return;
    const last = c.last, y = Number(last.d.slice(0, 4)), mm = last.d.slice(5, 7);
    const fred = ((goc.fred || {})[it.id] || []).map((p) => ({ d: String(p.d).slice(0, 10), v: p.v }));
    const wb = (((goc.wb || {}).series || {})[it.id] || []);
    const pct = (b) => (b ? (last.v / b - 1) * 100 : null);
    const daily = (targetMs, tolDays) => {
      let b = null;
      for (let i = fred.length - 1; i >= 0; i--) { if (ymdMs(fred[i].d) <= targetMs) { b = fred[i]; break; } }
      return b && (targetMs - ymdMs(b.d)) / DAY <= tolDays ? b.v : null;
    };
    const month = (m) => { const p = wb.find((x) => x.m === m); return p ? p.v : null; };
    const fredNote = 'Tính so với giá giao ngay hằng ngày của EIA (nguồn FRED)';
    const wbNote = (m) => `Ước tính: so với giá bình quân tháng ${m.slice(5)}/${m.slice(0, 4)} của World Bank`;
    if (c.ytd == null) {
      const f = daily(Date.UTC(y - 1, 11, 31), 7);
      if (f != null) { c.ytd = pct(f); c.ytdNote = fredNote; }
      else { const m = (y - 1) + '-12', v = month(m); if (v != null) { c.ytd = pct(v); c.ytdNote = wbNote(m); } }
    }
    if (c.yoy == null) {
      const f = daily(ymdMs(last.d) - 365 * DAY, 7);
      if (f != null) { c.yoy = pct(f); c.yoyNote = fredNote; }
      else { const m = (y - 1) + '-' + mm, v = month(m); if (v != null) { c.yoy = pct(v); c.yoyNote = wbNote(m); } }
    }
  }
  function kwRegex(list) {
    const w = (list || []).map((k) => norm(k).replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).filter(Boolean);
    return w.length ? new RegExp('(^|[^a-z0-9])(' + w.join('|') + ')([^a-z0-9]|$)') : null;
  }

  // Lịch sử 2 năm cho biểu đồ: giá bình quân tháng của World Bank cho phần trước khi trang bắt đầu lưu giá ngày
  function longHistory(it, goc) {
    const own = it.history;
    const wb = (((goc || {}).wb || {}).series || {})[it.id] || [];
    if (!wb.length) return own;
    const firstOwn = own[0].d, lastMs = ymdMs(own[own.length - 1].d);
    const fromMs = lastMs - 730 * DAY;
    const months = wb.map((p) => ({ d: p.m + '-15', v: p.v, m: true }))
      .filter((p) => p.d < firstOwn.slice(0, 7) + '-01' && ymdMs(p.d) >= fromMs);
    return months.concat(own);
  }

  // Biểu đồ đường gọn cho hàng hóa: trục ngày theo thời gian thật, lưới ngang, một đường giá
  function lineChartSVG(i, h) {
    h = h || i.chartHist || i.history;
    const W = 980, H = 360, pl = 64, pr = 18, pt = 14, pb = 34;
    const t0 = ymdMs(h[0].d), t1 = ymdMs(h[h.length - 1].d);
    const vals = h.map((p) => p.v);
    let lo = Math.min(...vals), hi = Math.max(...vals);
    // Mốc trục tung "đẹp" (1, 2, 2.5, 5 x 10^n)
    const span = hi - lo || Math.abs(hi) || 1;
    const raw = span / 4, mag = Math.pow(10, Math.floor(Math.log10(raw)));
    const stepY = [1, 2, 2.5, 5, 10].map((m) => m * mag).find((s) => s >= raw);
    lo = Math.floor(lo / stepY) * stepY; hi = Math.ceil(hi / stepY) * stepY;
    if (lo === hi) hi = lo + stepY;
    const ticksY = []; for (let v = lo; v <= hi + stepY / 2; v += stepY) ticksY.push(v);
    const decY = stepY >= 1 ? 0 : stepY >= 0.1 ? 1 : 2;
    const x = (d) => pl + (t1 === t0 ? 0 : (ymdMs(d) - t0) / (t1 - t0)) * (W - pl - pr);
    const y = (v) => pt + (1 - (v - lo) / (hi - lo)) * (H - pt - pb);
    const pts = h.map((p) => ({ x: x(p.d), y: y(p.v), p }));
    const path = pts.map((q, k) => (k ? 'L' : 'M') + q.x.toFixed(1) + ',' + q.y.toFixed(1)).join(' ');
    const nX = Math.min(8, h.length);
    const ticksX = []; for (let k = 0; k < nX; k++) ticksX.push(t0 + (t1 - t0) * k / Math.max(1, nX - 1));
    const dmy = (ms) => { const d = new Date(ms); return String(d.getUTCDate()).padStart(2, '0') + '/' + String(d.getUTCMonth() + 1).padStart(2, '0') + '/' + d.getUTCFullYear(); };
    const last = pts[pts.length - 1];
    const svg = `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Biểu đồ ${esc(i.name)}" class="lc-svg">
      ${ticksY.map((v) => `<line x1="${pl}" x2="${W - pr}" y1="${y(v).toFixed(1)}" y2="${y(v).toFixed(1)}" stroke="#e8ecf2"/><text x="${pl - 10}" y="${(y(v) + 4).toFixed(1)}" text-anchor="end">${fmtNum(v, decY)}</text>`).join('')}
      ${ticksX.map((t, k) => `<text x="${(pl + (W - pl - pr) * k / Math.max(1, nX - 1)).toFixed(1)}" y="${H - 10}" text-anchor="${k === 0 ? 'start' : k === nX - 1 ? 'end' : 'middle'}">${dmy(t)}</text>`).join('')}
      <path d="${path}" fill="none" stroke="#2c4a8a" stroke-width="2.4" stroke-linejoin="round" stroke-linecap="round"/>
      <circle cx="${last.x.toFixed(1)}" cy="${last.y.toFixed(1)}" r="3.6" fill="#2c4a8a"/>
      <rect class="lc-sel" x="0" y="${pt}" width="0" height="${H - pt - pb}" fill="#2c4a8a" opacity=".1" style="display:none"/>
      <line class="lc-cross" x1="0" x2="0" y1="${pt}" y2="${H - pb}" stroke="#94a3b8" stroke-dasharray="4 4" style="display:none"/>
      <circle class="lc-dot" r="5" fill="#fff" stroke="#2c4a8a" stroke-width="2.5" style="display:none"/>
      <rect class="lc-hit" x="${pl}" y="${pt}" width="${W - pl - pr}" height="${H - pt - pb}" fill="transparent"/>
    </svg>`;
    return { svg, geo: { W, pl, pr, pts, t0, t1 } };
  }

  // Chạm / rê chuột: hiện giá tại điểm gần nhất. Kéo ngang: phóng to khoảng đã chọn.
  function setupLineChart(wrap, geo, i, onZoom) {
    const svg = wrap.querySelector('svg'), hit = svg.querySelector('.lc-hit');
    const cross = svg.querySelector('.lc-cross'), dot = svg.querySelector('.lc-dot'), sel = svg.querySelector('.lc-sel');
    const tip = document.createElement('div'); tip.className = 'lc-tip'; tip.hidden = true; wrap.appendChild(tip);
    const toX = (e) => { const r = svg.getBoundingClientRect(); return (e.clientX - r.left) * geo.W / r.width; };
    const nearest = (sx) => { let b = geo.pts[0]; for (const q of geo.pts) if (Math.abs(q.x - sx) < Math.abs(b.x - sx)) b = q; return b; };
    const show = (e) => {
      const q = nearest(toX(e));
      cross.setAttribute('x1', q.x); cross.setAttribute('x2', q.x); cross.style.display = '';
      dot.setAttribute('cx', q.x); dot.setAttribute('cy', q.y); dot.style.display = '';
      const p = q.p;
      tip.innerHTML = `<div class="d">${p.m ? 'Tháng ' + p.d.slice(5, 7) + '/' + p.d.slice(0, 4) + ' · bình quân' : fmtDateShort(p.d)}</div><div class="v">${fmtNum(p.v, i.decimals)} <small>${esc(i.unit)}</small></div>`;
      tip.hidden = false;
      const r = svg.getBoundingClientRect(), wr = wrap.getBoundingClientRect();
      const px = r.left - wr.left + q.x * r.width / geo.W, py = r.top - wr.top + q.y * r.width / geo.W;
      const tw = tip.offsetWidth;
      tip.style.left = Math.max(4, Math.min(wr.width - tw - 4, px - tw / 2)) + 'px';
      tip.style.top = Math.max(0, py - tip.offsetHeight - 14) + 'px';
    };
    const hide = () => { cross.style.display = 'none'; dot.style.display = 'none'; tip.hidden = true; };
    let x0 = null, moved = false;
    hit.addEventListener('pointerdown', (e) => { x0 = toX(e); moved = false; hit.setPointerCapture(e.pointerId); show(e); });
    hit.addEventListener('pointermove', (e) => {
      show(e);
      if (x0 == null) return;
      const x1 = toX(e);
      if (Math.abs(x1 - x0) > 12) {
        moved = true;
        sel.style.display = ''; sel.setAttribute('x', Math.min(x0, x1)); sel.setAttribute('width', Math.abs(x1 - x0));
      }
    });
    hit.addEventListener('pointerup', (e) => {
      const x1 = toX(e);
      sel.style.display = 'none';
      if (x0 != null && moved) {
        const toT = (sx) => geo.t0 + (Math.max(geo.pl, Math.min(geo.W - geo.pr, sx)) - geo.pl) / (geo.W - geo.pl - geo.pr) * (geo.t1 - geo.t0);
        const a = toT(Math.min(x0, x1)), b = toT(Math.max(x0, x1));
        if (b - a > 2 * DAY) onZoom(a, b);
      }
      x0 = null;
      if (e.pointerType === 'mouse') return;
      setTimeout(hide, 2500);
    });
    hit.addEventListener('pointerleave', (e) => { if (e.pointerType === 'mouse' && x0 == null) hide(); });
  }


  // ---------- Duyệt thành viên (chỉ quản trị) ----------
  async function renderMembers() {
    setTitle('Duyệt thành viên');
    const r = await sbFetch('/rest/v1/members?select=*&order=created_at.desc');
    if (!r.ok) throw new Error('Không tải được danh sách thành viên');
    const rows = await r.json();
    const lab = { pending: 'Chờ duyệt', approved: 'Đã duyệt', rejected: 'Từ chối' };
    let filter = rows.some((m) => m.status === 'pending') ? 'pending' : 'all';
    app.innerHTML = `
      <div class="page-head"><div><h1>Duyệt thành viên</h1><p>Người đăng nhập bằng Google sẽ ở trạng thái chờ duyệt. Chấp nhận để họ xem được Vĩ mô, Hàng hóa, Danh mục.</p></div></div>
      <div class="chips" id="mbF">
        ${['pending', 'approved', 'rejected', 'all'].map((k) => `<button class="chip" data-f="${k}">${k === 'all' ? 'Tất cả' : lab[k]} (${k === 'all' ? rows.length : rows.filter((m) => m.status === k).length})</button>`).join('')}
      </div>
      <div class="card"><div class="table-wrap"><table class="pf-table mb-table" id="mbT"></table></div></div>`;
    const draw = () => {
      app.querySelectorAll('#mbF .chip').forEach((b) => b.classList.toggle('active', b.dataset.f === filter));
      const list = rows.filter((m) => filter === 'all' || m.status === filter);
      document.getElementById('mbT').innerHTML = `<thead><tr><th>Người đăng ký</th><th>Ngày đăng ký</th><th>Trạng thái</th><th></th></tr></thead><tbody>${list.length ? list.map((m) => `
        <tr data-u="${esc(m.user_id)}"><td><div class="mb-user">${m.avatar ? `<img src="${esc(m.avatar)}" alt="" referrerpolicy="no-referrer">` : '<span class="auth-ava">' + esc((m.full_name || m.email || '?').slice(0, 1).toUpperCase()) + '</span>'}<div><b>${esc(m.full_name || '')}</b><small>${esc(m.email)}</small></div></div></td>
          <td>${fmtDateShort(dayKey(m.created_at))}</td>
          <td><span class="mb-st ${esc(m.status)}">${m.role === 'admin' ? 'Quản trị' : lab[m.status]}</span></td>
          <td class="pf-act">${m.role === 'admin' ? '' : `${m.status !== 'approved' ? '<button class="btn btn-primary pf-sm" data-s="approved">Chấp nhận</button>' : ''}${m.status !== 'rejected' ? ` <button class="btn btn-outline pf-sm" data-s="rejected">${m.status === 'approved' ? 'Thu hồi' : 'Từ chối'}</button>` : ''}`}</td></tr>`).join('') : '<tr><td colspan="4" class="pf-empty">Không có ai trong mục này.</td></tr>'}</tbody>`;
      app.querySelectorAll('#mbT button[data-s]').forEach((b) => b.addEventListener('click', async () => {
        const uid = b.closest('tr').dataset.u, s = b.dataset.s;
        const res = await sbFetch('/rest/v1/rpc/set_member_status', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ p_user: uid, p_status: s }) });
        if (!res.ok) { toast('Không cập nhật được, thử lại'); return; }
        const m = rows.find((x) => x.user_id === uid); if (m) m.status = s;
        toast(s === 'approved' ? 'Đã chấp nhận ' + (m ? m.email : '') : 'Đã cập nhật'); draw();
      }));
    };
    app.querySelectorAll('#mbF .chip').forEach((b) => b.addEventListener('click', () => { filter = b.dataset.f; draw(); }));
    draw();
  }

  // ---------- Báo cáo: danh sách báo cáo nghiên cứu VIS Rating về trái phiếu, ngân hàng (data/bao-cao.json) ----------
  async function renderReports() {
    setTitle('Báo cáo');
    let data = { items: [] };
    try { data = await load('bao-cao', true); } catch (e) { /* chưa có dữ liệu */ }
    const all = (data.items || []).map((x) => ({ ...x, topic: /ngân hàng/i.test(x.sector) ? 'nh' : /trái phiếu/i.test(x.sector) ? 'tp' : 'khac', key: norm(x.title + ' ' + x.summary + ' ' + x.type + ' ' + x.sector) }));
    const types = [...new Set(all.map((x) => x.type).filter(Boolean))];
    const st = { topic: 'all', type: '', q: '' };
    app.innerHTML = `
      <div class="page-head"><div><h1>Báo cáo</h1><p>Báo cáo nghiên cứu về thị trường trái phiếu và ngành ngân hàng của VIS Rating, tự cập nhật khi có báo cáo mới.</p></div>
        ${data.updated ? `<div class="update-info"><span class="live-dot"></span>Cập nhật ${fmtTime(data.updated)} · ${fmtDateShort(dayKey(data.updated))}</div>` : ''}</div>
      <div class="card rp-bar">
        <div class="chips" id="rpTopic">
          <button class="chip active" data-t="all">Tất cả (${all.length})</button>
          <button class="chip" data-t="tp">Trái phiếu (${all.filter((x) => x.topic === 'tp').length})</button>
          <button class="chip" data-t="nh">Ngân hàng (${all.filter((x) => x.topic === 'nh').length})</button>
        </div>
        <div class="rp-tools">
          <select id="rpType" class="select"><option value="">Mọi loại báo cáo</option>${types.map((t) => `<option>${esc(t)}</option>`).join('')}</select>
          <input id="rpQ" class="search" type="search" placeholder="Tìm báo cáo: lãi suất, bất động sản, tháng 11…" autocomplete="off">
        </div>
      </div>
      <div class="rp-list" id="rpList"></div>
      <p class="src-note">Nguồn: <a href="https://visrating.com/nghien-cuu" target="_blank" rel="noopener">VIS Rating</a>. Bấm vào báo cáo để đọc bản đầy đủ trên trang VIS Rating.</p>`;
    const draw = () => {
      const q = norm(st.q.trim());
      const list = all.filter((x) => (st.topic === 'all' || x.topic === st.topic) && (!st.type || x.type === st.type) && (!q || x.key.includes(q)));
      document.getElementById('rpList').innerHTML = list.length ? list.map((x) => `
        <article class="card rp-item">
          <div class="rp-date"><b>${x.date.slice(8, 10)}</b><span>Th${Number(x.date.slice(5, 7))}/${x.date.slice(0, 4)}</span></div>
          <div class="rp-body">
            <div class="rp-meta"><span class="rp-tag ${x.topic}">${esc(x.sector || 'Khác')}</span><span class="rp-type">${esc(x.type)}</span></div>
            <h3><a href="${esc(x.link)}" target="_blank" rel="noopener">${esc(x.title)}</a></h3>
            ${x.summary ? `<p>${esc(x.summary)}</p>` : ''}
            <div class="rp-links"><a href="${esc(x.link)}" target="_blank" rel="noopener">Đọc báo cáo ↗</a>${x.en ? ` · <a href="${esc(x.en)}" target="_blank" rel="noopener">Bản tiếng Anh</a>` : ''}</div>
          </div>
        </article>`).join('') : '<div class="empty">Không có báo cáo phù hợp.</div>';
    };
    app.querySelectorAll('#rpTopic .chip').forEach((b) => b.addEventListener('click', () => {
      st.topic = b.dataset.t; app.querySelectorAll('#rpTopic .chip').forEach((x) => x.classList.toggle('active', x === b)); draw();
    }));
    document.getElementById('rpType').addEventListener('change', (e) => { st.type = e.target.value; draw(); });
    document.getElementById('rpQ').addEventListener('input', (e) => { st.q = e.target.value; draw(); });
    draw();
  }

  // ---------- Danh mục đầu tư: lưu trên trình duyệt (localStorage), giá từ data/gia-cp.json ----------
  const PF_KEY = 'dl-portfolio-v1';
  const PF_COLORS = ['#1f9d55', '#2c4a8a', '#f5b800', '#d0472f', '#7c4dff', '#00a3bf', '#e67e22', '#8e44ad', '#16a085', '#c0392b'];
  const pfNorm = (d) => ({ positions: (d && d.positions) || [], watch: (d && d.watch) || [], history: (d && d.history) || [] });
  const pfLocalKey = () => PF_KEY + (auth.session ? '-' + auth.session.user.id : '');
  const pfLoad = () => pfNorm(lsGet(pfLocalKey()) || lsGet(PF_KEY));
  // Lưu trên máy ngay, rồi đồng bộ lên tài khoản (Supabase) để đổi máy vẫn còn
  let pfTimer = null;
  const pfSave = (d) => {
    lsSet(pfLocalKey(), d);
    clearTimeout(pfTimer);
    pfTimer = setTimeout(() => {
      if (!auth.session) return;
      sbFetch('/rest/v1/portfolios?on_conflict=user_id', { method: 'POST', headers: { 'Content-Type': 'application/json', Prefer: 'resolution=merge-duplicates,return=minimal' }, body: JSON.stringify({ user_id: auth.session.user.id, data: d, updated_at: new Date().toISOString() }) })
        .then((r) => { if (!r.ok) toast('Chưa lưu được danh mục lên tài khoản, sẽ thử lại khi bạn sửa tiếp'); }).catch(() => {});
    }, 600);
  };
  async function pfLoadRemote() {
    if (!auth.session) return null;
    try {
      const r = await sbFetch('/rest/v1/portfolios?select=data&user_id=eq.' + encodeURIComponent(auth.session.user.id));
      if (!r.ok) return null;
      const rows = await r.json();
      return rows.length ? pfNorm(rows[0].data) : null;
    } catch (e) { return null; }
  }
  const fmtP = (v) => (v == null || !isFinite(v) ? '–' : Number(v).toLocaleString('vi-VN', { maximumFractionDigits: 2 }));
  const fmtV = (v) => (v == null || !isFinite(v) ? '–' : Math.round(v).toLocaleString('vi-VN'));
  const pfId = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 6);

  function donutSVG(parts, count) {
    const R = 44, C = 2 * Math.PI * R;
    let off = 0;
    const arcs = parts.length ? parts.map((p) => {
      const len = p.w * C; const s = `<circle r="${R}" cx="60" cy="60" fill="none" stroke="${p.color}" stroke-width="14" stroke-dasharray="${len.toFixed(2)} ${(C - len).toFixed(2)}" stroke-dashoffset="${(-off).toFixed(2)}" transform="rotate(-90 60 60)"/>`;
      off += len; return s; }).join('') : `<circle r="${R}" cx="60" cy="60" fill="none" stroke="#e8ecf2" stroke-width="14"/>`;
    return `<svg viewBox="0 0 120 120" class="pf-donut" aria-hidden="true">${arcs}<text x="60" y="58" text-anchor="middle" class="n">${count}</text><text x="60" y="76" text-anchor="middle" class="l">mã</text></svg>`;
  }

  async function renderPortfolio() {
    setTitle('Danh mục');
    app.classList.add('wrap-wide');
    let px = { p: {}, n: {} };
    try { px = await load('gia-cp', true); } catch (e) { /* chưa có bảng giá */ }
    const P = px.p || {}, NM = px.n || {};
    const syms = Object.keys(NM).length ? Object.keys(NM) : Object.keys(P);
    let db = pfLoad();
    const remote = await pfLoadRemote();
    if (remote) { db = remote; lsSet(pfLocalKey(), db); } else if (db.positions.length || db.watch.length) pfSave(db);
    let sort = { k: 'value', dir: -1 };
    const price = (s) => (P[s] ? P[s][0] : null);
    const pct = (s) => (P[s] ? P[s][1] : null);
    const priceTime = (s) => {
      if (!P[s]) return '';
      const d = P[s][2];
      return d === dayKey(new Date().toISOString()) && px.intraday ? fmtTime(px.updated) + ' hôm nay' : fmtDateShort(d);
    };

    app.innerHTML = `
      <section class="card pf-top">
        <div class="pf-top-head"><h1>Danh mục đầu tư</h1>
          <div class="pf-top-actions"><button class="btn btn-outline pf-sm" id="pfHist">Lịch sử danh mục</button></div></div>
        <div class="pf-sum" id="pfSum"></div>
      </section>
      <div class="pf-grid">
        <section class="card pf-main">
          <div class="pf-bar">
            <div><h2>Danh mục đã mua <span class="muted" id="pfCount"></span></h2>
              <p class="muted pf-hint">Đơn vị tiền: kVND (nghìn đồng). Nhập mã rồi bấm Thêm vị thế. Bấm vào ô Chốt lời, Cắt lỗ, Ghi chú để sửa, Enter để lưu.</p></div>
            <div class="pf-add">${pfSearchHTML('pfQ', 'Tìm mã để thêm')}<button class="btn btn-primary" id="pfAddBtn">Thêm vị thế</button></div>
          </div>
          <div class="table-wrap"><table class="pf-table" id="pfTable"></table></div>
        </section>
        <aside class="card pf-watch">
          <h2>Watchlist <span class="muted" id="pfWCount"></span></h2>
          <p class="muted pf-hint">Báo khi giá đạt mục tiêu (hiện ngay trên trang).</p>
          <div class="pf-add">${pfSearchHTML('pfWQ', 'Tìm mã để theo dõi')}<button class="btn btn-outline pf-sm" id="pfWAdd">+</button></div>
          <div class="table-wrap"><table class="pf-table pf-wtable" id="pfWTable"></table></div>
        </aside>
      </div>
      <p class="src-note">Danh mục được lưu theo tài khoản của bạn (chỉ bạn xem được), đổi máy vẫn còn. Giá: SSI FastConnect, cập nhật khoảng 30 phút một lần trong phiên${px.updated ? ' · lần gần nhất ' + fmtTime(px.updated) + ' ' + fmtDateShort(dayKey(px.updated)) : ''}.
        <button class="linkish" id="pfExport">Tải bản sao danh mục</button> · <label class="linkish">Khôi phục từ bản sao<input type="file" id="pfImport" accept=".json" hidden></label></p>
      <div class="pf-modal" id="pfModal" hidden></div>
    `;

    // ---- ô tìm mã có gợi ý ----
    function setupSearch(id, onPick) {
      const inp = document.getElementById(id), list = document.getElementById(id + 'L');
      let idx = 0, items = [];
      const draw = () => {
        const q = inp.value.trim().toUpperCase(), qn = norm(inp.value.trim());
        if (!q) { list.hidden = true; return; }
        items = syms.filter((s) => s.startsWith(q)).concat(syms.filter((s) => !s.startsWith(q) && NM[s] && norm(NM[s]).includes(qn))).slice(0, 8);
        idx = 0;
        list.innerHTML = items.length ? items.map((s, k) => `<div class="pf-opt ${k === 0 ? 'on' : ''}" data-s="${esc(s)}"><b>${esc(s)}</b><span>${esc(NM[s] || '')}</span><em>${fmtP(price(s))}</em></div>`).join('') : '<div class="pf-opt none">Không tìm thấy mã</div>';
        list.hidden = false;
        list.querySelectorAll('.pf-opt[data-s]').forEach((o) => o.addEventListener('mousedown', (e) => { e.preventDefault(); inp.value = o.dataset.s; list.hidden = true; onPick(o.dataset.s); }));
      };
      inp.addEventListener('input', draw);
      inp.addEventListener('keydown', (e) => {
        const opts = list.querySelectorAll('.pf-opt[data-s]');
        if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); if (!opts.length) return; idx = (idx + (e.key === 'ArrowDown' ? 1 : -1) + opts.length) % opts.length; opts.forEach((o, k) => o.classList.toggle('on', k === idx)); }
        else if (e.key === 'Enter') { e.preventDefault(); const s = items[idx] || inp.value.trim().toUpperCase(); if (s) { inp.value = s; list.hidden = true; onPick(s); } }
        else if (e.key === 'Escape') list.hidden = true;
      });
      inp.addEventListener('blur', () => setTimeout(() => { list.hidden = true; }, 150));
    }

    // ---- hộp Thêm vị thế ----
    const modal = document.getElementById('pfModal');
    function openAdd(sym, edit) {
      sym = (sym || '').toUpperCase();
      const pos = edit ? db.positions.find((p) => p.id === edit) : null;
      modal.innerHTML = `<div class="pf-dialog card" role="dialog" aria-modal="true" aria-label="Thêm vị thế">
        <div class="pf-dhead"><h3>${pos ? 'Sửa vị thế' : 'Thêm vị thế'}</h3><button class="pf-x" data-close aria-label="Đóng">×</button></div>
        <label>Mã<input id="fSym" value="${esc(pos ? pos.sym : sym)}" autocomplete="off" ${pos ? 'readonly' : ''}></label>
        <div class="muted pf-cur" id="fCur"></div>
        <label>Số lượng<input id="fQty" type="number" min="0" step="100" inputmode="numeric" value="${pos ? pos.qty : ''}" placeholder="VD: 1000"></label>
        <label>Giá vốn<span class="pf-unit"><input id="fCost" type="number" min="0" step="0.05" inputmode="decimal" value="${pos ? pos.cost : ''}" placeholder="VD: 20,5"><i>kVND</i></span><small class="muted">Đơn vị kVND, ví dụ 20.500 đồng nhập 20,5</small></label>
        <label>Ghi chú<input id="fNote" value="${esc(pos ? pos.note || '' : '')}" placeholder="Không bắt buộc"></label>
        <div class="pf-dfoot"><button class="btn btn-outline" data-close>Huỷ</button><button class="btn btn-primary" id="fSave">Lưu</button></div>
      </div>`;
      modal.hidden = false;
      const fSym = document.getElementById('fSym'), fCur = document.getElementById('fCur'), fCost = document.getElementById('fCost');
      const showCur = () => {
        const s = fSym.value.trim().toUpperCase();
        fCur.innerHTML = P[s] ? `${esc(NM[s] || s)} · giá hiện tại <b>${fmtP(price(s))}</b> (${signed(pct(s), 2)}%) · ${priceTime(s)}` : (s ? 'Chưa có giá của mã này' : '');
      };
      showCur(); fSym.addEventListener('input', showCur);
      if (!pos && P[sym] && !fCost.value) fCost.value = price(sym);
      (pos ? document.getElementById('fQty') : (sym ? document.getElementById('fQty') : fSym)).focus();
      modal.querySelectorAll('[data-close]').forEach((b) => b.addEventListener('click', () => { modal.hidden = true; }));
      modal.onkeydown = (e) => { if (e.key === 'Escape') modal.hidden = true; if (e.key === 'Enter') document.getElementById('fSave').click(); };
      document.getElementById('fSave').addEventListener('click', () => {
        const s = fSym.value.trim().toUpperCase();
        const qty = Number(document.getElementById('fQty').value), cost = Number(fCost.value);
        const note = document.getElementById('fNote').value.trim();
        if (!s) { toast('Nhập mã cổ phiếu'); return; }
        if (!(qty > 0)) {   // không nhập số lượng: đưa vào Watchlist
          if (!db.watch.some((w) => w.sym === s)) db.watch.push({ sym: s, target: null });
          pfSave(db); modal.hidden = true; toast('Đã thêm ' + s + ' vào Watchlist'); drawAll(); return;
        }
        if (!(cost > 0)) { toast('Nhập giá vốn (kVND)'); return; }
        if (pos) { Object.assign(pos, { qty, cost, note }); db.history.unshift({ t: Date.now(), type: 'edit', sym: s, qty, price: cost }); }
        else {
          const same = db.positions.find((p) => p.sym === s);
          if (same) {   // mua thêm: tính lại giá vốn bình quân
            const tq = same.qty + qty; same.cost = Math.round((same.qty * same.cost + qty * cost) / tq * 1000) / 1000; same.qty = tq; if (note) same.note = note;
          } else db.positions.push({ id: pfId(), sym: s, qty, cost, tp: null, sl: null, note, added: Date.now() });
          db.history.unshift({ t: Date.now(), type: 'buy', sym: s, qty, price: cost });
        }
        pfSave(db); modal.hidden = true; toast('Đã lưu ' + s); drawAll();
      });
    }
    modal.addEventListener('mousedown', (e) => { if (e.target === modal) modal.hidden = true; });

    // ---- vẽ ----
    function drawAll() {
      const rows = db.positions.map((p) => {
        const pr = price(p.sym), inv = p.qty * p.cost, val = pr != null ? p.qty * pr : null;
        return { ...p, pr, inv, val, pnl: val != null ? val - inv : null, pnlPct: val != null && inv ? (val / inv - 1) * 100 : null };
      });
      const totInv = rows.reduce((t, r) => t + r.inv, 0);
      const totVal = rows.reduce((t, r) => t + (r.val != null ? r.val : r.inv), 0);
      const pnl = totVal - totInv, pnlPct = totInv ? pnl / totInv * 100 : 0;
      const parts = rows.filter((r) => r.val != null && r.val > 0).sort((a, b) => b.val - a.val).map((r, k) => ({ sym: r.sym, w: r.val / totVal, color: PF_COLORS[k % PF_COLORS.length] }));
      document.getElementById('pfSum').innerHTML = `
        <div class="pf-nums">
          <div><div class="k">Tổng vốn</div><div class="v">${fmtV(totInv)} <small>kVND</small></div></div>
          <div><div class="k">Giá trị hiện tại</div><div class="v">${fmtV(totVal)} <small>kVND</small></div></div>
          <div><div class="k">Lãi / lỗ tạm tính</div><div class="v ${cls(pnl)}">${pnl > 0 ? '+' : ''}${fmtV(pnl)} <small>kVND</small></div><div class="p ${cls(pnl)}">${signed(pnlPct, 2)}%</div></div>
          <p class="muted pf-note">Tỷ trọng theo giá trị hiện tại của các vị thế đã có giá.</p>
        </div>
        <div class="pf-alloc">${donutSVG(parts, rows.length)}
          <div><div class="k">Phân bổ danh mục</div>
            ${parts.length ? parts.map((p) => `<div class="pf-leg"><i style="background:${p.color}"></i><b>${esc(p.sym)}</b><span>${(p.w * 100).toFixed(1).replace('.', ',')}%</span></div>`).join('') : '<div class="muted" style="font-size:13px">Chưa có vị thế.</div>'}</div></div>`;
      document.getElementById('pfCount').textContent = rows.length + ' mã';
      const key = { sym: (r) => r.sym, qty: (r) => r.qty, cost: (r) => r.cost, pr: (r) => r.pr, value: (r) => r.val, pnl: (r) => r.pnl }[sort.k];
      rows.sort((a, b) => { const x = key(a), y = key(b); return (x == null ? -Infinity : typeof x === 'string' ? 0 : x) - (y == null ? -Infinity : typeof y === 'string' ? 0 : y) || String(x).localeCompare(String(y)); });
      if (sort.k === 'sym') rows.sort((a, b) => a.sym.localeCompare(b.sym));
      if (sort.dir < 0) rows.reverse();
      const th = (k, t, c) => `<th class="${c || ''} ${k ? 'sortable' : ''}" ${k ? `data-k="${k}"` : ''}>${t}${k ? (sort.k === k ? (sort.dir < 0 ? ' ↓' : ' ↑') : ' ↕') : ''}</th>`;
      document.getElementById('pfTable').innerHTML = `<thead><tr>${th('sym', 'Mã')}${th('qty', 'SL', 'num')}${th('cost', 'Giá vốn', 'num')}${th('pr', 'Giá hiện tại', 'num')}${th('', 'Vốn đầu tư', 'num')}${th('value', 'Thành tiền', 'num')}${th('pnl', 'Lãi / lỗ', 'num')}${th('', 'Chốt lời', 'num')}${th('', 'Cắt lỗ', 'num')}${th('', 'Ghi chú')}${th('', '')}</tr></thead>
        <tbody>${rows.length ? rows.map((r) => {
          const hitTp = r.tp && r.pr != null && r.pr >= r.tp, hitSl = r.sl && r.pr != null && r.pr <= r.sl;
          return `<tr data-id="${r.id}" class="${hitTp ? 'hit-tp' : hitSl ? 'hit-sl' : ''}">
            <td><b class="pf-sym">${esc(r.sym)}</b>${hitTp ? '<span class="pf-tag up">Đạt chốt lời</span>' : hitSl ? '<span class="pf-tag down">Chạm cắt lỗ</span>' : ''}</td>
            <td class="num">${fmtV(r.qty)}</td><td class="num">${fmtP(r.cost)}</td>
            <td class="num"><b>${fmtP(r.pr)}</b><small class="${cls(pct(r.sym))}">${pct(r.sym) != null ? signed(pct(r.sym), 2) + '% · ' : ''}${priceTime(r.sym)}</small></td>
            <td class="num">${fmtV(r.inv)}</td><td class="num">${fmtV(r.val)}</td>
            <td class="num ${cls(r.pnl)}"><b>${r.pnl != null ? (r.pnl > 0 ? '+' : '') + fmtV(r.pnl) : '–'}</b><small>${r.pnlPct != null ? signed(r.pnlPct, 2) + '%' : ''}</small></td>
            <td class="num"><input class="pf-in" data-f="tp" type="number" step="0.05" value="${r.tp ?? ''}" placeholder="–"></td>
            <td class="num"><input class="pf-in" data-f="sl" type="number" step="0.05" value="${r.sl ?? ''}" placeholder="–"></td>
            <td><input class="pf-in pf-note-in" data-f="note" value="${esc(r.note || '')}" placeholder="+ Ghi chú"></td>
            <td class="pf-act"><button class="pf-ib" data-a="edit" title="Sửa / mua thêm">✎</button><button class="pf-ib" data-a="sell" title="Bán (đóng vị thế)">⇥</button><button class="pf-ib" data-a="del" title="Xoá">🗑</button></td>
          </tr>`; }).join('') : `<tr><td colspan="11" class="pf-empty">Chưa có vị thế. Gõ mã vào ô "Tìm mã để thêm" rồi bấm Thêm vị thế.</td></tr>`}</tbody>`;
      // Watchlist
      document.getElementById('pfWCount').textContent = db.watch.length;
      document.getElementById('pfWTable').innerHTML = `<thead><tr><th>Mã</th><th class="num">Giá</th><th class="num">Mục tiêu</th><th></th></tr></thead><tbody>${db.watch.length ? db.watch.map((w, k) => {
        const pr = price(w.sym), hit = w.target && pr != null && pr >= w.target;
        return `<tr data-w="${k}" class="${hit ? 'hit-tp' : ''}"><td><b class="pf-sym">${esc(w.sym)}</b>${hit ? '<span class="pf-tag up">Đạt mục tiêu</span>' : ''}</td>
          <td class="num"><b>${fmtP(pr)}</b><small class="${cls(pct(w.sym))}">${pct(w.sym) != null ? signed(pct(w.sym), 2) + '%' : ''}</small></td>
          <td class="num"><input class="pf-in" data-wf="target" type="number" step="0.05" value="${w.target ?? ''}" placeholder="–"></td>
          <td class="pf-act"><button class="pf-ib" data-wa="buy" title="Thêm vào danh mục">＋</button><button class="pf-ib" data-wa="del" title="Bỏ theo dõi">×</button></td></tr>`; }).join('') : '<tr><td colspan="4" class="pf-empty">Tìm mã để thêm vào Watchlist.</td></tr>'}</tbody>`;
      bindTable();
    }

    function bindTable() {
      app.querySelectorAll('#pfTable th.sortable').forEach((t) => t.addEventListener('click', () => { const k = t.dataset.k; sort = { k, dir: sort.k === k ? -sort.dir : (k === 'sym' ? 1 : -1) }; drawAll(); }));
      app.querySelectorAll('#pfTable .pf-in').forEach((inp) => {
        const save = () => {
          const pos = db.positions.find((p) => p.id === inp.closest('tr').dataset.id); if (!pos) return;
          const f = inp.dataset.f, v = f === 'note' ? inp.value.trim() : (inp.value === '' ? null : Number(inp.value));
          if (pos[f] === v) return; pos[f] = v; pfSave(db); drawAll();
        };
        inp.addEventListener('keydown', (e) => { if (e.key === 'Enter') inp.blur(); if (e.key === 'Escape') { drawAll(); } });
        inp.addEventListener('change', save);
      });
      app.querySelectorAll('#pfTable .pf-ib').forEach((b) => b.addEventListener('click', () => {
        const id = b.closest('tr').dataset.id, pos = db.positions.find((p) => p.id === id); if (!pos) return;
        if (b.dataset.a === 'edit') return openAdd(pos.sym, id);
        if (b.dataset.a === 'del') { if (!confirm('Xoá ' + pos.sym + ' khỏi danh mục? (không ghi vào lịch sử lãi/lỗ)')) return; db.positions = db.positions.filter((p) => p.id !== id); db.history.unshift({ t: Date.now(), type: 'del', sym: pos.sym, qty: pos.qty, price: pos.cost }); }
        if (b.dataset.a === 'sell') {
          const pr = price(pos.sym);
          const ans = prompt(`Bán ${pos.sym}: nhập "số lượng giá bán" (kVND). Mặc định bán hết theo giá hiện tại.`, `${pos.qty} ${pr ?? pos.cost}`);
          if (ans == null) return;
          const [q, p] = ans.trim().replace(',', '.').split(/\s+/).map(Number);
          const qty = Math.min(pos.qty, q > 0 ? q : pos.qty), sp = p > 0 ? p : (pr ?? pos.cost);
          const realized = qty * (sp - pos.cost);
          db.history.unshift({ t: Date.now(), type: 'sell', sym: pos.sym, qty, price: sp, cost: pos.cost, pnl: realized });
          pos.qty -= qty; if (pos.qty <= 0) db.positions = db.positions.filter((x) => x.id !== id);
          toast(`Đã bán ${fmtV(qty)} ${pos.sym}, lãi/lỗ ${realized > 0 ? '+' : ''}${fmtV(realized)} kVND`);
        }
        pfSave(db); drawAll();
      }));
      app.querySelectorAll('#pfWTable .pf-in').forEach((inp) => inp.addEventListener('change', () => {
        const w = db.watch[+inp.closest('tr').dataset.w]; if (!w) return; w.target = inp.value === '' ? null : Number(inp.value); pfSave(db); drawAll();
      }));
      app.querySelectorAll('#pfWTable .pf-ib').forEach((b) => b.addEventListener('click', () => {
        const k = +b.closest('tr').dataset.w, w = db.watch[k]; if (!w) return;
        if (b.dataset.wa === 'buy') return openAdd(w.sym);
        db.watch.splice(k, 1); pfSave(db); drawAll();
      }));
    }

    // ---- lịch sử ----
    document.getElementById('pfHist').addEventListener('click', () => {
      const lab = { buy: 'Mua', sell: 'Bán', del: 'Xoá', edit: 'Sửa' };
      const realized = db.history.filter((h) => h.type === 'sell').reduce((t, h) => t + (h.pnl || 0), 0);
      modal.innerHTML = `<div class="pf-dialog card pf-hist" role="dialog" aria-modal="true" aria-label="Lịch sử danh mục">
        <div class="pf-dhead"><h3>Lịch sử danh mục</h3><button class="pf-x" data-close aria-label="Đóng">×</button></div>
        <div class="muted" style="font-size:13px;margin-bottom:8px">Lãi/lỗ đã chốt (các lệnh bán): <b class="${cls(realized)}">${realized > 0 ? '+' : ''}${fmtV(realized)} kVND</b></div>
        <div class="table-wrap"><table class="pf-table"><thead><tr><th>Thời gian</th><th>Lệnh</th><th>Mã</th><th class="num">SL</th><th class="num">Giá</th><th class="num">Lãi/lỗ</th></tr></thead><tbody>
          ${db.history.length ? db.history.slice(0, 200).map((h) => `<tr><td>${fmtTime(new Date(h.t).toISOString())} ${fmtDateShort(dayKey(new Date(h.t).toISOString()))}</td><td>${lab[h.type] || h.type}</td><td><b>${esc(h.sym)}</b></td><td class="num">${fmtV(h.qty)}</td><td class="num">${fmtP(h.price)}</td><td class="num ${cls(h.pnl)}">${h.pnl != null ? (h.pnl > 0 ? '+' : '') + fmtV(h.pnl) : ''}</td></tr>`).join('') : '<tr><td colspan="6" class="pf-empty">Chưa có lịch sử.</td></tr>'}
        </tbody></table></div></div>`;
      modal.hidden = false;
      modal.querySelectorAll('[data-close]').forEach((b) => b.addEventListener('click', () => { modal.hidden = true; }));
    });

    // ---- sao lưu ----
    document.getElementById('pfExport').addEventListener('click', () => {
      const blob = new Blob([JSON.stringify(db, null, 2)], { type: 'application/json' });
      const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = 'danh-muc-' + dayKey(new Date().toISOString()) + '.json'; a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    });
    document.getElementById('pfImport').addEventListener('change', async (e) => {
      const f = e.target.files[0]; if (!f) return;
      try { const d = JSON.parse(await f.text()); if (!Array.isArray(d.positions)) throw 0; db = { positions: d.positions, watch: d.watch || [], history: d.history || [] }; pfSave(db); drawAll(); toast('Đã khôi phục danh mục'); }
      catch (err) { toast('File không đúng định dạng'); }
    });

    setupSearch('pfQ', (s) => openAdd(s));
    setupSearch('pfWQ', (s) => { if (!db.watch.some((w) => w.sym === s)) { db.watch.push({ sym: s, target: null }); pfSave(db); drawAll(); } document.getElementById('pfWQ').value = ''; });
    document.getElementById('pfAddBtn').addEventListener('click', () => openAdd(document.getElementById('pfQ').value.trim()));
    document.getElementById('pfWAdd').addEventListener('click', () => { const s = document.getElementById('pfWQ').value.trim().toUpperCase(); if (s && !db.watch.some((w) => w.sym === s)) { db.watch.push({ sym: s, target: null }); pfSave(db); drawAll(); } document.getElementById('pfWQ').value = ''; });
    drawAll();
  }
  const pfSearchHTML = (id, ph) => `<div class="pf-search"><input id="${id}" class="search" autocomplete="off" placeholder="${ph}" aria-label="${ph}"><div class="pf-opts" id="${id}L" hidden></div></div>`;

  // ---------- Hàng hóa: biểu đồ từ drphe.github.io (nhúng nguyên trang biểu đồ, trang đó tự tải và vẽ) ----------
  const DRPHE_URL = 'https://drphe.github.io/BM/chart.html?code=';
  // src: 'wc' = WiChart, 'inv' = Investing.com (theo nguồn trang drphe dùng cho mã đó); kw = từ khoá tìm tin liên quan
  const COM_GROUPS = [
    { name: 'Trong nước', items: [
      ['heo_hoi', 'Heo hơi', 'wc', ['heo hoi', 'gia heo', 'gia lon']], ['ca_tra', 'Cá tra', 'wc', ['ca tra']],
      ['vang', 'Giá vàng', 'wc', ['gia vang', 'vang mieng', 'sjc']], ['thep', 'Giá thép', 'wc', ['gia thep', 'thep xay dung']],
      ['phan_ure', 'Phân Ure (Phú Mỹ, Cà Mau)', 'wc', ['ure', 'urea', 'phan bon', 'phan dam']], ['xang_dau', 'Xăng dầu', 'wc', ['xang dau', 'gia xang']],
      ['tom_the', 'Tôm thẻ', 'wc', ['tom the', 'gia tom']], ['ca_phe', 'Cà phê', 'wc', ['ca phe']], ['tieu', 'Hồ tiêu', 'wc', ['ho tieu', 'gia tieu']],
      ['gao_tpxk', 'Gạo thành phẩm XK', 'wc', ['gia gao', 'xuat khau gao']], ['dien', 'Giá điện', 'wc', ['gia dien']] ] },
    { name: 'Năng lượng', items: [
      ['LCOc1', 'Dầu Brent', 'inv', ['dau brent', 'gia dau', 'brent', 'opec']], ['dau_wti', 'Dầu WTI', 'wc', ['dau wti', 'gia dau', 'wti']],
      ['natural_gas', 'Khí thiên nhiên', 'inv', ['khi tu nhien', 'khi dot', 'lng']], ['than_newcastle', 'Than Newcastle', 'wc', ['gia than', 'than da']],
      ['than_coc', 'Than cốc', 'wc', ['than coc']], ['khi_lpg_trung_quoc', 'Khí LPG Trung Quốc', 'wc', ['lpg']], ['mazut', 'Dầu Mazút', 'wc', ['mazut']] ] },
    { name: 'Kim loại & thép', items: [
      ['quang_sat', 'Quặng sắt', 'wc', ['quang sat']], ['hrc_trung_quoc', 'Thép HRC Trung Quốc', 'wc', ['hrc', 'thep can nong']],
      ['thep_thanh_trung_quoc', 'Thép thanh Trung Quốc', 'wc', ['thep thanh']], ['thep_day_trung_quoc', 'Thép dây Trung Quốc', 'wc', ['thep day']],
      ['thep_phe_anh', 'Thép phế Anh', 'wc', ['thep phe']], ['dong', 'Đồng', 'wc', ['gia dong']], ['nhom', 'Nhôm', 'wc', ['gia nhom']],
      ['niken', 'Niken', 'wc', ['niken']], ['bac', 'Bạc', 'wc', ['gia bac']], ['gold_future', 'Vàng thế giới', 'inv', ['vang the gioi', 'gia vang']] ] },
    { name: 'Hóa chất & phân bón', items: [
      ['phot_pho', 'Phốt pho vàng', 'wc', ['phot pho', 'phospho']], ['ure_trung_dong', 'Ure Trung Đông', 'wc', ['ure', 'urea']],
      ['phan_urea_trung_quoc', 'Ure Trung Quốc', 'wc', ['ure', 'urea']], ['phan_dap_trung_quoc', 'DAP Trung Quốc', 'wc', ['dap']],
      ['xut_naoh_trung_quoc', 'Xút NaOH Trung Quốc', 'wc', ['xut', 'naoh']], ['luu_huynh', 'Lưu huỳnh', 'wc', ['luu huynh']] ] },
    { name: 'Nhựa & nông sản', items: [
      ['nhua_pvc_trung_quoc', 'Hạt nhựa PVC', 'wc', ['nhua pvc', 'pvc', 'hat nhua']], ['nhua_pp_trung_quoc', 'Hạt nhựa PP', 'wc', ['nhua pp', 'hat nhua']],
      ['pet_trung_quoc', 'Hạt PET', 'wc', ['hat pet']], ['cao_su', 'Cao su', 'wc', ['cao su']], ['duong', 'Đường', 'wc', ['gia duong', 'mia duong']],
      ['soi_coton', 'Sợi cotton', 'wc', ['soi', 'bong xo']], ['bot_giay', 'Bột giấy', 'wc', ['bot giay']] ] },
    { name: 'Vận tải biển', items: [
      ['baltic_dry', 'Baltic Dry Index', 'inv', ['baltic', 'bdi', 'cuoc van tai bien', 'hang roi']] ] }
  ];

  // Ô thống kê đầu trang: giá tự lấy (data/hang-hoa.json), bấm vào mở biểu đồ tương ứng
  const COM_STATS = [
    ['vang-sjc-ban', 'Vàng SJC', 'vang'], ['vang-tg', 'Vàng thế giới', 'gold_future'], ['xang-ron95', 'Xăng RON 95', 'xang_dau'],
    ['brent', 'Dầu Brent', 'LCOc1'], ['wti', 'Dầu WTI', 'dau_wti'], ['gas', 'Khí thiên nhiên', 'natural_gas']
  ];
  // Mã biểu đồ drphe -> mã giá trang tự lưu (data/hang-hoa.json), để hiện ngày + giá ở khung tiêu đề
  const COM_DATA = {
    vang: 'vang-sjc-ban', gold_future: 'vang-tg', xang_dau: 'xang-ron95', heo_hoi: 'heo-hoi', ca_tra: 'ca-tra',
    LCOc1: 'brent', dau_wti: 'wti', natural_gas: 'gas', than_newcastle: 'than', than_coc: 'than-coc', quang_sat: 'quang-sat',
    hrc_trung_quoc: 'thep-hrc', phan_urea_trung_quoc: 'ure-tq', ure_trung_dong: 'ure-td', xut_naoh_trung_quoc: 'xut',
    cao_su: 'cao-su', duong: 'duong', baltic_dry: 'bdi'
  };
  function sparkSVG(h, up) {
    const W = 120, H = 36, v = h.map((p) => p.v);
    const lo = Math.min(...v), hi = Math.max(...v), r = hi - lo || 1;
    const pts = h.map((p, k) => (k * W / Math.max(1, h.length - 1)).toFixed(1) + ',' + (H - 3 - (p.v - lo) / r * (H - 6)).toFixed(1)).join(' ');
    const col = up ? '#12893f' : '#d0472f';
    return `<svg viewBox="0 0 ${W} ${H}" class="spark" aria-hidden="true"><polyline points="${pts}" fill="none" stroke="${col}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/></svg>`;
  }

  async function renderCommodities(args) {
    setTitle('Hàng hóa');
    const [news, data] = await Promise.all([loadNews(), load('hang-hoa', true).catch(() => ({ items: [] }))]);
    const all = COM_GROUPS.flatMap((g) => g.items.map(([code, name, src, kw]) => ({ code, name, src, kw, group: g.name, rx: kwRegex(kw), key: norm(name + ' ' + g.name) })));
    let cur = all.find((x) => x.code === (args && args[0])) || all.find((x) => x.code === 'LCOc1');
    const since = Date.now() - 7 * DAY;
    const recent = news.items.filter((n) => n._t > since);
    const byId = {}; (data.items || []).forEach((it) => { byId[it.id] = it; });

    app.innerHTML = `
      <div class="page-head"><div><h1>Giá hàng hóa</h1><p>Mặt hàng được quan tâm và biểu đồ giá dài hạn.</p></div>
      </div>
      <section class="com-stats">${COM_STATS.map(([, label, code]) => {
        const g = all.find((x) => x.code === code);
        return `<button class="card com-stat" data-code="${esc(code)}">
          <div class="cs-group">${esc(g ? g.group : '')}</div>
          <div class="cs-name">${esc(label)}</div>
          <div class="cs-go">Xem biểu đồ →</div>
        </button>`; }).join('')}</section>
      <div class="com-layout">
        <nav class="card com-nav" aria-label="Danh sách hàng hóa">
          <div class="com-search"><input id="comQ" class="search" type="search" placeholder="Tìm hàng hóa: dầu, vàng, ure, thép…" autocomplete="off" aria-label="Tìm hàng hóa"></div>
          <div id="comList">
          ${COM_GROUPS.map((g) => `<div class="com-nav-group"><div class="com-nav-title">${esc(g.name)}</div>
            ${g.items.map(([code, name]) => `<button class="com-nav-item" data-code="${esc(code)}">${esc(name)}</button>`).join('')}</div>`).join('')}
          </div>
          <div class="empty com-none" id="comNone" hidden>Không tìm thấy mặt hàng.</div>
        </nav>
        <section class="card com-view">
          <div class="com-view-head">
            <div><span class="com-group" id="comGroup"></span><h2 id="comTitle"></h2></div>
            <div class="src-note" id="comSrc"></div>
          </div>
          <div class="com-frame"><iframe id="comFrame" title="Biểu đồ giá" loading="lazy"></iframe></div>

        </section>
      </div>
      <h2 class="section" id="comNewsTitle">Tin liên quan trong 7 ngày</h2>
      <div class="news-list" id="comNews"></div>
      
    `;

    const show = (code, push) => {
      cur = all.find((x) => x.code === code) || cur;
      document.getElementById('comTitle').textContent = cur.name;
      document.getElementById('comGroup').textContent = cur.group;
      // Ngày + giá mới nhất: để nguyên dòng "Ngày … giá" của chính biểu đồ (luôn khớp đường giá), chỉ che dòng tên
      document.getElementById('comFrame').src = DRPHE_URL + encodeURIComponent(cur.code);
      document.getElementById('comSrc').textContent = cur.src === 'inv' ? 'Nguồn: Investing.com' : '';
      app.querySelectorAll('.com-nav-item').forEach((b) => b.classList.toggle('active', b.dataset.code === cur.code));
      app.querySelectorAll('.com-stat').forEach((b) => b.classList.toggle('active', b.dataset.code === cur.code));
      const list = cur.rx ? recent.filter((n) => cur.rx.test(norm(n.title))).slice(0, 20) : [];
      document.getElementById('comNewsTitle').textContent = 'Tin liên quan: ' + cur.name + ' (7 ngày)';
      document.getElementById('comNews').innerHTML = list.length ? list.map(newsItemHTML).join('') : '<div class="empty">Chưa có tin liên quan trong 7 ngày qua.</div>';
      if (push) history.replaceState(null, '', '#/hang-hoa/' + encodeURIComponent(cur.code));
    };
    const go = (code) => {
      show(code, true);
      if (window.innerWidth < 900) document.querySelector('.com-view').scrollIntoView({ behavior: 'smooth', block: 'start' });
    };
    app.querySelectorAll('.com-nav-item, .com-stat').forEach((b) => b.addEventListener('click', () => go(b.dataset.code)));
    // Tìm kiếm: không cần dấu, lọc danh sách; Enter mở mặt hàng đầu tiên
    const q = document.getElementById('comQ');
    q.addEventListener('input', () => {
      const s = norm(q.value.trim());
      let shown = 0;
      app.querySelectorAll('.com-nav-group').forEach((g) => {
        let n = 0;
        g.querySelectorAll('.com-nav-item').forEach((b) => {
          const it = all.find((x) => x.code === b.dataset.code);
          const ok = !s || it.key.includes(s);
          b.hidden = !ok; if (ok) n++;
        });
        g.hidden = n === 0; shown += n;
      });
      document.getElementById('comNone').hidden = shown > 0;
    });
    q.addEventListener('keydown', (e) => {
      if (e.key !== 'Enter') return;
      const b = [...app.querySelectorAll('.com-nav-item')].find((x) => !x.hidden);
      if (b) go(b.dataset.code);
    });
    show(cur.code, false);
  }

  async function renderIndicators(kind, args) {
    const data = await load(kind);
    const isMacro = kind === 'vi-mo';
    setTitle(isMacro ? 'Vĩ mô' : 'Hàng hóa');
    const groups = isMacro
      ? (data.groups && data.groups.length ? data.groups.map((g) => ({ name: g, items: data.items.filter((i) => i.group === g) })).filter((g) => g.items.length) : [{ name: '', items: data.items }])
      : data.groups;
    const all = groups.flatMap((g) => g.items);
    let selected = all[0];

    app.innerHTML = `
      <div class="page-head">
        <div><h1>${isMacro ? 'Vĩ mô Việt Nam' : 'Giá hàng hóa'}</h1><p>${esc(data.note || '')} Bấm vào từng ô để xem biểu đồ lịch sử.</p></div>
      </div>
      ${data.sample ? `<div class="notice"><b>Dữ liệu minh hoạ</b>, chưa phải số liệu thật. Mở file <code>data/${kind}.json</code> để nhập số liệu của bạn (hoặc nối với Google Sheets ở bước sau).</div>` : ''}
      ${!data.sample && data.source ? `<div class="notice" style="background:var(--brand-soft);border-color:#bfe3cb;color:var(--brand-dark)">Nguồn: <a href="${esc(data.sourceUrl)}" target="_blank" rel="noopener"><b>${esc(data.source)}</b></a> (giấy phép ${esc(data.license || 'CC BY 4.0')}), số liệu gốc của các cơ quan nhà nước. Cập nhật mỗi ngày, lần gần nhất ${fmtTime(data.updated)} ${fmtDateShort(dayKey(data.updated))}. Bấm vào biểu đồ để xem trang gốc của từng chỉ tiêu.</div>` : ''}
      ${isMacro ? explorerHTML() : ''}
      <div id="overview">
      <div class="card chart-card" id="chart"></div>
      ${groups.map((g) => `${g.name ? `<div class="group-title">${esc(g.name)}</div>` : ''}<div class="grid grid-4">${g.items.map((i) => tileHTML(i, true)).join('')}</div>`).join('')}
      </div>
    `;

    const drawChart = () => {
      const { last } = lastVals(selected);
      document.getElementById('chart').innerHTML = `
        <h3>${esc(selected.name)}</h3>
        <div class="sub">${fmtNum(last.v, selected.decimals)} ${esc(selected.unit)} · ${esc(last.t)}${selected.source ? ' · Nguồn: ' + (selected.sourceUrl ? `<a href="${esc(selected.sourceUrl)}" target="_blank" rel="noopener">${esc(selected.source)}</a>` : esc(selected.source)) : ''}</div>
        <div class="chart">${chartSVG(selected)}</div>`;
      app.querySelectorAll('.tile').forEach((t) => t.classList.toggle('active', t.dataset.id === selected.id));
    };
    app.querySelectorAll('.tile[data-id]').forEach((t) => t.addEventListener('click', () => {
      selected = all.find((i) => i.id === t.dataset.id);
      drawChart();
      document.getElementById('chart').scrollIntoView({ behavior: 'smooth', block: 'nearest' });
    }));
    drawChart();
    if (isMacro) await setupExplorer(args);
  }

  // ---------- tra cứu chi tiết vĩ mô: thanh chọn nhóm + ô tìm kiếm ----------
  // Dữ liệu: data/vi-mo/index.json (danh sách mọi chỉ tiêu) và data/vi-mo/<nhóm>.json (số liệu từng nhóm, tải khi cần)
  const autoDec = (v) => (Math.abs(v) >= 1000 ? 0 : Math.abs(v) >= 100 ? 1 : 2);
  function explorerHTML() {
    return `<section class="card explorer">
      <div class="exp-bar">
        <label class="exp-label" for="expGroup">Nhóm</label>
        <select id="expGroup" class="select exp-select"><option value="">Tổng quan (30 chỉ tiêu chính)</option></select>
        <div class="exp-search">
          <input id="expQ" class="search" type="search" autocomplete="off" placeholder="Tìm chỉ tiêu: xuất khẩu điện thoại, Toyota, lãi suất 12 tháng, Bắc Ninh…" aria-label="Tìm chỉ tiêu vĩ mô">
          <div id="expList" class="exp-list" role="listbox" hidden></div>
        </div>
      </div>
      <div class="exp-hint muted" id="expHint">Đang tải danh sách chỉ tiêu…</div>
    </section>
    <div id="expView"></div>`;
  }

  async function loadMacroGroup(slug) { return load('vi-mo/' + slug); }

  async function setupExplorer(args) {
    let idx;
    try { idx = await load('vi-mo/index'); } catch (e) { document.getElementById('expHint').textContent = 'Chưa có dữ liệu chi tiết.'; return; }
    const sel = document.getElementById('expGroup');
    const q = document.getElementById('expQ');
    const list = document.getElementById('expList');
    const view = document.getElementById('expView');
    const overview = document.getElementById('overview');
    const slugName = {};
    idx.groups.forEach((g) => { slugName[g.slug] = g.group; });
    sel.insertAdjacentHTML('beforeend', idx.groups.map((g) => `<option value="${esc(g.slug)}">${esc(g.group)} (${g.series})</option>`).join(''));
    const total = idx.groups.reduce((s, g) => s + g.series, 0);
    document.getElementById('expHint').textContent = `${fmtNum(total)} chỉ tiêu chi tiết trong ${idx.groups.length} nhóm. Chọn nhóm để duyệt, hoặc gõ vài chữ để tìm (không cần dấu).`;
    // [nhóm, trang, tên, cấp cha] + chuỗi để tìm
    const rows = idx.series.map((s) => ({ g: s[0], p: s[1], n: s[2], path: s[3], key: norm(s[2] + ' ' + s[3] + ' ' + (idx.pages[s[1]] || '')) }));

    // Duyệt theo nhóm
    async function showGroup(slug) {
      list.hidden = true;
      if (!slug) { view.innerHTML = ''; overview.hidden = false; history.replaceState(null, '', '#/vi-mo'); return; }
      overview.hidden = true;
      history.replaceState(null, '', '#/vi-mo/' + slug);
      view.innerHTML = '<p class="loading">Đang tải…</p>';
      const g = await loadMacroGroup(slug);
      view.innerHTML = `<h2 class="section">${esc(g.group)}</h2>` + g.pages.map((pg, pi) => `
        <details class="card exp-page" ${pi < 2 ? 'open' : ''}>
          <summary><b>${esc(pg.title)}</b> <span class="muted">· ${esc(pg.unit || '')} · ${pg.series.filter((s) => s.h.length).length} chỉ tiêu</span></summary>
          <div class="exp-rows">
            ${pg.series.map((s, si) => {
              const last = s.h[s.h.length - 1];
              return `<button class="exp-row lv${Math.min(s.lv, 4)} ${last ? '' : 'head'}" data-slug="${esc(slug)}" data-p="${esc(pg.page)}" data-i="${si}" ${last ? '' : 'disabled'}>
                <span class="nm">${esc(s.n)}</span>${last ? `<span class="vl">${fmtNum(last.v, autoDec(last.v))}</span><span class="pd">${esc(last.t)}</span>` : ''}</button>`;
            }).join('')}
          </div>
          <div class="exp-src">Nguồn: <a href="${esc(pg.url)}" target="_blank" rel="noopener">Dữ Liệu Kinh Tế – ${esc(pg.title)}</a></div>
        </details>`).join('');
    }

    // Xem chi tiết một chỉ tiêu
    async function showSeries(slug, page, i) {
      list.hidden = true;
      overview.hidden = true;
      const g = await loadMacroGroup(slug);
      const pg = g.pages.find((x) => x.page === page);
      const s = pg && pg.series[i];
      if (!s || !s.h.length) return;
      const last = s.h[s.h.length - 1], prev = s.h.length > 1 ? s.h[s.h.length - 2] : null;
      const dec = autoDec(last.v);
      const chg = prev ? last.v - prev.v : null;
      const unit = pg.unit || '';
      const isPct = /%/.test(unit);
      const kids = pg.series.map((x, xi) => ({ x, xi })).filter(({ x }) => x.lv === s.lv + 1 && x.path === (s.path ? s.path + ' › ' : '') + s.n && x.h.length);
      view.innerHTML = `
        <div class="card chart-card exp-detail">
          <div class="exp-crumb"><a href="#/vi-mo/${esc(slug)}" data-goto="${esc(slug)}">${esc(g.group)}</a> › ${esc(pg.title)}${s.path ? ' › ' + esc(s.path) : ''}</div>
          <h3>${esc(s.n)}</h3>
          <div class="exp-big">${fmtNum(last.v, dec)} <small>${esc(unit)}</small>
            ${chg != null ? `<span class="chg ${cls(chg)}">${chg > 0 ? '▲' : chg < 0 ? '▼' : '■'} ${signed(chg, dec)}${isPct ? ' điểm %' : ''}${!isPct && prev.v ? ' (' + signed(chg / Math.abs(prev.v) * 100, 1) + '%)' : ''}</span>` : ''}
            <span class="muted" style="font-size:13px">${esc(last.t)}${prev ? ' so với ' + esc(prev.t) : ''}</span></div>
          <div class="chart">${chartSVG({ name: s.n, unit, decimals: dec, history: s.h })}</div>
          <table class="mtable exp-table"><thead><tr><th>Kỳ</th><th class="num">Giá trị</th></tr></thead>
            <tbody>${s.h.slice(-12).reverse().map((p) => `<tr><td>${esc(p.t)}</td><td class="num">${fmtNum(p.v, dec)}</td></tr>`).join('')}</tbody></table>
          <div class="exp-src">Nguồn: <a href="${esc(pg.url)}" target="_blank" rel="noopener">Dữ Liệu Kinh Tế – ${esc(pg.title)}</a> (CC BY 4.0), số liệu gốc của cơ quan nhà nước.</div>
        </div>
        ${kids.length ? `<h2 class="section">Chi tiết trong "${esc(s.n)}"</h2><div class="card exp-rows" style="padding:8px">${kids.map(({ x, xi }) => {
          const l = x.h[x.h.length - 1];
          return `<button class="exp-row" data-slug="${esc(slug)}" data-p="${esc(page)}" data-i="${xi}"><span class="nm">${esc(x.n)}</span><span class="vl">${fmtNum(l.v, autoDec(l.v))}</span><span class="pd">${esc(l.t)}</span></button>`;
        }).join('')}</div>` : ''}
        <p><button class="btn btn-outline" id="expBack">← Về danh sách ${esc(g.group)}</button></p>`;
      sel.value = slug;
      document.getElementById('expBack').addEventListener('click', () => showGroup(slug));
      view.scrollIntoView({ behavior: 'smooth', block: 'start' });
    }

    // Ô tìm kiếm
    let hits = [], active = -1;
    function search() {
      const terms = norm(q.value.trim()).split(/\s+/).filter(Boolean);
      if (!terms.length) { list.hidden = true; return; }
      const gsel = sel.value;
      hits = rows.filter((r) => (!gsel || r.g === gsel) && terms.every((t) => r.key.includes(t))).slice(0, 40);
      active = -1;
      list.innerHTML = hits.length
        ? hits.map((r, k) => `<div class="exp-opt" role="option" data-k="${k}"><b>${esc(r.n)}</b><span>${esc(slugName[r.g])} › ${esc(idx.pages[r.p] || '')}${r.path ? ' › ' + esc(r.path) : ''}</span></div>`).join('')
        : '<div class="exp-empty">Không tìm thấy chỉ tiêu phù hợp.</div>';
      list.hidden = false;
    }
    async function pick(r) {
      q.value = r.n;
      const g = await loadMacroGroup(r.g);
      const pg = g.pages.find((x) => x.page === r.p);
      const i = pg.series.findIndex((s) => s.n === r.n && s.path === r.path);
      if (i >= 0) showSeries(r.g, r.p, i);
    }
    let tm;
    q.addEventListener('input', () => { clearTimeout(tm); tm = setTimeout(search, 120); });
    q.addEventListener('focus', () => { if (q.value.trim()) search(); });
    q.addEventListener('keydown', (e) => {
      if (list.hidden || !hits.length) return;
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
        e.preventDefault();
        active = (active + (e.key === 'ArrowDown' ? 1 : -1) + hits.length) % hits.length;
        list.querySelectorAll('.exp-opt').forEach((o, k) => o.classList.toggle('on', k === active));
        const on = list.querySelector('.exp-opt.on'); if (on) on.scrollIntoView({ block: 'nearest' });
      } else if (e.key === 'Enter') { e.preventDefault(); pick(hits[active >= 0 ? active : 0]); }
      else if (e.key === 'Escape') { list.hidden = true; }
    });
    list.addEventListener('mousedown', (e) => { const o = e.target.closest('.exp-opt'); if (o) { e.preventDefault(); pick(hits[+o.dataset.k]); } });
    document.addEventListener('click', (e) => { if (!e.target.closest('.exp-search')) list.hidden = true; });
    sel.addEventListener('change', () => { q.value = ''; showGroup(sel.value); });
    view.addEventListener('click', (e) => {
      const go = e.target.closest('[data-goto]');
      if (go) { e.preventDefault(); showGroup(go.dataset.goto); return; }
      const b = e.target.closest('.exp-row[data-i]');
      if (b && !b.disabled) showSeries(b.dataset.slug, b.dataset.p, +b.dataset.i);
    });

    const start = args && args[0];
    if (start && slugName[start]) { sel.value = start; await showGroup(start); }
  }

  // ---------- bài viết ----------
  function postCardHTML(p) {
    return `<a class="card post" href="#/bai-viet/${esc(p.slug)}">
      <div class="tag">${esc(p.tag)}</div>
      <h3>${esc(p.title)}</h3>
      <p>${esc(p.excerpt)}</p>
      <div class="date">${fmtDateShort(p.date)}${p.youtube ? ' · Có video' : ''}</div>
    </a>`;
  }

  async function renderPosts(args) {
    const data = await load('bai-viet');
    if (args[0]) {
      const p = data.items.find((x) => x.slug === args[0]);
      if (!p) { app.innerHTML = '<div class="empty">Không tìm thấy bài viết. <a href="#/bai-viet">Xem tất cả</a></div>'; return; }
      setTitle(p.title);
      app.innerHTML = `
        <p><a href="#/bai-viet" style="color:var(--brand);text-decoration:none">← Tất cả bài viết</a></p>
        <article class="card article">
          <div class="post" style="padding:0"><div class="tag">${esc(p.tag)}</div></div>
          <h1>${esc(p.title)}</h1>
          <div class="muted">${fmtDateShort(p.date)}</div>
          ${p.youtube ? `<div class="video"><iframe src="https://www.youtube-nocookie.com/embed/${esc(p.youtube)}" title="${esc(p.title)}" allowfullscreen loading="lazy"></iframe></div>` : ''}
          <div class="body">${p.body.map((para) => `<p>${esc(para)}</p>`).join('')}</div>
        </article>`;
      return;
    }
    setTitle('Bài viết');
    app.innerHTML = `
      <div class="page-head"><div><h1>Bài viết & video</h1><p>Phân tích cổ phiếu, vĩ mô và kiến thức đầu tư.</p></div></div>
      <div class="grid grid-3">${data.items.map(postCardHTML).join('')}</div>`;
  }

  // ---------- khởi động ----------
  document.querySelector('.nav-toggle').addEventListener('click', (e) => {
    const nav = document.querySelector('.nav');
    nav.classList.toggle('open');
    e.currentTarget.setAttribute('aria-expanded', nav.classList.contains('open'));
  });
  if ('scrollRestoration' in history) history.scrollRestoration = 'manual';
  app.addEventListener('click', onTickerClick);
  window.addEventListener('hashchange', router);
  auth.ready = initAuth();
  router();
})();
