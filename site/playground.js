'use strict';
(() => {
  const domains = ['example.org', 'example.net'];
  const traffic = [12, 9, 7, 5, 4, 8, 22, 39, 65, 88, 77, 64, 69, 82, 96, 71, 66, 55, 58, 46, 33, 29, 24, 18];
  const initialRecords = () => [
    { id: 1, type: 'A', name: 'blog.example.org', content: '192.0.2.24', proxy: true, ttl: 'Auto' },
    { id: 2, type: 'CNAME', name: 'docs.example.org', content: 'pages.example.org', proxy: true, ttl: 'Auto' },
    { id: 3, type: 'A', name: 'home.example.net', content: '198.51.100.18', proxy: false, ttl: '300' },
    { id: 4, type: 'TXT', name: 'example.org', content: 'v=spf1 include:_spf.example.org ~all', proxy: false, ttl: '3600' },
  ];
  let language = 'zh-CN';
  let active = 'overview';
  let domain = '';
  let metric = 'requests';
  let search = '';
  let proxyFilter = '';
  let records = initialRecords();
  let selectedRecord = null;
  let share = 90;
  let appliedShare = 90;
  let showLogs = false;
  let notice = '';
  let root;
  let live;
  const t = (zh, en) => language === 'en' ? en : zh;
  const fmt = n => new Intl.NumberFormat(language).format(n);
  const node = (tag, cls, text) => {
    const item = document.createElement(tag);
    if (cls) item.className = cls;
    if (text !== undefined) item.textContent = text;
    return item;
  };
  const append = (parent, ...items) => { items.filter(Boolean).forEach(item => parent.append(item)); return parent; };
  const button = (title, action, cls = 'pg-button') => {
    const item = node('button', cls, title);
    item.type = 'button';
    item.addEventListener('click', action);
    return item;
  };
  const icon = (name, size = 18) => {
    const paths = {
      overview: ['M3 3h7v7H3z', 'M14 3h7v7h-7z', 'M3 14h7v7H3z', 'M14 14h7v7h-7z'],
      dns: ['M12 8v8', 'M5 17l7-9 7 9', 'M12 8a3 3 0 1 0 0-6 3 3 0 0 0 0 6', 'M5 22a3 3 0 1 0 0-6 3 3 0 0 0 0 6', 'M19 22a3 3 0 1 0 0-6 3 3 0 0 0 0 6'],
      workers: ['M13 2 4 14h7l-1 8 10-13h-7z'],
      globe: ['M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0', 'M3 12h18', 'M12 3c5 5 5 13 0 18-5-5-5-13 0-18'],
      search: ['M17 10a7 7 0 1 1-14 0 7 7 0 0 1 14 0', 'm15 15 6 6'],
      refresh: ['M20 7v5h-5', 'M20 12a8 8 0 1 0-2 6'],
      edit: ['m14 4 6 6', 'm4 14 12-12 6 6-12 12H4z'],
      cloud: ['M7 18h11a4 4 0 0 0 0-8 6 6 0 0 0-11-3 5 5 0 0 0 0 11'],
      close: ['m6 6 12 12', 'M18 6 6 18'],
      check: ['m5 12 4 4L20 5'],
    };
    const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    svg.setAttribute('viewBox', '0 0 24 24');
    svg.setAttribute('width', size);
    svg.setAttribute('height', size);
    svg.setAttribute('aria-hidden', 'true');
    svg.setAttribute('fill', 'none');
    svg.setAttribute('stroke', 'currentColor');
    svg.setAttribute('stroke-width', '1.65');
    svg.setAttribute('stroke-linecap', 'round');
    svg.setAttribute('stroke-linejoin', 'round');
    for (const d of paths[name] || []) {
      const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
      path.setAttribute('d', d);
      svg.append(path);
    }
    return svg;
  };
  const select = (label, entries, value, action) => {
    const item = node('select', 'pg-select');
    item.setAttribute('aria-label', label);
    for (const [key, title] of entries) {
      const opt = node('option', '', title);
      opt.value = key;
      item.append(opt);
    }
    item.value = value;
    item.addEventListener('change', () => action(item.value));
    return item;
  };
  const announce = text => { notice = text; if (live) live.textContent = text; };
  function render() {
    root = document.getElementById('playground');
    if (!root) return;
    root.replaceChildren();
    const shell = node('div', 'pg-shell');
    const chrome = node('div', 'pg-chrome');
    const controls = node('div', 'pg-window-controls');
    controls.setAttribute('aria-hidden', 'true');
    append(controls, node('i'), node('i'), node('i'));
    const tabs = node('div', 'pg-tabs');
    tabs.setAttribute('role', 'tablist');
    tabs.setAttribute('aria-label', t('体验页面', 'Preview pages'));
    const titles = [t('概览', 'Overview'), 'DNS', 'Workers'];
    ['overview', 'dns', 'workers'].forEach((key, i) => {
      const tab = button('', () => { active = key; selectedRecord = null; notice = ''; render(); }, 'pg-tab' + (active === key ? ' pg-active' : ''));
      append(tab, icon(key), node('span', '', titles[i]));
      tab.setAttribute('role', 'tab');
      tab.setAttribute('aria-selected', String(active === key));
      tab.setAttribute('id', 'pg-tab-' + key);
      tab.setAttribute('aria-controls', 'pg-panel');
      tab.tabIndex = active === key ? 0 : -1;
      tab.addEventListener('keydown', event => {
        const offset = event.key === 'ArrowRight' ? 1 : event.key === 'ArrowLeft' ? -1 : 0;
        if (!offset) return;
        event.preventDefault();
        active = ['overview', 'dns', 'workers'][(i + offset + 3) % 3];
        selectedRecord = null;
        render();
        document.getElementById('pg-tab-' + active).focus();
      });
      tabs.append(tab);
    });
    const reset = button('', () => {
      domain = ''; metric = 'requests'; search = ''; proxyFilter = ''; records = initialRecords();
      selectedRecord = null; share = 90; appliedShare = 90; showLogs = false;
      notice = t('已恢复初始数据', 'Preview reset'); render();
    }, 'pg-reset');
    append(reset, icon('refresh', 16), node('span', '', t('重置', 'Reset')));
    reset.setAttribute('aria-label', t('重置演示数据', 'Reset preview data'));
    append(chrome, controls, tabs, reset);
    const panel = node('div', 'pg-panel');
    panel.id = 'pg-panel';
    panel.setAttribute('role', 'tabpanel');
    panel.setAttribute('aria-labelledby', 'pg-tab-' + active);
    if (active === 'overview') renderOverview(panel);
    if (active === 'dns') renderDNS(panel);
    if (active === 'workers') renderWorkers(panel);
    live = node('div', 'pg-notice', notice);
    live.setAttribute('role', 'status');
    live.setAttribute('aria-live', 'polite');
    const footer = node('div', 'pg-footer');
    append(footer, node('span', 'pg-sample-dot'), node('span', '', t('交互演示 · 数据仅保存在此页', 'Interactive preview · Data stays on this page')));
    append(shell, chrome, panel, live, footer);
    root.append(shell);
  }
  function heading(title, subtitle) {
    const header = node('div', 'pg-heading');
    append(header, node('h3', '', title), node('p', '', subtitle));
    return header;
  }
  function renderOverview(panel) {
    append(panel, heading(t('你的 Cloudflare', 'Your Cloudflare'), t('今天需要留意的事', 'What needs your attention')));
    const warning = node('div', 'pg-attention');
    append(warning, node('span', 'pg-attention-icon', '◷'), node('span', '', t('example.org 将在 12 天后到期', 'example.org expires in 12 days')), node('span', 'pg-attention-tag', t('域名到期', 'Renewal')));
    panel.append(warning);
    const grid = node('div', 'pg-overview-grid');
    const card = node('div', 'pg-card pg-chart-card');
    const top = node('div', 'pg-card-top');
    const picker = select(t('流量域名', 'Traffic domain'), [['', t('全部域名', 'All domains')], ...domains.map(d => [d, d])], domain, value => { domain = value; render(); });
    append(top, append(node('div', 'pg-domain-picker'), icon('globe'), picker), node('span', 'pg-period', t('近 24 小时', 'Last 24 hours')));
    card.append(top);
    // 分别累加两个站点每小时的值，确保切换后总数和图表一致。
    const hours = traffic.map((amount, index) => {
      const blog = amount * (index < 13 ? 60 : 98);
      const docs = amount * 130 - blog;
      const selected = [blog, docs].map((requests, i) => ({
        requests, bytes: requests * (i ? 3800 : 1800) * (index === 14 ? 2 : 1),
        visits: Math.round(requests / (i ? 4 : 9) * (index > 17 ? 1.6 : 1)),
      })).filter((_, i) => !domain || domain === domains[i]);
      const sum = key => selected.reduce((n, item) => n + item[key], 0);
      return {requests: sum('requests'), bytes: sum('bytes'), visits: sum('visits')};
    });
    const total = key => hours.reduce((sum, hour) => sum + hour[key], 0);
    const peak = Math.max(...hours.map(hour => hour[metric]));
    const metrics = node('div', 'pg-metrics');
    [['requests', t('请求量', 'Requests'), fmt(total('requests'))], ['bytes', t('传输量', 'Transfer'), (total('bytes') / 1e9).toFixed(2) + ' GB'], ['visits', t('访问次数', 'Visits'), fmt(total('visits'))]].forEach(([key, title, value]) => {
      const metricButton = button('', () => { metric = key; render(); }, 'pg-metric' + (metric === key ? ' pg-metric-active' : ''));
      metricButton.setAttribute('aria-pressed', String(metric === key));
      append(metricButton, node('span', 'pg-metric-label', title), node('strong', '', value));
      metrics.append(metricButton);
    });
    card.append(metrics);
    const chart = node('div', 'pg-chart');
    chart.setAttribute('role', 'group');
    chart.setAttribute('aria-label', t('逐小时流量，聚焦柱形查看详情', 'Hourly traffic. Focus a bar for details.'));
    const detail = node('div', 'pg-chart-detail', t('点选柱形查看每小时数据', 'Select a bar for hourly data'));
    hours.forEach((hour, index) => {
      const number = hour[metric];
      const value = metric === 'bytes' ? (number / 1e6).toFixed(1) + ' MB' : fmt(number);
      const text = String(index).padStart(2, '0') + ':00 · ' + value;
      const bar = button('', () => { detail.textContent = text; }, 'pg-bar');
      bar.style.height = (number / peak * 91 + 3).toFixed(2) + '%';
      bar.setAttribute('aria-label', text);
      bar.addEventListener('mouseenter', () => { detail.textContent = text; });
      bar.addEventListener('focus', () => { detail.textContent = text; });
      chart.append(bar);
    });
    const axis = node('div', 'pg-axis');
    ['00:00', '08:00', '16:00', '23:00'].forEach(hour => axis.append(node('span', '', hour)));
    append(card, chart, axis, detail);
    const status = node('div', 'pg-card pg-health');
    status.append(node('h4', '', t('运行状态', 'Service health')));
    const rings = node('div', 'pg-rings');
    [[2, t('生效域名', 'Active domains'), ''], [1, t('健康隧道', 'Healthy tunnel'), ' pg-ring-mint']].forEach(([number, title, cls]) => {
      const item = node('div', 'pg-ring-wrap');
      const ring = node('div', 'pg-ring' + cls);
      append(ring, node('strong', '', String(number)), node('span', '', '/' + number));
      append(item, ring, node('span', 'pg-ring-label', title));
      rings.append(item);
    });
    append(status, rings, append(node('div', 'pg-health-line'), node('span', '', 'Workers · 24h'), node('strong', '', t('3 次错误', '3 errors'))), append(node('div', 'pg-health-line'), node('span', '', 'Pages'), node('span', 'pg-good', t('已部署', 'Deployed'))));
    append(grid, card, status);
    panel.append(grid);
    const quick = node('div', 'pg-quick-cards');
    [['DNS', t('找到并修改一条解析记录', 'Find and edit a DNS record'), 'dns'], ['Workers', t('查看日志与版本分流', 'Inspect logs and traffic splits'), 'workers']].forEach(([title, copy, key]) => {
      const item = button('', () => { active = key; render(); }, 'pg-quick');
      append(item, icon(key), append(node('span'), node('strong', '', title), node('small', '', copy)), node('span', 'pg-arrow', '↗'));
      quick.append(item);
    });
    panel.append(quick);
  }
  function renderDNS(panel) {
    append(panel, heading(t('DNS 记录', 'DNS records'), t('试试搜索 blo，再点开记录修改', 'Search blo, then open a record to edit it')));
    const filters = node('div', 'pg-dns-filters');
    const searchBox = node('label', 'pg-search');
    const field = node('input');
    field.type = 'search'; field.placeholder = t('搜索名称或内容', 'Search name or content'); field.value = search;
    field.setAttribute('aria-label', t('搜索 DNS 记录', 'Search DNS records'));
    append(searchBox, icon('search', 17), field);
    const table = node('div', 'pg-records');
    field.addEventListener('input', () => { search = field.value; renderRecords(table); });
    append(filters, searchBox, select(t('代理状态', 'Proxy status'), [['', t('全部代理状态', 'All states')], ['on', t('已代理', 'Proxied')], ['off', t('仅 DNS', 'DNS only')]], proxyFilter, value => { proxyFilter = value; renderRecords(table); }));
    append(panel, filters, table);
    renderRecords(table);
    if (selectedRecord !== null) renderEditor(panel);
  }
  function renderRecords(table) {
    table.replaceChildren();
    const query = search.trim().toLocaleLowerCase();
    const found = records.filter(row => (!query || (row.name + ' ' + row.content).toLowerCase().includes(query)) && (!proxyFilter || row.proxy === (proxyFilter === 'on')));
    for (const row of found) {
      const item = node('div', 'pg-record');
      const main = button('', () => { selectedRecord = row.id; render(); }, 'pg-record-main');
      append(main, node('span', 'pg-record-type', row.type), append(node('span', 'pg-record-text'), node('strong', '', row.name), node('small', '', row.content + ' · TTL ' + (row.ttl === 'Auto' ? t('自动', 'Auto') : row.ttl + 's'))));
      const state = button('', () => {
        row.proxy = !row.proxy;
        if (row.proxy) row.ttl = 'Auto';
        renderRecords(table);
        announce(t('已更新代理状态，仅影响演示数据', 'Proxy status updated in this preview'));
      }, 'pg-proxy' + (row.proxy ? ' pg-proxied' : ''));
      append(state, icon('cloud', 21), node('span', '', row.proxy ? t('已代理', 'Proxied') : t('仅 DNS', 'DNS only')));
      state.setAttribute('aria-label', row.name + ' · ' + t('切换代理', 'Toggle proxy'));
      state.setAttribute('aria-pressed', String(row.proxy));
      state.disabled = row.type === 'TXT';
      const edit = button('', () => { selectedRecord = row.id; render(); }, 'pg-icon-button');
      edit.append(icon('edit', 17));
      edit.setAttribute('aria-label', t('编辑 ', 'Edit ') + row.name);
      append(item, main, state, edit);
      table.append(item);
    }
    if (!found.length) table.append(node('div', 'pg-empty', t('没有匹配的记录', 'No matching records')));
    const count = node('p', 'pg-result-count', t(found.length + ' 条记录', found.length + (found.length === 1 ? ' record' : ' records')));
    table.append(count);
  }
  function renderEditor(panel) {
    const row = records.find(item => item.id === selectedRecord);
    if (!row) return;
    const editor = node('form', 'pg-editor');
    editor.setAttribute('aria-label', t('编辑 DNS 记录', 'Edit DNS record'));
    const head = node('div', 'pg-editor-head');
    const close = button('', () => { selectedRecord = null; render(); }, 'pg-icon-button');
    close.append(icon('close', 17)); close.setAttribute('aria-label', t('关闭编辑', 'Close editor'));
    append(head, node('strong', '', row.name), close);
    const fields = node('div', 'pg-editor-fields');
    const contentLabel = node('label', 'pg-field', t('记录内容', 'Content'));
    const content = node('input', 'pg-input'); content.value = row.content; content.required = true; content.maxLength = 240;
    contentLabel.append(content);
    const ttlLabel = node('label', 'pg-field', 'TTL');
    const ttl = select('TTL', [['Auto', t('自动', 'Auto')], ['300', t('5 分钟', '5 minutes')], ['3600', t('1 小时', '1 hour')]], row.ttl, () => {});
    ttlLabel.append(ttl);
    const proxyLabel = node('label', 'pg-check');
    const proxy = node('input'); proxy.type = 'checkbox'; proxy.checked = row.proxy; proxy.disabled = row.type === 'TXT';
    ttl.disabled = proxy.checked;
    proxy.addEventListener('change', () => { ttl.disabled = proxy.checked; if (proxy.checked) ttl.value = 'Auto'; });
    append(proxyLabel, proxy, node('span', '', t('启用 Cloudflare 代理', 'Enable Cloudflare proxy')));
    const submit = node('button', 'pg-button pg-primary', t('保存记录', 'Save record')); submit.type = 'submit';
    append(fields, contentLabel, ttlLabel);
    append(editor, head, fields, proxyLabel, submit);
    editor.addEventListener('submit', event => {
      event.preventDefault();
      const value = content.value.trim();
      const ipv4 = /^(\d{1,3}\.){3}\d{1,3}$/;
      if (row.type === 'A' && (!ipv4.test(value) || value.split('.').some(number => Number(number) > 255))) {
        content.setCustomValidity(t('请输入有效的 IPv4 地址', 'Enter a valid IPv4 address'));
        content.reportValidity(); return;
      }
      if (!value) return;
      row.content = value; row.proxy = proxy.checked; row.ttl = proxy.checked ? 'Auto' : ttl.value;
      selectedRecord = null; notice = t('记录已保存，仅影响演示数据', 'Record saved in this preview'); render();
    });
    content.addEventListener('input', () => content.setCustomValidity(''));
    panel.append(editor);
    requestAnimationFrame(() => { if (editor.isConnected) editor.scrollIntoView({ block: 'nearest', behavior: 'auto' }); });
  }
  function renderWorkers(panel) {
    append(panel, heading('Workers', t('调整版本分流，看看一次请求的日志', 'Adjust traffic between versions and inspect a request')));
    const card = node('div', 'pg-card');
    const top = node('div', 'pg-worker-top');
    append(top, append(node('div', 'pg-worker-name'), icon('workers', 23), append(node('span'), node('strong', '', 'edge-api'), node('small', '', 'edge-api.example.workers.dev'))), node('span', 'pg-deployed', t('运行中', 'Running')));
    card.append(top);
    const stats = node('div', 'pg-worker-stats');
    [[t('24 小时调用', 'Requests · 24h'), '14,728'], [t('错误率', 'Error rate'), '0.02%'], [t('CPU 时间 · P50', 'CPU time · P50'), '1.8 ms']].forEach(([title, value]) => append(stats, append(node('div'), node('span', '', title), node('strong', '', value))));
    card.append(stats);
    const split = node('div', 'pg-split');
    append(split, node('h4', '', t('版本分流', 'Traffic split')));
    const versions = node('div', 'pg-versions');
    const stable = node('strong', '', ''); const rollout = node('strong', '', '');
    append(versions, append(node('div'), node('span', '', t('v12 · 当前版本', 'v12 · Stable')), stable), append(node('div'), node('span', '', t('v13 · 新版本', 'v13 · New')), rollout));
    const range = node('input', 'pg-range'); range.type = 'range'; range.min = '0'; range.max = '100'; range.step = '5'; range.value = String(share);
    range.setAttribute('aria-label', t('当前版本的流量比例', 'Stable version traffic percentage'));
    const apply = button(t('应用分流', 'Apply split'), () => {
      appliedShare = share; apply.disabled = true; applied.textContent = t('当前分配 ', 'Live split ') + appliedShare + '% / ' + (100 - appliedShare) + '%';
      announce(t('已应用分流，仅影响演示数据', 'Traffic split applied in this preview'));
    }, 'pg-button pg-primary');
    const applied = node('span', 'pg-applied', '');
    const updateRange = () => { share = Number(range.value); stable.textContent = share + '%'; rollout.textContent = (100 - share) + '%'; apply.disabled = share === appliedShare; };
    range.addEventListener('input', updateRange); updateRange();
    applied.textContent = t('当前分配 ', 'Live split ') + appliedShare + '% / ' + (100 - appliedShare) + '%';
    append(split, versions, range, append(node('div', 'pg-split-bottom'), applied, apply));
    append(card, split);
    panel.append(card);
    const logButton = button(showLogs ? t('收起日志', 'Hide logs') : t('查看请求日志', 'View request logs'), () => { showLogs = !showLogs; render(); }, 'pg-button pg-log-button');
    logButton.setAttribute('aria-expanded', String(showLogs));
    panel.append(logButton);
    if (showLogs) {
      const logs = node('div', 'pg-logs');
      const title = node('div', 'pg-log-title', t('最近请求 · 演示数据', 'Recent requests · Preview data'));
      logs.append(title);
      [['12:42:08', '200', 'GET /api/status', '2 ms'], ['12:41:56', '200', 'GET /api/articles', '4 ms'], ['12:41:31', '404', 'GET /favicon.ico', '1 ms']].forEach(([time, code, route, duration]) => {
        append(logs, append(node('div', 'pg-log'), node('span', '', time), node('span', 'pg-log-code' + (code === '404' ? ' pg-log-warn' : ''), code), node('code', '', route), node('span', '', duration)));
      });
      panel.append(logs);
    }
  }
  window.initPlayground = lang => {
    const next = lang === 'en' ? 'en' : 'zh-CN';
    if (next !== language) notice = '';
    language = next; render();
  };
})();
