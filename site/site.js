'use strict';

// Release metadata and destinations are maintained here.
const CFDECK_SITE = Object.freeze({
  version: '0.0.1',
  repository: 'https://github.com/barogram/CFDeck',
  assetName: 'CFDeck-0.0.1-unsigned.ipa',
  checksumName: 'SHA256SUMS',
  defaultLanguage: 'zh-CN',
});

const english = {
  skip: 'Skip to content',
  navFeatures: 'Features',
  navDownload: 'Get CFDeck',
  eyebrow: 'Built natively for iPhone and iPad',
  headline1: 'Everyday Cloudflare',
  headline2: 'Handled, right here',
  lead: 'From DNS and Tunnel to R2, Workers and AI. Keep your everyday services in one native app. Check what is running and take care of the next task.',
  downloadIPA: 'Download IPA',
  viewSource: 'View source',
  requirement: 'iOS / iPadOS 26+',
  signingShort: 'Unsigned IPA. Sign with your own certificate before installing.',
  illustrationTag: 'Layout illustration',
  workspace: 'WORKSPACE',
  yourCloud: 'Your Cloudflare',
  connectedTogether: 'Everyday services, together',
  nativeChip: 'SwiftUI · Native interaction',
  featuresEyebrow: 'Less switching for the everyday tasks',
  featuresTitle: 'Organized around what you do',
  featuresIntro:
    'Connect a Cloudflare account and choose the features you need. Share one token across products, or assign dedicated tokens to specific features.',
  networkTitle: 'Domains & networking',
  networkCopy:
    'Find and change DNS records. Manage Tunnels, hostname mappings and Access. Work on public entry points and access settings together.',
  storageTitle: 'Files & email',
  storageCopy:
    'Browse R2 objects, upload files, copy links and review bucket policies. Manage Email Routing rules and forwarding destinations.',
  computeTitle: 'Compute & AI',
  computeCopy:
    'Review Workers and Pages. Manage AI Gateway routes and model aliases. Check usage and try Workers AI inference.',
  nativeEyebrow: 'At home on your Apple devices',
  nativeTitle: 'Light, clear, made for the device',
  nativeCopy:
    'Built with Swift and SwiftUI. Native navigation, forms and system sharing bring familiar interactions to iPhone and iPad.',
  nativeItem1: 'Simplified Chinese by default, with an English option',
  nativeItem2: 'Credentials stay on the device, with account state preserved',
  nativeItem3: 'Run the Mac Catalyst source target through Xcode',
  downloadEyebrow: 'Open source · In your hands',
  downloadTitle: 'Keep your services close',
  downloadCopy:
    'Download the iPhone and iPad package or build from source. CFDeck is an independent open-source project, unaffiliated with Cloudflare.',
  releaseNotes: 'Release notes',
  checksums: 'SHA256 checksums',
  installNote:
    'Requires iOS / iPadOS 26 or later. The IPA is unsigned and must be signed before installation. It cannot be installed directly like an App Store app. Run Mac Catalyst from source in Xcode.',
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
    ? 'CFDeck is a native Apple app for everyday Cloudflare services. Manage networking, storage, compute and AI on iPhone and iPad.'
    : 'CFDeck 是 Apple 原生的 Cloudflare 常用服务聚合应用，在 iPhone 与 iPad 上管理网络、存储、计算和 AI。';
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
  checksums: assetBase + CFDECK_SITE.checksumName,
  issues: CFDECK_SITE.repository + '/issues',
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
