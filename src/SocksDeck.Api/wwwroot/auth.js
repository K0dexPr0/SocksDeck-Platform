"use strict";

window.SocksDeckAuth = (() => {
  const pendingKey = "socksdeck.oidc.pending";
  let config = null;
  let discovery = null;
  let accessToken = null;
  let expiresAt = 0;
  let idTokenClaims = null;
  let localSession = false;
  let csrfToken = null;

  function base64UrlEncode(bytes) {
    let binary = "";
    for (let i = 0; i < bytes.length; i += 1) binary += String.fromCharCode(bytes[i]);
    return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
  }

  function base64UrlDecode(value) {
    const normalized = value.replace(/-/g, "+").replace(/_/g, "/");
    const padded = normalized + "=".repeat((4 - normalized.length % 4) % 4);
    const binary = atob(padded);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
    return bytes;
  }

  function decodeJsonPart(value) {
    return JSON.parse(new TextDecoder().decode(base64UrlDecode(value)));
  }

  function randomValue(byteCount) {
    const bytes = new Uint8Array(byteCount);
    crypto.getRandomValues(bytes);
    return base64UrlEncode(bytes);
  }

  async function sha256Base64Url(value) {
    const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
    return base64UrlEncode(new Uint8Array(digest));
  }

  function clearPending() {
    sessionStorage.removeItem(pendingKey);
  }

  function clearLocalSession() {
    accessToken = null;
    expiresAt = 0;
    idTokenClaims = null;
    localSession = false;
    csrfToken = null;
  }

  async function getDiscovery() {
    if (discovery) return discovery;
    if (!config || !config.oidcConfigured) throw new Error("El proveedor OIDC no está configurado.");

    const authority = config.authority;
    const discoveryUrl = authority.replace(/\/+$/, "") + "/.well-known/openid-configuration";
    const response = await fetch(discoveryUrl, { cache: "no-store", credentials: "omit" });
    if (!response.ok) throw new Error("No fue posible consultar la configuración OIDC.");
    const document = await response.json();

    if (document.issuer !== authority ||
        !isHttpsUrl(document.authorization_endpoint) ||
        !isHttpsUrl(document.token_endpoint) ||
        !isHttpsUrl(document.jwks_uri)) {
      throw new Error("La configuración OIDC no coincide con el emisor HTTPS esperado.");
    }
    discovery = document;
    return discovery;
  }

  function isHttpsUrl(value) {
    try { return new URL(value).protocol === "https:"; }
    catch (_) { return false; }
  }

  async function login() {
    const document = await getDiscovery();
    const state = randomValue(32);
    const nonce = randomValue(32);
    const verifier = randomValue(64);
    const challenge = await sha256Base64Url(verifier);

    sessionStorage.setItem(pendingKey, JSON.stringify({
      state: state,
      nonce: nonce,
      verifier: verifier,
      createdAt: Date.now()
    }));

    const authorization = new URL(document.authorization_endpoint);
    authorization.searchParams.set("client_id", config.clientId);
    authorization.searchParams.set("response_type", "code");
    authorization.searchParams.set("redirect_uri", config.redirectUri);
    authorization.searchParams.set("scope", config.scope);
    authorization.searchParams.set("state", state);
    authorization.searchParams.set("nonce", nonce);
    authorization.searchParams.set("code_challenge", challenge);
    authorization.searchParams.set("code_challenge_method", "S256");
    window.location.assign(authorization.toString());
  }

  async function verifyIdToken(token, expectedNonce, document) {
    const parts = token.split(".");
    if (parts.length !== 3) throw new Error("El proveedor devolvió un ID token inválido.");

    const header = decodeJsonPart(parts[0]);
    const claims = decodeJsonPart(parts[1]);
    if (header.crit || !header.kid || !["RS256", "ES256", "PS256"].includes(header.alg))
      throw new Error("El ID token usa un algoritmo o encabezado no permitido.");

    const jwksResponse = await fetch(document.jwks_uri, { cache: "no-store", credentials: "omit" });
    if (!jwksResponse.ok) throw new Error("No fue posible verificar la firma del ID token.");
    const jwks = await jwksResponse.json();
    const jwk = Array.isArray(jwks.keys) ? jwks.keys.find(key =>
      key.kid === header.kid && (!key.use || key.use === "sig") &&
      (!key.alg || key.alg === header.alg) &&
      (!Array.isArray(key.key_ops) || key.key_ops.includes("verify"))) : null;
    if (!jwk) throw new Error("No se encontró la clave pública del ID token.");

    let importAlgorithm;
    let verifyAlgorithm;
    if (header.alg === "RS256") {
      importAlgorithm = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
      verifyAlgorithm = { name: "RSASSA-PKCS1-v1_5" };
    } else if (header.alg === "PS256") {
      importAlgorithm = { name: "RSA-PSS", hash: "SHA-256" };
      verifyAlgorithm = { name: "RSA-PSS", saltLength: 32 };
    } else {
      if (jwk.crv !== "P-256") throw new Error("La curva de firma OIDC no está permitida.");
      importAlgorithm = { name: "ECDSA", namedCurve: "P-256" };
      verifyAlgorithm = { name: "ECDSA", hash: "SHA-256" };
    }

    const publicKey = await crypto.subtle.importKey("jwk", jwk, importAlgorithm, false, ["verify"]);
    const valid = await crypto.subtle.verify(
      verifyAlgorithm,
      publicKey,
      base64UrlDecode(parts[2]),
      new TextEncoder().encode(parts[0] + "." + parts[1])
    );
    if (!valid) throw new Error("La firma del ID token no es válida.");

    const now = Math.floor(Date.now() / 1000);
    const audiences = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
    if (claims.iss !== document.issuer ||
        !audiences.includes(config.clientId) ||
        (claims.azp && claims.azp !== config.clientId) ||
        (audiences.length > 1 && claims.azp !== config.clientId) ||
        typeof claims.sub !== "string" || claims.sub.length === 0 ||
        !Number.isFinite(claims.iat) || claims.iat > now + 60 ||
        !Number.isFinite(claims.exp) || claims.exp <= now ||
        (Number.isFinite(claims.nbf) && claims.nbf > now + 60) ||
        claims.nonce !== expectedNonce) {
      throw new Error("El ID token no cumple la validación de emisor, audiencia, vigencia o nonce.");
    }
    return claims;
  }

  async function handleCallback() {
    const query = new URLSearchParams(window.location.search);
    const code = query.get("code");
    const error = query.get("error");
    if (!code && !error) return false;

    let pending;
    try { pending = JSON.parse(sessionStorage.getItem(pendingKey) || "null"); }
    catch (_) { pending = null; }
    clearPending();

    try {
      if (!pending || Date.now() - pending.createdAt > 10 * 60 * 1000 ||
          query.get("state") !== pending.state)
        throw new Error("La respuesta de inicio de sesión no coincide con esta sesión.");
      if (error) throw new Error("El proveedor OIDC rechazó el acceso: " + (query.get("error_description") || error));

      const oidcDocument = await getDiscovery();
      const body = new URLSearchParams();
      body.set("grant_type", "authorization_code");
      body.set("client_id", config.clientId);
      body.set("code", code);
      body.set("redirect_uri", config.redirectUri);
      body.set("code_verifier", pending.verifier);

      const tokenResponse = await fetch(oidcDocument.token_endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json" },
        body: body.toString(),
        cache: "no-store",
        credentials: "omit",
        redirect: "error"
      });
      if (!tokenResponse.ok) throw new Error("El intercambio del código OIDC fue rechazado.");
      const tokens = await tokenResponse.json();
      if (!tokens.access_token || !tokens.id_token ||
          String(tokens.token_type || "").toLowerCase() !== "bearer" ||
          !Number.isFinite(tokens.expires_in) || tokens.expires_in <= 0)
        throw new Error("El proveedor no devolvió los tokens requeridos.");

      const claims = await verifyIdToken(tokens.id_token, pending.nonce, oidcDocument);
      accessToken = tokens.access_token;
      expiresAt = Date.now() + (tokens.expires_in * 1000);
      idTokenClaims = claims;
      window.history.replaceState({}, window.document.title, window.location.pathname);
      return true;
    } catch (errorDuringCallback) {
      window.history.replaceState({}, window.document.title, window.location.pathname);
      clearLocalSession();
      throw errorDuringCallback;
    }
  }

  function configure(publicConfig) {
    config = publicConfig;
  }

  function isAuthenticated() {
    return localSession || Boolean(accessToken && expiresAt > Date.now() + 15000);
  }

  async function getCsrfToken() {
    if (csrfToken) return csrfToken;
    const response = await fetch("/api/v1/auth/csrf", {
      method: "GET", cache: "no-store", credentials: "same-origin"
    });
    if (!response.ok) throw new Error("No se pudo preparar la protección CSRF.");
    const result = await response.json();
    if (!result.requestToken) throw new Error("El servidor no entregó un token CSRF.");
    csrfToken = result.requestToken;
    return csrfToken;
  }

  async function getBootstrapStatus() {
    const response = await fetch("/api/v1/auth/bootstrap/status", {
      cache: "no-store", credentials: "same-origin"
    });
    if (!response.ok) throw new Error("No se pudo consultar el estado de configuración inicial.");
    return response.json();
  }

  async function restoreLocalSession() {
    try {
      await getCsrfToken();
      const response = await fetch("/api/v1/auth/session", {
        cache: "no-store", credentials: "same-origin"
      });
      if (!response.ok) {
        localSession = false;
        return false;
      }
      const result = await response.json();
      if (!result.authenticated || !result.subject) return false;
      localSession = true;
      idTokenClaims = {
        sub: result.subject,
        email: result.email || "",
        name: result.email || "Administrador SocksDeck"
      };
      return true;
    } catch (_) {
      localSession = false;
      return false;
    }
  }

  async function localPost(path, payload) {
    const token = await getCsrfToken();
    const response = await fetch(path, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "X-SocksDeck-CSRF": token
      },
      body: JSON.stringify(payload),
      cache: "no-store",
      credentials: "same-origin",
      redirect: "error"
    });
    if (!response.ok) {
      let data = null;
      try { data = await response.json(); } catch (_) { }
      if (response.status === 401) throw new Error("Correo o contraseña incorrectos, o cuenta temporalmente bloqueada.");
      if (response.status === 409) throw new Error("La configuración inicial ya fue completada o existe un conflicto.");
      if (response.status === 429) throw new Error("Demasiados intentos. Espera antes de volver a intentarlo.");
      if (response.status === 400 && data && data.error === "csrf_validation_failed")
        throw new Error("La protección de sesión expiró. Recarga la página e inténtalo nuevamente.");
      throw new Error(data && data.error ? String(data.error) : "No se pudo completar la autenticación.");
    }
    csrfToken = null;
    if (!await restoreLocalSession())
      throw new Error("El servidor no pudo establecer una sesión autenticada.");
  }

  async function loginLocal(email, password) {
    await localPost("/api/v1/auth/login", { email: email, password: password });
  }

  async function bootstrapLocalOwner(data) {
    await localPost("/api/v1/auth/bootstrap", data);
  }

  function getClaims() {
    return idTokenClaims;
  }

  async function apiFetch(path, options, tenantId) {
    if (!isAuthenticated()) {
      clearLocalSession();
      window.location.replace("/");
      throw new Error("La sesión expiró. Inicia sesión nuevamente.");
    }
    const requestOptions = options || {};
    const headers = new Headers(requestOptions.headers || {});
    headers.set("Accept", "application/json");
    if (tenantId) headers.set("X-SocksDeck-Tenant", tenantId);

    let credentials = "omit";
    if (localSession) {
      credentials = "same-origin";
      const method = String(requestOptions.method || "GET").toUpperCase();
      if (!["GET", "HEAD", "OPTIONS", "TRACE"].includes(method))
        headers.set("X-SocksDeck-CSRF", await getCsrfToken());
    } else {
      headers.set("Authorization", "Bearer " + accessToken);
    }

    const response = await fetch(path, {
      ...requestOptions,
      headers: headers,
      cache: "no-store",
      credentials: credentials
    });
    if (response.status === 401) clearLocalSession();
    return response;
  }

  async function logout() {
    if (localSession) {
      try {
        const token = await getCsrfToken();
        await fetch("/api/v1/auth/logout", {
          method: "POST",
          headers: { "X-SocksDeck-CSRF": token },
          cache: "no-store",
          credentials: "same-origin"
        });
      } catch (_) { }
    }
    clearLocalSession();
    window.location.replace("/");
  }

  return {
    configure: configure,
    login: login,
    handleCallback: handleCallback,
    isAuthenticated: isAuthenticated,
    getClaims: getClaims,
    apiFetch: apiFetch,
    logout: logout,
    getBootstrapStatus: getBootstrapStatus,
    restoreLocalSession: restoreLocalSession,
    loginLocal: loginLocal,
    bootstrapLocalOwner: bootstrapLocalOwner
  };
})();
