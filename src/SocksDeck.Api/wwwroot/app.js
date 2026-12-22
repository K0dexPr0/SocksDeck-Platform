"use strict";

(() => {
  const byId = (id) => document.getElementById(id);
  let publicConfig = null;
  let tenants = [];
  let selectedTenantId = null;
  let currentRole = null;
  let nodes = [];
  let hostServices = [];
  let proxyInbounds = [];
  let proxyClients = [];
  let pendingLifecycle = null;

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
    show(byId("token-result"), false);
    setText("enrollment-token", "");
    setText("token-expires", "");
    show(byId("dashboard-error"), false);
    const context = await api("/api/v1/tenant/context", {}, selectedTenantId);
    currentRole = context.role;
    await loadNodes();
    if (publicConfig && publicConfig.standaloneMode === true) {
      await loadHostServices();
      await loadProxies();
    } else {
      show(byId("host-services-card"), false);
      show(byId("proxy-card"), false);
    }
    show(byId("enrollment-card"), currentRole === "owner" || currentRole === "admin");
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
      actionsCell.appendChild(actions);
      row.append(nameCell, platformCell, statusCell, seenCell, versionCell, resourcesCell, actionsCell);
      body.appendChild(row);
    });

    updateStats(nodes);
    show(byId("nodes-empty"), nodes.length === 0);
    show(byId("nodes-table"), nodes.length > 0);
  }

  async function loadNodes() {
    nodes = await api("/api/v1/tenant/nodes", {}, selectedTenantId);
    renderNodes();
  }

  function hostServiceStatusClass(activeState, loadState) {
    if (loadState === "not-found" || loadState === "error") return "status-revoked";
    if (activeState === "active") return "status-online";
    if (activeState === "failed") return "status-revoked";
    if (activeState === "activating" || activeState === "deactivating" || activeState === "reloading")
      return "status-pending";
    return "status-offline";
  }

  function hostServiceStatusLabel(item) {
    if (item.loadState === "not-found") return "No instalado";
    if (item.loadState !== "loaded") return item.loadState || "Desconocido";
    return item.activeState || "Desconocido";
  }

  function renderHostServices() {
    const body = byId("host-services-body");
    body.replaceChildren();
    const canManage = currentRole === "owner" || currentRole === "admin";
    hostServices.forEach((service) => {
      const row = document.createElement("tr");
      const unitCell = document.createElement("td");
      const unit = document.createElement("span");
      unit.className = "node-name";
      unit.textContent = service.unit;
      unitCell.appendChild(unit);

      const descriptionCell = document.createElement("td");
      descriptionCell.textContent = service.description || "—";

      const statusCell = document.createElement("td");
      const status = document.createElement("span");
      status.className = "status " + hostServiceStatusClass(service.activeState, service.loadState);
      status.textContent = hostServiceStatusLabel(service);
      statusCell.appendChild(status);

      const subStateCell = document.createElement("td");
      subStateCell.textContent = service.subState || "—";

      const actionsCell = document.createElement("td");
      const actions = document.createElement("div");
      actions.className = "row-actions";
      const manageable = ["socksdeck-agent.service", "3proxy.service", "xray.service", "sing-box.service"].includes(service.unit) &&
        service.loadState === "loaded";
      if (canManage && manageable) {
        if (service.activeState === "active") {
          actions.appendChild(makeHostActionButton("Reiniciar", service.unit, "restart"));
          actions.appendChild(makeHostActionButton("Detener", service.unit, "stop", true));
        } else {
          actions.appendChild(makeHostActionButton("Iniciar", service.unit, "start"));
        }
      }
      actionsCell.appendChild(actions);
      row.append(unitCell, descriptionCell, statusCell, subStateCell, actionsCell);
      body.appendChild(row);
    });

    show(byId("host-services-empty"), hostServices.length === 0);
    show(byId("host-services-table"), hostServices.length > 0);
  }

  function makeHostActionButton(label, unit, operation, danger) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "button button-small " + (danger ? "button-danger" : "button-secondary");
    button.textContent = label;
    button.addEventListener("click", () => openReasonDialog({
      kind: "host",
      unit: unit,
      action: operation
    }));
    return button;
  }

  async function loadHostServices() {
    try {
      hostServices = await api("/api/v1/tenant/host/services", {}, selectedTenantId);
      show(byId("host-services-error"), false);
      renderHostServices();
    } catch (error) {
      hostServices = [];
      byId("host-services-body").replaceChildren();
      show(byId("host-services-table"), false);
      show(byId("host-services-empty"), true);
      setText("host-services-error", error.message);
      show(byId("host-services-error"), true);
    }
  }

  function proxyStatus(enabled, expiresAt) {
    if (!enabled) return { label: "Deshabilitado", css: "status-offline" };
    if (expiresAt && new Date(expiresAt).getTime() <= Date.now())
      return { label: "Expirado", css: "status-revoked" };
    return { label: "Activo", css: "status-online" };
  }

  function renderProxyInbounds() {
    const body = byId("proxy-inbounds-body");
    body.replaceChildren();
    const canManage = currentRole === "owner" || currentRole === "admin";
    proxyInbounds.forEach((inbound) => {
      const row = document.createElement("tr");
      const protocol = document.createElement("td");
      protocol.textContent = inbound.protocol === "socks5" ? "SOCKS5" : "HTTP CONNECT";
      const address = document.createElement("td");
      address.textContent = inbound.listenAddress + ":" + inbound.listenPort;
      const stateCell = document.createElement("td");
      const state = document.createElement("span");
      state.className = "status " + (inbound.enabled ? "status-online" : "status-offline");
      state.textContent = inbound.enabled ? "Habilitado" : "Deshabilitado";
      stateCell.appendChild(state);
      const created = document.createElement("td");
      created.textContent = formatDate(inbound.createdAt);
      const actionsCell = document.createElement("td");
      if (canManage) {
        actionsCell.appendChild(makeProxyToggleButton(
          inbound.enabled ? "Deshabilitar" : "Habilitar",
          "inbound", inbound.inboundId, inbound.enabled));
      }
      row.append(protocol, address, stateCell, created, actionsCell);
      body.appendChild(row);
    });
  }

  function renderProxyClients() {
    const body = byId("proxy-clients-body");
    body.replaceChildren();
    const canManage = currentRole === "owner" || currentRole === "admin";
    proxyClients.forEach((client) => {
      const row = document.createElement("tr");
      const username = document.createElement("td");
      const user = document.createElement("span");
      user.className = "node-name";
      user.textContent = client.username;
      username.appendChild(user);

      const protocols = document.createElement("td");
      protocols.textContent = [
        client.allowSocks5 ? "SOCKS5" : null,
        client.allowHttpConnect ? "HTTP CONNECT" : null
      ].filter(Boolean).join(", ");

      const quota = document.createElement("td");
      quota.textContent = client.dailyQuotaMb == null
        ? "Sin límite diario" : Number(client.dailyQuotaMb).toLocaleString("es") + " MB/día";

      const expiry = document.createElement("td");
      expiry.textContent = formatDate(client.expiresAt);

      const statusCell = document.createElement("td");
      const statusData = proxyStatus(client.enabled, client.expiresAt);
      const status = document.createElement("span");
      status.className = "status " + statusData.css;
      status.textContent = statusData.label;
      statusCell.appendChild(status);

      const actionsCell = document.createElement("td");
      if (canManage) {
        actionsCell.appendChild(makeProxyToggleButton(
          client.enabled ? "Deshabilitar" : "Habilitar",
          "client", client.clientId, client.enabled));
      }
      row.append(username, protocols, quota, expiry, statusCell, actionsCell);
      body.appendChild(row);
    });
  }

  function makeProxyToggleButton(label, resourceType, resourceId, currentlyEnabled) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "button button-small " +
      (currentlyEnabled ? "button-danger" : "button-secondary");
    button.textContent = label;
    button.addEventListener("click", () => openReasonDialog({
      kind: "proxy",
      resourceType: resourceType,
      resourceId: resourceId,
      enabled: !currentlyEnabled,
      action: currentlyEnabled ? "disable" : "enable"
    }));
    return button;
  }

  function renderProxies() {
    renderProxyInbounds();
    renderProxyClients();
  }

  async function loadProxies() {
    if (!publicConfig || publicConfig.standaloneMode !== true) {
      show(byId("proxy-card"), false);
      return;
    }
    try {
      const result = await api("/api/v1/tenant/proxies", {}, selectedTenantId);
      proxyInbounds = result.inbounds || [];
      proxyClients = result.clients || [];
      show(byId("proxy-card"), true);
      show(byId("proxy-error"), false);
      renderProxies();
    } catch (error) {
      setText("proxy-error", error.message);
      show(byId("proxy-error"), true);
      show(byId("proxy-card"), true);
    }
  }

  async function createProxyInbound(event) {
    event.preventDefault();
    const request = {
      protocol: byId("proxy-inbound-protocol").value,
      listenAddress: byId("proxy-inbound-address").value.trim(),
      listenPort: Number(byId("proxy-inbound-port").value)
    };
    try {
      await api("/api/v1/tenant/proxies/inbounds", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(request)
      }, selectedTenantId);
      byId("proxy-inbound-form").reset();
      byId("proxy-inbound-address").value = "0.0.0.0";
      byId("proxy-inbound-port").value = "1080";
      notify("Listener creado y configuración aplicada.", false);
      await loadProxies();
      await loadHostServices();
    } catch (error) {
      notify(error.message, true);
      await loadProxies();
    }
  }

  async function createProxyClient(event) {
    event.preventDefault();
    const expiryValue = byId("proxy-client-expiry").value;
    const quotaValue = byId("proxy-client-quota").value;
    const request = {
      username: byId("proxy-client-username").value.trim(),
      password: byId("proxy-client-password").value,
      allowSocks5: byId("proxy-client-socks5").checked,
      allowHttpConnect: byId("proxy-client-http").checked,
      dailyQuotaMb: quotaValue ? Number(quotaValue) : null,
      expiresAt: expiryValue ? new Date(expiryValue).toISOString() : null
    };
    try {
      await api("/api/v1/tenant/proxies/clients", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(request)
      }, selectedTenantId);
      byId("proxy-client-form").reset();
      byId("proxy-client-socks5").checked = true;
      byId("proxy-client-password").value = "";
      notify("Cliente creado. La contraseña no se almacena en texto plano ni podrá recuperarse.", false);
      await loadProxies();
      await loadHostServices();
    } catch (error) {
      notify(error.message, true);
      await loadProxies();
    }
  }

  async function reconcileProxies() {
    try {
      await api("/api/v1/tenant/proxies/reconcile", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: "{}"
      }, selectedTenantId);
      notify("Configuración de 3proxy aplicada.", false);
      await loadHostServices();
      await loadProxies();
    } catch (error) {
      notify(error.message, true);
    }
  }

  function openReasonDialog(action) {
    pendingLifecycle = action;
    const titles = {
      disable: "Deshabilitar nodo",
      enable: "Habilitar nodo",
      revoke: "Revocar nodo",
      start: "Iniciar servicio del VPS",
      stop: "Detener servicio del VPS",
      restart: "Reiniciar servicio del VPS"
    };
    setText("reason-title", action.kind === "proxy"
      ? (action.action === "enable" ? "Habilitar recurso proxy" : "Deshabilitar recurso proxy")
      : (titles[action.action] || "Confirmar operación"));
    setText("reason-description", action.kind === "host"
      ? "El cambio de servicio quedará registrado en la auditoría del VPS."
      : action.kind === "proxy"
        ? "El cambio de acceso proxy quedará registrado en la auditoría de la organización."
        : "El motivo quedará registrado en la auditoría de la organización.");
    byId("reason-input").value = "";
    byId("reason-dialog").showModal();
    byId("reason-input").focus();
  }

  async function executeLifecycle(action, reason) {
    if (action.kind === "proxy") {
      const plural = action.resourceType === "client" ? "clients" : "inbounds";
      const proxyPath = "/api/v1/tenant/proxies/" + plural + "/" +
        encodeURIComponent(action.resourceId) + "/enabled";
      await api(proxyPath, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ enabled: action.enabled, reason: reason })
      }, selectedTenantId);
      notify("Recurso proxy " + (action.enabled ? "habilitado." : "deshabilitado."), false);
      await loadProxies();
      await loadHostServices();
      return;
    }

    if (action.kind === "host") {
      const hostPath = "/api/v1/tenant/host/services/" +
        encodeURIComponent(action.unit) + "/" + action.action;
      await api(hostPath, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ reason: reason })
      }, selectedTenantId);
      notify("Operación " + action.action + " enviada a " + action.unit + ".", false);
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
      show(byId("host-services-card"), publicConfig.standaloneMode === true);
      show(byId("proxy-card"), publicConfig.standaloneMode === true);

      if (publicConfig.oidcConfigured) {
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

      if (publicConfig.localAuthAvailable) {
        const status = await window.SocksDeckAuth.getBootstrapStatus();
        if (status.bootstrapRequired) {
          setText("login-description", "Crea el primer propietario para activar esta instalación.");
          show(byId("bootstrap-form"), true);
          show(byId("local-login-form"), false);
          show(byId("login-button"), false);
          return;
        }

        if (await window.SocksDeckAuth.restoreLocalSession()) {
          showDashboard();
          await loadTenants();
          return;
        }

        setText("login-description", "Inicia sesión con la cuenta local de esta instalación.");
        show(byId("local-login-form"), true);
        show(byId("bootstrap-form"), false);
        show(byId("login-button"), Boolean(publicConfig.oidcConfigured));
        if (publicConfig.oidcConfigured)
          setText("login-description", "Usa tu cuenta local o el proveedor de identidad de tu organización.");
        return;
      }

      if (publicConfig.oidcConfigured) {
        setText("login-description", "Inicia sesión con el proveedor de identidad configurado para tu organización.");
        show(byId("login-button"), true);
        return;
      }

      byId("login-button").disabled = true;
      setText("login-description", "El panel está instalado, pero la autenticación todavía no está disponible.");
      setText("configuration-message", "Configura PostgreSQL para habilitar el modo autónomo o configura un proveedor OIDC para el modo Cloud.");
      show(byId("configuration-message"), true);
    } catch (error) {
      showLogin(error.message);
    }
  }

  byId("login-button").addEventListener("click", async () => {
    try { await window.SocksDeckAuth.login(); }
    catch (error) { setText("login-error", error.message); show(byId("login-error"), true); }
  });

  byId("local-login-form").addEventListener("submit", async (event) => {
    event.preventDefault();
    setText("login-error", "");
    show(byId("login-error"), false);
    const email = byId("local-login-email").value.trim();
    const password = byId("local-login-password").value;
    try {
      await window.SocksDeckAuth.loginLocal(email, password);
      byId("local-login-password").value = "";
      showDashboard();
      await loadTenants();
    } catch (error) {
      setText("login-error", error.message);
      show(byId("login-error"), true);
    }
  });

  byId("bootstrap-form").addEventListener("submit", async (event) => {
    event.preventDefault();
    setText("login-error", "");
    show(byId("login-error"), false);
    const data = {
      email: byId("bootstrap-email").value.trim(),
      password: byId("bootstrap-password").value,
      tenantDisplayName: byId("bootstrap-tenant-name").value.trim(),
      tenantSlug: byId("bootstrap-tenant-slug").value.trim()
    };
    try {
      await window.SocksDeckAuth.bootstrapLocalOwner(data);
      byId("bootstrap-password").value = "";
      showDashboard();
      await loadTenants();
    } catch (error) {
      setText("login-error", error.message);
      show(byId("login-error"), true);
    }
  });

  byId("logout-button").addEventListener("click", () => window.SocksDeckAuth.logout());

  byId("tenant-select").addEventListener("change", async (event) => {
    selectedTenantId = event.target.value;
    try { await loadSelectedTenant(); }
    catch (error) { setText("dashboard-error", error.message); show(byId("dashboard-error"), true); }
  });

  byId("refresh-button").addEventListener("click", async () => {
    try { await loadNodes(); notify("Inventario actualizado.", false); }
    catch (error) { notify(error.message, true); }
  });

  byId("refresh-host-services").addEventListener("click", async () => {
    await loadHostServices();
  });
  byId("refresh-proxies").addEventListener("click", async () => {
    await loadProxies();
  });
  byId("proxy-reconcile").addEventListener("click", reconcileProxies);
  byId("proxy-inbound-form").addEventListener("submit", createProxyInbound);
  byId("proxy-client-form").addEventListener("submit", createProxyClient);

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
    const action = pendingLifecycle;
    pendingLifecycle = null;
    byId("reason-dialog").close();
    try { await executeLifecycle(action, reason); }
    catch (error) { notify(error.message, true); }
  });

  initialize();
})();
