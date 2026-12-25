'use strict';

// Release metadata and destinations are maintained here.
const CFDECK_SITE = Object.freeze({
  version: '0.0.8',
  repository: 'https://github.com/barogram/CFDeck',
  get assetName() { return 'CFDeck-' + this.version + '-unsigned.ipa'; },
  get macName() { return 'CFDeck-' + this.version + '-macOS-arm64.dmg'; },
  checksumName: 'SHA256SUMS',
  defaultLanguage: 'zh-CN',
});

const english = {
  skip: 'Skip to content',
  navPrivacy: 'Privacy',
  navFeatures: 'Features',
  navDownload: 'Get CFDeck',
  eyebrow: 'Built natively for iPhone, iPad and Mac',
  headline1: 'Everyday Cloudflare',
  headline2: 'Handled, right here',
  lead: 'Check traffic, renewals and failed deployments at a glance. Search DNS, manage Tunnels, upload to R2 or roll back a Pages deployment.',
  downloadIPA: 'Download IPA',
  downloadMac: 'Mac DMG',
  requirement: 'iOS / iPadOS 26+ · macOS 26+ (Apple Silicon)',
  signingShort: 'Sign the IPA before installation. The Mac app is not notarized.',
  illustrationTag: 'Layout illustration',
  workspace: 'WORKSPACE',
  yourCloud: 'Your Cloudflare',
  connectedTogether: 'Everyday services, together',
  nativeChip: 'SwiftUI · Native interaction',
  featuresEyebrow: 'Overview · Last 24 complete hours',
  featuresTitle: 'See what needs attention',
  featuresIntro:
    'See traffic for all domains by default, or choose a single domain. See upcoming renewals, offline tunnels, Worker errors and failed Pages deployments together.',
  networkTitle: 'Domains & networking',
  networkCopy:
    'Search records across domains, filter by type or proxy status and check public DNS answers. Manage Tunnels, hostnames and Access.',
  storageTitle: 'Files & email',
  storageCopy:
    'Browse R2 objects, upload files, copy links and review bucket policies. Manage Email Routing rules and forwarding destinations.',
  computeTitle: 'Compute & AI',
  computeCopy:
    'Schedule Workers, split traffic and manage Pages variables, builds and logs. Review AI Gateway and Workers AI usage.',
  nativeEyebrow: 'Privacy & security',
  nativeTitle: 'Local by default. No telemetry.',
  nativeCopy:
    'CFDeck encrypts accounts locally and calls your configured services directly. Neither the app nor this site includes ads or behavioral tracking. The app sends no crash reports and runs no background polling.',
  nativeItem1: 'Sync is off by default. Compare and merge encrypted accounts manually via iCloud Drive or WebDAV. You keep the sync key.',
  nativeItem2: 'Accounts imported by sync start read-only. Enable token management to review account, domain and user permissions.',
  nativeItem3: 'Set an optional HTTP or SOCKS5 proxy for the app. Connecting to a local service may prompt for local network access.',
  securityLink: 'Data flows and security limits ↗',
  downloadEyebrow: 'Open source · In your hands',
  downloadTitle: 'Keep your services close',
  downloadCopy:
    'Choose a download for iPhone, iPad or Mac. CFDeck is an independent open-source project, unaffiliated with Cloudflare.',
  releaseNotes: 'Release notes',
  checksums: 'IPA checksum',
  macChecksum: 'DMG checksum',
  installNote:
    'The IPA requires iOS or iPadOS 26 or later and your own signature. The Mac app requires macOS 26 or later on Apple silicon. It is ad hoc signed and has not been notarized by Apple.',
  starCopy: 'If CFDeck is useful to you, give it a Star on GitHub. Found a problem? Open an Issue.',
};
const accessible = {
  nav: ['主导航', 'Main navigation'],
  illustration: [
    '功能布局示意，非真实产品截图',
    'Feature layout illustration, not a product screenshot',
  ],
  services: ['支持的 Cloudflare 产品', 'Supported Cloudflare products'],
};
const chinese = new Map(
  [...document.querySelectorAll('[data-i18n]')].map((element) => [
    element.dataset.i18n,
    element.textContent,
  ]),
);

function applyLanguage(language) {
  const isEnglish = language === 'en';
  document.documentElement.lang = isEnglish ? 'en' : 'zh-CN';
  document.title = isEnglish
    ? 'CFDeck · Everyday Cloudflare, together'
    : 'CFDeck · Cloudflare，随手管理';
  document.querySelector('meta[name="description"]').content = isEnglish
    ? 'CFDeck is a native Apple app for everyday Cloudflare services. Manage networking, storage, compute and AI on iPhone, iPad and Mac.'
    : 'CFDeck 是 Apple 原生的 Cloudflare 常用服务聚合应用，在 iPhone、iPad 和 Mac 上管理网络、存储、计算和 AI。';
  for (const element of document.querySelectorAll('[data-i18n]')) {
    const key = element.dataset.i18n;
    element.textContent = isEnglish ? english[key] : chinese.get(key);
  }
  for (const element of document.querySelectorAll('[data-label]')) {
    element.setAttribute('aria-label', accessible[element.dataset.label][isEnglish ? 1 : 0]);
  }
  const button = document.getElementById('language');
  button.textContent = isEnglish ? '中文' : 'EN';
  button.lang = isEnglish ? 'zh-CN' : 'en';
  button.setAttribute('aria-label', isEnglish ? '切换为简体中文' : 'Switch to English');
  try {
    localStorage.setItem('cfdeck.site.language', isEnglish ? 'en' : 'zh-CN');
  } catch {
    /* Storage is optional for a static page. */
  }
}

const tag = 'v' + CFDECK_SITE.version;
const release = CFDECK_SITE.repository + '/releases/tag/' + tag;
const assetBase = CFDECK_SITE.repository + '/releases/download/' + tag + '/';
const destinations = {
  repository: CFDECK_SITE.repository,
  release,
  download: assetBase + CFDECK_SITE.assetName,
  mac: assetBase + CFDECK_SITE.macName,
  macChecksum: assetBase + CFDECK_SITE.macName + '.sha256',
  checksums: assetBase + CFDECK_SITE.checksumName,
  issues: CFDECK_SITE.repository + '/issues',
  security: CFDECK_SITE.repository + '/blob/main/SECURITY.md',
  license: CFDECK_SITE.repository + '/blob/main/LICENSE',
};
for (const element of document.querySelectorAll('[data-link]'))
  element.href = destinations[element.dataset.link];
for (const element of document.querySelectorAll('[data-version]')) element.textContent = tag;
document
  .getElementById('language')
  .addEventListener('click', () =>
    applyLanguage(document.documentElement.lang === 'en' ? 'zh-CN' : 'en'),
  );
let language = CFDECK_SITE.defaultLanguage;
try {
  if (localStorage.getItem('cfdeck.site.language') === 'en') language = 'en';
} catch {
  /* Continue with the default language. */
}
applyLanguage(language);
