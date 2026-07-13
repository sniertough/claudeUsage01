const limits = document.querySelector('#limits');
const refresh = document.querySelector('#refresh');
const notice = document.querySelector('#notice');
const plan = document.querySelector('#plan');
const updated = document.querySelector('#updated');
const dot = document.querySelector('#dot');
const state = document.querySelector('#state');

function resetText(value) {
  if (!value) return 'Reset time unavailable';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return 'Reset time unavailable';
  const seconds = Math.max(0, Math.round((date - Date.now()) / 1000));
  if (seconds < 60) return 'Resets in under a minute';
  if (seconds < 86400) return `Resets in ${Math.floor(seconds / 3600)}h ${Math.floor(seconds % 3600 / 60)}m`;
  return `Resets ${date.toLocaleString([], { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' })}`;
}

function renderRow(row) {
  const percent = Math.max(0, Math.min(100, Number(row.percent) || 0));
  const item = document.createElement('article'); item.className = 'limit';
  const line = document.createElement('div'); line.className = 'line';
  const label = document.createElement('span'); label.className = 'label'; label.textContent = row.label || 'Usage limit';
  const value = document.createElement('span'); value.className = 'percentage'; value.textContent = `${Math.round(percent)}%`;
  line.append(label, value);
  const track = document.createElement('div'); track.className = 'track';
  const bar = document.createElement('div'); bar.className = `bar${percent >= 95 ? ' danger' : percent >= 80 ? ' warning' : ''}`; bar.style.width = `${percent}%`; track.append(bar);
  const subline = document.createElement('div'); subline.className = 'subline';
  const used = document.createElement('span'); used.textContent = percent >= 95 ? 'Nearly at limit' : percent >= 80 ? 'Approaching limit' : 'Available';
  const reset = document.createElement('span'); reset.className = 'reset'; reset.textContent = resetText(row.resets_at);
  subline.append(used, reset); item.append(line, track, subline); return item;
}

function showNotice(message, error = false) { notice.hidden = !message; notice.className = `notice${error ? ' error' : ''}`; notice.textContent = message || ''; }

function render(data) {
  const status = data._status || 'error';
  plan.textContent = data._plan || 'Claude';
  limits.replaceChildren();
  const rows = Array.isArray(data._rows) ? data._rows : [];
  if (rows.length) rows.forEach(row => limits.append(renderRow(row)));
  else { const empty = document.createElement('div'); empty.className = 'loading'; empty.textContent = 'No usage limits were returned.'; limits.append(empty); }
  const fetched = data._fetched_at ? new Date(data._fetched_at) : null;
  updated.textContent = fetched && !Number.isNaN(fetched) ? `Updated ${fetched.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}` : 'Update unavailable';
  dot.className = status === 'live' ? '' : status === 'stale' ? 'stale' : 'error';
  state.textContent = status === 'live' ? 'Live' : status === 'stale' ? 'Cached' : 'Needs attention';
  const messages = { no_token: 'Claude Code is not logged in for this Windows account. Run `claude` and complete sign-in, then refresh.', auth: 'The Claude Code session needs to be refreshed. Open `claude`, sign in if prompted, then refresh.', rate_limit: 'Claude temporarily rate-limited this endpoint. Cached data will remain visible until the retry window ends.', network: 'Could not reach Claude. Cached data is shown when available.', server: data.detail || 'The local dashboard could not run the usage script.' };
  showNotice(messages[data._error], status === 'error');
}

async function load(force = false) {
  refresh.disabled = true; refresh.classList.add('loading');
  try {
    const response = await fetch(`/api/usage${force ? '?force=1' : ''}`, { cache: 'no-store' });
    const data = await response.json(); render(data);
  } catch (_) {
    render({ _status: 'error', _error: 'network', _rows: [] });
  } finally { refresh.disabled = false; refresh.classList.remove('loading'); }
}
refresh.addEventListener('click', () => load(true));
load();
setInterval(() => load(false), 10 * 60 * 1000);
