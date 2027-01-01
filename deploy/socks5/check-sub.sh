#!/usr/bin/env bash
# =============================================================================
# SocksDeck - Verificacion LOCAL de suscripciones de usuario (ejecutar en VPS)
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/deploy/socks5/check-sub.sh | sudo bash
# Imprime la URL de suscripcion de cada usuario y cuantos nodos/socks trae,
# tanto en formato enlaces (/sub64/) como en el JSON que usa HiddifyNext.
# =============================================================================
set -u
HD=/opt/hiddify-manager
PY="$HD/.venv313/bin/python"; [ -x "$PY" ] || PY="$(command -v python3)"
SP="$HD/scripts/common/socks_panel.py"
CJ="$HD/data/current.json"
DOMAIN="${SUB_DOMAIN:-socksdeck-jdlc.online}"

[ "$(id -u)" -eq 0 ] || { echo "Ejecuta con sudo."; exit 77; }

# 1) client proxy_path desde current.json (busqueda recursiva)
CP="$("$PY" - "$CJ" <<'PYEOF'
import json,sys
try:
    d=json.load(open(sys.argv[1]))
except Exception:
    print(""); raise SystemExit
def find(o,key):
    if isinstance(o,dict):
        for k,v in o.items():
            if k==key and isinstance(v,str) and v:
                return v
            r=find(v,key)
            if r: return r
    elif isinstance(o,list):
        for v in o:
            r=find(v,key)
            if r: return r
    return ""
print(find(d,"proxy_path_client") or find(d,"proxy_path") or "")
PYEOF
)"

# 2) UUIDs de usuario via el cliente del panel (autodescubre credenciales)
"$PY" "$SP" list --json > /tmp/sd_users.json 2>/dev/null || echo "[]" > /tmp/sd_users.json

echo "============================================================"
echo " SocksDeck · Verificacion local de suscripciones"
echo " Dominio: $DOMAIN   client_path: ${CP:-<no encontrado>}"
echo "============================================================"

[ -z "$CP" ] && { echo "No se encontro proxy_path_client en $CJ"; exit 1; }

"$PY" - "$CP" "$DOMAIN" /tmp/sd_users.json <<'PYEOF'
import json,sys,subprocess,base64,re
cp, domain, path = sys.argv[1:4]
try:
    users=json.load(open(path))
except Exception as e:
    print("No se pudo leer usuarios:", e); users=[]
if not users:
    print("Sin usuarios (o socks_panel list --json fallo).")

hidden = set()
try:
    for line in open("/opt/hiddify-manager/socksdeck_hidden_users.txt", encoding="utf-8"):
        line = line.strip()
        if line and not line.startswith("#"):
            hidden.add(line.lower())
except Exception:
    pass

def curl(url, ua):
    try:
        return subprocess.run(
            ["curl","-sk","--max-time","25","--resolve",f"{domain}:443:127.0.0.1",
             "-A",ua, url],
            capture_output=True,text=True,timeout=40).stdout or ""
    except Exception as e:
        print("    error curl:", e)
        return ""

for u in users:
    uuid=u.get("uuid"); name=u.get("name")
    if not uuid: continue
    base=f"https://{domain}/{cp}/{uuid}"
    print(f"\n* {name}  ({uuid[:8]}...)")
    print(f"  URL : {base}/")
    is_hidden = uuid.lower() in hidden or str(name or "").lower() in hidden
    if is_hidden:
        print("  Oculto por socksdeck_hidden_users.txt: no debe recibir Kodex/extra.")

    # ── Formato enlaces /sub64 (v2rayNG, navegador, importacion por URL) ──
    body=curl(base+"/sub64/","v2rayNG/1.8.5").strip()
    dec=body
    try:
        dec=base64.b64decode(body+"="*(-len(body)%4)).decode("utf-8","replace")
    except Exception:
        pass
    links=re.findall(r"[a-z0-9]+://[^\s\"'<>]+", dec, flags=re.I)
    schemes={}
    for s in re.findall(r"([a-z0-9]+)://", dec, flags=re.I):
        schemes[s.lower()]=schemes.get(s.lower(),0)+1
    socks=[l for l in links if l.lower().startswith("socks")]
    has10808="10808" in dec
    hasK="KodexDev" in dec or "JoelDLC" in dec
    print(f"  [links] Nodos={len(links)} esquemas={schemes}")
    print(f"  [links] SOCKS={len(socks)} :10808={has10808} KodexDev/JoelDLC={hasK}")
    for l in socks[:4]:
        print("    ->", l[:180])
    if not links:
        print("    (sin enlaces; primeros 160 chars):", dec[:160].replace("\n"," "))

    # ── Formato JSON HiddifyNext/sing-box (lo que consume la app Hiddify) ──
    raw_json=curl(base+"/","HiddifyNext/5.9.15 (Android)").strip()
    try:
        cfg=json.loads(raw_json)
        outbounds=cfg.get("outbounds",[]) if isinstance(cfg,dict) else []
        tags=[str(o.get("tag","")) for o in outbounds if isinstance(o,dict)]
        socks_ob=[o for o in outbounds if isinstance(o,dict) and str(o.get("type","")).lower()=="socks"]
        kodex_ob=[o for o in socks_ob if "10808" in str(o.get("server_port","")) or "KodexDev" in str(o.get("tag",""))]
        print(f"  [json ] outbounds={len(outbounds)} socks={len(socks_ob)} kodex={len(kodex_ob)}")
        for o in kodex_ob[:3]:
            print("    ->", o.get("tag"), o.get("server"), o.get("server_port"),
                  "user=", str(o.get("username",""))[:40])
        for g in outbounds:
            if isinstance(g,dict) and g.get("tag") in ("Select","Auto"):
                opts=g.get("outbounds",[])
                hit=[x for x in opts if "KodexDev" in str(x)]
                print(f"    grupo {g.get('tag')}: Kodex en grupo = {bool(hit)} {hit[:2]}")
        if not kodex_ob:
            print("    (JSON sin Kodex; primeros tags):", " | ".join(tags[:8]))
    except Exception:
        head=raw_json[:120].replace("\n"," ")
        print("  [json ] no es JSON HiddifyNext; respuesta:", head)
PYEOF

echo
echo "============================================================"
echo " Si SOCKS/kodex=0 en AMBOS formatos, revisa:"
echo "   grep -n SOCKSDECK /opt/hiddify-manager/panel/user/user.py 2>/dev/null"
echo "   journalctl -u hiddify-panel -n 120 --no-pager | grep -iE 'socksdeck|render|sublink|error'"
echo "   systemctl restart hiddify-panel && bash /tmp/check-sub.sh"
echo "============================================================"
