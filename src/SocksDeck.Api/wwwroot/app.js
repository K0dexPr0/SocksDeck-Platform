"use strict";

(() => {
  const byId = (id) => document.getElementById(id);
  let publicConfig = null;
  let tenants = [];
  let selectedTenantId = null;
  let currentRole = null;
  let nodes = [];
  let selectedCommandNodeId = null;
  let pendingLifecycle = null;
  let hostServices = [];
  let proxyUsers = [];
  let proxyStatus = null;
  let protocolClients = [];
  let lastProtocolShareLink = "";
  let lastProtocolShareTenantId = null;

  function show(element, visible) {
    element.classList.toggle("hidden", !visible);
  }

  function setText(id, value) {
    byId(id).textContent = value == null ? "" : String(value);
  }

  function notify(message, isError) {
    const toast = byId("toast");
    toast.textContent = message;
    toast.classList.toggle("notice-error", Boolean(isError));
    show(toast, true);
    window.setTimeout(() => show(toast, false), 4200);
  }

  function showLogin(message) {
    show(byId("login-view"), true);
    show(byId("dashboard-view"), false);
    show(byId("logout-button"), false);
    if (message) {
      setText("login-error", message);
      show(byId("login-error"), true);
    }
  }

  function showDashboard() {
    show(byId("login-view"), false);
    show(byId("dashboard-view"), true);
    show(byId("logout-button"), true);
    const claims = window.SocksDeckAuth.getClaims();
    setText("welcome-line", claims && (claims.name || claims.preferred_username || claims.sub)
      ? "Sesión iniciada como " + (claims.name || claims.preferred_username || claims.sub)
      : "Nodos y recursos de tu organización.");
  }

  async function readError(response) {
    let payload = null;
    try { payload = await response.json(); } catch (_) { }
    if (response.status === 401) return "La sesión expiró o el acceso fue rechazado. Inicia sesión nuevamente.";
    if (response.status === 403) return "Tu rol no tiene permisos para realizar esta operación.";
    if (response.status === 404) return "El recurso ya no existe o no pertenece a esta organización.";
    if (response.status === 409) return "La operación no es válida para el estado actual del nodo.";
    if (response.status === 429) return "Demasiadas solicitudes. Espera un momento e inténtalo de nuevo.";
    if (response.status >= 500) return "El servicio no está disponible temporalmente.";
    return payload && payload.error ? String(payload.error) : "La solicitud no pudo completarse.";
  }

  async function api(path, options, tenantId) {
    const response = await window.SocksDeckAuth.apiFetch(path, options, tenantId);
    if (response.status === 401) {
      showLogin("Tu sesión expiró. Vuelve a iniciar sesión.");
      throw new Error("Sesión expirada.");
    }
    if (!response.ok) throw new Error(await readError(response));
    if (response.status === 204) return null;
    return response.json();
  }

  async function loadTenants() {
    tenants = await api("/api/v1/me/tenants");
    const select = byId("tenant-select");
    select.replaceChildren();
    tenants.forEach((tenant) => {
      const option = document.createElement("option");
      option.value = tenant.tenantId;
      option.textContent = tenant.displayName + "  ·  " + tenant.role;
      select.appendChild(option);
    });

    if (!tenants.length) {
      selectedTenantId = null;
      setText("dashboard-error", "Tu identidad está autenticada, pero no tiene membresías activas. Solicita acceso al propietario de la organización.");
      show(byId("dashboard-error"), true);
      show(byId("enrollment-card"), false);
      byId("nodes-body").replaceChildren();
      show(byId("nodes-empty"), true);
      show(byId("nodes-table"), false);
      updateStats([]);
      return;
    }

    selectedTenantId = tenants[0].tenantId;
    select.value = selectedTenantId;
    await loadSelectedTenant();
  }

  async function loadSelectedTenant() {
    if (!selectedTenantId) return;
    selectedCommandNodeId = null;
    show(byId("agent-commands-card"), false);
    show(byId("token-result"), false);
    setText("enrollment-token", "");
    setText("token-expires", "");
    show(byId("dashboard-error"), false);
    const context = await api("/api/v1/tenant/context", {}, selectedTenantId);
    currentRole = context.role;
    await loadNodes();
    await loadHostServices();
    await loadThreeProxy();
    await loadProtocolClients();
    show(byId("enrollment-card"), currentRole === "owner" || currentRole === "admin");
  }

  async function loadHostServices() {
    try {
      const items = await api("/api/v1/host/services");
      hostServices = Array.isArray(items) ? items : [];
      show(byId("host-services-card"), true);
      show(byId("host-services-error"), false);
      renderHostServices();
      await loadHostServiceAudit();
    } catch (error) {
      hostServices = [];
      if (String(error.message).includes("forbidden") ||
          String(error.message).includes("not_authorized") ||
          String(error.message).includes("403")) {
        show(byId("host-services-card"), false);
        return;
      }
      show(byId("host-services-card"), true);
      show(byId("host-services-error"), true);
      setText("host-services-error", "No fue posible consultar los servicios administrables: " + error.message);
      show(byId("host-services-table"), false);
      show(byId("host-services-empty"), false);
    }
  }

  async function loadHostServiceAudit() {
    try {
      const events = await api("/api/v1/host/services/audit?limit=25");
      const body = byId("host-services-audit-body");
      body.replaceChildren();
      (Array.isArray(events) ? events : []).forEach((event) => {
        const row = document.createElement("tr");
        const date = document.createElement("td");
        date.textContent = formatDate(event.occurredAt);
        const operation = document.createElement("td");
        operation.textContent = event.operation;
        const service = document.createElement("td");
        service.textContent = event.serviceName;
        const outcome = document.createElement("td");
        outcome.textContent = event.outcome;
        const reason = document.createElement("td");
        reason.textContent = event.reason;
        row.append(date, operation, service, outcome, reason);
        body.appendChild(row);
      });
      show(byId("host-services-audit-empty"), body.children.length === 0);
      show(byId("host-services-audit-table"), body.children.length > 0);
    } catch (error) {
      show(byId("host-services-audit-empty"), true);
      setText("host-services-audit-empty", "No se pudo cargar la auditoría: " + error.message);
    }
  }

  function renderHostServices() {
    const body = byId("host-services-body");
    body.replaceChildren();
    hostServices.forEach((service) => {
      const row = document.createElement("tr");
      const name = document.createElement("td");
      name.textContent = service.service;
      const state = document.createElement("td");
      const status = document.createElement("span");
      status.className = "status " + (service.activeState === "active" ? "status-online" : "status-offline");
      status.textContent = service.loadState === "not-found"
        ? "No instalado"
        : service.activeState + " · " + service.subState;
      state.appendChild(status);
      const enabled = document.createElement("td");
      enabled.textContent = service.unitFileState || "—";
      const actionsCell = document.createElement("td");
      const actions = document.createElement("div");
      actions.className = "row-actions";
      if (service.loadState !== "not-found") {
        if (service.activeState === "active") {
          actions.appendChild(makeActionButton("Detener", {
            kind: "host-service", serviceName: service.service, action: "stop"
          }, true));
          actions.appendChild(makeActionButton("Reiniciar", {
            kind: "host-service", serviceName: service.service, action: "restart"
          }, false));
        } else {
          actions.appendChild(makeActionButton("Iniciar", {
            kind: "host-service", serviceName: service.service, action: "start"
          }, false));
        }
      }
      actionsCell.appendChild(actions);
      row.append(name, state, enabled, actionsCell);
      body.appendChild(row);
    });
    show(byId("host-services-empty"), hostServices.length === 0);
    show(byId("host-services-table"), hostServices.length > 0);
  }

  async function loadThreeProxy() {
    show(byId("proxy-card"), true);
    show(byId("proxy-user-form"), currentRole === "owner" || currentRole === "admin");
    show(byId("proxy-error"), false);
    try {
      proxyStatus = await api("/api/v1/tenant/proxy/3proxy/status", {}, selectedTenantId);
      const state = proxyStatus.status === "active" ? "Activo" :
        proxyStatus.status === "not_installed" ? "No instalado" : "Inactivo";
      setText("proxy-status", "3proxy: " + state + " · SOCKS5 TCP " +
        proxyStatus.socks5Port + " · HTTP CONNECT TCP " + proxyStatus.httpConnectPort);
      const host = window.location.hostname;
      setText("proxy-endpoints", "SOCKS5: " + host + ":" + proxyStatus.socks5Port +
        " · HTTP CONNECT: " + host + ":" + proxyStatus.httpConnectPort);
    } catch (error) {
      proxyStatus = null;
      setText("proxy-status", "Estado del motor no disponible.");
      setText("proxy-endpoints", "");
      setText("proxy-error", error.message);
      show(byId("proxy-error"), true);
    }

    try {
      proxyUsers = await api("/api/v1/tenant/proxy/3proxy/users", {}, selectedTenantId);
      renderProxyUsers();
    } catch (error) {
      proxyUsers = [];
      renderProxyUsers();
      setText("proxy-error", "No fue posible cargar los usuarios proxy: " + error.message);
      show(byId("proxy-error"), true);
    }
  }

  function renderProxyUsers() {
    const body = byId("proxy-users-body");
    body.replaceChildren();
    proxyUsers.forEach((user) => {
      const row = document.createElement("tr");
      const display = document.createElement("td");
      display.textContent = user.displayUsername;
      const credential = document.createElement("td");
      credential.textContent = user.proxyUsername;
      const state = document.createElement("td");
      const status = document.createElement("span");
      const expired = user.expiresAt && new Date(user.expiresAt).getTime() <= Date.now();
      status.className = "status " + (user.isEnabled && !expired ? "status-online" : "status-offline");
      status.textContent = expired ? "Vencido" : user.isEnabled ? "Activo" : "Deshabilitado";
      state.appendChild(status);
      const expiry = document.createElement("td");
      expiry.textContent = user.expiresAt ? formatDate(user.expiresAt) : "Sin vencimiento";
      const actionsCell = document.createElement("td");
      const actions = document.createElement("div");
      actions.className = "row-actions";
      if (currentRole === "owner" || currentRole === "admin") {
        const toggle = document.createElement("button");
        toggle.type = "button";
        toggle.className = "button button-small button-secondary";
        toggle.textContent = user.isEnabled ? "Deshabilitar" : "Habilitar";
        toggle.addEventListener("click", async () => {
          try {
            const result = await api("/api/v1/tenant/proxy/3proxy/users/" + encodeURIComponent(user.proxyUserId) +
              (user.isEnabled ? "/disable" : "/enable"), { method: "POST" }, selectedTenantId);
            notify(result && result.configuration === "pending_reconciliation"
              ? "Estado guardado; la configuración del motor está pendiente de sincronización."
              : "Estado del usuario proxy actualizado.", Boolean(result && result.configuration === "pending_reconciliation"));
            await loadThreeProxy();
          } catch (error) { notify(error.message, true); }
        });
        actions.appendChild(toggle);

        const rotate = document.createElement("button");
        rotate.type = "button";
        rotate.className = "button button-small button-secondary";
        rotate.textContent = "Cambiar contraseña";
        rotate.addEventListener("click", async () => {
          const password = window.prompt("Nueva contraseña (16–128 caracteres):");
          if (password === null) return;
          try {
            const result = await api("/api/v1/tenant/proxy/3proxy/users/" + encodeURIComponent(user.proxyUserId) +
              "/rotate-password", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ password: password })
              }, selectedTenantId);
            notify(result && result.configuration === "pending_reconciliation"
              ? "Contraseña guardada; la configuración del motor está pendiente de sincronización."
              : "Contraseña actualizada y configuración aplicada.",
              Boolean(result && result.configuration === "pending_reconciliation"));
            await loadThreeProxy();
          } catch (error) { notify(error.message, true); }
        });
        actions.appendChild(rotate);
      }
      actionsCell.appendChild(actions);
      row.append(display, credential, state, expiry, actionsCell);
      body.appendChild(row);
    });
    show(byId("proxy-users-empty"), proxyUsers.length === 0);
    show(byId("proxy-users-table"), proxyUsers.length > 0);
  }

  async function createProxyUser(event) {
    event.preventDefault();
    const button = byId("proxy-create");
    button.disabled = true;
    const expiresInput = byId("proxy-expires").value;
    const expiresAt = expiresInput ? new Date(expiresInput).toISOString() : null;
    try {
      const result = await api("/api/v1/tenant/proxy/3proxy/users", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          username: byId("proxy-username").value.trim(),
          password: byId("proxy-password").value,
          expiresAt: expiresAt
        })
      }, selectedTenantId);
      byId("proxy-user-form").reset();
      const pending = result && result.configuration === "pending_reconciliation";
      notify(pending
        ? "Usuario guardado; el motor proxy está pendiente de sincronización."
        : "Usuario proxy creado y configurado.", pending);
      await loadThreeProxy();
    } catch (error) {
      notify(error.message, true);
      await loadThreeProxy();
    } finally {
      button.disabled = false;
    }
  }

  async function loadProtocolClients() {
    if (lastProtocolShareTenantId && lastProtocolShareTenantId !== selectedTenantId) {
      showProtocolShareLink("");
    }
    show(byId("protocols-card"), true);
    const canManageProtocols = currentRole === "owner" || currentRole === "admin";
    show(byId("xray-client-form"), canManageProtocols);
    show(byId("singbox-client-form"), canManageProtocols);
    show(byId("protocols-error"), false);
    try {
      const status = await api("/api/v1/tenant/protocols/status", {}, selectedTenantId);
      setText("xray-engine-status", "Estado: " + status.xray.status + " · TCP " + status.xray.port);
      setText("singbox-engine-status", "Estado: " + status.singBox.status + " · TCP/UDP " + status.singBox.port);
    } catch (error) {
      setText("xray-engine-status", "Estado no disponible.");
      setText("singbox-engine-status", "Estado no disponible.");
      setText("protocols-error", error.message);
      show(byId("protocols-error"), true);
    }
    try {
      protocolClients = await api("/api/v1/tenant/protocols/clients", {}, selectedTenantId);
      renderProtocolClients();
    } catch (error) {
      protocolClients = [];
      renderProtocolClients();
      setText("protocols-error", "No fue posible cargar los clientes: " + error.message);
      show(byId("protocols-error"), true);
    }
  }

  function renderProtocolClients() {
    const body = byId("protocol-clients-body");
    body.replaceChildren();
    protocolClients.forEach((client) => {
      const row = document.createElement("tr");
      const engine = document.createElement("td");
      engine.textContent = client.engine === "xray"
        ? "Xray · VLESS + REALITY"
        : "sing-box · Shadowsocks 2022";
      const name = document.createElement("td");
      name.textContent = client.displayName + " (" + client.clientName + ")";
      const state = document.createElement("td");
      const expired = client.expiresAt && new Date(client.expiresAt).getTime() <= Date.now();
      const badge = document.createElement("span");
      badge.className = "status " + (client.isEnabled && !expired ? "status-online" : "status-offline");
      badge.textContent = expired ? "Vencido" : client.isEnabled ? "Activo" : "Deshabilitado";
      state.appendChild(badge);
      const expiry = document.createElement("td");
      expiry.textContent = client.expiresAt ? formatDate(client.expiresAt) : "Sin vencimiento";
      const actionsCell = document.createElement("td");
      const actions = document.createElement("div");
      actions.className = "row-actions";
      if (currentRole === "owner" || currentRole === "admin") {
        if (client.expiresAt) {
          const renew = document.createElement("button");
          renew.type = "button";
          renew.className = "button button-small button-secondary";
          renew.textContent = "Extender 30 días";
          renew.addEventListener("click", async () => {
            const now = Date.now();
            const currentExpiry = new Date(client.expiresAt).getTime();
            const nextExpiry = Math.min(
              Math.max(now, currentExpiry) + 30 * 24 * 60 * 60 * 1000,
              now + 730 * 24 * 60 * 60 * 1000
            );
            try {
              const result = await api("/api/v1/tenant/protocols/clients/" +
                encodeURIComponent(client.protocolClientId) + "/renew", {
                  method: "POST",
                  headers: { "Content-Type": "application/json" },
                  body: JSON.stringify({ expiresAt: new Date(nextExpiry).toISOString() })
                }, selectedTenantId);
              notify(result && result.configuration === "pending_reconciliation"
                ? "Vencimiento actualizado; sincronización pendiente."
                : "Vencimiento actualizado.",
                Boolean(result && result.configuration === "pending_reconciliation"));
              await loadProtocolClients();
            } catch (error) {
              notify(error.message, true);
              await loadProtocolClients();
            }
          });
          actions.appendChild(renew);
        }

        const share = document.createElement("button");
        share.type = "button";
        share.className = "button button-small button-secondary";
        share.textContent = "Enlace";
        share.addEventListener("click", async () => {
          try {
            const result = await api("/api/v1/tenant/protocols/clients/" +
              encodeURIComponent(client.protocolClientId) + "/share-link", {}, selectedTenantId);
            showProtocolShareLink(result.shareLink);
          } catch (error) { notify(error.message, true); }
        });
        actions.appendChild(share);

        const toggle = document.createElement("button");
        toggle.type = "button";
        toggle.className = "button button-small button-secondary";
        toggle.textContent = client.isEnabled ? "Deshabilitar" : "Habilitar";
        toggle.addEventListener("click", async () => {
          try {
            const result = await api("/api/v1/tenant/protocols/clients/" +
              encodeURIComponent(client.protocolClientId) +
              (client.isEnabled ? "/disable" : "/enable"), { method: "POST" }, selectedTenantId);
            notify(result && result.configuration === "pending_reconciliation"
              ? "Cambio guardado; los motores están pendientes de sincronización."
              : "Estado del cliente actualizado.",
              Boolean(result && result.configuration === "pending_reconciliation"));
            await loadProtocolClients();
          } catch (error) { notify(error.message, true); }
        });
        actions.appendChild(toggle);

        const rotate = document.createElement("button");
        rotate.type = "button";
        rotate.className = "button button-small button-secondary";
        rotate.textContent = "Rotar credencial";
        rotate.addEventListener("click", async () => {
          if (!window.confirm("La credencial anterior dejará de funcionar. ¿Continuar?")) return;
          showProtocolShareLink("");
          try {
            const result = await api("/api/v1/tenant/protocols/clients/" +
              encodeURIComponent(client.protocolClientId) + "/rotate-credential",
              { method: "POST" }, selectedTenantId);
            if (result && result.shareLink) showProtocolShareLink(result.shareLink);
            notify(result && result.configuration === "pending_reconciliation"
              ? "Credencial guardada; sincronización pendiente."
              : "Credencial rotada. Comparte el nuevo enlace con el cliente.",
              Boolean(result && result.configuration === "pending_reconciliation"));
            await loadProtocolClients();
          } catch (error) { notify(error.message, true); }
        });
        actions.appendChild(rotate);
      }
      actionsCell.appendChild(actions);
      row.append(engine, name, state, expiry, actionsCell);
      body.appendChild(row);
    });
    show(byId("protocol-clients-empty"), protocolClients.length === 0);
    show(byId("protocol-clients-table"), protocolClients.length > 0);
  }

  function showProtocolShareLink(link) {
    lastProtocolShareLink = link || "";
    lastProtocolShareTenantId = lastProtocolShareLink ? selectedTenantId : null;
    byId("protocol-share-link").value = lastProtocolShareLink;
    show(byId("protocol-share-result"), Boolean(lastProtocolShareLink));
  }

  async function createProtocolClient(event, engine) {
    event.preventDefault();
    const isXray = engine === "xray";
    const nameId = isXray ? "xray-client-name" : "singbox-client-name";
    const expiryId = isXray ? "xray-client-expires" : "singbox-client-expires";
    const button = byId(isXray ? "xray-client-create" : "singbox-client-create");
    button.disabled = true;
    showProtocolShareLink("");
    const expiryValue = byId(expiryId).value;
    const expiresAt = expiryValue ? new Date(expiryValue).toISOString() : null;
    const endpoint = isXray
      ? "/api/v1/tenant/protocols/xray/vless-reality/clients"
      : "/api/v1/tenant/protocols/sing-box/shadowsocks-2022/clients";
    try {
      const result = await api(endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ displayName: byId(nameId).value.trim(), expiresAt: expiresAt })
      }, selectedTenantId);
      byId(isXray ? "xray-client-form" : "singbox-client-form").reset();
      if (result && result.shareLink) showProtocolShareLink(result.shareLink);
      notify(result && result.configuration === "pending_reconciliation"
        ? "Cliente guardado; configuración pendiente. Usa «Enlace» cuando termine la sincronización."
        : "Cliente creado. Copia y entrega el enlace de conexión.",
        Boolean(result && result.configuration === "pending_reconciliation"));
      await loadProtocolClients();
    } catch (error) {
      notify(error.message, true);
    } finally {
      button.disabled = false;
    }
  }

  function updateStats(items) {
    setText("stat-total", items.length);
    setText("stat-online", items.filter(item => item.status === "online").length);
    setText("stat-pending", items.filter(item => item.status === "pending").length);
    setText("stat-disabled", items.filter(item => item.status === "disabled" || item.status === "revoked").length);
  }

  function statusLabel(status) {
    const labels = {
      online: "En línea",
      pending: "Pendiente",
      offline: "Desconectado",
      disabled: "Deshabilitado",
      revoked: "Revocado"
    };
    return labels[status] || status;
  }

  function formatDate(value) {
    if (!value) return "—";
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) return "—";
    return new Intl.DateTimeFormat("es", {
      dateStyle: "medium",
      timeStyle: "short"
    }).format(date);
  }

  function formatBytes(value) {
    const bytes = Number(value);
    if (!Number.isFinite(bytes) || bytes < 0) return "—";
    if (bytes === 0) return "0 B";
    const units = ["B", "KB", "MB", "GB", "TB"];
    const exponent = Math.min(Math.floor(Math.log(bytes) / Math.log(1024)), units.length - 1);
    return (bytes / Math.pow(1024, exponent)).toFixed(exponent >= 2 ? 1 : 0) + " " + units[exponent];
  }

  function telemetrySummary(node) {
    const telemetry = node.telemetrySnapshot;
    if (!telemetry) return "Esperando primer informe";
    const cpu = "CPU " + (telemetry.logicalProcessorCount || "—");
    const totalMemory = telemetry.memory && telemetry.memory.totalBytes != null
      ? Number(telemetry.memory.totalBytes) : NaN;
    const availableMemory = telemetry.memory && telemetry.memory.availableBytes != null
      ? Number(telemetry.memory.availableBytes) : NaN;
    const memory = Number.isFinite(totalMemory) && Number.isFinite(availableMemory)
      ? "RAM " + formatBytes(Math.max(0, totalMemory - availableMemory)) +
        " / " + formatBytes(totalMemory)
      : "RAM —";
    const disks = Array.isArray(telemetry.disks) ? telemetry.disks : [];
    const disk = disks.find(item => item.mountPoint === "/" || String(item.mountPoint).toUpperCase() === "C:\\") || disks[0];
    const storage = disk
      ? "Disco " + formatBytes(Math.max(0, Number(disk.totalBytes) - Number(disk.availableBytes))) +
        " / " + formatBytes(disk.totalBytes)
      : "Disco —";
    return [cpu, memory, storage].join(" · ");
  }

  function makeActionButton(label, action, danger) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "button button-small " + (danger ? "button-danger" : "button-secondary");
    button.textContent = label;
    button.addEventListener("click", () => openReasonDialog(action));
    return button;
  }

  function renderNodes() {
    const body = byId("nodes-body");
    body.replaceChildren();
    nodes.forEach((node) => {
      const row = document.createElement("tr");

      const nameCell = document.createElement("td");
      const name = document.createElement("span");
      name.className = "node-name";
      name.textContent = node.nodeName;
      const id = document.createElement("span");
      id.className = "node-id";
      id.textContent = node.nodeId;
      nameCell.append(name, id);

      const platformCell = document.createElement("td");
      platformCell.textContent = String(node.platform || "").toUpperCase() + " · " + (node.architecture || "unknown");

      const statusCell = document.createElement("td");
      const status = document.createElement("span");
      status.className = "status status-" + node.status;
      status.textContent = statusLabel(node.status);
      statusCell.appendChild(status);

      const seenCell = document.createElement("td");
      seenCell.textContent = formatDate(node.lastSeenAt);

      const versionCell = document.createElement("td");
      versionCell.textContent = node.agentVersion || "—";

      const resourcesCell = document.createElement("td");
      const resources = document.createElement("span");
      resources.textContent = telemetrySummary(node);
      const resourcesMeta = document.createElement("span");
      resourcesMeta.className = "node-id";
      resourcesMeta.textContent = node.telemetrySnapshot
        ? String(node.telemetrySnapshot.operatingSystem || "Sistema operativo no disponible") +
          " · " + formatDate(node.telemetryCollectedAt)
        : "Sin telemetría recibida";
      resourcesCell.append(resources, resourcesMeta);

      const actionsCell = document.createElement("td");
      const actions = document.createElement("div");
      actions.className = "row-actions";
      if (currentRole === "owner" || currentRole === "admin") {
        if (node.status === "disabled") {
          actions.appendChild(makeActionButton("Habilitar", { nodeId: node.nodeId, action: "enable" }, false));
          actions.appendChild(makeActionButton("Revocar", { nodeId: node.nodeId, action: "revoke" }, true));
        } else if (node.status !== "revoked") {
          actions.appendChild(makeActionButton("Deshabilitar", { nodeId: node.nodeId, action: "disable" }, false));
          actions.appendChild(makeActionButton("Revocar", { nodeId: node.nodeId, action: "revoke" }, true));
        }
      }
      if (node.status !== "revoked") {
        const commandButton = document.createElement("button");
        commandButton.type = "button";
        commandButton.className = "button button-small button-secondary";
        commandButton.textContent = "Comandos";
        commandButton.addEventListener("click", async () => {
          selectedCommandNodeId = node.nodeId;
          setText("agent-command-node-label", node.nodeName + " · " + node.nodeId);
          show(byId("agent-commands-card"), true);
          show(byId("agent-command-actions"), node.status !== "disabled" &&
            (currentRole === "owner" || currentRole === "admin" || currentRole === "operator"));
          try { await loadAgentCommands(); }
          catch (error) { notify(error.message || "No se pudo consultar el historial de comandos.", true); }
          byId("agent-commands-card").scrollIntoView({ behavior: "smooth", block: "start" });
        });
        actions.appendChild(commandButton);
      }
      actionsCell.appendChild(actions);
      row.append(nameCell, platformCell, statusCell, seenCell, versionCell, resourcesCell, actionsCell);
      body.appendChild(row);
    });

    updateStats(nodes);
    show(byId("nodes-empty"), nodes.length === 0);
    show(byId("nodes-table"), nodes.length > 0);
  }

  async function loadAgentCommands() {
    if (!selectedCommandNodeId || !selectedTenantId) return;
    const commands = await api(
      "/api/v1/tenant/nodes/" + encodeURIComponent(selectedCommandNodeId) + "/commands",
      {}, selectedTenantId);
    const body = byId("agent-command-history-body");
    body.replaceChildren();
    commands.forEach((command) => {
      const row = document.createElement("tr");
      const created = document.createElement("td");
      created.textContent = formatDate(command.createdAt);
      const operation = document.createElement("td");
      operation.textContent = command.operation;
      const status = document.createElement("td");
      status.textContent = command.status;
      const result = document.createElement("td");
      const resultDetails = [];
      if (command.result && command.result.status) resultDetails.push(String(command.result.status));
      if (command.result && Array.isArray(command.result.services)) {
        const services = command.result.services;
        resultDetails.push(services.length + " servicios" +
          (services.length ? ": " + services.slice(0, 5).join(", ") : ""));
      }
      if (command.result && command.result.hostname) resultDetails.push(String(command.result.hostname));
      if (command.result && command.result.agentVersion) resultDetails.push("v" + String(command.result.agentVersion));
      if (command.result && Number.isSafeInteger(command.result.uptimeSeconds)) {
        resultDetails.push("Uptime " + Math.floor(command.result.uptimeSeconds / 3600) + " h");
      }
      if (command.resultCode) resultDetails.push(command.resultCode);
      result.textContent = resultDetails.join(" · ") || "—";
      const expires = document.createElement("td");
      expires.textContent = formatDate(command.expiresAt);
      row.append(created, operation, status, result, expires);
      body.appendChild(row);
    });
    show(byId("agent-command-history-empty"), commands.length === 0);
    show(byId("agent-command-history-table"), commands.length > 0);
  }

  async function enqueueAgentCommand(operation) {
    if (!selectedCommandNodeId) return;
    try {
      await api("/api/v1/tenant/nodes/" + encodeURIComponent(selectedCommandNodeId) + "/commands", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          idempotencyKey: window.crypto.randomUUID(),
          operation: operation,
          arguments: {}
        })
      }, selectedTenantId);
      notify("Consulta enviada al agente. El resultado aparecerá cuando el nodo responda.", false);
      await loadAgentCommands();
    } catch (error) {
      notify(error.message || "No se pudo enviar la consulta.", true);
    }
  }

  async function loadNodes() {
    nodes = await api("/api/v1/tenant/nodes", {}, selectedTenantId);
    renderNodes();
  }

  function openReasonDialog(action) {
    pendingLifecycle = action;
    const isHostService = action.kind === "host-service";
    const titles = {
      disable: "Deshabilitar nodo",
      enable: "Habilitar nodo",
      revoke: "Revocar nodo",
      start: "Iniciar servicio",
      stop: "Detener servicio",
      restart: "Reiniciar servicio"
    };
    setText("reason-title", titles[action.action] || "Confirmar operación");
    setText("reason-description", isHostService
      ? "Servicio: " + action.serviceName + ". El motivo quedará registrado en la auditoría del VPS."
      : "El motivo quedará registrado en la auditoría de la organización.");
    byId("reason-input").value = "";
    byId("host-service-confirmation").value = "";
    const needsConfirmation = isHostService &&
      (action.action === "stop" || action.action === "restart");
    byId("host-service-confirmation").required = needsConfirmation;
    show(byId("host-service-confirmation-field"), needsConfirmation);
    byId("reason-dialog").showModal();
    byId("reason-input").focus();
  }

  async function executeLifecycle(action, reason, confirmation) {
    if (action.kind === "host-service") {
      const path = "/api/v1/host/services/" + encodeURIComponent(action.serviceName) + "/" + action.action;
      await api(path, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ reason: reason, confirmation: confirmation || null })
      });
      notify("Operación " + action.action + " completada para " + action.serviceName + ".", false);
      await loadHostServices();
      return;
    }

    const path = "/api/v1/tenant/nodes/" + encodeURIComponent(action.nodeId) + "/" + action.action;
    await api(path, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ reason: reason })
    }, selectedTenantId);
    const messages = {
      disable: "Nodo deshabilitado.",
      enable: "Nodo habilitado. Esperando heartbeat.",
      revoke: "Identidad del nodo revocada permanentemente."
    };
    notify(messages[action.action] || "Operación completada.", false);
    await loadNodes();
  }

  async function createEnrollmentToken(event) {
    event.preventDefault();
    const nodeName = byId("node-name").value.trim();
    const lifetimeMinutes = Number(byId("token-lifetime").value);
    try {
      const result = await api("/api/v1/tenant/nodes/enrollment-tokens", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ nodeName: nodeName, lifetimeMinutes: lifetimeMinutes })
      }, selectedTenantId);
      setText("enrollment-token", result.token);
      setText("token-expires", "Válido hasta: " + formatDate(result.expiresAt));
      show(byId("token-result"), true);
      byId("node-name").value = "";
      notify("Token generado. Cópialo ahora; no podrá recuperarse.", false);
    } catch (error) {
      notify(error.message, true);
    }
  }

  async function initialize() {
    try {
      const configResponse = await fetch("/app-config.json", { cache: "no-store" });
      if (!configResponse.ok) throw new Error("No se pudo cargar la configuración del panel.");
      publicConfig = await configResponse.json();
      window.SocksDeckAuth.configure(publicConfig);

      if (publicConfig.localAuthEnabled) {
        if (publicConfig.oidcConfigured &&
            (new URLSearchParams(window.location.search).has("code") ||
             new URLSearchParams(window.location.search).has("error"))) {
          try {
            const callbackHandled = await window.SocksDeckAuth.handleCallback();
            if (callbackHandled && window.SocksDeckAuth.isAuthenticated()) {
              showDashboard();
              await loadTenants();
              return;
            }
          } catch (callbackError) {
            showLogin(callbackError.message);
            return;
          }
        }
        const statusResponse = await fetch("/api/v1/local-auth/status", {
          cache: "no-store", credentials: "same-origin"
        });
        if (!statusResponse.ok) throw new Error("No se pudo consultar el estado de la autenticación local.");
        const localStatus = await statusResponse.json();
        if (localStatus.bootstrapRequired) {
          setText("login-description", "Primera configuración: crea la cuenta propietaria de esta instalación.");
          show(byId("bootstrap-form"), true);
          show(byId("local-login-form"), false);
          show(byId("login-button"), false);
          return;
        }

        if (await window.SocksDeckAuth.checkLocalSession()) {
          showDashboard();
          await loadTenants();
          return;
        }

        setText("login-description", "Accede con la cuenta administradora local de esta instalación.");
        show(byId("local-login-form"), true);
        show(byId("bootstrap-form"), false);
        show(byId("login-button"), Boolean(publicConfig.oidcConfigured));
        if (publicConfig.oidcConfigured)
          setText("login-button", "Iniciar sesión con SSO");
        return;
      }

      if (!publicConfig.oidcConfigured) {
        byId("login-button").disabled = true;
        setText("login-description", "La autenticación no está configurada. Verifica la instalación y la base de datos.");
        setText("configuration-message", "SocksDeck necesita PostgreSQL para habilitar el acceso local, o un proveedor OIDC para el modo Cloud.");
        show(byId("configuration-message"), true);
        return;
      }

      try {
        const callbackHandled = await window.SocksDeckAuth.handleCallback();
        if (callbackHandled && window.SocksDeckAuth.isAuthenticated()) {
          showDashboard();
          await loadTenants();
          return;
        }
      } catch (callbackError) {
        showLogin(callbackError.message);
        return;
      }

      if (window.SocksDeckAuth.isAuthenticated()) {
        showDashboard();
        await loadTenants();
      }
    } catch (error) {
      showLogin(error.message);
    }
  }

  byId("local-login-form").addEventListener("submit", async (event) => {
    event.preventDefault();
    const button = byId("local-login-submit");
    button.disabled = true;
    try {
      await window.SocksDeckAuth.loginLocal(
        byId("local-login-email").value,
        byId("local-login-password").value
      );
      byId("local-login-password").value = "";
      showDashboard();
      await loadTenants();
    } catch (error) {
      setText("login-error", error.message);
      show(byId("login-error"), true);
    } finally {
      button.disabled = false;
    }
  });

  byId("bootstrap-form").addEventListener("submit", async (event) => {
    event.preventDefault();
    const button = byId("bootstrap-submit");
    button.disabled = true;
    try {
      await window.SocksDeckAuth.bootstrapLocal(
        byId("bootstrap-email").value,
        byId("bootstrap-password").value,
        byId("bootstrap-tenant-slug").value,
        byId("bootstrap-tenant-name").value
      );
      byId("bootstrap-password").value = "";
      showDashboard();
      await loadTenants();
    } catch (error) {
      setText("login-error", error.message);
      show(byId("login-error"), true);
    } finally {
      button.disabled = false;
    }
  });

  byId("login-button").addEventListener("click", async () => {
    try { await window.SocksDeckAuth.login(); }
    catch (error) { setText("login-error", error.message); show(byId("login-error"), true); }
  });

  byId("logout-button").addEventListener("click", () => window.SocksDeckAuth.logout());

  window.setInterval(() => {
    if (selectedCommandNodeId && !document.hidden) {
      loadAgentCommands().catch(() => {});
    }
  }, 10000);

  byId("tenant-select").addEventListener("change", async (event) => {
    selectedTenantId = event.target.value;
    try { await loadSelectedTenant(); }
    catch (error) { setText("dashboard-error", error.message); show(byId("dashboard-error"), true); }
  });

  byId("host-services-refresh").addEventListener("click", loadHostServices);
  byId("proxy-refresh").addEventListener("click", loadThreeProxy);
  byId("proxy-user-form").addEventListener("submit", createProxyUser);
  byId("protocols-refresh").addEventListener("click", loadProtocolClients);
  byId("xray-client-form").addEventListener("submit", (event) => createProtocolClient(event, "xray"));
  byId("singbox-client-form").addEventListener("submit", (event) => createProtocolClient(event, "sing-box"));
  byId("protocol-share-copy").addEventListener("click", async () => {
    if (!lastProtocolShareLink) return;
    try {
      await navigator.clipboard.writeText(lastProtocolShareLink);
      notify("Enlace copiado al portapapeles.", false);
    } catch (error) {
      byId("protocol-share-link").focus();
      byId("protocol-share-link").select();
      notify("Selecciona el enlace y cópialo manualmente.", false);
    }
  });

  byId("agent-commands-refresh").addEventListener("click", async () => {
    try { await loadAgentCommands(); notify("Historial de comandos actualizado.", false); }
    catch (error) { notify(error.message || "No se pudo actualizar el historial.", true); }
  });
  byId("agent-command-health").addEventListener("click", () => enqueueAgentCommand("host.health.get"));
  byId("agent-command-services").addEventListener("click", () => enqueueAgentCommand("host.services.list"));
  byId("agent-command-version").addEventListener("click", () => enqueueAgentCommand("agent.version.get"));

  byId("refresh-button").addEventListener("click", async () => {
    try { await loadNodes(); notify("Inventario actualizado.", false); }
    catch (error) { notify(error.message, true); }
  });

  byId("enrollment-form").addEventListener("submit", createEnrollmentToken);

  byId("copy-token-button").addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(byId("enrollment-token").textContent);
      notify("Token copiado al portapapeles.", false);
    } catch (_) {
      notify("No fue posible copiar automáticamente. Selecciona el token y cópialo manualmente.", true);
    }
  });

  byId("cancel-reason-button").addEventListener("click", () => {
    pendingLifecycle = null;
    byId("reason-dialog").close();
  });

  byId("reason-form").addEventListener("submit", async (event) => {
    event.preventDefault();
    if (!pendingLifecycle) return;
    const reason = byId("reason-input").value.trim();
    const confirmation = byId("host-service-confirmation").value.trim();
    const action = pendingLifecycle;
    pendingLifecycle = null;
    byId("reason-dialog").close();
    try { await executeLifecycle(action, reason, confirmation); }
    catch (error) { notify(error.message, true); }
  });

  initialize();
})();
