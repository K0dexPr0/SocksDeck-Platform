import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const root = "src/SocksDeck.Api/wwwroot/";
const [html, auth, app] = await Promise.all([
  readFile(root + "index.html", "utf8"),
  readFile(root + "auth.js", "utf8"),
  readFile(root + "app.js", "utf8")
]);

assert.match(html, /<script src="\/auth\.js" defer><\/script>/);
assert.match(html, /<script src="\/app\.js" defer><\/script>/);
assert.doesNotMatch(html, /<script\s*>/i, "the panel must not contain inline scripts");
assert.match(auth, /code_challenge_method", "S256"/);
assert.match(auth, /sessionStorage/);
assert.doesNotMatch(auth, /localStorage/, "OIDC tokens must not be persisted in localStorage");
assert.match(auth, /crypto\.subtle\.verify/);
assert.match(auth, /claims\.nonce !== expectedNonce/);
assert.match(auth, /claims\.iat/);
assert.doesNotMatch(auth, /offline_access/);
assert.doesNotMatch(auth, /sessionStorage\.setItem\(["']accessToken/);
assert.match(auth, /claims\.iss !== document\.issuer/);
assert.match(auth, /audiences\.includes\(config\.clientId\)/);
assert.match(auth, /X-SocksDeck-CSRF/);
assert.match(auth, /credentials: "same-origin"/);
assert.match(auth, /bootstrapLocalOwner/);
assert.match(auth, /loginLocal/);
assert.match(auth, /restoreLocalSession/);
assert.match(app, /\/api\/v1\/me\/tenants/);
assert.match(auth, /X-SocksDeck-Tenant/);
assert.match(app, /textContent/);
assert.doesNotMatch(app, /innerHTML/, "untrusted API values must not be inserted as HTML");
assert.match(app, /nodes\/enrollment-tokens/);
assert.match(app, /action: "revoke"/);
assert.match(html, /id="local-login-form"/);
assert.match(html, /id="bootstrap-form"/);
assert.match(app, /getBootstrapStatus/);
assert.match(app, /bootstrapLocalOwner/);
assert.match(html, /id="host-services-card"/);
assert.match(html, /id="host-services-body"/);
assert.match(app, /\/api\/v1\/tenant\/host\/services/);
assert.match(app, /makeHostActionButton/);
assert.match(app, /sing-box\.service/);
assert.match(html, /id="proxy-card"/);
assert.match(html, /id="proxy-inbound-form"/);
assert.match(html, /id="proxy-client-form"/);
assert.match(app, /createProxyInbound/);
assert.match(app, /createProxyClient/);
assert.match(app, /standaloneMode/);
assert.match(app, /api\/v1\/tenant\/proxies/);

console.log("SocksDeck web panel security contract tests passed.");
