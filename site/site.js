'use strict';

const CFDECK_SITE = Object.freeze({
  version: '0.1.2',
  repository: 'https://github.com/barogram/CFDeck',
  defaultLanguage: 'zh-CN',
});

const english = {
  skip: 'Skip to content', try: 'Try online', features: 'Features', privacy: 'Privacy', download: 'Download',
  news: 'Row actions, network counts and account editor fixes', hero: 'One window for',
  lead: 'Check traffic, edit DNS and manage deployments on Mac, iPhone and iPad. Free and open source.',
  get: 'Get CFDeck', zoomMac: 'Enlarge the Mac screenshot', zoomPhone: 'Enlarge the iPhone screenshot',
  mac: 'Overview on Mac', phone: 'Overview on iPhone', close: 'Close',
  trialTitle: 'Take it for a spin',
  trialIntro: 'Switch domains or search DNS for “blo” and edit a record. No token required. Refresh to reset the sample data.',
  featuresTitle: 'Catch a problem and fix it',
  featuresIntro: 'See the last 24 hours of traffic across your domains, along with upcoming renewals, unhealthy tunnels and failed deployments.',
  dnsTitle: 'Which domain was it?',
  dnsCopy: 'Press ⌘K on Mac and type part of a name or IP address. Edit the matching record, then check the public DNS response.',
  deployTitle: 'Give a new Worker 5% of traffic',
  deployCopy: 'Save a version first, then choose how much traffic it gets. Bind D1, KV and R2 separately for Pages production and preview.',
  filesTitle: 'Paste screenshots into R2',
  filesCopy: 'Set up S3 credentials and a public URL. Paste or drop an image, then copy the Markdown link straight into your post.',
  network: 'Check tunnel health, route private hostnames and rotate Access service tokens.',
  mail: 'Compare routing status and rule counts across domains. Create an alias or change its destination.',
  ai: 'Check daily usage, generate embeddings or transcribe an audio file.',
  localTitle: 'Your accounts stay on your device',
  localCopy: 'CFDeck talks directly to Cloudflare. Access starts read-only. Select + to review the active token and allow changes locally. No telemetry or resident background process.',
  sync: 'Settings are encrypted locally. Sync manually via iCloud Drive or WebDAV if you choose. Automatic update checks are off by default.',
  security: 'Security', permissions: 'Token permissions', notes: 'Release notes',
  dmg: 'Download DMG', ipa: 'Download IPA',
  macInstall: 'Open the DMG and drag CFDeck to Applications. The app is ad hoc signed and has not been notarized by Apple.',
  phoneInstall: 'The IPA is unsigned. Sign it with your own development certificate before installing.',
  capabilities: 'Supported actions', guide: 'Installation and setup', independent: 'An independent open-source project. No affiliation with Cloudflare.', feedback: 'Report an issue',
};

const { version, repository, defaultLanguage } = CFDECK_SITE;
const base = repository + '/releases/download/v' + version + '/';
const mac = base + 'CFDeck-' + version + '-macOS-arm64.dmg';
const destinations = {
  mac, macHash: mac + '.sha256', ipa: base + 'CFDeck-' + version + '-unsigned.ipa',
  ipaHash: base + 'SHA256SUMS', release: repository + '/releases/tag/v' + version,
};
document.querySelectorAll('[data-link]').forEach(link => { link.href = destinations[link.dataset.link]; });
document.querySelectorAll('[data-version]').forEach(el => { el.textContent = 'v' + version; });

const language = document.getElementById('language');
const initialTitle = document.title;
const translations = [];
for (const [attribute, prop] of [['i18n', 'textContent'], ['alt', 'alt'], ['label', 'ariaLabel']]) {
  for (const el of document.querySelectorAll('[data-' + attribute + ']')) {
    translations.push({ el, prop, zh: el[prop], en: english[el.dataset[attribute]] });
  }
}
function setLanguage(lang) {
  const en = lang === 'en';
  document.documentElement.lang = lang;
  document.title = en ? 'CFDeck · One window for Cloudflare' : initialTitle;
  language.lang = en ? defaultLanguage : 'en';
  language.textContent = en ? '中文' : 'EN';
  language.setAttribute('aria-label', en ? '切换到中文' : 'Switch to English');
  for (const item of translations) item.el[item.prop] = en ? item.en : item.zh;
  document.querySelector('[data-guide]').href = repository + '/blob/main/docs/getting-started' + (en ? '.en' : '') + '.md';
  window.initPlayground(lang);
}
language.hidden = false;
language.addEventListener('click', () => {
  setLanguage(language.lang);
  if (location.protocol.startsWith('http') && requestedLanguage) {
    const url = new URL(location.href);
    url.searchParams.set('lang', document.documentElement.lang);
    history.replaceState(null, '', url);
  }
  try { localStorage.setItem('cfdeck.site.language', document.documentElement.lang); }
  catch { /* Private browsing can disable storage. The switch still works for this page. */ }
});
let preferred = defaultLanguage;
try { if (localStorage.getItem('cfdeck.site.language') === 'en') preferred = 'en'; }
catch { /* Use the default language when storage is unavailable. */ }
const requestedLanguage = new URLSearchParams(location.search).get('lang');
setLanguage(['en', 'zh-CN'].includes(requestedLanguage) ? requestedLanguage : preferred);

const viewer = document.getElementById('viewer');
for (const shot of document.querySelectorAll('.screenshot')) {
  shot.addEventListener('click', event => {
    if (!viewer.showModal || event.metaKey || event.ctrlKey || event.shiftKey) return;
    event.preventDefault();
    const img = viewer.querySelector('img');
    img.src = shot.href;
    img.alt = shot.querySelector('img').alt;
    viewer.showModal();
  });
}
viewer.addEventListener('click', () => viewer.close());
