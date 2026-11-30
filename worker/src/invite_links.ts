import type { Hono } from 'hono'
import type { AppEnv } from './app.ts'

const privacy = {
  'Cache-Control': 'no-store',
  'Referrer-Policy': 'no-referrer',
  'X-Content-Type-Options': 'nosniff',
}
const fingerprint = /^(?:[0-9A-F]{2}:){31}[0-9A-F]{2}$/
const packageName = 'biz.wisemap.family_share'
const bundleId = 'biz.wisemap.familyShare'

const playStore = 'https://play.google.com/store/apps/details?id=' + packageName
const appStore = 'https://apps.apple.com/app/id6839227117'

function distributionUrl(value: string | undefined, platform: 'android' | 'ios') {
  if (!value) return undefined
  try {
    const url = new URL(value)
    if (url.protocol !== 'https:' || url.username || url.password) return undefined
    if (platform === 'android') {
      return url.host === 'play.google.com' ? url.href : undefined
    }
    if (url.host === 'apps.apple.com' ||
        (url.host === 'testflight.apple.com' && /^\/join\/[A-Za-z0-9]+\/?$/.test(url.pathname))) {
      return url.href
    }
  } catch { return undefined }
}

function escapeAttribute(value: string) {
  return value.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;')
}

function storeLink(id: string, value: string, label: string) {
  return '<a class="button store" id="' + id + '" href="' + escapeAttribute(value) + '">' + label + '</a>'
}

export function registerInviteLinks(app: Hono<AppEnv>) {
  app.get('/.well-known/assetlinks.json', c => {
    const certs = (c.env.ANDROID_APP_CERTS ?? '').split(',').map(s => s.trim().toUpperCase())
      .filter(cert => fingerprint.test(cert))
    return c.json(certs.length ? [{
      relation: ['delegate_permission/common.handle_all_urls'],
      target: { namespace: 'android_app', package_name: packageName, sha256_cert_fingerprints: certs },
    }] : [], 200, privacy)
  })
  app.get('/.well-known/apple-app-site-association', c => {
    const team = c.env.IOS_TEAM_ID ?? ''
    return c.json({ applinks: { details: /^[A-Z0-9]{10}$/.test(team) ? [{
      appIDs: [team + '.' + bundleId], components: [{ '/': '/invite/*' }],
    }] : [] } }, 200, privacy)
  })
  app.get('/invite-open.js', c => c.body(`
const button = document.getElementById('open-app');
const iosButton = document.getElementById('open-ios');
const link = new URL(location.href);
if (button && /^\\/invite\\/[a-f0-9]{32}$/.test(link.pathname) && link.protocol === 'https:') {
  const fallback = document.getElementById('android-store').href;
  button.href = 'intent://' + link.host + link.pathname +
    '#Intent;scheme=https;package=biz.wisemap.family_share;S.browser_fallback_url=' +
    encodeURIComponent(fallback) + ';end';
  button.hidden = false;
}
if (iosButton && /^\\/invite\\/[a-f0-9]{32}$/.test(link.pathname) && link.protocol === 'https:') {
  iosButton.href = 'sukusuku://app' + link.pathname;
  iosButton.hidden = false;
}
`, 200, { ...privacy, 'Content-Type': 'application/javascript; charset=utf-8' }))

  app.get('/invite/:code', c => {
    if (!/^[a-f0-9]{32}$/.test(c.req.param('code'))) return c.notFound()
    const ua = c.req.header('User-Agent') ?? ''
    const android = /Android/i.test(ua)
    const ios = /iPhone|iPad|iPod/i.test(ua)
    const androidStore = distributionUrl(c.env.ANDROID_STORE_URL, 'android') ?? playStore
    const iosStore = distributionUrl(c.env.IOS_STORE_URL, 'ios') ?? appStore
    const iosStoreLabel = iosStore.startsWith('https://testflight.apple.com/')
      ? 'TestFlightでインストール'
      : 'Apple Storeでインストール'
    c.header('Vary', 'User-Agent')
    c.header('Content-Security-Policy', "default-src 'none'; img-src 'self'; script-src 'self'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'")
    return c.html(`<!doctype html><html lang="ja"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>すくすくへの招待</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#fff;color:#392920;font:1rem/1.55 system-ui,sans-serif}
main{position:relative;max-width:28rem;min-height:calc(100svh - 20px);margin:10px auto;padding:24px 22px max(18px,env(safe-area-inset-bottom)) 28px;background:#f7ead6;border:6px solid #977356;border-left-width:17px;border-radius:18px;box-shadow:0 3px 0 #b99775,inset 0 0 0 1px #ccaf8e;display:flex;flex-direction:column;align-items:center;text-align:center}
main::before{content:"";position:absolute;left:-17px;top:5%;height:90%;width:21px;background:linear-gradient(to bottom,#9b7455 0 4px,transparent 4px 100%) top/100% 14% repeat-y;pointer-events:none}
.legal{display:flex;flex-wrap:wrap;justify-content:center;gap:8px 16px;font-size:.8rem}
.legal a{color:#624332}
.brand{display:flex;align-items:center;justify-content:center;gap:12px;font-size:1.65rem;font-weight:750}
.brand img{border-radius:12px}
h1{margin:12px 0 4px;font-size:2rem;letter-spacing:.08em}
p{margin:0}
.collage{display:block;width:min(100%,20rem);height:auto;margin:18px 0;padding:5px;background:#fff6e4;box-shadow:2px 3px #ccaf8e}
.actions{width:100%;display:grid;gap:9px}
.button{display:grid;place-items:center;min-height:48px;padding:8px 14px;border:1px solid #825a46;border-radius:26px;background:#784e3b;color:#fff;font-weight:650;text-decoration:none}
.store{background:#fcf4e7;color:#624332}
.help{color:#624332;font-size:.75rem}
a:focus-visible,button:focus-visible{outline:3px solid #51382a;outline-offset:2px}
[hidden]{display:none!important}
</style>
<main>
<header><div class="brand"><img src="/invite-art/app-icon.png" width="48" height="48" alt="">すくすく</div><h1>招待状</h1><p>家族のアルバムに招待されました。</p></header>
<img class="collage" src="/invite-art/family-collage.jpg" width="860" height="860" alt="家族の思い出の写真">
<div class="actions">
${android ? '<a id="open-app" class="button" hidden>すくすくで開く</a>' : ''}
${ios ? '<a id="open-ios" class="button" hidden>すくすくで開く</a>' : ''}
${!android ? storeLink('ios-store', iosStore, iosStoreLabel) : ''}
${!ios ? storeLink('android-store', androidStore, 'Google Playでインストール') : ''}
<p class="help">インストール後は、家族から届いた元の招待リンクをもう一度開いてください。アプリが開かないときは、SafariまたはChromeで開いてから「すくすくで開く」を押してください。</p>
</div>
<nav class="legal" aria-label="アプリについて"><a href="https://sukusuku.wisemap.biz/privacy-policy/">プライバシーポリシー</a><a href="https://sukusuku.wisemap.biz/terms/">利用規約</a></nav>
<script src="/invite-open.js" defer></script>
</main></html>`, 200, privacy)
  })
}
