// Runs in the page before Orrery's own code, only in the iPhone and iPad app. It adds Google sign-in, reminders and a part in Settings.
// Reminders use the web app's own lists, so both follow the same rules. If one is missing after a web update, only that part stops.
(function () {
  const port = window.webkit?.messageHandlers?.orrery;
  if (!port || window.orreryApp) return;
  const native = (what, more) => port.postMessage({ do: what, ...more }), el = (id) => document.getElementById(id);

  // ---- Reminders. Kept on this device, so an iPad doesn't repeat what the iPhone already said.
  const KEY = 'ios-remind', R = { on: false, at: '09:00', before: 7 };
  try { Object.assign(R, JSON.parse(localStorage.getItem(KEY))); } catch { /* starts fresh */ }
  const about = { device: 'iPhone', allowed: 'unknown', until: 0 };
  let last = '', waiting = null, said = '';

  const two = (n) => String(n).padStart(2, '0'), iso = (d) => `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}`;
  const day = (s, add = 0) => { const [y, m, d] = s.split('-').map(Number); return new Date(y, m - 1, d + add); };
  const names = (list) => (list.length > 4 ? [...list.slice(0, 3), `${list.length - 3} more`] : list).join(', ').replace(/, ([^,]*)$/, ' and $1');

  // One reminder a day at most, with everything that day is about.
  function plan(now = new Date()) {
    if (!R.on) return [];
    const [h, min] = R.at.split(':').map(Number), at = (d) => new Date(d.getFullYear(), d.getMonth(), d.getDate(), h, min).getTime();
    const today = iso(now), first = iso(at(now) > now.getTime() + 5000 ? now : day(today, 1)), days = new Map();
    const put = (d, kind, name) => { if (d < first) return; const x = days.get(d) || { now: [], soon: [], todo: [] }; if (!x[kind].includes(name)) x[kind].push(name); days.set(d, x); };
    if (typeof getAllExpiringEntries === 'function') getAllExpiringEntries().forEach((e) => {
      if (!/^\d{4}-\d\d-\d\d$/.test(e.expiry)) return;
      put(e.expiry, 'now', e.name);
      if (R.before) put(iso(day(e.expiry, -R.before)), 'soon', e.name);
    });
    // Something late comes up at the next chance.
    if (typeof upkeepList === 'function') upkeepList().forEach((u) => put(u.due < first ? first : u.due, 'todo', u.name));
    // iPhones keep 64 at most. Opening Orrery adds the rest.
    return [...days].sort((a, b) => (a[0] < b[0] ? -1 : 1)).slice(0, 60).map(([d, x]) => ({
      id: 'day-' + d, at: at(day(d)), title: x.now.length ? 'Expires today' : x.soon.length ? 'About to expire' : 'Home upkeep',
      body: [x.now.length && (x.now.length && !x.soon.length && !x.todo.length ? names(x.now) : `Today: ${names(x.now)}`), x.soon.length && `In ${R.before === 1 ? '1 day' : R.before + ' days'}: ${names(x.soon)}`, x.todo.length && (x.now.length || x.soon.length ? `To do: ${names(x.todo)}` : names(x.todo))].filter(Boolean).join('\n'),
    }));
  }
  async function schedule() {
    let list; try { list = plan(); } catch { return; } // not ready yet
    const k = JSON.stringify(list); if (k === last) return;
    last = k;
    try { waiting = await native('plan', { list }); draw(); } catch { last = ''; }
  }
  async function know(what) { try { const now = await native(what); if (now === 'granted' && about.allowed !== 'granted') last = ''; about.allowed = now; } catch { /* asked again later */ } draw(); }
  async function change(p) {
    Object.assign(R, p); try { localStorage.setItem(KEY, JSON.stringify(R)); } catch { /* not kept */ }
    said = ''; draw();
    if (p.on) await know('ask');
    schedule();
  }
  async function test() {
    await know('ask');
    const ok = about.allowed === 'granted' && await native('test').catch(() => false);
    said = ok ? 'It comes in 5 seconds. Lock your device or stay here.' : about.allowed === 'denied' ? '' : "That didn't work."; draw();
  }

  // ---- The part in Settings, in the same style as the rest
  function draw() {
    const box = el('ios-box'); if (!box) return;
    const until = about.until ? new Date(about.until).toLocaleString('en-US', { weekday: 'long', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' }) : '';
    const days = [[0, 'No'], [1, '1 day'], [3, '3 days'], [7, '1 week'], [14, '2 weeks'], [30, '30 days']];
    box.innerHTML = `<div class="name hue h-red"><svg width="20" height="20" aria-hidden="true"><use href="#i-bell"/></svg>Orrery on this ${about.device}</div>
      <label class="check1"><input id="ios-on" type="checkbox" ${R.on ? 'checked' : ''}>Remind me about expiry dates and upkeep</label>
      ${R.on && about.allowed === 'denied' ? `<small class="late" role="alert">Notifications are off for Orrery in your ${about.device}'s settings.</small><button type="button" class="line" id="ios-settings">Open ${about.device} settings</button>` : ''}
      ${R.on ? `<label class="between"><span>At</span><input id="ios-at" type="time" value="${R.at}" style="width:auto"></label>
      <label class="between"><span>Also before something expires</span><select id="ios-before" style="width:auto">${days.map(([v, t]) => `<option value="${v}" ${v === R.before ? 'selected' : ''}>${t}</option>`).join('')}</select></label>
      <button type="button" class="line" id="ios-test">Send a test</button>${said ? `<small role="status">${said}</small>` : ''}
      <small>At most one a day. ${waiting === null ? '' : waiting ? `${waiting} ${waiting === 1 ? 'day is' : 'days are'} set. ` : 'Nothing is coming up. '}Open Orrery here after changing things on another device, so this ${about.device} knows.</small>` : ''}
      ${until ? `<small>This app opens until ${until}. Renew it from your Mac before then. Nothing is lost if you're late.</small>` : ''}`;
    const on = (id, what, f) => el(id)?.addEventListener(what, f);
    on('ios-on', 'change', (e) => change({ on: e.target.checked }));
    on('ios-at', 'blur', (e) => /^\d\d:\d\d/.test(e.target.value) && e.target.value.slice(0, 5) !== R.at && change({ at: e.target.value.slice(0, 5) }));
    on('ios-before', 'change', (e) => change({ before: +e.target.value }));
    on('ios-test', 'click', test); on('ios-settings', 'click', () => native('settings').catch(() => {}));
  }

  async function look() { // a reminder was tapped
    if (typeof openUrgent === 'function' && await native('tapped').catch(() => false)) openUrgent();
  }

  window.orreryApp = { signIn: () => native('signIn'), look, plan };
  Object.defineProperty(navigator, 'standalone', { value: true, configurable: true });

  const theme = () => { native('theme', { theme: document.documentElement.dataset.theme || 'auto' }).catch(() => {}); };
  const wake = async () => { try { Object.assign(about, await native('about')); } catch { /* keeps what it had */ } draw(); schedule(); look(); };
  window.addEventListener('load', () => {
    theme(); new MutationObserver(theme).observe(document.documentElement, { attributeFilter: ['data-theme'] });
    const where = el('module-settings')?.querySelector('.col');
    if (where) { const box = document.createElement('div'); box.id = 'ios-box'; box.className = 'block'; where.append(box); }
    wake();
    setInterval(schedule, 15000); // picks up changes here and ones that sync in
  });
  document.addEventListener('visibilitychange', () => { document.hidden ? schedule() : wake(); });
})();
