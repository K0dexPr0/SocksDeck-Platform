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
assert.match(app, /\/api\/v1\/me\/tenants/);
assert.match(auth, /X-SocksDeck-Tenant/);
assert.match(app, /textContent/);
assert.doesNotMatch(app, /innerHTML/, "untrusted API values must not be inserted as HTML");
assert.match(app, /nodes\/enrollment-tokens/);
assert.match(app, /action: "revoke"/);

console.log("SocksDeck web panel security contract tests passed.");

assert.match(html, /id="local-login-form"/);
assert.match(html, /id="bootstrap-form"/);
assert.match(auth, /credentials: "same-origin"/);
assert.match(auth, /X-SocksDeck-CSRF/);
assert.match(auth, /loginLocal/);
assert.match(auth, /bootstrapLocal/);
assert.match(app, /localAuthEnabled/);
assert.match(app, /local-auth\/status/);

assert.match(html, /id="host-services-card"/);
assert.match(html, /id="host-services-audit-table"/);
assert.match(html, /id="host-service-confirmation"/);
assert.ok(app.includes("/api/v1/host/services"));
assert.match(app, /host-service-confirmation/);
assert.match(app, /hostServices/);

assert.match(html, /id="proxy-card"/);
assert.match(html, /id="proxy-user-form"/);
assert.match(html, /id="proxy-users-table"/);
assert.match(app, /\/api\/v1\/tenant\/proxy\/3proxy\/users/);
assert.match(app, /loadThreeProxy/);
assert.match(app, /proxyUsername/);
assert.match(app, /let hostServices = \[\]/, "host service state must be declared in strict mode");
const proxyRenderer = app.split("function renderProxyUsers()")[1].split("async function createProxyUser")[0];
assert.doesNotMatch(proxyRenderer, /client\.expiresAt/, "protocol-client expiry controls must not run in proxy-user rendering");
const protocolRenderer = app.split("function renderProtocolClients()")[1].split("function showProtocolShareLink")[0];
assert.match(protocolRenderer, /if \(client\.expiresAt\)/, "protocol client expiry renewal must be rendered in the protocol client list");
const proxyCreator = app.split("async function createProxyUser")[1].split("async function loadProtocolClients")[0];
assert.match(proxyCreator, /catch \(error\)[\s\S]*?await loadThreeProxy\(\)/, "proxy creation errors must refresh proxy state");

assert.match(html, /id="protocols-card"/);
assert.match(html, /id="xray-client-form"/);
assert.match(html, /id="singbox-client-form"/);
assert.match(html, /id="protocol-share-link"/);
assert.match(app, /\/api\/v1\/tenant\/protocols\/xray\/vless-reality\/clients/);
assert.match(app, /\/api\/v1\/tenant\/protocols\/sing-box\/shadowsocks-2022\/clients/);
assert.match(app, /rotate-credential/);
assert.match(app, /share-link/);

assert.match(html, /id="agent-commands-card"/);
assert.match(html, /id="agent-command-history-table"/);
assert.match(app, /\/api\/v1\/tenant\/nodes\//);
assert.match(app, /host\.health\.get/);
assert.match(app, /host\.services\.list/);
assert.match(app, /agent\.version\.get/);
assert.match(app, /loadAgentCommands/);
