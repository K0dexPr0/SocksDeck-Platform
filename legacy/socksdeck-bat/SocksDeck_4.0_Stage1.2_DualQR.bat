@echo off
setlocal EnableExtensions
title SocksDeck
rem ============================================================
rem  SocksDeck 4.0 Stage 1.2  -  Joel DLC - KodexDev
rem  Launcher: extrae el bloque PowerShell de este mismo archivo
rem  y lo ejecuta EN MEMORIA (sin archivos temporales).
rem  No edites la linea marcadora de abajo.
rem ============================================================
set "SD_SELF=%~f0"
set "SD_A1=%~1"
set "SD_A2=%~2"
set "SD_A3=%~3"
set "SD_OLDCP="
for /f "tokens=2 delims=:." %%a in ('chcp 2^>nul') do set /a SD_OLDCP=%%a 2>nul
chcp 65001 >nul 2>&1
where powershell.exe >nul 2>&1
if errorlevel 1 (
  echo [ERROR] No se encontro powershell.exe. SocksDeck necesita Windows 10/11.
  pause
  exit /b 1
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$global:SD_RC=1; try { $l=[IO.File]::ReadAllLines($env:SD_SELF,[Text.Encoding]::UTF8); $i=[Array]::IndexOf($l,'#=== POWERSHELL ==='); if ($i -lt 0) { throw 'Marcador no encontrado: el archivo esta danado o fue editado.' }; $s=[string]::Join([Environment]::NewLine,$l[($i+1)..($l.Length-1)]); & ([scriptblock]::Create($s)) } catch { Write-Host ('[ERROR] ' + $_) -ForegroundColor Red; Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray; $global:SD_RC=1 }; exit ([int]$global:SD_RC)"
set "SD_RC=%ERRORLEVEL%"
if defined SD_OLDCP chcp %SD_OLDCP% >nul 2>&1
if "%SD_RC%"=="0" exit /b 0
if "%SD_RC%"=="-1073741510" exit /b %SD_RC%
echo.
echo [SocksDeck] Finalizo con error ^(codigo %SD_RC%^).
echo Registro de errores: %LOCALAPPDATA%\SocksDeck\crash.log
echo.
pause
exit /b %SD_RC%
#=== POWERSHELL ===
# ============================================================
#  SocksDeck 4.0 Stage 1.2  -  Joel DLC - KodexDev
#  Gestor de proxies SOCKS5: panel movil, rotacion, failover,
#  tunel local para proxies con usuario/clave, QR local.
#  (Archivo 100% ASCII: no depende de la codificacion.)
# ============================================================
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# ---------- comprobaciones de entorno ----------
if ($PSVersionTable.PSVersion.Major -lt 5) { throw 'Se requiere PowerShell 5.1 o superior (Windows 10/11).' }
if ($env:OS -ne 'Windows_NT') { throw 'SocksDeck solo funciona en Windows.' }
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { throw ('PowerShell esta en modo restringido (' + $ExecutionContext.SessionState.LanguageMode + '). Una politica del sistema (AppLocker/WDAC) bloquea este script.') }
if (-not $env:LOCALAPPDATA) { throw 'No se encontro la variable LOCALAPPDATA.' }
Add-Type -AssemblyName System.Security
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
try { $Host.UI.RawUI.WindowTitle = 'SocksDeck' } catch {}

# ---------- estado global (un solo hashtable, sin problemas de scope) ----------
$SD = @{
    Version = '4.0.0-stage1.2'
    Port    = 8099
    Anim    = $true
    Intro   = $false
    Relays  = @{}
    NetOk   = $false
    NetErr  = ''
    Self    = $env:SD_SELF
    Pref    = ''
    Live    = @{}
    Ver     = 0
    Browsers = @()
    PingJob = $null
    FullJob = $null
    NeedGeo = $false
    NextPing = (Get-Date)
    Quit    = $false
    Sel     = 0
    UI      = @{}
    All     = @()
}
$SD.Root     = Join-Path $env:LOCALAPPDATA 'SocksDeck'
$SD.Store    = Join-Path $SD.Root 'store.json'
$SD.LogFile  = Join-Path $SD.Root 'audit.log'
$SD.CrashLog = Join-Path $SD.Root 'crash.log'
$SD.StateF   = Join-Path $SD.Root 'netstate.json'
$SD.CursorF  = Join-Path $SD.Root 'cursor.txt'
$SD.Home     = if ($SD.Self -and (Test-Path -LiteralPath $SD.Self)) { Split-Path -Parent $SD.Self } else { (Get-Location).Path }
$SD.QrLibrary = Join-Path $SD.Home 'lib\QRCoder.dll'
$SD.PanelBase = ''
$SD.PanelUrl  = ''
$SD.PanelPort = 0
$SD.PanelIps  = @()
$SD.RegPath  = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
if (-not (Test-Path -LiteralPath $SD.Root)) { New-Item -ItemType Directory -Path $SD.Root -Force | Out-Null }

$C1 = 'Cyan'; $C2 = 'Magenta'; $CG = 'Green'; $CY = 'Yellow'; $CR = 'Red'; $CD = 'DarkGray'
$SD.Pal  = @('Cyan', 'Magenta', 'White', 'DarkCyan', 'Blue', 'DarkMagenta', 'DarkBlue')
$SD.Junk = ([char[]](0x2593, 0x2592, 0x2591)) + ('#@%&$*+=<>/\|'.ToCharArray())

# Fuente del banner codificada en ASCII: # = bloque, 1..4 y = | son esquinas/lineas de caja
$fontSrc = @{
    ' ' = @('   ','   ','   ','   ','   ')
    '-' = @('    ','    ',' == ','    ','    ')
    'S' = @('#######1','##2====3','#######1','4====##|','#######|')
    'O' = @(' ######1 ','##2===##1','##|   ##|','4######23',' 4=====3 ')
    'C' = @(' ######1','##2====3','##|     ','##|     ','4######1')
    'K' = @('##1  ##1','##| ##23','#####23 ','##2=##1 ','##|  ##1')
    'D' = @('######1 ','##2==##1','##|  ##|','##|  ##|','######23')
    'E' = @('#######1','##2====3','#####1  ','##2==3  ','#######1')
    'J' = @('   ##1 ','   ##| ','## ##| ','4####23',' 4===3 ')
    'L' = @('##1     ','##|     ','##|     ','##|     ','#######1')
    'X' = @('##1  ##1','4##1##23',' 4###23 ',' ##2##1 ','##23 ##1')
    'V' = @('##1   ##1','##|   ##|','4##1 ##23',' 4####23 ','  4===3  ')
}
$glyphMap = @(@('#', 0x2588), @('1', 0x2557), @('2', 0x2554), @('3', 0x255D), @('4', 0x255A), @('=', 0x2550), @('|', 0x2551))
$SD.Font = @{}
foreach ($k in @($fontSrc.Keys)) {
    $rows = @()
    foreach ($r in $fontSrc[$k]) {
        $x = [string]$r
        foreach ($g in $glyphMap) { $x = $x.Replace([string]$g[0], [string][char]$g[1]) }
        $rows += $x
    }
    $SD.Font[$k] = $rows
}

# ============================================================
#  Modulo C#: relay SOCKS5 (con auth upstream), sondeo paralelo, QR
# ============================================================
$SD.CSharp = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Text;
using System.Threading;

namespace SdNet
{
    public class ProbeReq
    {
        public string Host; public int Port; public string User; public string Pass;
        public string TargetHost; public int TargetPort; public bool Tls; public string Path;
    }

    public class ProbeResult
    {
        public bool Ok; public int Ms; public int ConnMs; public string Body; public string Error;
    }

    public static class Net
    {
        public static void ReadExact(Socket s, byte[] buf, int n)
        {
            int got = 0;
            while (got < n)
            {
                int r = s.Receive(buf, got, n - got, SocketFlags.None);
                if (r <= 0) throw new IOException("conexion cerrada");
                got += r;
            }
        }

        public static Socket ConnectTcp(string host, int port, int timeoutMs)
        {
            IPAddress[] addrs = Dns.GetHostAddresses(host);
            Exception last = null;
            foreach (IPAddress a in addrs)
            {
                Socket s = new Socket(a.AddressFamily, SocketType.Stream, ProtocolType.Tcp);
                try
                {
                    s.NoDelay = true;
                    IAsyncResult ar = s.BeginConnect(a, port, null, null);
                    if (!ar.AsyncWaitHandle.WaitOne(timeoutMs))
                    {
                        try { s.Close(); } catch { }
                        last = new TimeoutException("tiempo de espera agotado");
                        continue;
                    }
                    s.EndConnect(ar);
                    s.ReceiveTimeout = timeoutMs;
                    s.SendTimeout = timeoutMs;
                    return s;
                }
                catch (Exception ex)
                {
                    last = ex;
                    try { s.Close(); } catch { }
                }
            }
            if (last == null) last = new IOException("sin direccion para " + host);
            throw last;
        }

        static byte[] BuildConnect(string host, int port)
        {
            IPAddress ip;
            MemoryStream ms = new MemoryStream();
            ms.WriteByte(5); ms.WriteByte(1); ms.WriteByte(0);
            if (IPAddress.TryParse(host, out ip))
            {
                byte[] b = ip.GetAddressBytes();
                ms.WriteByte(b.Length == 4 ? (byte)1 : (byte)4);
                ms.Write(b, 0, b.Length);
            }
            else
            {
                byte[] hb = Encoding.UTF8.GetBytes(host);
                if (hb.Length > 255) throw new IOException("host demasiado largo");
                ms.WriteByte(3); ms.WriteByte((byte)hb.Length);
                ms.Write(hb, 0, hb.Length);
            }
            ms.WriteByte((byte)(port >> 8));
            ms.WriteByte((byte)(port & 255));
            return ms.ToArray();
        }

        // Abre un tunel SOCKS5 (con o sin usuario/clave) hasta thost:tport.
        public static Socket SocksConnect(string phost, int pport, string user, string pass, string thost, int tport, int timeoutMs)
        {
            Socket s = ConnectTcp(phost, pport, timeoutMs);
            try
            {
                bool auth = !string.IsNullOrEmpty(user);
                byte[] hello = auth ? new byte[] { 5, 2, 0, 2 } : new byte[] { 5, 1, 0 };
                s.Send(hello);
                byte[] r = new byte[4];
                ReadExact(s, r, 2);
                if (r[0] != 5) throw new IOException("el servidor no responde SOCKS5");
                if (r[1] == 2)
                {
                    byte[] ub = Encoding.UTF8.GetBytes(user ?? "");
                    byte[] pb = Encoding.UTF8.GetBytes(pass ?? "");
                    if (ub.Length > 255 || pb.Length > 255) throw new IOException("usuario o clave demasiado largos");
                    byte[] a = new byte[3 + ub.Length + pb.Length];
                    a[0] = 1;
                    a[1] = (byte)ub.Length;
                    Buffer.BlockCopy(ub, 0, a, 2, ub.Length);
                    a[2 + ub.Length] = (byte)pb.Length;
                    Buffer.BlockCopy(pb, 0, a, 3 + ub.Length, pb.Length);
                    s.Send(a);
                    ReadExact(s, r, 2);
                    if (r[1] != 0) throw new IOException("usuario o clave rechazados");
                }
                else if (r[1] != 0)
                {
                    throw new IOException("metodo de autenticacion no soportado (" + r[1] + ")");
                }
                s.Send(BuildConnect(thost, tport));
                ReadExact(s, r, 4);
                if (r[1] != 0) throw new IOException("el proxy rechazo la conexion (codigo " + r[1] + ")");
                int skip;
                if (r[3] == 1) skip = 6;
                else if (r[3] == 4) skip = 18;
                else if (r[3] == 3) { byte[] l = new byte[1]; ReadExact(s, l, 1); skip = l[0] + 2; }
                else throw new IOException("respuesta SOCKS5 invalida");
                byte[] junk = new byte[skip];
                ReadExact(s, junk, skip);
                return s;
            }
            catch
            {
                try { s.Close(); } catch { }
                throw;
            }
        }

        static string Dechunk(string b)
        {
            StringBuilder o = new StringBuilder();
            int p = 0;
            while (p < b.Length)
            {
                int e = b.IndexOf("\r\n", p);
                if (e < 0) break;
                string ls = b.Substring(p, e - p);
                int sc = ls.IndexOf(';');
                if (sc >= 0) ls = ls.Substring(0, sc);
                int len;
                if (!int.TryParse(ls.Trim(), System.Globalization.NumberStyles.HexNumber, null, out len) || len == 0) break;
                p = e + 2;
                if (p + len > b.Length) { o.Append(b.Substring(p)); break; }
                o.Append(b.Substring(p, len));
                p += len + 2;
            }
            return o.ToString();
        }

        public static ProbeResult Probe(ProbeReq q, int timeoutMs)
        {
            ProbeResult res = new ProbeResult();
            System.Diagnostics.Stopwatch sw = System.Diagnostics.Stopwatch.StartNew();
            Socket s = null;
            try
            {
                s = SocksConnect(q.Host, q.Port, q.User, q.Pass, q.TargetHost, q.TargetPort, timeoutMs);
                res.ConnMs = (int)sw.ElapsedMilliseconds;
                Stream st = new NetworkStream(s, false);
                if (q.Tls)
                {
                    SslStream ssl = new SslStream(st, false);
                    ssl.AuthenticateAsClient(q.TargetHost, null, SslProtocols.Tls12, false);
                    st = ssl;
                }
                string rq = "GET " + q.Path + " HTTP/1.0\r\nHost: " + q.TargetHost + "\r\nUser-Agent: SocksDeck/3\r\nAccept: application/json\r\nConnection: close\r\n\r\n";
                byte[] rb = Encoding.ASCII.GetBytes(rq);
                st.Write(rb, 0, rb.Length);
                st.Flush();
                MemoryStream ms = new MemoryStream();
                byte[] buf = new byte[4096];
                int n;
                while ((n = st.Read(buf, 0, buf.Length)) > 0)
                {
                    ms.Write(buf, 0, n);
                    if (ms.Length > 65536) break;
                    if (sw.ElapsedMilliseconds > timeoutMs * 3L) break;
                }
                sw.Stop();
                string all = Encoding.UTF8.GetString(ms.ToArray());
                int hi = all.IndexOf("\r\n\r\n");
                if (hi < 0 || !all.StartsWith("HTTP/")) throw new IOException("respuesta HTTP invalida");
                string head = all.Substring(0, hi);
                string body = all.Substring(hi + 4);
                string[] first = head.Split('\n')[0].Trim().Split(' ');
                string code = first.Length > 1 ? first[1] : "?";
                if (code != "200") throw new IOException("HTTP " + code);
                if (head.ToLowerInvariant().Contains("transfer-encoding: chunked")) body = Dechunk(body);
                res.Ok = true;
                res.Ms = (int)sw.ElapsedMilliseconds;
                res.Body = body;
            }
            catch (Exception ex)
            {
                res.Ok = false;
                res.Error = ex.Message;
            }
            finally
            {
                if (s != null) { try { s.Close(); } catch { } }
            }
            return res;
        }

        // Latencia ligera: tiempo de tunel (ConnMs) y de una peticion HTTP minima (Ms).
        public static ProbeResult Ping(ProbeReq q, int timeoutMs)
        {
            ProbeResult res = new ProbeResult();
            System.Diagnostics.Stopwatch sw = System.Diagnostics.Stopwatch.StartNew();
            Socket s = null;
            try
            {
                s = SocksConnect(q.Host, q.Port, q.User, q.Pass, "www.gstatic.com", 80, timeoutMs);
                res.ConnMs = (int)sw.ElapsedMilliseconds;
                byte[] rb = Encoding.ASCII.GetBytes("GET /generate_204 HTTP/1.0\r\nHost: www.gstatic.com\r\nConnection: close\r\n\r\n");
                s.Send(rb);
                byte[] buf = new byte[512];
                int n = s.Receive(buf);
                string h = Encoding.ASCII.GetString(buf, 0, n > 0 ? n : 0);
                if (!h.StartsWith("HTTP/")) throw new IOException("respuesta invalida");
                string[] f = h.Split(' ');
                string code = f.Length > 1 ? f[1] : "?";
                if (code != "204" && code != "200") throw new IOException("HTTP " + code);
                res.Ok = true;
                res.Ms = (int)sw.ElapsedMilliseconds;
            }
            catch (Exception ex)
            {
                res.Ok = false;
                res.Error = ex.Message;
            }
            finally
            {
                if (s != null) { try { s.Close(); } catch { } }
            }
            return res;
        }

        // Comprobacion completa (IP, pais, region) con servicio de respaldo.
        public static ProbeResult ProbeFull(ProbeReq q, int timeoutMs)
        {
            ProbeResult r = Probe(q, timeoutMs);
            if (r.Ok) return r;
            if (r.ConnMs == 0 && (r.Error == null || !r.Error.StartsWith("el proxy rechazo"))) return r;
            ProbeReq q2 = new ProbeReq();
            q2.Host = q.Host; q2.Port = q.Port; q2.User = q.User; q2.Pass = q.Pass;
            q2.TargetHost = "ip-api.com"; q2.TargetPort = 80; q2.Tls = false;
            q2.Path = "/json?fields=status,query,countryCode,regionName,city";
            ProbeResult r2 = Probe(q2, timeoutMs);
            if (r2.Ok) return r2;
            return r;
        }

        public static bool Quick(string host, int port, string user, string pass, int timeoutMs)
        {
            Socket s = null;
            try
            {
                s = SocksConnect(host, port, user, pass, "www.gstatic.com", 80, timeoutMs);
                return true;
            }
            catch { return false; }
            finally
            {
                if (s != null) { try { s.Close(); } catch { } }
            }
        }
    }

    // Ejecuta comprobaciones en segundo plano (no bloquea la interfaz).
    public class Job
    {
        ProbeReq[] reqs;
        int timeout;
        bool ping;
        public ProbeResult[] Results;
        volatile bool done;
        public bool Done { get { return done; } }

        public Job(ProbeReq[] reqs, int timeoutMs, bool ping)
        {
            this.reqs = reqs; this.timeout = timeoutMs; this.ping = ping;
            Results = new ProbeResult[reqs.Length];
        }

        public void Start()
        {
            Thread t = new Thread(Run);
            t.IsBackground = true;
            t.Start();
        }

        void Run()
        {
            Thread[] ts = new Thread[reqs.Length];
            for (int i = 0; i < reqs.Length; i++)
            {
                int k = i;
                ts[i] = new Thread(delegate()
                {
                    try { Results[k] = ping ? Net.Ping(reqs[k], timeout) : Net.ProbeFull(reqs[k], timeout); }
                    catch (Exception ex)
                    {
                        ProbeResult r = new ProbeResult();
                        r.Ok = false; r.Error = ex.Message;
                        Results[k] = r;
                    }
                });
                ts[i].IsBackground = true;
                ts[i].Start();
            }
            for (int i = 0; i < ts.Length; i++) { ts[i].Join(); }
            done = true;
        }
    }

    // Servidor SOCKS5 local (127.0.0.1) sin autenticacion que reenvia a un proxy
    // SOCKS5 remoto CON usuario/clave. Chrome y Windows no soportan SOCKS5 con clave.
    public class Relay
    {
        public int Port;
        public long Conns;
        public string LastError;
        string upHost; int upPort; string user; string pass;
        TcpListener lst;
        Thread th;
        volatile bool stopped;

        public Relay(string upHost, int upPort, string user, string pass)
        {
            this.upHost = upHost; this.upPort = upPort; this.user = user; this.pass = pass;
        }

        public int Start()
        {
            lst = new TcpListener(IPAddress.Loopback, 0);
            lst.Start(128);
            Port = ((IPEndPoint)lst.LocalEndpoint).Port;
            th = new Thread(AcceptLoop);
            th.IsBackground = true;
            th.Start();
            return Port;
        }

        public void Stop()
        {
            stopped = true;
            try { lst.Stop(); } catch { }
        }

        void AcceptLoop()
        {
            while (!stopped)
            {
                Socket c = null;
                try { c = lst.AcceptSocket(); }
                catch { if (stopped) return; Thread.Sleep(25); continue; }
                Thread t = new Thread(Handle);
                t.IsBackground = true;
                t.Start(c);
            }
        }

        static void Pump(Socket from, Socket to)
        {
            byte[] buf = new byte[16384];
            try
            {
                while (true)
                {
                    int n = from.Receive(buf);
                    if (n <= 0) break;
                    int off = 0;
                    while (off < n) off += to.Send(buf, off, n - off, SocketFlags.None);
                }
                try { to.Shutdown(SocketShutdown.Send); } catch { }
            }
            catch
            {
                try { from.Close(); } catch { }
                try { to.Close(); } catch { }
            }
        }

        static string ReadZ(Socket c)
        {
            byte[] b = new byte[1];
            List<byte> l = new List<byte>();
            while (true)
            {
                Net.ReadExact(c, b, 1);
                if (b[0] == 0) break;
                if (l.Count > 255) throw new IOException("campo demasiado largo");
                l.Add(b[0]);
            }
            return Encoding.UTF8.GetString(l.ToArray());
        }

        void Handle(object o)
        {
            Socket c = (Socket)o;
            Socket u = null;
            try
            {
                c.NoDelay = true;
                c.ReceiveTimeout = 15000;
                c.SendTimeout = 15000;
                byte[] h = new byte[262];
                Net.ReadExact(c, h, 2);
                string host;
                int port;
                bool v4 = false;
                if (h[0] == 4)
                {
                    v4 = true;
                    if (h[1] != 1) { c.Send(new byte[] { 0, 0x5B, 0, 0, 0, 0, 0, 0 }); return; }
                    byte[] rest = new byte[6];
                    Net.ReadExact(c, rest, 6);
                    port = (rest[0] << 8) | rest[1];
                    ReadZ(c);
                    if (rest[2] == 0 && rest[3] == 0 && rest[4] == 0 && rest[5] != 0) host = ReadZ(c);
                    else host = new IPAddress(new byte[] { rest[2], rest[3], rest[4], rest[5] }).ToString();
                }
                else if (h[0] == 5)
                {
                    int nm = h[1];
                    if (nm > 0) Net.ReadExact(c, h, nm);
                    c.Send(new byte[] { 5, 0 });
                    Net.ReadExact(c, h, 4);
                    if (h[0] != 5 || h[1] != 1)
                    {
                        c.Send(new byte[] { 5, 7, 0, 1, 0, 0, 0, 0, 0, 0 });
                        return;
                    }
                    int atyp = h[3];
                    if (atyp == 1)
                    {
                        Net.ReadExact(c, h, 4);
                        host = new IPAddress(new byte[] { h[0], h[1], h[2], h[3] }).ToString();
                    }
                    else if (atyp == 4)
                    {
                        byte[] b6 = new byte[16];
                        Net.ReadExact(c, b6, 16);
                        host = new IPAddress(b6).ToString();
                    }
                    else if (atyp == 3)
                    {
                        Net.ReadExact(c, h, 1);
                        int l = h[0];
                        byte[] hb = new byte[l];
                        if (l > 0) Net.ReadExact(c, hb, l);
                        host = Encoding.UTF8.GetString(hb);
                    }
                    else
                    {
                        c.Send(new byte[] { 5, 8, 0, 1, 0, 0, 0, 0, 0, 0 });
                        return;
                    }
                    Net.ReadExact(c, h, 2);
                    port = (h[0] << 8) | h[1];
                }
                else
                {
                    return;
                }
                byte[] fail = v4 ? new byte[] { 0, 0x5B, 0, 0, 0, 0, 0, 0 } : new byte[] { 5, 5, 0, 1, 0, 0, 0, 0, 0, 0 };
                byte[] okr = v4 ? new byte[] { 0, 0x5A, 0, 0, 0, 0, 0, 0 } : new byte[] { 5, 0, 0, 1, 0, 0, 0, 0, 0, 0 };
                try
                {
                    u = Net.SocksConnect(upHost, upPort, user, pass, host, port, 15000);
                }
                catch (Exception ex)
                {
                    LastError = ex.Message;
                    c.Send(fail);
                    return;
                }
                c.Send(okr);
                Interlocked.Increment(ref Conns);
                c.ReceiveTimeout = 0; c.SendTimeout = 0;
                u.ReceiveTimeout = 0; u.SendTimeout = 0;
                Socket cc = c; Socket uu = u;
                Thread back = new Thread(delegate() { Pump(uu, cc); });
                back.IsBackground = true;
                back.Start();
                Pump(cc, uu);
                back.Join(600000);
            }
            catch (Exception ex2)
            {
                LastError = ex2.Message;
            }
            finally
            {
                try { c.Close(); } catch { }
                if (u != null) { try { u.Close(); } catch { } }
            }
        }
    }

    // Generador de codigos QR (modo byte, correccion M, versiones 1-6).
    public class QrCode
    {
        static readonly int[] EccPerBlock = { 0, 10, 16, 26, 18, 24, 16 };
        static readonly int[] NumBlocks = { 0, 1, 1, 1, 2, 2, 4 };
        static readonly int[][] Align = {
            new int[0], new int[0], new int[] { 6, 18 }, new int[] { 6, 22 },
            new int[] { 6, 26 }, new int[] { 6, 30 }, new int[] { 6, 34 } };

        int size;
        bool[,] mod;
        bool[,] fn;

        static int RawModules(int v)
        {
            int r = (16 * v + 128) * v + 64;
            if (v >= 2) { int n = v / 7 + 2; r -= (25 * n - 10) * n - 55; }
            return r;
        }

        static int GfMul(int x, int y)
        {
            int z = 0;
            for (int i = 7; i >= 0; i--)
            {
                z = (z << 1) ^ ((z >> 7) * 0x11D);
                z ^= ((y >> i) & 1) * x;
            }
            return z & 0xFF;
        }

        static int[] RsDivisor(int deg)
        {
            int[] res = new int[deg];
            res[deg - 1] = 1;
            int root = 1;
            for (int i = 0; i < deg; i++)
            {
                for (int j = 0; j < deg; j++)
                {
                    res[j] = GfMul(res[j], root);
                    if (j + 1 < deg) res[j] ^= res[j + 1];
                }
                root = GfMul(root, 2);
            }
            return res;
        }

        static int[] RsRem(int[] data, int off, int len, int[] div)
        {
            int[] res = new int[div.Length];
            for (int k = 0; k < len; k++)
            {
                int f = data[off + k] ^ res[0];
                Array.Copy(res, 1, res, 0, res.Length - 1);
                res[res.Length - 1] = 0;
                for (int i = 0; i < div.Length; i++) res[i] ^= GfMul(div[i], f);
            }
            return res;
        }

        static void AddBits(List<int> bits, int val, int n)
        {
            for (int i = n - 1; i >= 0; i--) bits.Add((val >> i) & 1);
        }

        public static string[] Encode(string text)
        {
            byte[] data = Encoding.UTF8.GetBytes(text);
            int ver = 0;
            for (int v = 1; v <= 6; v++)
            {
                int cap = RawModules(v) / 8 - EccPerBlock[v] * NumBlocks[v];
                if (12 + 8 * data.Length <= cap * 8) { ver = v; break; }
            }
            if (ver == 0) throw new ArgumentException("texto demasiado largo para el QR");
            QrCode q = new QrCode();
            return q.Build(data, ver);
        }

        void SetF(int x, int y, bool d)
        {
            mod[y, x] = d;
            fn[y, x] = true;
        }

        void Finder(int cx, int cy)
        {
            for (int dy = -4; dy <= 4; dy++)
            {
                for (int dx = -4; dx <= 4; dx++)
                {
                    int dist = Math.Max(Math.Abs(dx), Math.Abs(dy));
                    int x = cx + dx, y = cy + dy;
                    if (x >= 0 && x < size && y >= 0 && y < size) SetF(x, y, dist != 2 && dist != 4);
                }
            }
        }

        void DrawFormat(int mask)
        {
            int d = mask;
            int r = d;
            for (int i = 0; i < 10; i++) r = (r << 1) ^ ((r >> 9) * 0x537);
            int bits = ((d << 10) | r) ^ 0x5412;
            for (int i = 0; i <= 5; i++) SetF(8, i, ((bits >> i) & 1) != 0);
            SetF(8, 7, ((bits >> 6) & 1) != 0);
            SetF(8, 8, ((bits >> 7) & 1) != 0);
            SetF(7, 8, ((bits >> 8) & 1) != 0);
            for (int i = 9; i < 15; i++) SetF(14 - i, 8, ((bits >> i) & 1) != 0);
            for (int i = 0; i < 8; i++) SetF(size - 1 - i, 8, ((bits >> i) & 1) != 0);
            for (int i = 8; i < 15; i++) SetF(8, size - 15 + i, ((bits >> i) & 1) != 0);
            SetF(8, size - 8, true);
        }

        void ApplyMask(int mask)
        {
            for (int y = 0; y < size; y++)
            {
                for (int x = 0; x < size; x++)
                {
                    if (fn[y, x]) continue;
                    bool inv;
                    switch (mask)
                    {
                        case 0: inv = (x + y) % 2 == 0; break;
                        case 1: inv = y % 2 == 0; break;
                        case 2: inv = x % 3 == 0; break;
                        case 3: inv = (x + y) % 3 == 0; break;
                        case 4: inv = (x / 3 + y / 2) % 2 == 0; break;
                        case 5: inv = (x * y) % 2 + (x * y) % 3 == 0; break;
                        case 6: inv = ((x * y) % 2 + (x * y) % 3) % 2 == 0; break;
                        default: inv = ((x + y) % 2 + (x * y) % 3) % 2 == 0; break;
                    }
                    if (inv) mod[y, x] = !mod[y, x];
                }
            }
        }

        static int CountOcc(string s, string pat)
        {
            int c = 0, p = 0;
            while (true)
            {
                int i = s.IndexOf(pat, p, StringComparison.Ordinal);
                if (i < 0) break;
                c++;
                p = i + pat.Length;
            }
            return c;
        }

        int Penalty()
        {
            int p = 0;
            for (int pass = 0; pass < 2; pass++)
            {
                for (int a = 0; a < size; a++)
                {
                    int run = 1;
                    bool prev = false;
                    StringBuilder hist = new StringBuilder();
                    for (int b = 0; b < size; b++)
                    {
                        bool c = pass == 0 ? mod[a, b] : mod[b, a];
                        hist.Append(c ? '1' : '0');
                        if (b > 0)
                        {
                            if (c == prev) run++;
                            else
                            {
                                if (run >= 5) p += 3 + run - 5;
                                run = 1;
                            }
                        }
                        prev = c;
                    }
                    if (run >= 5) p += 3 + run - 5;
                    string hs = hist.ToString();
                    p += 40 * (CountOcc(hs, "10111010000") + CountOcc(hs, "00001011101"));
                }
            }
            for (int y = 0; y < size - 1; y++)
            {
                for (int x = 0; x < size - 1; x++)
                {
                    bool c = mod[y, x];
                    if (c == mod[y, x + 1] && c == mod[y + 1, x] && c == mod[y + 1, x + 1]) p += 3;
                }
            }
            int dark = 0;
            for (int y = 0; y < size; y++) for (int x = 0; x < size; x++) if (mod[y, x]) dark++;
            int tot = size * size;
            int k = (Math.Abs(dark * 20 - tot * 10) + tot - 1) / tot - 1;
            p += k * 10;
            return p;
        }

        string[] Build(byte[] data, int ver)
        {
            int nb = NumBlocks[ver], eb = EccPerBlock[ver];
            int raw = RawModules(ver) / 8;
            int datacw = raw - nb * eb;
            List<int> bits = new List<int>();
            AddBits(bits, 4, 4);
            AddBits(bits, data.Length, 8);
            foreach (byte b in data) AddBits(bits, b, 8);
            int capBits = datacw * 8;
            AddBits(bits, 0, Math.Min(4, capBits - bits.Count));
            while (bits.Count % 8 != 0) bits.Add(0);
            List<int> cw = new List<int>();
            for (int i = 0; i < bits.Count; i += 8)
            {
                int v = 0;
                for (int j = 0; j < 8; j++) v = (v << 1) | bits[i + j];
                cw.Add(v);
            }
            int pad = 0xEC;
            while (cw.Count < datacw) { cw.Add(pad); pad ^= 0xEC ^ 0x11; }
            int[] cwa = cw.ToArray();

            int nshort = nb - raw % nb;
            int shortlen = raw / nb;
            int[] div = RsDivisor(eb);
            int[][] blocks = new int[nb][];
            int kk = 0;
            for (int i = 0; i < nb; i++)
            {
                int ln = shortlen - eb + (i < nshort ? 0 : 1);
                int[] e = RsRem(cwa, kk, ln, div);
                int[] blk = new int[shortlen + 1];
                Array.Copy(cwa, kk, blk, 0, ln);
                Array.Copy(e, 0, blk, shortlen + 1 - eb, eb);
                kk += ln;
                blocks[i] = blk;
            }
            List<int> fin = new List<int>();
            for (int i = 0; i < shortlen + 1; i++)
                for (int j = 0; j < nb; j++)
                    if (i != shortlen - eb || j >= nshort) fin.Add(blocks[j][i]);

            size = ver * 4 + 17;
            mod = new bool[size, size];
            fn = new bool[size, size];
            for (int i = 0; i < size; i++) { SetF(6, i, i % 2 == 0); SetF(i, 6, i % 2 == 0); }
            Finder(3, 3); Finder(size - 4, 3); Finder(3, size - 4);
            int[] ap = Align[ver];
            for (int i = 0; i < ap.Length; i++)
            {
                for (int j = 0; j < ap.Length; j++)
                {
                    if ((i == 0 && j == 0) || (i == 0 && j == ap.Length - 1) || (i == ap.Length - 1 && j == 0)) continue;
                    for (int dy = -2; dy <= 2; dy++)
                        for (int dx = -2; dx <= 2; dx++)
                            SetF(ap[i] + dx, ap[j] + dy, Math.Max(Math.Abs(dx), Math.Abs(dy)) != 1);
                }
            }
            DrawFormat(0);

            int bi = 0;
            int total = fin.Count * 8;
            for (int i = size - 1; i >= 1; i -= 2)
            {
                if (i == 6) i = 5;
                for (int vert = 0; vert < size; vert++)
                {
                    for (int j = 0; j < 2; j++)
                    {
                        int x = i - j;
                        bool upward = ((i + 1) & 2) == 0;
                        int y = upward ? size - 1 - vert : vert;
                        if (!fn[y, x] && bi < total)
                        {
                            mod[y, x] = ((fin[bi >> 3] >> (7 - (bi & 7))) & 1) != 0;
                            bi++;
                        }
                    }
                }
            }

            int best = 0, bp = int.MaxValue;
            for (int m = 0; m < 8; m++)
            {
                ApplyMask(m);
                DrawFormat(m);
                int pe = Penalty();
                if (pe < bp) { bp = pe; best = m; }
                ApplyMask(m);
            }
            ApplyMask(best);
            DrawFormat(best);

            string[] rows = new string[size];
            for (int y = 0; y < size; y++)
            {
                StringBuilder sb = new StringBuilder();
                for (int x = 0; x < size; x++) sb.Append(mod[y, x] ? '1' : '0');
                rows[y] = sb.ToString();
            }
            return rows;
        }
    }
}
'@

$SD.Wininet = @'
using System;
using System.Runtime.InteropServices;
namespace SdNet
{
    public static class Wininet
    {
        [DllImport("wininet.dll")]
        static extern bool InternetSetOption(IntPtr h, int o, IntPtr b, int l);
        public static void Refresh()
        {
            InternetSetOption(IntPtr.Zero, 39, IntPtr.Zero, 0);
            InternetSetOption(IntPtr.Zero, 37, IntPtr.Zero, 0);
        }
    }
}
'@

# ============================================================
#  Utilidades base
# ============================================================
function SdLog($m) {
    try {
        if ((Test-Path -LiteralPath $SD.LogFile) -and ((Get-Item -LiteralPath $SD.LogFile).Length -gt 1MB)) {
            Move-Item -LiteralPath $SD.LogFile -Destination ($SD.LogFile + '.old') -Force
        }
        Add-Content -LiteralPath $SD.LogFile -Value ('{0}  {1}' -f (Get-Date -Format 's'), $m) -Encoding UTF8
    } catch {}
}
function SdOk($t)   { Write-Host ('  > ' + $t) -ForegroundColor $CG }
function SdWarn($t) { Write-Host ('  ! ' + $t) -ForegroundColor $CY }
function SdErr($t)  { Write-Host ('  x ' + $t) -ForegroundColor $CR }
function SdInfo($t) { Write-Host ('  ' + $t) -ForegroundColor $CD }

function SdAsk($prompt) {
    try { $v = Read-Host $prompt } catch { return $null }
    if ($null -eq $v) { return '' }
    $v.Trim()
}
function SdPause($t = 'Enter para continuar') { [void](SdAsk ('  ' + $t)) }
function SdIsAdmin {
    try { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { $false }
}
function SdKeyQuit {
    try {
        while ([Console]::KeyAvailable) {
            $k = [Console]::ReadKey($true)
            if ($k.Key -eq 'Escape' -or $k.KeyChar -eq 'q' -or $k.KeyChar -eq 'Q') { return $true }
        }
    } catch {}
    return $false
}
function SdH($s) { if ($null -eq $s) { return '' }; [Net.WebUtility]::HtmlEncode([string]$s) }

# ---------- compilacion del modulo C# (con degradacion elegante) ----------
function SdInitNet {
    try {
        if (-not ('SdNet.Net' -as [type])) { Add-Type -TypeDefinition $SD.CSharp -ErrorAction Stop }
        $SD.NetOk = $true
    } catch {
        $SD.NetOk = $false
        $SD.NetErr = $_.Exception.Message
        SdLog ('C# no compilo: ' + $SD.NetErr)
    }
    try {
        if (-not ('SdNet.Wininet' -as [type])) { Add-Type -TypeDefinition $SD.Wininet -ErrorAction Stop }
    } catch { SdLog ('Wininet no compilo: ' + $_.Exception.Message) }
}
function SdWininetRefresh { try { [SdNet.Wininet]::Refresh() } catch {} }

# ============================================================
#  Motor visual
# ============================================================
function SdUp($n) {
    try { [Console]::SetCursorPosition(0, [Math]::Max(0, [Console]::CursorTop - $n)) } catch { }
}
function SdWidth { try { [Console]::WindowWidth } catch { 80 } }
function SdClear { try { Clear-Host } catch {} }
function SdTyped($t, $c = $C1) {
    if (-not $SD.Anim) { Write-Host $t -ForegroundColor $c; return }
    foreach ($ch in $t.ToCharArray()) { Write-Host $ch -NoNewline -ForegroundColor $c; Start-Sleep -Milliseconds 4 }
    Write-Host ''
}
function SdLine($c = $CD) { Write-Host ([string][char]0x2500 * 58) -ForegroundColor $c }
function SdRender($s) {
    $rows = @('', '', '', '', '')
    foreach ($ch in $s.ToUpper().ToCharArray()) {
        $g = $SD.Font[[string]$ch]
        if (-not $g) { $g = $SD.Font[' '] }
        for ($i = 0; $i -lt 5; $i++) { $rows[$i] += $g[$i] + ' ' }
    }
    $rows
}
function SdGlitchArt($text, [int]$frames = 4) {
    $rows = @(SdRender $text)
    if ($rows[0].Length -ge ((SdWidth) - 1)) {
        Write-Host ('  ' + $text.ToUpper()) -ForegroundColor $C1
        return
    }
    if ($SD.Anim) {
        for ($f = 0; $f -lt $frames; $f++) {
            for ($i = 0; $i -lt 5; $i++) {
                $ch = $rows[$i].ToCharArray()
                for ($j = 0; $j -lt $ch.Length; $j++) {
                    if ((Get-Random -Maximum 100) -lt 16) { $ch[$j] = $SD.Junk[(Get-Random -Maximum $SD.Junk.Length)] }
                }
                Write-Host ((' ' * (Get-Random -Maximum 5)) + (-join $ch)) -ForegroundColor $SD.Pal[(Get-Random -Maximum $SD.Pal.Length)]
            }
            Start-Sleep -Milliseconds 38
            if ($f -lt $frames - 1) { SdUp 5 }
        }
        foreach ($g in @('Magenta', 'Cyan', 'White')) {
            SdUp 5
            for ($i = 0; $i -lt 5; $i++) { Write-Host ((' ' * (Get-Random -Maximum 3)) + $rows[$i]) -ForegroundColor $g }
            Start-Sleep -Milliseconds 32
        }
        SdUp 5
    }
    $grad = @('DarkCyan', 'Cyan', 'White', 'Cyan', 'DarkCyan')
    for ($i = 0; $i -lt 5; $i++) { Write-Host $rows[$i] -ForegroundColor $grad[$i] }
}
function SdCredit {
    $dot = [string][char]0x00B7
    $t = 'Joel DLC  ' + $dot + '  KodexDev'
    if (-not $SD.Anim) { Write-Host ('        ' + $t) -ForegroundColor $C2; return }
    for ($f = 0; $f -lt 4; $f++) {
        $c = $t.ToCharArray()
        for ($i = 0; $i -lt $c.Length; $i++) {
            if ((Get-Random -Maximum 100) -lt 22) { $c[$i] = $SD.Junk[(Get-Random -Maximum $SD.Junk.Length)] }
        }
        Write-Host ('        ' + (-join $c)) -ForegroundColor $SD.Pal[(Get-Random -Maximum $SD.Pal.Length)]
        Start-Sleep -Milliseconds 38
        if ($f -lt 3) { SdUp 1 }
    }
    SdUp 1
    Write-Host ('        ' + $t) -ForegroundColor $C2
}
function SdBanner {
    SdClear
    if (-not $SD.Intro -and $SD.Anim) {
        foreach ($l in @('   .  *  .    * .   *  .    *  .   *   .  *   .', '    *   .   *    .   *   .    *   .   *   .   *')) {
            Write-Host $l -ForegroundColor DarkCyan
            Start-Sleep -Milliseconds 55
        }
        Write-Host ''
        SdGlitchArt 'SOCKDECK' 4
        Write-Host ''
        SdCredit
        $SD.Intro = $true
    } else {
        $rows = @(SdRender 'SOCKDECK')
        if ($rows[0].Length -ge ((SdWidth) - 1)) {
            Write-Host '  SOCKDECK' -ForegroundColor $C1
        } else {
            $grad = @('DarkCyan', 'Cyan', 'White', 'Cyan', 'DarkCyan')
            for ($i = 0; $i -lt 5; $i++) { Write-Host $rows[$i] -ForegroundColor $grad[$i] }
        }
        Write-Host ''
        Write-Host ('        Joel DLC  ' + [char]0x00B7 + '  KodexDev') -ForegroundColor $C2
    }
    SdLine $CD
}

# ============================================================
#  Almacen (JSON + DPAPI), con validacion y respaldo
# ============================================================
function SdProt($s) {
    if ([string]::IsNullOrEmpty($s)) { return $null }
    [Convert]::ToBase64String([Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($s), $null, 'CurrentUser'))
}
function SdUnprot($b) {
    if ([string]::IsNullOrEmpty($b)) { return $null }
    try { [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($b), $null, 'CurrentUser')) } catch { $null }
}
function SdNorm($p) {
    $defaults = @(
        @('id', ''), @('enabled', $true), @('health', '?'), @('lastIp', $null), @('lastCountry', $null),
        @('lastLatency', $null), @('lastCheck', $null), @('lastRegion', $null), @('lastConn', $null), @('note', ''), @('tags', @()),
        @('userEnc', $null), @('passEnc', $null)
    )
    foreach ($d in $defaults) {
        if (-not ($p.PSObject.Properties.Name -contains $d[0])) {
            $p.PSObject.Properties.Add([Management.Automation.PSNoteProperty]::new($d[0], $d[1]))
        }
    }
    if (-not $p.id) { $p.id = [guid]::NewGuid().ToString() }
    $p
}
function SdLoad {
    if (-not (Test-Path -LiteralPath $SD.Store)) { return }
    $raw = $null
    try { $raw = [IO.File]::ReadAllText($SD.Store, [Text.Encoding]::UTF8) }
    catch { throw ('No se pudo leer ' + $SD.Store + ': ' + $_.Exception.Message) }
    if ([string]::IsNullOrWhiteSpace($raw)) { return }
    $d = $null
    try { $d = $raw | ConvertFrom-Json }
    catch {
        $bk = $SD.Store + '.corrupto_' + (Get-Date -Format 'yyyyMMdd_HHmmss')
        try { Copy-Item -LiteralPath $SD.Store -Destination $bk -Force } catch {}
        SdWarn ('store.json danado. Copia guardada en: ' + $bk)
        SdLog 'store.json corrupto'
        return
    }
    $out = New-Object System.Collections.ArrayList
    foreach ($x in @($d)) {
        if ($null -eq $x) { continue }
        if ($x -is [array]) { foreach ($y in $x) { if ($null -ne $y) { [void]$out.Add((SdNorm $y)) } } }
        else { [void]$out.Add((SdNorm $x)) }
    }
    $out.ToArray()
}
function SdSave($list) {
    $arr = @($list)
    $json = ConvertTo-Json -InputObject $arr -Depth 6
    $tmp = $SD.Store + '.tmp'
    [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding $false))
    if (Test-Path -LiteralPath $SD.Store) { try { Copy-Item -LiteralPath $SD.Store -Destination ($SD.Store + '.bak') -Force } catch {} }
    Move-Item -LiteralPath $tmp -Destination $SD.Store -Force
}
function SdCreds($p) { [pscustomobject]@{ u = (SdUnprot $p.userEnc); p = (SdUnprot $p.passEnc) } }
function SdUri($p) {
    $c = SdCreds $p
    if ($c.u) { 'socks5://{0}:{1}@{2}:{3}' -f [uri]::EscapeDataString($c.u), [uri]::EscapeDataString([string]$c.p), $p.host, $p.port }
    else { 'socks5://{0}:{1}' -f $p.host, $p.port }
}
function SdNewEntry($name, $h, $port, $u, $w, $tags, $note) {
    $tl = @()
    foreach ($t in (("$tags") -split ',')) { $t = $t.Trim(); if ($t) { $tl += $t } }
    [pscustomobject]@{
        id = [guid]::NewGuid().ToString(); name = $name; host = $h; port = [int]$port
        userEnc = (SdProt $u); passEnc = (SdProt $w); tags = $tl; note = "$note"; enabled = $true
        health = '?'; lastIp = $null; lastCountry = $null; lastLatency = $null; lastCheck = $null
    }
}
function SdValidHost($h, $port) {
    if (-not $h -or $h -notmatch '^[A-Za-z0-9._\-]+$') { throw ('Host invalido: ' + $h) }
    $p = 0
    if (-not [int]::TryParse("$port", [ref]$p) -or $p -lt 1 -or $p -gt 65535) { throw ('Puerto invalido: ' + $port) }
}
function SdParseProxy($line) {
    $s = "$line".Trim()
    if (-not $s -or $s.StartsWith('#')) { return $null }
    $r = $null
    if ($s -match '^(?<n>[^|]*)\|(?<h>[^|]+)\|(?<p>\d+)\|(?<u>[^|]*)\|(?<w>[^|]*)(\|(?<t>.*))?$') {
        $r = @{ n = $Matches['n'].Trim(); h = $Matches['h'].Trim(); p = $Matches['p']; u = $Matches['u']; w = $Matches['w']; t = "$($Matches['t'])" }
    } else {
        $url = $false
        if ($s -match '^socks5h?://') { $s = $s -replace '^socks5h?://', ''; $url = $true }
        $s = $s.TrimEnd('/')
        if ($s -match '^(?<u>[^:@/\s]+):(?<w>.+)@(?<h>[^@:/\s]+):(?<p>\d+)$') {
            $u = $Matches['u']; $w = $Matches['w']
            if ($url) { try { $u = [uri]::UnescapeDataString($u); $w = [uri]::UnescapeDataString($w) } catch {} }
            $r = @{ n = ''; h = $Matches['h']; p = $Matches['p']; u = $u; w = $w; t = '' }
        } elseif ($s -match '^(?<h>[^:@/\s]+):(?<p>\d+):(?<u>[^:]*):(?<w>.*)$') {
            $r = @{ n = ''; h = $Matches['h']; p = $Matches['p']; u = $Matches['u']; w = $Matches['w']; t = '' }
        } elseif ($s -match '^(?<h>[^:@/\s]+):(?<p>\d+)$') {
            $r = @{ n = ''; h = $Matches['h']; p = $Matches['p']; u = ''; w = ''; t = '' }
        }
    }
    if (-not $r) { return $null }
    if (-not $r.n) { $r.n = '{0}-{1}' -f $r.h, $r.p }
    SdValidHost $r.h $r.p
    [pscustomobject]$r
}
# Anade entradas evitando duplicados (mismo host+puerto+usuario). Devuelve las nuevas.
function SdAddEntries($items) {
    $all = @(SdLoad)
    $added = @()
    foreach ($it in @($items)) {
        $dup = $false
        foreach ($e in $all) {
            if ($e.host -eq $it.h -and [int]$e.port -eq [int]$it.p -and ((SdUnprot $e.userEnc) -eq $(if ($it.u) { $it.u } else { $null }))) { $dup = $true; break }
        }
        if ($dup) { SdWarn ('Duplicado omitido: ' + $it.h + ':' + $it.p); continue }
        $ne = SdNewEntry $it.n $it.h $it.p $it.u $it.w $it.t ''
        $all += $ne; $added += $ne
    }
    if ($added.Count) { SdSave $all }
    $added
}
function SdResolve($t) {
    $all = @(SdLoad)
    if (-not $all.Count) { throw 'No hay proxies registrados.' }
    $t = "$t".Trim()
    $t = ($t -replace '^socksdeck://', '').TrimEnd('/')
    try { $t = [uri]::UnescapeDataString($t) } catch {}
    if (-not $t) { throw 'Falta indicar el proxy (numero o nombre).' }
    if ($t -match '^\d+$') {
        $i = [int]$t - 1
        if ($i -lt 0 -or $i -ge $all.Count) { throw ('Numero invalido: ' + $t) }
        return $all[$i]
    }
    $byId = @($all | Where-Object { $_.id -eq $t })
    if ($byId.Count -eq 1) { return $byId[0] }
    $ex = @($all | Where-Object { $_.name -eq $t })
    if ($ex.Count -eq 1) { return $ex[0] }
    $pat = '*' + [Management.Automation.WildcardPattern]::Escape($t) + '*'
    $m = @($all | Where-Object { $_.name -like $pat -or (($_.tags -join ',') -like $pat) })
    if (-not $m.Count) { throw ('Sin coincidencias: ' + $t) }
    if ($m.Count -gt 1) { throw ('Ambiguo: ' + (($m | ForEach-Object { $_.name }) -join ', ')) }
    $m[0]
}

# ============================================================
#  Comprobacion de proxies (paralela, sin depender de curl)
# ============================================================
function SdApplyOk($p, $ip, $country, $region, $ms, $conn) {
    $p.health = 'ok'; $p.lastIp = $ip; $p.lastCountry = $country; $p.lastRegion = $region
    $p.lastLatency = [int]$ms; $p.lastConn = [int]$conn; $p.lastCheck = (Get-Date -Format 's')
}
function SdApplyFail($p) {
    $p.health = 'fail'; $p.lastLatency = $null; $p.lastCheck = (Get-Date -Format 's')
}
function SdCheckCurl($p) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $out = $null; $code = 1
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $uri = (SdUri $p) -replace '^socks5://', 'socks5h://'
        $out = & curl.exe -s --max-time 8 -x $uri 'https://ipinfo.io/json' 2>$null
        $code = $LASTEXITCODE
    } catch { $code = 1 }
    $ErrorActionPreference = $old
    $sw.Stop()
    $ok = $false
    if ($code -eq 0 -and $out) {
        try { $j = (($out -join '') | ConvertFrom-Json); if ($j.ip) { SdApplyOk $p $j.ip $j.country '' $sw.ElapsedMilliseconds 0; $ok = $true } } catch {}
    }
    if (-not $ok) { SdApplyFail $p }
}
function SdCheck($entries) {
    $list = @($entries | Where-Object { $_.enabled })
    if (-not $list.Count) { return }
    if ($SD.NetOk) { SdCheckNative $list }
    else { foreach ($p in $list) { SdCheckCurl $p } }
}
function SdCheckAll {
    $all = @(SdLoad)
    $n = @($all | Where-Object { $_.enabled }).Count
    if (-not $n) { SdWarn 'No hay proxies habilitados.'; return }
    SdInfo ('Comprobando ' + $n + ' proxy(s)...')
    SdCheck $all
    SdSave $all
}
function SdAlive($p) {
    $c = SdCreds $p
    if ($SD.NetOk) { return [bool][SdNet.Net]::Quick([string]$p.host, [int]$p.port, [string]$c.u, [string]$c.p, 5000) }
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $code = 1
    try { $uri = (SdUri $p) -replace '^socks5://', 'socks5h://'; & curl.exe -s --max-time 5 -x $uri -o NUL 'https://www.gstatic.com/generate_204' 2>$null; $code = $LASTEXITCODE } catch {}
    $ErrorActionPreference = $old
    return ($code -eq 0)
}
function SdHealthy { @(SdLoad | Where-Object { $_.enabled -and $_.health -eq 'ok' }) }
function SdPickNext {
    $c = @(SdHealthy)
    if (-not $c.Count) { $c = @(SdLoad | Where-Object { $_.enabled }) }
    if (-not $c.Count) { throw 'Sin proxies habilitados.' }
    $i = 0
    if (Test-Path -LiteralPath $SD.CursorF) { try { $i = [int](Get-Content -LiteralPath $SD.CursorF -Raw) } catch { $i = 0 } }
    $i = ($i + 1) % $c.Count
    try { Set-Content -LiteralPath $SD.CursorF -Value $i } catch {}
    $c[$i]
}

# ============================================================
#  Endpoint local (tunel para proxies con clave), navegador y proxy de sistema
# ============================================================
function SdStopRelay($id) {
    $r = $SD.Relays[$id]
    if ($null -ne $r) { try { $r.Stop() } catch {}; $SD.Relays.Remove($id) }
}

# ============================================================
#  Panel movil: servidor HTTP minimo sobre TcpListener
#  (no necesita admin ni urlacl, a diferencia de HttpListener)
# ============================================================
function SdLanIps {
    $res = New-Object System.Collections.ArrayList
    try {
        foreach ($ni in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($ni.OperationalStatus -ne 'Up') { continue }
            if ($ni.NetworkInterfaceType -eq 'Loopback' -or $ni.NetworkInterfaceType -eq 'Tunnel') { continue }
            $props = $ni.GetIPProperties()
            $gw = $false
            foreach ($g in $props.GatewayAddresses) {
                if ($g.Address.AddressFamily -eq 'InterNetwork' -and $g.Address.ToString() -ne '0.0.0.0') { $gw = $true }
            }
            foreach ($ua in $props.UnicastAddresses) {
                if ($ua.Address.AddressFamily -ne 'InterNetwork') { continue }
                $s = $ua.Address.ToString()
                if ($s -like '169.254.*' -or $s -like '127.*') { continue }
                [void]$res.Add([pscustomobject]@{ ip = $s; gw = $gw; name = $ni.Name })
            }
        }
    } catch { SdLog ('SdLanIps: ' + $_.Exception.Message) }
    @($res | Sort-Object -Property gw -Descending)
}
function SdParseForm($s) {
    $d = @{}
    foreach ($kv in ("$s" -split '&')) {
        if (-not $kv) { continue }
        $x = $kv.Split('=', 2)
        $k = $x[0].Replace('+', ' '); $v = ''
        if ($x.Count -gt 1) { $v = $x[1].Replace('+', ' ') }
        try { $d[[uri]::UnescapeDataString($k)] = [uri]::UnescapeDataString($v) } catch {}
    }
    $d
}
function SdHttpRead($cl) {
    $st = $cl.GetStream(); $st.ReadTimeout = 1500
    $ms = New-Object IO.MemoryStream
    $buf = New-Object byte[] 4096
    $end = -1; $txt = ''
    while ($end -lt 0 -and $ms.Length -lt 65536) {
        $n = $st.Read($buf, 0, $buf.Length)
        if ($n -le 0) { break }
        $ms.Write($buf, 0, $n)
        $txt = [Text.Encoding]::ASCII.GetString($ms.ToArray())
        $end = $txt.IndexOf("`r`n`r`n")
    }
    if ($end -lt 0) { return $null }
    $lines = $txt.Substring(0, $end) -split "`r`n"
    $first = $lines[0] -split ' '
    if ($first.Count -lt 2) { return $null }
    $len = 0
    foreach ($l in $lines) { if ($l -imatch '^content-length:\s*(\d+)') { $len = [int]$Matches[1] } }
    if ($len -gt 32768) { return $null }
    $bs = $end + 4
    while (($ms.Length - $bs) -lt $len) {
        $n = $st.Read($buf, 0, $buf.Length)
        if ($n -le 0) { break }
        $ms.Write($buf, 0, $n)
    }
    $bytes = $ms.ToArray()
    $body = ''
    if ($len -gt 0 -and $bytes.Length -ge ($bs + $len)) { $body = [Text.Encoding]::UTF8.GetString($bytes, $bs, $len) }
    $target = $first[1]; $path = $target; $qs = ''
    $ix = $target.IndexOf('?')
    if ($ix -ge 0) { $path = $target.Substring(0, $ix); $qs = $target.Substring($ix + 1) }
    [pscustomobject]@{ Method = $first[0].ToUpper(); Path = $path; Query = (SdParseForm $qs); Form = (SdParseForm $body) }
}
function SdHttpSend($cl, [int]$code, $ctype, $body, $loc = $null) {
    $reasons = @{ 200 = 'OK'; 303 = 'See Other'; 400 = 'Bad Request'; 403 = 'Forbidden'; 404 = 'Not Found'; 500 = 'Internal Server Error' }
    $bytes = [Text.Encoding]::UTF8.GetBytes([string]$body)
    $h = 'HTTP/1.1 ' + $code + ' ' + $reasons[$code] + "`r`n"
    $h += 'Content-Type: ' + $ctype + "`r`n"
    $h += 'Content-Length: ' + $bytes.Length + "`r`n"
    $h += "Cache-Control: no-store`r`nReferrer-Policy: no-referrer`r`nX-Content-Type-Options: nosniff`r`nConnection: close`r`n"
    if ($loc) { $h += 'Location: ' + $loc + "`r`n" }
    $h += "`r`n"
    $hb = [Text.Encoding]::ASCII.GetBytes($h)
    $st = $cl.GetStream()
    $st.Write($hb, 0, $hb.Length)
    if ($bytes.Length -gt 0) { $st.Write($bytes, 0, $bytes.Length) }
    $st.Flush()
}
function SdQrSvgLibrary([string]$text) {
    $path = [string]$SD.QrLibrary
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $null }
    $gen = $null; $data = $null; $qr = $null
    try {
        $asm = [Reflection.Assembly]::LoadFrom($path)
        $gt = $asm.GetType('QRCoder.QRCodeGenerator', $true)
        $et = $asm.GetType('QRCoder.QRCodeGenerator+ECCLevel', $true)
        $st = $asm.GetType('QRCoder.SvgQRCode', $true)
        $gen = [Activator]::CreateInstance($gt)
        $ecc = [Enum]::Parse($et, 'M')
        $create = @($gt.GetMethods() | Where-Object {
            $_.Name -eq 'CreateQrCode' -and $_.GetParameters().Count -ge 2 -and
            $_.GetParameters()[0].ParameterType -eq [string] -and
            $_.GetParameters()[1].ParameterType -eq $et
        } | Sort-Object { $_.GetParameters().Count }) | Select-Object -First 1
        if (-not $create) { throw 'QRCoder: no se encontro CreateQrCode compatible.' }
        $cp = $create.GetParameters(); $ca = New-Object object[] $cp.Count
        for ($i = 0; $i -lt $cp.Count; $i++) {
            if ($i -eq 0) { $ca[$i] = $text }
            elseif ($i -eq 1) { $ca[$i] = $ecc }
            elseif ($cp[$i].HasDefaultValue) { $ca[$i] = $cp[$i].DefaultValue }
            elseif ($cp[$i].ParameterType -eq [bool]) { $ca[$i] = $false }
            elseif ($cp[$i].ParameterType -eq [int]) { $ca[$i] = 0 }
            else { $ca[$i] = $null }
        }
        $data = $create.Invoke($gen, $ca)
        $ctor = @($st.GetConstructors() | Where-Object {
            $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.IsAssignableFrom($data.GetType())
        }) | Select-Object -First 1
        if (-not $ctor) { throw 'QRCoder: no se encontro el constructor SVG compatible.' }
        $qr = $ctor.Invoke(@($data))
        $graphic = @($st.GetMethods() | Where-Object {
            $_.Name -eq 'GetGraphic' -and $_.ReturnType -eq [string] -and
            $_.GetParameters().Count -ge 1 -and $_.GetParameters()[0].ParameterType -eq [int]
        } | Sort-Object { $_.GetParameters().Count }) | Select-Object -First 1
        if (-not $graphic) { throw 'QRCoder: no se encontro GetGraphic compatible.' }
        $gp = $graphic.GetParameters(); $ga = New-Object object[] $gp.Count
        for ($i = 0; $i -lt $gp.Count; $i++) {
            if ($i -eq 0) { $ga[$i] = 8 }
            elseif ($gp[$i].HasDefaultValue) { $ga[$i] = $gp[$i].DefaultValue }
            elseif ($gp[$i].ParameterType -eq [bool]) { $ga[$i] = $true }
            elseif ($gp[$i].ParameterType -eq [string]) { $ga[$i] = $(if ($i -eq 1) { '#000000' } else { '#ffffff' }) }
            else { $ga[$i] = $null }
        }
        $svg = [string]$graphic.Invoke($qr, $ga)
        if ($svg -notmatch '^\s*<svg\b') { throw 'QRCoder devolvio un SVG no valido.' }
        return $svg
    } catch {
        SdLog ('QRCoder no disponible; se usara el generador integrado: ' + $_.Exception.Message)
        return $null
    } finally {
        foreach ($o in @($qr, $data, $gen)) { if ($null -ne $o -and $o -is [IDisposable]) { try { $o.Dispose() } catch {} } }
    }
}
function SdQrSvgPrimary([string]$text) {
    $svg = SdQrSvgLibrary $text
    if ($svg) { return $svg }
    if ($SD.NetOk) {
        try { return (SdQrSvg ([SdNet.QrCode]::Encode($text))) }
        catch { SdLog ('QR integrado: ' + $_.Exception.Message) }
    }
    return '<p>No se pudo generar el QR. Usa el enlace que aparece abajo.</p>'
}
function SdQrSvg($rows) {
    $n = $rows.Count; $q = 4; $dim = $n + 2 * $q
    $sb = New-Object Text.StringBuilder
    for ($y = 0; $y -lt $n; $y++) {
        $r = [string]$rows[$y]; $x = 0
        while ($x -lt $n) {
            if ($r.Substring($x, 1) -eq '1') {
                $s = $x
                while ($x -lt $n -and $r.Substring($x, 1) -eq '1') { $x++ }
                [void]$sb.Append('M' + ($s + $q) + ' ' + ($y + $q) + 'h' + ($x - $s) + 'v1h-' + ($x - $s) + 'z')
            } else { $x++ }
        }
    }
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' + $dim + ' ' + $dim + '" shape-rendering="crispEdges" width="300" height="300"><rect width="100%" height="100%" fill="#fff"/><path d="' + $sb.ToString() + '" fill="#000"/></svg>'
}
function SdQrConsole($rows) {
    $n = $rows.Count; $q = 2
    $full = [string][char]0x2588; $up = [string][char]0x2580; $dn = [string][char]0x2584
    for ($y = -$q; $y -lt ($n + $q); $y += 2) {
        $line = New-Object Text.StringBuilder
        for ($x = -$q; $x -lt ($n + $q); $x++) {
            $t = $false; $b = $false
            if ($x -ge 0 -and $x -lt $n) {
                if ($y -ge 0 -and $y -lt $n) { $t = ($rows[$y].Substring($x, 1) -eq '1') }
                if (($y + 1) -ge 0 -and ($y + 1) -lt $n) { $b = ($rows[$y + 1].Substring($x, 1) -eq '1') }
            }
            if ($t -and $b) { [void]$line.Append($full) }
            elseif ($t) { [void]$line.Append($up) }
            elseif ($b) { [void]$line.Append($dn) }
            else { [void]$line.Append(' ') }
        }
        Write-Host '  ' -NoNewline
        Write-Host $line.ToString() -ForegroundColor Black -BackgroundColor White
    }
}
$SD.QrPage = @'
<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>SocksDeck QR</title>
<style>body{background:#0a0a12;color:#e6edf3;font-family:system-ui,sans-serif;text-align:center;padding:18px;margin:auto;max-width:760px}
h2{letter-spacing:3px;text-shadow:2px 0 #f0f,-2px 0 #0ff}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:16px;margin:18px 0}.card{background:#12121c;border:1px solid #29293b;border-radius:12px;padding:14px;min-width:0}.card h3{font-size:15px;color:#7ee0ff;margin:4px}.card svg{width:100%;max-width:300px;height:auto;background:#fff;border-radius:8px}.url{color:#9aa8c2;font-size:12px;word-break:break-all;margin-top:10px}.note{font-size:12px;color:#7c8aa5}.gl{color:#e6edf3;text-shadow:1px 0 #f0f,-1px 0 #0ff;margin-top:18px}</style></head>
<body><h2>SOCKSDECK &middot; ACCESO</h2><div class="grid"><section class="card"><h3>LAN &middot; MISMA RED WI-FI</h3>@@LAN_SVG@@<p class="url">@@LAN_URL@@</p></section><section class="card"><h3>REMOTO &middot; TAILSCALE</h3>@@REMOTE_SVG@@<p class="url">@@REMOTE_URL@@</p><p class="note">Requiere Tailscale conectado en el telefono.</p></section></div><p class="gl">Joel DLC &middot; KodexDev</p></body></html>
'@
$SD.Panel = @'
<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="dark"><title>SocksDeck</title>
<style>body{font-family:system-ui,sans-serif;background:#0a0a12;color:#e6edf3;margin:0;padding:12px;max-width:560px;margin:auto}
h1{font-size:19px;color:#fff;text-shadow:2px 0 #f0f,-2px 0 #0ff;letter-spacing:3px;animation:g 3s infinite}
@keyframes g{0%,92%,100%{transform:translate(0)}94%{transform:translate(2px,-1px)}96%{transform:translate(-2px,1px)}}
.card{background:#12121c;border:1px solid #1e1e2e;border-radius:12px;padding:12px;margin:10px 0}.off{opacity:.55}
.top{display:flex;justify-content:space-between;gap:8px}.badge{font-size:11px;padding:2px 8px;border-radius:9px;color:#04120b;white-space:nowrap}
.mono{font-family:ui-monospace,monospace;color:#7ee0ff;margin:6px 0;font-size:14px;word-break:break-all}.meta{font-size:12px;color:#7c8aa5;margin-bottom:8px}
.row{display:flex;gap:6px;flex-wrap:wrap}button,.btn,.alt{flex:1;min-width:70px;padding:11px 6px;border:0;border-radius:9px;background:#1e1e2e;color:#e6edf3;font-size:13px;text-align:center;text-decoration:none;font-family:inherit}
.btn{background:#1f9;color:#04120b;font-weight:600}.del{flex:0 0 38px;background:#3d1418;color:#f99;line-height:38px;text-align:center;border-radius:9px;text-decoration:none}
.bar{margin:10px 0;display:flex}form{background:#12121c;border:1px solid #1e1e2e;border-radius:12px;padding:12px;margin:14px 0}
input{width:100%;padding:10px;margin:5px 0;border-radius:8px;border:1px solid #1e1e2e;background:#0a0a12;color:#e6edf3;box-sizing:border-box;font-size:15px}
.foot{text-align:center;font-size:12px;margin:20px 0;text-shadow:1px 0 #f0f,-1px 0 #0ff}.empty{color:#7c8aa5;text-align:center;padding:20px}</style></head>
<body><h1>SOCKDECK</h1><div class="bar"><a class="btn" href="/api/checkall?t=@@TOK@@">Comprobar todos (@@COUNT@@)</a></div>
@@ROWS@@
<form method="post" action="/api/add?t=@@TOK@@"><b>Anadir proxy</b>
<input name="name" placeholder="Nombre"><input name="host" placeholder="Host o IP" required autocapitalize="off">
<input name="port" placeholder="Puerto" inputmode="numeric" required>
<input name="user" placeholder="Usuario (opcional)" autocapitalize="off"><input name="pass" placeholder="Clave (opcional)" autocapitalize="off">
<input name="tags" placeholder="Etiquetas (coma)"><button class="btn" style="width:100%;margin-top:6px">Guardar y probar</button></form>
<div class="foot">Joel DLC &middot; KodexDev</div>
<script>
function fb(t,cb){var a=document.createElement('textarea');a.value=t;a.style.position='fixed';a.style.opacity='0';document.body.appendChild(a);a.focus();a.select();try{document.execCommand('copy')}catch(x){}document.body.removeChild(a);cb()}
document.addEventListener('click',function(e){var b=e.target.closest('button[data-copy]');if(!b)return;var t=b.getAttribute('data-copy');var o=b.textContent;
var done=function(){b.textContent='Copiado';setTimeout(function(){b.textContent=o},900)};
if(navigator.clipboard&&window.isSecureContext){navigator.clipboard.writeText(t).then(done,function(){fb(t,done)})}else{fb(t,done)}});
</script></body></html>
'@
function SdCardsHtml($tok) {
    $sb = New-Object Text.StringBuilder
    $all = @(SdLoad)
    if (-not $all.Count) { return '<div class="empty">Sin proxies. Anade uno abajo.</div>' }
    foreach ($p in $all) {
        $c = SdCreds $p
        $col = '#789'; $bd = '?'
        if ($p.health -eq 'ok') { $col = '#1f9'; $bd = 'OK' }
        elseif ($p.health -eq 'fail') { $col = '#f45'; $bd = 'CAIDO' }
        $app = if ($c.u) { '{0}:{1}:{2}:{3}' -f $p.host, $p.port, $c.u, $c.p } else { '{0}:{1}' -f $p.host, $p.port }
        $meta = ''
        if ($p.health -eq 'ok') { $meta = ('{0} {1} {2}ms' -f $p.lastCountry, $p.lastIp, $p.lastLatency) }
        if (-not $p.enabled) { $meta = (($meta + ' (desactivado)').Trim()) }
        if ($c.u) { $meta = (($meta + ' [con clave]').Trim()) }
        $id = [uri]::EscapeDataString([string]$p.id)
        $cls = if ($p.enabled) { 'card' } else { 'card off' }
        $tg = if ($p.enabled) { 'Desactivar' } else { 'Activar' }
        [void]$sb.Append('<div class="' + $cls + '"><div class="top"><b>' + (SdH $p.name) + '</b><span class="badge" style="background:' + $col + '">' + $bd + '</span></div>')
        [void]$sb.Append('<div class="mono">' + (SdH $p.host) + ':' + (SdH $p.port) + '</div><div class="meta">' + (SdH $meta) + '</div>')
        [void]$sb.Append('<div class="row"><button data-copy="' + (SdH (SdUri $p)) + '">URI</button>')
        [void]$sb.Append('<button data-copy="' + (SdH $app) + '">host:port:user:clave</button>')
        [void]$sb.Append('<a class="btn" href="/api/open?id=' + $id + '&amp;t=' + $tok + '">Abrir en PC</a>')
        [void]$sb.Append('<a class="alt" href="/api/toggle?id=' + $id + '&amp;t=' + $tok + '">' + $tg + '</a>')
        [void]$sb.Append('<a class="del" href="/api/del?id=' + $id + '&amp;t=' + $tok + '" onclick="return confirm(''Borrar?'')">x</a></div></div>')
    }
    $sb.ToString()
}
function SdTailscalePanelUrl([string]$tok) {
    # Obtiene el nombre DNS real del propio equipo desde el cliente Tailscale.
    # No inventa el dominio ni cambia la configuracion de Serve.
    $exe = $null
    try { $cmd = Get-Command 'tailscale.exe' -ErrorAction Stop; $exe = $cmd.Path } catch {}
    if (-not $exe) {
        $known = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
        if (Test-Path -LiteralPath $known) { $exe = $known }
    }
    if (-not $exe) { return $null }
    try {
        $raw = (& $exe status --json 2>$null | Out-String).Trim()
        if (-not $raw) { return $null }
        $status = $raw | ConvertFrom-Json -ErrorAction Stop
        $dns = [string]$status.Self.DNSName
        $dns = $dns.Trim().TrimEnd('.')
        if ($dns -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]*\.ts\.net$') { return $null }
        return ('https://{0}/?t={1}' -f $dns, $tok)
    } catch {
        SdLog ('Tailscale DNS no disponible: ' + $_.Exception.Message)
        return $null
    }
}

function SdHandle($cl, $tok) {
    $rq = SdHttpRead $cl
    if ($null -eq $rq) { return }
    if ($rq.Query['t'] -ne $tok) { SdHttpSend $cl 403 'text/plain; charset=utf-8' 'Acceso denegado'; return }
    $back = '/?t=' + $tok
    $txt = 'text/plain; charset=utf-8'
    $htm = 'text/html; charset=utf-8'
    switch ($rq.Path) {
        '/qr' {
            # Dos QR independientes: LAN y Tailscale HTTPS. Ambos conservan el token.
            $lanUrl = [string]$SD.PanelUrl
            if (-not $lanUrl) {
                $candidate = @(SdLanIps | Select-Object -First 1)
                if ($candidate.Count -and $SD.PanelPort -gt 0) {
                    $lanUrl = ('http://{0}:{1}/?t={2}' -f $candidate[0].ip, $SD.PanelPort, $tok)
                }
            }
            $remoteUrl = SdTailscalePanelUrl $tok
            $lanSvg = if ($lanUrl -match '^https?://') { SdQrSvgPrimary $lanUrl } else { '<p>IP LAN no disponible.</p>' }
            $remoteSvg = if ($remoteUrl) { SdQrSvgPrimary $remoteUrl } else { '<p>Tailscale no esta disponible o no tiene DNS configurado.</p>' }
            if (-not $lanUrl) { $lanUrl = 'No disponible' }
            if (-not $remoteUrl) { $remoteUrl = 'Activa Tailscale y comprueba Tailscale Serve.' }
            $page = $SD.QrPage.Replace('@@LAN_SVG@@', $lanSvg).Replace('@@LAN_URL@@', (SdH $lanUrl))
            $page = $page.Replace('@@REMOTE_SVG@@', $remoteSvg).Replace('@@REMOTE_URL@@', (SdH $remoteUrl))
            SdHttpSend $cl 200 $htm $page
        }
        '/api/checkall' { SdCheckAll; SdHttpSend $cl 303 $txt '' $back }
        '/api/open' { SdOpen (SdResolve $rq.Query['id']); SdHttpSend $cl 303 $txt '' $back }
        '/api/toggle' {
            $e = SdResolve $rq.Query['id']
            $all = @(SdLoad)
            foreach ($p in $all) { if ($p.id -eq $e.id) { $p.enabled = -not [bool]$p.enabled } }
            SdSave $all
            SdHttpSend $cl 303 $txt '' $back
        }
        '/api/del' {
            $e = SdResolve $rq.Query['id']
            SdStopRelay $e.id
            SdSave @(SdLoad | Where-Object { $_.id -ne $e.id })
            SdLog ('del ' + $e.name)
            SdHttpSend $cl 303 $txt '' $back
        }
        '/api/add' {
            if ($rq.Method -ne 'POST') { SdHttpSend $cl 303 $txt '' $back; return }
            $f = $rq.Form
            $h = "$($f['host'])".Trim(); $pt = "$($f['port'])".Trim()
            SdValidHost $h $pt
            $nm = "$($f['name'])".Trim()
            if (-not $nm) { $nm = '{0}-{1}' -f $h, $pt }
            $it = [pscustomobject]@{ n = $nm; h = $h; p = [int]$pt; u = "$($f['user'])"; w = "$($f['pass'])"; t = "$($f['tags'])" }
            $new = @(SdAddEntries @($it))
            if ($new.Count) {
                $all = @(SdLoad)
                $tg = @($all | Where-Object { $_.id -eq $new[0].id })
                SdCheck $tg
                SdSave $all
                SdLog ('add(phone) ' + $nm)
            }
            SdHttpSend $cl 303 $txt '' $back
        }
        '/' {
            $page = $SD.Panel.Replace('@@TOK@@', $tok).Replace('@@ROWS@@', (SdCardsHtml $tok)).Replace('@@COUNT@@', [string]@(SdLoad).Count)
            SdHttpSend $cl 200 $htm $page
        }
        default { SdHttpSend $cl 404 $txt 'No encontrado' }
    }
}
function SdNetworkDiagnostics {
    SdClear
    Write-Host '  SOCKSDECK  |  DIAGNOSTICO DE RED' -ForegroundColor $C2
    SdLine $CD
    Write-Host '  INFORMACION DEL EQUIPO' -ForegroundColor $C1
    try {
        $hn = [Net.Dns]::GetHostName()
        Write-Host ('  Equipo: ' + $hn) -ForegroundColor White
    } catch {}
    try {
        $cfg = Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.NetAdapter.Status -eq 'Up' }
        foreach ($c in $cfg) {
            $v4 = @($c.IPv4Address | ForEach-Object { $_.IPAddress }) -join ', '
            $gw = @($c.IPv4DefaultGateway | ForEach-Object { $_.NextHop }) -join ', '
            $metric = ''
            try { $metric = [string]$c.NetAdapter.InterfaceMetric } catch {}
            Write-Host ('  [{0}] {1}  IP: {2}  Gateway: {3}  Metric: {4}' -f $c.NetAdapter.InterfaceIndex, $c.NetAdapter.Name, $v4, $(if ($gw) {$gw} else {'-'}), $(if ($metric) {$metric} else {'-'})) -ForegroundColor White
        }
    } catch {
        Write-Host '  No se pudo consultar Get-NetIPConfiguration; usando NetworkInterface.' -ForegroundColor $CY
        try {
            foreach ($ni in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
                if ($ni.OperationalStatus -ne 'Up') { continue }
                $ips = @($ni.GetIPProperties().UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' } | ForEach-Object { $_.Address.ToString() }) -join ', '
                if ($ips) { Write-Host ('  {0} ({1}): {2}' -f $ni.Name, $ni.NetworkInterfaceType, $ips) -ForegroundColor White }
            }
        } catch { Write-Host ('  Error de adaptadores: ' + $_.Exception.Message) -ForegroundColor $CR }
    }
    SdLine $CD
    Write-Host '  CANDIDATAS LAN (orden actual de SocksDeck)' -ForegroundColor $C1
    $ips = @(SdLanIps)
    if ($ips.Count) {
        for ($i = 0; $i -lt $ips.Count; $i++) {
            $mark = if ($i -eq 0) { ' [SELECCIONADA]' } else { '' }
            Write-Host ('  {0}. {1}  | {2} | Gateway: {3}{4}' -f ($i + 1), $ips[$i].ip, $ips[$i].name, $ips[$i].gw, $mark) -ForegroundColor $(if ($i -eq 0) {$CG} else {$CD})
        }
    } else { Write-Host '  No se encontraron direcciones IPv4 LAN validas.' -ForegroundColor $CY }
    SdLine $CD
    Write-Host ('  LISTENERS TCP: puertos {0}-{1}' -f $SD.Port, ($SD.Port + 24)) -ForegroundColor $C1
    $listeners = @()
    try {
        $listeners = @(Get-NetTCPConnection -State Listen -ErrorAction Stop | Where-Object { $_.LocalPort -ge $SD.Port -and $_.LocalPort -le ($SD.Port + 24) })
    } catch {
        try {
            foreach ($line in @(netstat.exe -ano -p tcp)) {
                if ($line -match '^\s*TCP\s+\S+:(\d+)\s+\S+\s+LISTENING\s+(\d+)') {
                    $lp = [int]$Matches[1]
                    $pidFound = [int]$Matches[2]
                    if ($lp -ge $SD.Port -and $lp -le ($SD.Port + 24)) {
                        $ep = ($line.Trim() -split '\s+')[1]
                        $la = $ep.Substring(0, $ep.LastIndexOf(':'))
                        $listeners += [pscustomobject]@{ LocalAddress = $la; LocalPort = $lp; OwningProcess = $pidFound }
                    }
                }
            }
        } catch {}
    }
    if ($listeners.Count) {
        foreach ($x in $listeners) { Write-Host ('  {0}:{1}  PID: {2}' -f $x.LocalAddress, $x.LocalPort, $x.OwningProcess) -ForegroundColor $CG }
    } else { Write-Host '  No hay listener SocksDeck activo en ese rango (normal si el panel esta cerrado).' -ForegroundColor $CY }
    SdLine $CD
    Write-Host '  FIREWALL' -ForegroundColor $C1
    try {
        $rules = @(Get-NetFirewallRule -DisplayName 'SocksDeck*' -ErrorAction Stop)
        if ($rules.Count) {
            foreach ($r in $rules) {
                $pf = $null; $addr = $null
                try { $pf = Get-NetFirewallPortFilter -AssociatedNetFirewallRule $r -ErrorAction Stop } catch {}
                try { $addr = Get-NetFirewallAddressFilter -AssociatedNetFirewallRule $r -ErrorAction Stop } catch {}
                Write-Host ('  {0} | Enabled={1} | Direction={2} | Action={3} | Profile={4}' -f $r.DisplayName, $r.Enabled, $r.Direction, $r.Action, $r.Profile) -ForegroundColor White
                if ($pf) { Write-Host ('    Protocol={0} LocalPort={1}' -f $pf.Protocol, ($pf.LocalPort -join ',')) -ForegroundColor $CD }
                if ($addr) { Write-Host ('    RemoteAddress={0}' -f ($addr.RemoteAddress -join ',')) -ForegroundColor $CD }
            }
        } else { Write-Host '  No se encontro una regla con nombre SocksDeck*.' -ForegroundColor $CY }
    } catch { Write-Host ('  No se pudo consultar el firewall: ' + $_.Exception.Message) -ForegroundColor $CY }
    SdLine $CD
    Write-Host '  ESTADO HTTP' -ForegroundColor $C1
    if ($SD.PanelPort -gt 0) {
        Write-Host ('  Ultimo puerto del panel: ' + $SD.PanelPort) -ForegroundColor White
        Write-Host ('  URL LAN registrada: ' + $SD.PanelBase) -ForegroundColor White
        Write-Host '  La prueba HTTP en vivo se ejecutara en la siguiente etapa; el servidor debe estar activo para validarla.' -ForegroundColor $CD
    } else {
        Write-Host '  El panel movil no esta iniciado en esta sesion.' -ForegroundColor $CY
    }
    SdLine $CD
    Write-Host '  NOTA: este diagnostico es de solo lectura; no cambia firewall ni red.' -ForegroundColor $CD
    SdPause 'Enter para volver al menu'
}

function SdFirewall {
    $rule = 'advfirewall firewall add rule name=SocksDeck dir=in action=allow protocol=TCP localport=' + $SD.Port + '-' + ($SD.Port + 24) + ' profile=private remoteip=localsubnet'
    $del = 'advfirewall firewall delete rule name=SocksDeck'
    if (SdIsAdmin) {
        $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try {
            & netsh.exe $del.Split(' ') 2>&1 | Out-Null
            & netsh.exe $rule.Split(' ') 2>&1 | Out-Null
            $rc = $LASTEXITCODE
        } finally { $ErrorActionPreference = $old }
        if ($rc -eq 0) { SdOk 'Regla de firewall creada (solo red privada y subred local).' } else { SdWarn 'netsh no pudo crear la regla.' }
    } else {
        SdInfo 'Se pedira permiso de administrador SOLO para abrir el puerto del firewall...'
        try {
            Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c netsh ' + $del + ' >nul 2>&1 & netsh ' + $rule) -Verb RunAs -Wait -WindowStyle Hidden
            SdOk 'Solicitud de firewall enviada.'
        } catch { SdWarn 'Permiso de administrador cancelado: el panel movil puede pedirte permitir el acceso al iniciar.' }
    }
}
function SdServe {
    $ips = @(SdLanIps)
    if (-not $ips.Count) { throw 'Sin red local. Conecta el PC al Wi-Fi o al router.' }
    $l = $null; $port = $SD.Port
    for ($i = 0; $i -lt 25; $i++) {
        $tp = $SD.Port + $i
        try { $l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Any, $tp); $l.Start(); $port = $tp; break } catch { $l = $null }
    }
    if (-not $l) { throw ('No se pudo abrir ningun puerto entre ' + $SD.Port + ' y ' + ($SD.Port + 24) + '.') }
    $tb = New-Object byte[] 8
    $rng = New-Object Security.Cryptography.RNGCryptoServiceProvider
    $rng.GetBytes($tb)
    $tok = ([BitConverter]::ToString($tb) -replace '-', '').ToLower()
    $base = 'http://{0}:{1}/' -f $ips[0].ip, $port
    $url = $base + '?t=' + $tok
    $SD.PanelBase = $base
    $SD.PanelUrl = $url
    $SD.PanelPort = $port
    $SD.PanelIps = @($ips)
    SdClear
    Write-Host '  SOCKDECK  PANEL MOVIL' -ForegroundColor $C2
    SdLine $CD
    Write-Host '  QR LAN: para dispositivos conectados al mismo Wi-Fi.' -ForegroundColor $CY
    Write-Host '  QR REMOTO: Tailscale HTTPS; requiere Tailscale conectado en el telefono.' -ForegroundColor $CY
    Write-Host ('  URL LAN: ' + $url) -ForegroundColor $C1
    $remoteConsoleUrl = SdTailscalePanelUrl $tok
    if ($remoteConsoleUrl) { Write-Host ('  URL REMOTA: ' + $remoteConsoleUrl) -ForegroundColor $C1 }
    else { Write-Host '  URL REMOTA: no detectada; revisa que Tailscale Serve este activo.' -ForegroundColor $CD }
    if ($ips.Count -gt 1) { Write-Host ('     Otras IP: ' + (($ips | Select-Object -Skip 1 | ForEach-Object { $_.ip }) -join ', ')) -ForegroundColor $CD }
    Write-Host '  Esc o Q para volver al menu. Si el movil no conecta, usa [I] Instalar (firewall).' -ForegroundColor $CD
    SdLine $CD
    if ($SD.NetOk) {
        try {
            $rows = [SdNet.QrCode]::Encode($url)
            $need = [int](($rows.Count + 4) / 2) + 8
            $fitW = ((SdWidth) -ge ($rows.Count + 8))
            $fitH = $true
            try { $fitH = ($Host.UI.RawUI.WindowSize.Height -ge $need + 4) } catch {}
            if ($fitW -and $fitH) { SdQrConsole $rows }
        } catch { SdLog ('QR consola: ' + $_.Exception.Message) }
    }
    try { Start-Process ($base + 'qr?t=' + $tok) } catch {}
    SdLog ('serve ' + $url)
    $pending = New-Object System.Collections.ArrayList
    try {
        while ($true) {
            if (SdKeyQuit) { break }
            while ($l.Pending()) { [void]$pending.Add(@{ c = $l.AcceptTcpClient(); t = (Get-Date) }) }
            $busy = $false
            foreach ($it in @($pending.ToArray())) {
                $cl = $it.c
                $drop = $false
                try {
                    if ($cl.Available -gt 0) {
                        $busy = $true
                        try { SdHandle $cl $tok }
                        catch {
                            SdLog ('serve error: ' + $_.Exception.Message)
                            try { SdHttpSend $cl 500 'text/html; charset=utf-8' ('<meta charset="utf-8"><body style="background:#0a0a12;color:#f99;font-family:sans-serif;padding:20px"><h3>Error</h3><p>' + (SdH $_.Exception.Message) + '</p><a style="color:#1f9" href="/?t=' + $tok + '">Volver</a>') } catch {}
                        }
                        $drop = $true
                    }
                    elseif ($cl.Client.Poll(0, [Net.Sockets.SelectMode]::SelectRead)) { $drop = $true }
                    elseif (((Get-Date) - $it.t).TotalSeconds -gt 10) { $drop = $true }
                } catch { $drop = $true }
                if ($drop) { try { $cl.Close() } catch {}; $pending.Remove($it) }
            }
            if (-not $busy) { Start-Sleep -Milliseconds 40 }
        }
    } finally {
        foreach ($it in @($pending.ToArray())) { try { $it.c.Close() } catch {} }
        try { $l.Stop() } catch {}
    }
}

# ============================================================
#  Modos: por pestana y rotacion
# ============================================================
function SdWatchTabs {
    $dp = 9333
    $prof = Join-Path $SD.Root 'profile_controller'
    $a = @("--remote-debugging-port=$dp", ('--user-data-dir="{0}"' -f $prof), '--no-first-run', '--no-default-browser-check', 'about:blank')
    $br = SdPrefBrowser
    if (-not $br) { throw 'No se detecto Google Chrome ni Brave Browser.' }
    Start-Process -FilePath $br.path -ArgumentList $a
    $ready = $false
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 500
        try { [void](Invoke-RestMethod ('http://127.0.0.1:{0}/json/version' -f $dp) -TimeoutSec 2); $ready = $true; break } catch {}
    }
    if (-not $ready) { throw 'No se pudo conectar al puerto de depuracion del navegador (9333). Cierra otras ventanas del perfil controlador e intenta de nuevo.' }
    $seen = @{}; $current = $null; $fails = 0; $last = Get-Date
    try { foreach ($t in @(Invoke-RestMethod ('http://127.0.0.1:{0}/json/list' -f $dp) -TimeoutSec 3)) { $seen[$t.id] = 1 } } catch {}
    SdBanner
    Write-Host '  MODO POR PESTANA' -ForegroundColor $C2
    SdInfo 'Cada Ctrl+T abre una ventana con otra IP. Esc o Q para volver.'
    SdLine
    while ($true) {
        if (SdKeyQuit) { break }
        try {
            $pages = @(Invoke-RestMethod ('http://127.0.0.1:{0}/json/list' -f $dp) -TimeoutSec 3 | Where-Object { $_.type -eq 'page' })
            $new = @($pages | Where-Object { -not $seen.ContainsKey($_.id) })
            foreach ($p in $pages) { $seen[$p.id] = 1 }
            if ($new.Count) {
                $e = SdPickNext
                SdOpen $e
                $current = $e; $fails = 0
                foreach ($n in $new) { try { [void](Invoke-RestMethod ('http://127.0.0.1:{0}/json/close/{1}' -f $dp, $n.id) -TimeoutSec 3) } catch {} }
            }
        } catch {}
        if ($current -and (((Get-Date) - $last).TotalSeconds -ge 15)) {
            $last = Get-Date
            if (-not (SdAlive $current)) {
                $fails++
                SdWarn ('fallo ' + $fails + ' en ' + $current.name)
                if ($fails -ge 2) {
                    try { $current = SdPickNext; $fails = 0; SdOpen $current; SdLog 'failover'; Write-Host '  >> FAILOVER' -ForegroundColor $C2 }
                    catch { SdErr $_.Exception.Message }
                }
            } else { $fails = 0 }
        }
        Start-Sleep -Milliseconds 500
    }
}
function SdRotate {
    $mins = 10
    $a = SdAsk '  Minutos por proxy [10]'
    if ($a -match '^\d+$' -and [int]$a -ge 1 -and [int]$a -le 1440) { $mins = [int]$a }
    SdBanner
    Write-Host '  ROTACION AUTOMATICA' -ForegroundColor $C2
    SdInfo ('Cambia cada ' + $mins + ' min y ante fallo. Esc o Q para volver.')
    SdLine
    $n = 0; $quit = $false
    while (-not $quit) {
        try { $c = SdPickNext; SdOpen $c } catch { SdErr $_.Exception.Message; break }
        $n++
        SdInfo ('[' + $n + '] ' + $c.name + ' - ' + $mins + ' min')
        $w = 0; $f = 0; $limit = $mins * 60
        while ($w -lt $limit -and -not $quit) {
            for ($t = 0; $t -lt 15; $t++) {
                Start-Sleep -Seconds 1; $w++
                if (SdKeyQuit) { $quit = $true; break }
            }
            if ($quit) { break }
            if (SdAlive $c) { $f = 0 } else { $f++ }
            if ($f -ge 2) { Write-Host '  >> FAILOVER' -ForegroundColor $C2; SdLog 'failover'; break }
        }
    }
}

# ============================================================
#  Instalar, anadir, creditos, menu
# ============================================================
function SdInstall {
    if (-not $SD.Self -or -not (Test-Path -LiteralPath $SD.Self)) { throw 'Ejecuta SocksDeck desde su archivo .bat/.cmd para poder instalarlo.' }
    $dest = Join-Path $SD.Root 'SocksDeck.cmd'
    $cur = (Resolve-Path -LiteralPath $SD.Self).Path
    if ($cur -ne $dest) { Copy-Item -LiteralPath $SD.Self -Destination $dest -Force }
    SdOk ('Copia fija: ' + $dest)
    try {
        $ws = New-Object -ComObject WScript.Shell
        $lnk = $ws.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'SocksDeck.lnk'))
        $lnk.TargetPath = $dest; $lnk.WorkingDirectory = $SD.Root
        $lnk.IconLocation = '%SystemRoot%\System32\shell32.dll,14'
        $lnk.Save()
        SdOk 'Acceso directo creado en el escritorio.'
    } catch { SdWarn ('No se pudo crear el acceso directo: ' + $_.Exception.Message) }
    try {
        $k = 'HKCU:\Software\Classes\socksdeck'
        New-Item -Path ($k + '\shell\open\command') -Force | Out-Null
        Set-ItemProperty -Path $k -Name '(Default)' -Value 'URL:SocksDeck'
        Set-ItemProperty -Path $k -Name 'URL Protocol' -Value ''
        Set-ItemProperty -Path ($k + '\shell\open\command') -Name '(Default)' -Value ('"' + $dest + '" chrome "%1"')
        SdOk 'Protocolo socksdeck:// registrado.'
    } catch { SdWarn ('No se pudo registrar socksdeck://: ' + $_.Exception.Message) }
    SdFirewall
}
function SdAskSecret($prompt) {
    try {
        $ss = Read-Host $prompt -AsSecureString
        $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss)
        try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
    } catch { return (SdAsk $prompt) }
}
function SdAfterAdd($new) {
    $new = @($new)
    if (-not $new.Count) { SdWarn 'No se registro nada.'; return }
    SdOk ('Registrado(s): ' + $new.Count + '. Comprobando...')
    $all = @(SdLoad)
    $ids = @($new | ForEach-Object { $_.id })
    $tg = @($all | Where-Object { $ids -contains $_.id })
    SdCheck $tg
    SdSave $all
    foreach ($p in $tg) {
        if ($p.health -eq 'ok') { SdOk ('{0}: OK  {1} {2}ms' -f $p.name, $p.lastCountry, $p.lastLatency) }
        else { SdWarn ($p.name + ': sin respuesta (revisa host, puerto y credenciales)') }
    }
}
function SdAddMenu {
    Write-Host '  [1] Pegar del portapapeles (una o varias lineas)' -ForegroundColor $CG
    Write-Host '      host:puerto  |  host:puerto:user:clave  |  user:clave@host:puerto  |  socks5://...' -ForegroundColor $CD
    Write-Host '  [2] Escribirlo a mano' -ForegroundColor $CG
    Write-Host '  [3] Importar archivo .txt  (nombre|host|puerto|user|clave|etiquetas, o formatos de [1])' -ForegroundColor $CG
    $o = SdAsk "`n  Opcion"
    switch ($o) {
        '1' {
            $lines = @()
            try { $lines = @(Get-Clipboard) } catch {}
            $items = @(); $bad = 0
            foreach ($ln in $lines) {
                if (-not "$ln".Trim()) { continue }
                try { $it = SdParseProxy $ln; if ($it) { $items += $it } } catch { $bad++; SdWarn $_.Exception.Message }
            }
            if (-not $items.Count) { SdErr 'El portapapeles no contiene proxies en un formato reconocido.'; return }
            if ($items.Count -eq 1) {
                $nm = SdAsk ('  Nombre [' + $items[0].n + ']')
                if ($nm) { $items[0].n = $nm }
            }
            SdAfterAdd @(SdAddEntries $items)
        }
        '2' {
            $nm = SdAsk '  Nombre'; $h = SdAsk '  Host'; $pt = SdAsk '  Puerto'
            SdValidHost $h $pt
            $u = SdAsk '  Usuario (vacio=no)'
            $w = ''
            if ($u) { $w = SdAskSecret '  Clave' }
            if (-not $nm) { $nm = '{0}-{1}' -f $h, $pt }
            $it = [pscustomobject]@{ n = $nm; h = $h; p = [int]$pt; u = $u; w = $w; t = '' }
            SdAfterAdd @(SdAddEntries @($it))
        }
        '3' {
            $f = (SdAsk '  Ruta del .txt').Trim('"')
            if (-not (Test-Path -LiteralPath $f)) { SdErr 'Archivo no encontrado.'; return }
            $items = @()
            foreach ($ln in (Get-Content -LiteralPath $f -Encoding UTF8)) {
                try { $it = SdParseProxy $ln; if ($it) { $items += $it } } catch { SdWarn ('Linea omitida: ' + $_.Exception.Message) }
            }
            SdAfterAdd @(SdAddEntries $items)
        }
        default { SdWarn 'Opcion invalida.' }
    }
}
function SdWizard {
    SdBanner
    SdTyped '  Bienvenido. Vamos a registrar tu primer proxy.' $CY
    SdLine
    try { SdAddMenu } catch { SdErr $_.Exception.Message }
    Start-Sleep 1
}

# ============================================================
#  Navegadores (Chrome / Brave), sesiones, proxy de sistema
# ============================================================
function SdDetectBrowsers {
    $defs = @(
        @{ key = 'chrome'; name = 'Google Chrome'; exe = 'chrome.exe'; rel = 'Google\Chrome\Application\chrome.exe' },
        @{ key = 'brave'; name = 'Brave Browser'; exe = 'brave.exe'; rel = 'BraveSoftware\Brave-Browser\Application\brave.exe' }
    )
    foreach ($d in $defs) {
        $cands = @()
        foreach ($hive in @('HKLM', 'HKCU')) {
            try {
                $v = (Get-ItemProperty ($hive + ':\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\' + $d.exe) -ErrorAction Stop).'(default)'
                if ($v) { $cands += ([string]$v).Trim('"') }
            } catch {}
        }
        foreach ($r in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA)) {
            if ($r) { $cands += (Join-Path $r $d.rel) }
        }
        foreach ($c in $cands) {
            if ($c -and (Test-Path -LiteralPath $c)) { [pscustomobject]@{ key = $d.key; name = $d.name; path = $c }; break }
        }
    }
}
function SdPrefBrowser {
    $b = @($SD.Browsers)
    if (-not $b.Count) { return $null }
    $m = @($b | Where-Object { $_.key -eq $SD.Pref })
    if ($m.Count) { return $m[0] }
    $b[0]
}
function SdSettingsLoad {
    try {
        $f = Join-Path $SD.Root 'settings.json'
        if (Test-Path -LiteralPath $f) {
            $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json
            if ($j.browser) { $SD.Pref = [string]$j.browser }
        }
    } catch {}
}
function SdSettingsSave {
    try {
        $f = Join-Path $SD.Root 'settings.json'
        [IO.File]::WriteAllText($f, (@{ browser = $SD.Pref } | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
    } catch { SdLog ('settings: ' + $_.Exception.Message) }
}
function SdNative($exe, $argList) {
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $o = & $exe @argList 2>&1
        return @{ rc = $LASTEXITCODE; out = ($o | Out-String) }
    } catch { return @{ rc = 1; out = $_.Exception.Message } }
    finally { $ErrorActionPreference = $old }
}
# Sesiones de navegador lanzadas por SocksDeck (procesos principales con perfil propio).
function SdSessions {
    $procs = @()
    try { $procs = @(Get-CimInstance Win32_Process -Filter "Name='chrome.exe' OR Name='brave.exe'" -ErrorAction Stop) } catch { return }
    foreach ($pr in $procs) {
        $cl = [string]$pr.CommandLine
        if (-not $cl -or $cl -match '--type=') { continue }
        if ($cl -match 'SocksDeck\\(profile_[^\\"\s]+)') {
            $leaf = $Matches[1]
            $label = $leaf -replace '^profile_', ''
            [pscustomobject]@{ pid = [int]$pr.ProcessId; leaf = $leaf; label = $label; exe = $pr.Name }
        }
    }
}
function SdCloseSession($s) {
    [void](SdNative 'taskkill.exe' @('/PID', [string]$s.pid, '/T', '/F'))
    for ($i = 0; $i -lt 10; $i++) {
        Start-Sleep -Milliseconds 200
        if (-not @(SdSessions | Where-Object { $_.pid -eq $s.pid }).Count) { return $true }
    }
    return $false
}
function SdEndpoint($p, $force = $false) {
    $c = SdCreds $p
    if (-not $c.u -and -not $force) { return [pscustomobject]@{ host = [string]$p.host; port = [int]$p.port; relay = $false } }
    if (-not $SD.NetOk) {
        if (-not $c.u) { return [pscustomobject]@{ host = [string]$p.host; port = [int]$p.port; relay = $false } }
        throw 'Este proxy requiere usuario/clave y el modulo de tunel no cargo. Detalle en audit.log.'
    }
    $r = $SD.Relays[$p.id]
    if ($null -eq $r) {
        $r = [SdNet.Relay]::new([string]$p.host, [int]$p.port, [string]$c.u, [string]$c.p)
        [void]$r.Start()
        $SD.Relays[$p.id] = $r
        SdLog ('relay ' + $p.name + ' -> 127.0.0.1:' + $r.Port)
    }
    [pscustomobject]@{ host = '127.0.0.1'; port = [int]$r.Port; relay = $true }
}
function SdVerifyEndpoint($ep, $p) {
    if (-not $SD.NetOk) { SdWarn 'Sin modulo de red: no se pudo verificar el proxy antes de aplicar.'; return }
    if (-not [SdNet.Net]::Quick([string]$ep.host, [int]$ep.port, '', '', 7000)) {
        throw ('El proxy "' + $p.name + '" no responde (cadena local -> remoto). No se aplico nada.')
    }
}
function SdOpen($p, $br = $null) {
    if (-not $br) { $br = SdPrefBrowser }
    if (-not $br) { throw 'No se detecto Google Chrome ni Brave Browser.' }
    $ep = SdEndpoint $p
    SdVerifyEndpoint $ep $p
    $safe = ($p.name -replace '[^\w\-]', '_')
    $leaf = 'profile_' + $br.key + '_' + $safe + '_' + $p.id.Substring(0, 6)
    $prof = Join-Path $SD.Root $leaf
    $a = @(
        ('--proxy-server=socks5://{0}:{1}' -f $ep.host, $ep.port),
        '--proxy-bypass-list="<local>"',
        ('--user-data-dir="{0}"' -f $prof),
        '--no-first-run', '--no-default-browser-check', '--disable-quic',
        '--force-webrtc-ip-handling-policy=disable_non_proxied_udp'
    )
    [void](Start-Process -FilePath $br.path -ArgumentList $a -PassThru)
    $up = $false
    for ($i = 0; $i -lt 25; $i++) {
        Start-Sleep -Milliseconds 200
        if (@(SdSessions | Where-Object { $_.leaf -eq $leaf }).Count) { $up = $true; break }
    }
    if (-not $up) { throw ($br.name + ' no inicio con el proxy (sin proceso con el perfil de SocksDeck).') }
    SdLog ('browser ' + $br.key + ' ' + $p.name)
    $via = if ($ep.relay) { ' via tunel local 127.0.0.1:' + $ep.port + ' (mantener SocksDeck abierto)' } else { '' }
    SdOk ($br.name + ' abierto con "' + $p.name + '"' + $via)
}
function SdSysRead {
    $c = Get-ItemProperty -Path $SD.RegPath
    [pscustomobject]@{ e = [int]$c.ProxyEnable; s = [string]$c.ProxyServer; b = [string]$c.ProxyOverride; hasS = ($null -ne $c.ProxyServer); hasB = ($null -ne $c.ProxyOverride) }
}
function SdSysWrite($e, $s, $b) {
    Set-ItemProperty -Path $SD.RegPath -Name ProxyEnable -Value ([int]$e) -Type DWord
    if ($null -ne $s) { Set-ItemProperty -Path $SD.RegPath -Name ProxyServer -Value $s }
    else { Remove-ItemProperty -Path $SD.RegPath -Name ProxyServer -ErrorAction SilentlyContinue }
    if ($null -ne $b) { Set-ItemProperty -Path $SD.RegPath -Name ProxyOverride -Value $b }
    else { Remove-ItemProperty -Path $SD.RegPath -Name ProxyOverride -ErrorAction SilentlyContinue }
    SdWininetRefresh
}
function SdSetSystem($p) {
    $ep = SdEndpoint $p $true
    SdVerifyEndpoint $ep $p
    $before = SdSysRead
    $created = $false
    if (-not (Test-Path -LiteralPath $SD.StateF)) {
        $st = @{ e = $before.e; s = $(if ($before.hasS) { $before.s } else { $null }); b = $(if ($before.hasB) { $before.b } else { $null }); n = $p.name; w = 0 }
        [IO.File]::WriteAllText($SD.StateF, ($st | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
        $created = $true
    }
    $want = 'socks={0}:{1}' -f $ep.host, $ep.port
    try {
        SdSysWrite 1 $want '<local>;127.*;10.*;172.16.*;192.168.*;*.local'
        $after = SdSysRead
        if ($after.e -ne 1 -or $after.s -ne $want) { throw 'Windows no conservo la configuracion del proxy.' }
    } catch {
        $msg = $_.Exception.Message
        try { SdSysWrite $before.e $(if ($before.hasS) { $before.s } else { $null }) $(if ($before.hasB) { $before.b } else { $null }) } catch {}
        if ($created) { Remove-Item -LiteralPath $SD.StateF -Force -ErrorAction SilentlyContinue }
        throw ('Proxy de sistema NO aplicado (configuracion anterior restaurada): ' + $msg)
    }
    $wh = ''
    if (SdIsAdmin) {
        $r = SdNative 'netsh.exe' @('winhttp', 'import', 'proxy', 'source=ie')
        if ($r.rc -eq 0) {
            $wh = ' + WinHTTP'
            try {
                $s2 = Get-Content -LiteralPath $SD.StateF -Raw | ConvertFrom-Json
                $s2.w = 1; $s2.n = $p.name
                [IO.File]::WriteAllText($SD.StateF, ($s2 | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
            } catch {}
        }
    } elseif (-not $created) {
        try {
            $s2 = Get-Content -LiteralPath $SD.StateF -Raw | ConvertFrom-Json
            $s2.n = $p.name
            [IO.File]::WriteAllText($SD.StateF, ($s2 | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
        } catch {}
    }
    SdLog ('system ' + $want)
    SdOk ('Windows usa "' + $p.name + '" (' + $want + ') - WinINET' + $wh + ', verificado en el registro y a traves del tunel.')
    if ($ep.relay) { SdWarn 'Funciona mientras SocksDeck siga abierto; se restaura solo al salir.' }
    if (-not $wh) { SdInfo 'Servicios que usan WinHTTP solo se cambian ejecutando SocksDeck como administrador.' }
}
function SdClearSystem {
    $st = $null
    if (Test-Path -LiteralPath $SD.StateF) { try { $st = Get-Content -LiteralPath $SD.StateF -Raw | ConvertFrom-Json } catch { SdLog ('netstate ilegible: ' + $_.Exception.Message) } }
    if ($st) {
        $s = if ($st.s) { [string]$st.s } else { $null }
        $b = if ($st.b) { [string]$st.b } else { $null }
        SdSysWrite ([int]$st.e) $s $b
        $now = SdSysRead
        if ($now.e -ne [int]$st.e -or ($null -ne $s -and $now.s -ne $s)) { throw 'No se pudo restaurar la configuracion original (se conserva netstate.json para reintentar).' }
        if ($st.w -eq 1 -and (SdIsAdmin)) { [void](SdNative 'netsh.exe' @('winhttp', 'reset', 'proxy')) }
        Remove-Item -LiteralPath $SD.StateF -Force -ErrorAction SilentlyContinue
    } else {
        $cur = SdSysRead
        if ($cur.e -eq 1) { SdSysWrite 0 $(if ($cur.hasS) { $cur.s } else { $null }) $(if ($cur.hasB) { $cur.b } else { $null }) }
        if ((SdSysRead).e -ne 0) { throw 'No se pudo desactivar el proxy de sistema.' }
    }
    SdLog 'system off'
    SdOk 'Configuracion anterior de Windows restaurada y verificada.'
}
function SdStaleCheck {
    if (-not (Test-Path -LiteralPath $SD.StateF)) { return }
    $cur = $null
    try { $cur = SdSysRead } catch { return }
    if ($cur.e -ne 1) { Remove-Item -LiteralPath $SD.StateF -Force -ErrorAction SilentlyContinue; return }
    if ($cur.s -match '^socks=127\.0\.0\.1:(\d+)$') {
        $port = [int]$Matches[1]
        $alive = $false
        foreach ($r in $SD.Relays.Values) { if ($r.Port -eq $port) { $alive = $true } }
        if (-not $alive) {
            SdWarn 'Quedo un proxy de sistema de una sesion anterior sin tunel activo (sin internet).'
            $a = SdAsk '  Restaurar la conexion directa ahora? [S/n]'
            if ($a -notmatch '^[nN]') { try { SdClearSystem } catch { SdErr $_.Exception.Message } }
        }
    }
}
function SdSysState {
    $cur = $null
    try { $cur = SdSysRead } catch {}
    $st = $null
    if (Test-Path -LiteralPath $SD.StateF) { try { $st = Get-Content -LiteralPath $SD.StateF -Raw | ConvertFrom-Json } catch {} }
    if ($cur -and $cur.e -eq 1 -and $st) { return [pscustomobject]@{ text = 'PROXY ' + $st.n; color = $CG } }
    if ($cur -and $cur.e -eq 1) { return [pscustomobject]@{ text = 'proxy externo'; color = $CY } }
    [pscustomobject]@{ text = 'directo'; color = $CD }
}

# ============================================================
#  Estado, mejor proxy y comprobaciones en segundo plano
# ============================================================
function SdState($p) {
    $lv = $SD.Live[$p.id]
    $conn = $null; $ms = $null; $label = 'NO VERIFICADO'; $color = $CY
    if (-not $p.enabled) { $label = 'DESACTIVADO'; $color = $CD }
    elseif ($lv) {
        if ($lv.ok) { $label = 'ACTIVO'; $color = $CG; $conn = $lv.conn; $ms = $lv.ms }
        else { $label = 'INACTIVO'; $color = $CR; if ($lv.conn) { $conn = $lv.conn } }
    }
    if ($null -eq $conn -and $p.lastConn) { $conn = $p.lastConn }
    if ($null -eq $ms -and $p.health -eq 'ok' -and $p.lastLatency) { $ms = $p.lastLatency }
    $loc = (@($p.lastCountry, $p.lastRegion) | Where-Object { $_ }) -join ' '
    [pscustomobject]@{ label = $label; color = $color; conn = $conn; ms = $ms; loc = $loc }
}
function SdBestId($list = $null) {
    if ($null -eq $list) { $list = @(SdLoad) }
    $best = $null; $bm = [int]::MaxValue
    foreach ($p in @($list | Where-Object { $_.enabled })) {
        $lv = $SD.Live[$p.id]; $ms = $null
        if ($lv) { if ($lv.ok) { $ms = [int]$lv.ms } }
        elseif ($p.health -eq 'ok' -and $p.lastLatency) { $ms = [int]$p.lastLatency }
        if ($null -ne $ms -and $ms -lt $bm) { $bm = $ms; $best = $p.id }
    }
    $best
}
function SdPickBest {
    $id = SdBestId
    if (-not $id) { SdCheckAll; $id = SdBestId }
    if (-not $id) { throw 'Ningun proxy responde actualmente.' }
    @(SdLoad | Where-Object { $_.id -eq $id })[0]
}
function SdMakeReqs($entries) {
    $arr = @()
    foreach ($p in @($entries)) {
        $c = SdCreds $p
        $q = New-Object SdNet.ProbeReq
        $q.Host = [string]$p.host; $q.Port = [int]$p.port
        $q.User = [string]$c.u; $q.Pass = [string]$c.p
        $q.TargetHost = 'ipinfo.io'; $q.TargetPort = 443; $q.Tls = $true; $q.Path = '/json'
        $arr += $q
    }
    return ,([SdNet.ProbeReq[]]$arr)
}
function SdWaitJob($job, $msg) {
    $sp = '|/-\'; $i = 0
    while (-not $job.Done) {
        Write-Host ("`r  " + $sp[$i % 4] + ' ' + $msg) -NoNewline -ForegroundColor $C1
        $i++; Start-Sleep -Milliseconds 90
    }
    Write-Host ("`r" + (' ' * ($msg.Length + 6)) + "`r") -NoNewline
}
function SdApplyFull($entries, $results) {
    $entries = @($entries)
    for ($i = 0; $i -lt $entries.Count; $i++) {
        $p = $entries[$i]; $r = $results[$i]; $done = $false
        if ($r -and $r.Ok) {
            try {
                $j = $r.Body | ConvertFrom-Json
                $ip = if ($j.ip) { $j.ip } else { $j.query }
                $cc = if ($j.country) { $j.country } else { $j.countryCode }
                $rg = if ($j.region) { $j.region } else { $j.regionName }
                if ($ip) {
                    $loc = (@($j.city, $rg) | Where-Object { $_ }) -join ', '
                    SdApplyOk $p $ip $cc $loc $r.Ms $r.ConnMs
                    $done = $true
                }
            } catch {}
        }
        if (-not $done) { SdApplyFail $p; if ($r -and $r.ConnMs) { $p.lastConn = [int]$r.ConnMs } }
        $cm = 0; $mm = 0
        if ($r) { $cm = [int]$r.ConnMs; $mm = [int]$r.Ms }
        $SD.Live[$p.id] = @{ ok = $done; conn = $cm; ms = $mm; at = (Get-Date) }
    }
    $SD.Ver++
}
function SdCheckNative($entries) {
    $reqs = SdMakeReqs $entries
    $job = [SdNet.Job]::new($reqs, 8000, $false)
    $job.Start()
    SdWaitJob $job 'Comprobando proxies...'
    SdApplyFull $entries $job.Results
}
function SdPingStart {
    $list = @($SD.All | Where-Object { $_.enabled })
    if (-not $list.Count) { $SD.NextPing = (Get-Date).AddSeconds(20); return }
    $job = [SdNet.Job]::new((SdMakeReqs $list), 7000, $true)
    $job.Start()
    $SD.PingJob = @{ job = $job; ids = @($list | ForEach-Object { $_.id }) }
}
function SdFullStart {
    $SD.NeedGeo = $false
    $list = @($SD.All | Where-Object { $_.enabled -and $_.health -eq '?' })
    if (-not $list.Count) { return }
    $job = [SdNet.Job]::new((SdMakeReqs $list), 9000, $false)
    $job.Start()
    $SD.FullJob = @{ job = $job; ids = @($list | ForEach-Object { $_.id }) }
}
function SdJobsPoll {
    if (-not $SD.NetOk) { return }
    if ($SD.FullJob -and $SD.FullJob.job.Done) {
        $fj = $SD.FullJob; $SD.FullJob = $null
        $all = @(SdLoad)
        $tg = @($all | Where-Object { $fj.ids -contains $_.id })
        $res = @()
        foreach ($t in $tg) { $res += $fj.job.Results[[array]::IndexOf($fj.ids, $t.id)] }
        SdApplyFull $tg $res
        try { SdSave $all } catch { SdLog ('save geo: ' + $_.Exception.Message) }
    }
    elseif ($SD.PingJob -and $SD.PingJob.job.Done) {
        $pj = $SD.PingJob; $SD.PingJob = $null
        for ($i = 0; $i -lt $pj.ids.Count; $i++) {
            $r = $pj.job.Results[$i]
            $ok = [bool]($r -and $r.Ok)
            $cm = 0; $mm = 0
            if ($r) { $cm = [int]$r.ConnMs; $mm = [int]$r.Ms }
            $SD.Live[$pj.ids[$i]] = @{ ok = $ok; conn = $cm; ms = $mm; at = (Get-Date) }
        }
        $SD.Ver++
        $SD.NextPing = (Get-Date).AddSeconds(20)
    }
    if (-not $SD.FullJob -and -not $SD.PingJob) {
        if ($SD.NeedGeo) { SdFullStart }
        elseif ((Get-Date) -ge $SD.NextPing) { SdPingStart }
    }
}

# ============================================================
#  Interfaz interactiva: seleccion por flechas/letras, animacion continua
# ============================================================
function SdAt($x, $y, $text, $fg = 'Gray', $bg = $null) {
    try { [Console]::SetCursorPosition([int]$x, [int]$y) } catch { return }
    if ($bg) { Write-Host $text -NoNewline -ForegroundColor $fg -BackgroundColor $bg }
    else { Write-Host $text -NoNewline -ForegroundColor $fg }
}
function SdSegs($y, $segs) {
    $W = SdWidth
    SdAt 0 $y (' ' * ($W - 1)) 'Gray'
    try { [Console]::SetCursorPosition(2, [int]$y) } catch { return }
    $left = $W - 4
    foreach ($s in $segs) {
        if ($left -le 0) { break }
        $t = [string]$s[0]
        if ($t.Length -gt $left) { $t = $t.Substring(0, $left) }
        Write-Host $t -NoNewline -ForegroundColor $s[1]
        $left -= $t.Length
    }
}
function SdHeight { try { [Console]::WindowHeight } catch { 30 } }
function SdPickLine($title, $labels, $multi) {
    Write-Host ('  ' + $title) -ForegroundColor $C2
    for ($i = 0; $i -lt $labels.Count; $i++) { Write-Host ('  [{0}] {1}' -f ($i + 1), $labels[$i]) }
    $a = SdAsk $(if ($multi) { '  Numeros separados por coma' } else { '  Numero' })
    if (-not $a) { return $null }
    $ix = @(); foreach ($t in ($a -split '[,\s]+')) { if ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le $labels.Count) { $ix += ([int]$t - 1) } }
    if ($multi) { return ,$ix }
    if ($ix.Count) { return $ix[0] }
    $null
}
# Selector generico: flechas, Enter, Esc; Espacio marca en modo multiple.
function SdPick($title, $labels, $multi = $false, $pre = @(), $foot = '') {
    $labels = @($labels); $n = $labels.Count
    if (-not $n) { return $null }
    $inter = $true
    try { [void][Console]::KeyAvailable; if ([Console]::IsInputRedirected) { $inter = $false } } catch { $inter = $false }
    if (-not $inter) { return (SdPickLine $title $labels $multi) }
    $sel = New-Object bool[] $n
    foreach ($i in @($pre)) { if ($null -ne $i -and $i -ge 0 -and $i -lt $n) { $sel[$i] = $true } }
    $cur = 0
    Write-Host ''
    Write-Host ('  ' + $title) -ForegroundColor $C2
    SdLine
    foreach ($l in $labels) { Write-Host '' }
    $top = [Console]::CursorTop - $n
    $W = SdWidth
    $draw = {
        param($i)
        $mk = ''
        if ($multi) { $mk = if ($sel[$i]) { '[x] ' } else { '[ ] ' } }
        $t = (' ' + $(if ($i -eq $cur) { '>' } else { ' ' }) + ' ' + $mk + $labels[$i])
        if ($t.Length -gt ($W - 3)) { $t = $t.Substring(0, $W - 3) }
        $t = '  ' + $t.PadRight($W - 5)
        if ($i -eq $cur) { SdAt 0 ($top + $i) $t 'Black' 'Cyan' }
        else { SdAt 0 ($top + $i) $t $(if ($sel[$i]) { 'Green' } else { 'White' }) }
    }
    for ($i = 0; $i -lt $n; $i++) { & $draw $i }
    if (-not $foot) { $foot = if ($multi) { 'Flechas mover | Espacio marcar | Enter aplicar | Esc cancelar' } else { 'Flechas mover | Enter elegir | Esc cancelar' } }
    SdAt 2 ($top + $n) $foot $CD
    Write-Host ''
    try { [Console]::CursorVisible = $false } catch {}
    try {
        while ($true) {
            $k = [Console]::ReadKey($true)
            $old = $cur
            switch ($k.Key) {
                'UpArrow' { $cur = if ($cur -gt 0) { $cur - 1 } else { $n - 1 } }
                'DownArrow' { $cur = if ($cur -lt $n - 1) { $cur + 1 } else { 0 } }
                'Home' { $cur = 0 }
                'End' { $cur = $n - 1 }
                'Spacebar' { if ($multi) { $sel[$cur] = -not $sel[$cur]; & $draw $cur } }
                'Escape' { return $null }
                'Enter' {
                    if ($multi) { $r = @(); for ($i = 0; $i -lt $n; $i++) { if ($sel[$i]) { $r += $i } }; return ,$r }
                    return $cur
                }
                default {
                    if ($k.KeyChar -match '^[1-9]$') { $d = [int][string]$k.KeyChar - 1; if ($d -lt $n) { $cur = $d; if (-not $multi) { return $cur } } }
                }
            }
            if ($old -ne $cur) { & $draw $old; & $draw $cur }
        }
    } finally { try { [Console]::CursorVisible = $true } catch {} }
}
function SdItems {
    $hasB = (@($SD.Browsers).Count -gt 0)
    $it = @()
    $it += @{ k = 'P'; t = 'Aplicar proxy (nav./sistema)'; a = { SdApplyDialog } }
    if ($hasB) { $it += @{ k = 'B'; t = 'Aplicar el mejor proxy'; a = { SdApplyDialog $null $true } } }
    $it += @{ k = 'S'; t = 'Proxy de sistema (Windows)'; a = { SdSystemDialog } }
    $it += @{ k = 'O'; t = 'Directo / restaurar Windows'; a = { SdClearSystem; SdPause } }
    $it += @{ k = 'K'; t = 'Desactivar / cerrar sesiones'; a = { SdDeactivateDialog } }
    $it += @{ k = 'C'; t = 'Comprobar ahora'; a = { SdCheckAll; SdOk 'Comprobado.'; Start-Sleep 1 } }
    $it += @{ k = 'W'; t = 'Panel movil + QR'; a = { SdServe } }
    $it += @{ k = 'G'; t = 'Diagnostico de red'; a = { SdNetworkDiagnostics } }
    if ($hasB) {
        $it += @{ k = 'T'; t = 'Modo por pestana'; a = { SdWatchTabs } }
        $it += @{ k = 'R'; t = 'Rotacion automatica'; a = { SdRotate } }
        $it += @{ k = 'N'; t = 'Navegador preferido'; a = { SdPrefDialog } }
    }
    $it += @{ k = 'A'; t = 'Anadir proxies'; a = { SdAddMenu; Start-Sleep 1 } }
    $it += @{ k = 'D'; t = 'Borrar proxy'; a = { SdDeleteDialog } }
    $it += @{ k = 'E'; t = 'Activar/Desactivar proxy'; a = { SdToggleDialog } }
    $it += @{ k = 'L'; t = 'Registros (logs)'; a = { SdLogsMenu } }
    $it += @{ k = 'I'; t = 'Instalar acceso directo'; a = { SdInstall; SdPause } }
    $it += @{ k = 'M'; t = 'Animacion ON/OFF'; a = { $SD.Anim = -not $SD.Anim; SdWarn ('Animacion ' + $(if ($SD.Anim) { 'ON' } else { 'OFF' })); Start-Sleep 1 } }
    $it += @{ k = '?'; t = 'Creditos'; a = { SdAbout } }
    $it += @{ k = 'X'; t = 'Salir'; a = { $SD.Quit = $true } }
    $it
}
function SdDeleteDialog {
    $all = @(SdLoad)
    $i = SdPick 'Borrar proxy' @($all | ForEach-Object { '{0}  {1}:{2}' -f $_.name, $_.host, $_.port })
    if ($null -eq $i) { return }
    $e = $all[$i]
    $c = SdAsk ('  Borrar "' + $e.name + '"? [s/N]')
    if ($c -match '^[sSyY]') {
        SdStopRelay $e.id
        SdSave @($all | Where-Object { $_.id -ne $e.id })
        if (@(SdLoad | Where-Object { $_.id -eq $e.id }).Count) { throw 'No se pudo borrar.' }
        SdOk 'Borrado.'
    }
    Start-Sleep 1
}
function SdToggleDialog {
    $all = @(SdLoad)
    $i = SdPick 'Activar / desactivar proxy' @($all | ForEach-Object { '{0}  {1}:{2}  {3}' -f $_.name, $_.host, $_.port, $(if ($_.enabled) { '(activo)' } else { '(desactivado)' }) })
    if ($null -eq $i) { return }
    $all[$i].enabled = -not [bool]$all[$i].enabled
    SdSave $all
    SdOk ($all[$i].name + ': ' + $(if ($all[$i].enabled) { 'activado' } else { 'desactivado' }))
    Start-Sleep 1
}
function SdPrefDialog {
    $b = @($SD.Browsers)
    $i = SdPick 'Navegador preferido (digitos 1-9, modo pestana, rotacion)' @($b | ForEach-Object { $_.name + '  -  ' + $_.path })
    if ($null -eq $i) { return }
    $SD.Pref = $b[$i].key
    SdSettingsSave
    SdOk ('Preferido: ' + $b[$i].name)
    Start-Sleep 1
}
function SdApplyDialog($pre = $null, $best = $false) {
    $en = @(SdLoad | Where-Object { $_.enabled })
    if (-not $en.Count) { throw 'No hay proxies habilitados.' }
    if ($best) { $p = SdPickBest; SdInfo ('Mejor proxy: ' + $p.name) }
    else {
        $labels = @(); foreach ($e in $en) { $labels += ('{0,-14} {1}:{2}  {3}' -f $e.name, $e.host, $e.port, (SdState $e).label) }
        $i = SdPick 'Elige el proxy' $labels
        if ($null -eq $i) { return }
        $p = $en[$i]
    }
    $targets = @()
    foreach ($b in @($SD.Browsers)) { $targets += @{ type = 'b'; br = $b; label = ($b.name + '  (solo este navegador)') } }
    $targets += @{ type = 's'; label = 'Windows  (proxy global del sistema)' }
    $def = 0
    $pb = SdPrefBrowser
    if ($pb) { for ($i = 0; $i -lt $targets.Count; $i++) { if ($targets[$i].type -eq 'b' -and $targets[$i].br.key -eq $pb.key) { $def = $i } } }
    $sel = SdPick ('Aplicar "' + $p.name + '" a...') @($targets | ForEach-Object { $_.label }) $true @($def)
    if ($null -eq $sel) { return }
    $sel = @($sel)
    if (-not $sel.Count) { SdWarn 'Nada seleccionado.'; SdPause; return }
    $ok = 0; $bad = 0
    foreach ($ix in $sel) {
        $t = $targets[$ix]
        try {
            if ($t.type -eq 'b') { SdOpen $p $t.br } else { SdSetSystem $p }
            $ok++
        } catch { SdErr ($t.label.Split('(')[0].Trim() + ': ' + $_.Exception.Message); SdLog ('apply fail: ' + $_.Exception.Message); $bad++ }
    }
    Write-Host ''
    SdInfo ('Aplicados: ' + $ok + '   Fallidos: ' + $bad)
    SdPause
}
function SdSystemDialog {
    $en = @(SdLoad | Where-Object { $_.enabled })
    if (-not $en.Count) { throw 'No hay proxies habilitados.' }
    $i = SdPick 'Proxy de sistema (Windows)' @($en | ForEach-Object { '{0,-14} {1}:{2}  {3}' -f $_.name, $_.host, $_.port, (SdState $_).label })
    if ($null -eq $i) { return }
    SdSetSystem $en[$i]
    SdPause
}
function SdDeactivateDialog {
    $items = @()
    foreach ($s in @(SdSessions)) { $items += @{ type = 'b'; s = $s; label = ('Cerrar navegador: ' + $s.label + '  (PID ' + $s.pid + ')') } }
    $sys = SdSysState
    if (Test-Path -LiteralPath $SD.StateF) { $items += @{ type = 's'; label = ('Restaurar Windows (hoy: ' + $sys.text + ')') } }
    if (-not $items.Count) { SdWarn 'No hay sesiones de SocksDeck ni proxy de sistema activos.'; SdPause; return }
    $sel = SdPick 'Desactivar / restaurar' @($items | ForEach-Object { $_.label }) $true @(0..($items.Count - 1))
    if ($null -eq $sel) { return }
    foreach ($ix in @($sel)) {
        $t = $items[$ix]
        try {
            if ($t.type -eq 'b') {
                if (SdCloseSession $t.s) { SdOk ('Cerrado: ' + $t.s.label) } else { SdErr ('No se pudo cerrar: ' + $t.s.label) }
            } else { SdClearSystem }
        } catch { SdErr $_.Exception.Message }
    }
    SdPause
}

# ---------- registros ----------
function SdOwnLogs {
    @(Get-ChildItem -LiteralPath $SD.Root -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(audit|crash)\.log(\.old)?$' })
}
function SdLogLabel($f) { '{0,-16} {1,8} KB   {2}' -f $f.Name, [Math]::Ceiling($f.Length / 1KB), $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm') }
function SdDeleteLogs($files) {
    $n = 0
    foreach ($f in @($files)) {
        if ($f.DirectoryName -ne $SD.Root -or $f.Name -notmatch '^(audit|crash)\.log(\.old)?$') { SdWarn ('Omitido (no es de SocksDeck): ' + $f.Name); continue }
        try { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop } catch { SdErr ($f.Name + ': ' + $_.Exception.Message); continue }
        if (Test-Path -LiteralPath $f.FullName) { SdErr ('No se pudo eliminar: ' + $f.Name) } else { $n++ }
    }
    SdOk ('Eliminados: ' + $n)
}
function SdLogsMenu {
    while ($true) {
        SdClear
        $files = @(SdOwnLogs)
        Write-Host '  REGISTROS DE SOCKSDECK' -ForegroundColor $C2
        SdInfo ('Carpeta: ' + $SD.Root)
        $a = SdPick ('Archivos: ' + $files.Count) @('Ver un registro', 'Eliminar registros...', 'Limpiar diagnostico (crash.log y .old)', 'Volver')
        if ($null -eq $a -or $a -eq 3) { return }
        if (-not $files.Count) { SdWarn 'No hay registros.'; SdPause; continue }
        if ($a -eq 0) {
            $i = SdPick 'Ver registro' @($files | ForEach-Object { SdLogLabel $_ })
            if ($null -eq $i) { continue }
            SdClear
            Write-Host ('  ' + $files[$i].Name + '  (ultimas 40 lineas)') -ForegroundColor $C1
            SdLine
            Get-Content -LiteralPath $files[$i].FullName -Tail 40 -ErrorAction SilentlyContinue | ForEach-Object { Write-Host ('  ' + $_) -ForegroundColor Gray }
            SdPause 'Enter para volver'
        } elseif ($a -eq 1) {
            $s = SdPick 'Eliminar registros' @($files | ForEach-Object { SdLogLabel $_ }) $true
            if ($null -eq $s -or -not @($s).Count) { continue }
            $sel = @(); foreach ($ix in @($s)) { $sel += $files[$ix] }
            $c = SdAsk ('  Eliminar ' + $sel.Count + ' registro(s) de SocksDeck? [s/N]')
            if ($c -match '^[sSyY]') { SdDeleteLogs $sel } else { SdInfo 'Cancelado.' }
            SdPause
        } else {
            $sel = @($files | Where-Object { $_.Name -eq 'crash.log' -or $_.Name -like '*.old' })
            if (-not $sel.Count) { SdInfo 'No hay registros de diagnostico.'; SdPause; continue }
            $c = SdAsk ('  Limpiar ' + $sel.Count + ' archivo(s) de diagnostico? [s/N]')
            if ($c -match '^[sSyY]') { SdDeleteLogs $sel } else { SdInfo 'Cancelado.' }
            SdPause
        }
    }
}

# ---------- creditos ----------
function SdAbout {
    SdClear; Write-Host ''
    $fits = ((SdRender 'KODEXDEV')[0].Length -lt ((SdWidth) - 1))
    SdGlitchArt 'JOEL DLC' 4; Write-Host ''
    $top2 = [Console]::CursorTop
    SdGlitchArt 'KODEXDEV' 4; Write-Host ''
    $b = [string][char]0x2550
    $line = ('  ' + [char]0x2554 + ($b * 46) + [char]0x2557)
    Write-Host $line -ForegroundColor $C2
    $in1 = ('  SocksDeck v' + $SD.Version + '  -  Gestor de proxies SOCKS5').PadRight(46)
    Write-Host ('  ' + [char]0x2551 + $in1 + [char]0x2551) -ForegroundColor $C1
    Write-Host ('  ' + [char]0x2551 + '  Creado por:  Joel DLC - KodexDev'.PadRight(46) + [char]0x2551) -ForegroundColor White
    Write-Host ('  ' + [char]0x2551 + '  Chrome | Brave | Windows (global)'.PadRight(46) + [char]0x2551) -ForegroundColor $CD
    Write-Host ('  ' + [char]0x255A + ($b * 46) + [char]0x255D) -ForegroundColor $C2
    Write-Host ('  Datos: ' + $SD.Root) -ForegroundColor $CD
    Write-Host '  Claves cifradas con DPAPI (solo tu cuenta de Windows).' -ForegroundColor $CD
    Write-Host ('  Modulo de red: ' + $(if ($SD.NetOk) { 'OK' } else { 'NO CARGADO - ' + $SD.NetErr })) -ForegroundColor $CD
    Write-Host '  Cualquier tecla para volver...' -ForegroundColor $CD
    $pal = @('DarkCyan', 'Cyan', 'White', 'Cyan', 'DarkCyan', 'DarkMagenta', 'Magenta', 'DarkMagenta')
    $rows = @(SdRender 'KODEXDEV'); $ph = 0
    try {
        while (-not [Console]::KeyAvailable) {
            if ($SD.Anim -and $fits) { for ($i = 0; $i -lt 5; $i++) { SdAt 0 ($top2 + $i) $rows[$i] $pal[($i + $ph) % $pal.Count] } }
            $ph++; Start-Sleep -Milliseconds 140
        }
        [void][Console]::ReadKey($true)
    } catch { [void](SdAsk '') }
}

# ---------- pantalla principal ----------
function SdArtFits { ((SdRender 'SOCKDECK')[0].Length -lt ((SdWidth) - 1)) }
function SdRowSegs($p, $idx, $best) {
    $st = SdState $p
    $dot = [string][char]0x25CF
    $conn = if ($null -ne $st.conn -and $st.conn) { '{0}ms' -f $st.conn } else { '--' }
    $ms = if ($null -ne $st.ms -and $st.ms) { '{0}ms' -f $st.ms } else { '--' }
    $l1 = @(@(($dot + ' '), $st.color), @(('[{0}] ' -f $idx), 'White'), @(('{0,-14} ' -f $p.name), $C1), @(('{0,-22} ' -f ($p.host + ':' + $p.port)), $CD), @($st.label, $st.color))
    if ($best) { $l1 += , @('  << MEJOR', $C2) }
    if (SdUnprot $p.userEnc) { $l1 += , @('  [clave]', $CD) }
    $loc = if ($st.loc) { $st.loc } else { '--' }
    $l2 = @(@('      ', 'Gray'), @($loc, 'White'), @('   conexion ', $CD), @($conn, $(if ($st.conn) { $CG } else { $CD })), @('   HTTP ', $CD), @($ms, $(if ($st.ms) { $CG } else { $CD })))
    , @($l1, $l2)
}
function SdDrawProxies {
    $all = @($SD.All); $best = SdBestId $all
    $max = [int]$SD.UI.propMax; $y = [int]$SD.UI.propTop
    for ($i = 0; $i -lt $max; $i++) {
        if ($i -lt $all.Count) {
            $r = SdRowSegs $all[$i] ($i + 1) ($all[$i].id -eq $best)
            SdSegs $y $r[0]; SdSegs ($y + 1) $r[1]
        } else { SdSegs $y @(); SdSegs ($y + 1) @() }
        $y += 2
    }
    if ($all.Count -gt $max) { SdSegs $y @(, @(('+' + ($all.Count - $max) + ' proxies mas (usa [P] para elegir)'), $CD)) } else { SdSegs $y @() }
}
function SdDrawStatus($phase) {
    $y = [int]$SD.UI.status
    $sp = '|/-\'
    if (-not $SD.SysAt -or ((Get-Date) - $SD.SysAt).TotalSeconds -gt 2) { $SD.SysCache = SdSysState; $SD.SysAt = Get-Date }
    $sys = $SD.SysCache
    $bn = if (@($SD.Browsers).Count) { (@($SD.Browsers | ForEach-Object { $_.name -replace '^(Google|Brave) ', '' }) -join ' + ') } else { 'ninguno detectado' }
    $mon = if (-not $SD.NetOk) { 'monitor OFF' } elseif ($SD.PingJob -or $SD.FullJob) { 'midiendo ' + $sp[$phase % 4] } else { 'monitor ' + [char]0x25CF }
    SdSegs $y @(@('Navegadores: ', $CD), @($bn, $C1), @('   Windows: ', $CD), @($sys.text, $sys.color), @('   ', 'Gray'), @($mon, $CY))
}
function SdDrawItem($items, $i) {
    $it = $items[$i]; $rows = [int]$SD.UI.rows; $cw = [int]$SD.UI.cw
    $x = 2 + [int][Math]::Floor($i / $rows) * $cw; $y = [int]$SD.UI.itemTop + ($i % $rows)
    $txt = ('[{0}] {1}' -f $it.k, $it.t)
    if ($txt.Length -gt ($cw - 2)) { $txt = $txt.Substring(0, $cw - 2) }
    $txt = $txt.PadRight($cw - 2)
    if ($i -eq $SD.Sel) { SdAt $x $y (' ' + $txt) 'Black' 'Cyan' }
    else {
        SdAt $x $y ' ' 'Gray'
        SdAt ($x + 1) $y ('[' + $it.k + ']') 'Yellow'
        $lab = (' ' + $it.t).PadRight($cw - 5)
        SdAt ($x + 4) $y $lab 'White'
    }
}
function SdDrawAll($items) {
    SdClear
    $W = SdWidth; $H = SdHeight
    $compact = ($H -lt 34 -or $W -lt 84 -or -not (SdArtFits))
    $rows = [Math]::Ceiling($items.Count / 2); $SD.UI.rows = $rows
    $SD.UI.cw = [Math]::Max(30, [Math]::Min(46, [int][Math]::Floor(($W - 2) / 2)))
    $SD.UI.W = $W; $SD.UI.H = $H; $SD.UI.compact = $compact
    $hdr = if ($compact) { 2 } else { 7 }
    $fixed = $hdr + 1 + 1 + 1 + $rows + 1 + 1 + 1
    $SD.UI.propMax = [Math]::Max(1, [Math]::Min(@($SD.All).Count, [int][Math]::Floor(($H - 1 - $fixed) / 2)))
    if ($compact) {
        $SD.UI.artRows = 0; $SD.UI.credit = [Console]::CursorTop
        Write-Host ''
    } else {
        if (-not $SD.Intro -and $SD.Anim) { SdGlitchArt 'SOCKDECK' 4; $SD.Intro = $true }
        else {
            $r5 = @(SdRender 'SOCKDECK'); $g = @('DarkCyan', 'Cyan', 'White', 'Cyan', 'DarkCyan')
            for ($i = 0; $i -lt 5; $i++) { Write-Host $r5[$i] -ForegroundColor $g[$i] }
        }
        $SD.UI.artRows = 5; $SD.UI.artTop = [Console]::CursorTop - 5
        $SD.UI.artText = @(SdRender 'SOCKDECK')
        $SD.UI.credit = [Console]::CursorTop
        Write-Host ''
    }
    SdLine $CD
    $SD.UI.status = [Console]::CursorTop; Write-Host ''
    Write-Host ('  PROXIES (' + @($SD.All).Count + ')') -ForegroundColor $C2
    $SD.UI.propTop = [Console]::CursorTop
    for ($i = 0; $i -lt (2 * $SD.UI.propMax + 1); $i++) { Write-Host '' }
    SdLine $CD
    $SD.UI.itemTop = [Console]::CursorTop
    for ($i = 0; $i -lt $rows; $i++) { Write-Host '' }
    SdLine $CD
    Write-Host '  Flechas: mover   Enter: ejecutar   Letra: atajo   1-9: abrir proxy en el navegador preferido' -ForegroundColor $CD
    SdCreditTick 0
    SdDrawStatus 0
    SdDrawProxies
    for ($i = 0; $i -lt $items.Count; $i++) { SdDrawItem $items $i }
}
function SdCreditTick($phase) {
    $pal = @('Magenta', 'Cyan', 'White', 'Cyan')
    $t = '-=[ Joel DLC - KodexDev ]=-'
    $c = $pal[$phase % $pal.Count]
    if ($SD.UI.compact) { SdSegs $SD.UI.credit @(@('SOCKDECK  ', $C1), @($t, $c)) }
    else { SdAt 8 $SD.UI.credit $t $c }
}
function SdAnimTick($phase) {
    $pal = @('DarkCyan', 'Cyan', 'White', 'Cyan', 'DarkCyan', 'DarkMagenta', 'Magenta', 'DarkMagenta')
    if (-not $SD.UI.compact) { for ($i = 0; $i -lt 5; $i++) { SdAt 0 ($SD.UI.artTop + $i) $SD.UI.artText[$i] $pal[($i + $phase) % $pal.Count] } }
    SdCreditTick ([int]($phase / 3))
    SdDrawStatus ([int]($phase / 2))
}
function SdMenuLoop($items) {
    $phase = 0; $last = [DateTime]::UtcNow; $drawn = $SD.Ver; $lastSys = [DateTime]::UtcNow
    $cnt = @($SD.All).Count
    try { [Console]::CursorVisible = $false } catch {}
    try {
        while ($true) {
            if ([Console]::KeyAvailable) {
                $ki = [Console]::ReadKey($true); $old = $SD.Sel
                switch ($ki.Key) {
                    'UpArrow' { $SD.Sel = if ($SD.Sel -gt 0) { $SD.Sel - 1 } else { $items.Count - 1 } }
                    'DownArrow' { $SD.Sel = if ($SD.Sel -lt $items.Count - 1) { $SD.Sel + 1 } else { 0 } }
                    'LeftArrow' { $SD.Sel = [Math]::Max(0, $SD.Sel - [int]$SD.UI.rows) }
                    'RightArrow' { $SD.Sel = [Math]::Min($items.Count - 1, $SD.Sel + [int]$SD.UI.rows) }
                    'Home' { $SD.Sel = 0 }
                    'End' { $SD.Sel = $items.Count - 1 }
                    'Enter' { return $items[$SD.Sel] }
                    default {
                        $ch = $ki.KeyChar.ToString().ToUpper()
                        for ($i = 0; $i -lt $items.Count; $i++) { if ($items[$i].k -eq $ch) { $SD.Sel = $i; return $items[$i] } }
                        if ($ch -match '^[1-9]$' -and @($SD.Browsers).Count) {
                            $n = [int]$ch
                            return @{ k = $ch; t = 'abrir'; a = { SdOpenByIndex $n }.GetNewClosure() }
                        }
                    }
                }
                if ($old -ne $SD.Sel) { SdDrawItem $items $old; SdDrawItem $items $SD.Sel }
                continue
            }
            $now = [DateTime]::UtcNow
            if ((SdWidth) -ne $SD.UI.W -or (SdHeight) -ne $SD.UI.H) { return $null }
            if (($now - $last).TotalMilliseconds -ge 130) {
                $last = $now; $phase++
                if ($SD.Anim) { SdAnimTick $phase } elseif (($phase % 4) -eq 0) { SdDrawStatus ([int]($phase / 4)) }
            }
            SdJobsPoll
            if ($SD.Ver -ne $drawn) { $drawn = $SD.Ver; SdDrawProxies; SdDrawStatus ([int]($phase / 2)) }
            Start-Sleep -Milliseconds 35
        }
    } finally { try { [Console]::CursorVisible = $true } catch {} }
}
function SdOpenByIndex($n) {
    $all = @(SdLoad)
    if ($n -gt $all.Count) { throw ('No existe el proxy ' + $n) }
    SdOpen $all[$n - 1]
    Start-Sleep 1
}
function SdMenuLine($items) {
    Write-Host ''
    foreach ($it in $items) { Write-Host ('  [{0}] {1}' -f $it.k, $it.t) -ForegroundColor White }
    $k = SdAsk "`n  Opcion"
    if ($null -eq $k) { $SD.Quit = $true; return $null }
    $k = $k.ToUpper()
    foreach ($it in $items) { if ($it.k -eq $k) { return $it } }
    if ($k -match '^\d+$') { $n = [int]$k; return @{ k = $k; t = 'abrir'; a = { SdOpenByIndex $n }.GetNewClosure() } }
    $null
}
function SdRunAction($it) {
    try { [Console]::CursorVisible = $true } catch {}
    SdClear
    try { & $it.a } catch {
        SdErr $_.Exception.Message
        SdLog ('menu error [' + $it.k + ']: ' + $_.Exception.Message)
        SdPause
    }
}
function SdShutdown {
    if (Test-Path -LiteralPath $SD.StateF) {
        SdInfo 'Restaurando conexion directa de Windows...'
        try { SdClearSystem } catch { SdErr ($_.Exception.Message + ' Usa [O] o netstate.json para restaurar.') }
    }
    foreach ($id in @($SD.Relays.Keys)) { SdStopRelay $id }
}
function SdMenu {
    SdStaleCheck
    $inter = $true
    try { [void][Console]::KeyAvailable; if ([Console]::IsInputRedirected) { $inter = $false } } catch { $inter = $false }
    $nulls = 0
    while (-not $SD.Quit) {
        $all = @(SdLoad)
        if ($all.Count -eq 0) { SdWizard; $all = @(SdLoad); if ($all.Count -eq 0) { $nulls++; if ($nulls -ge 3) { return }; continue } }
        $SD.All = $all
        $SD.NeedGeo = [bool](@($all | Where-Object { $_.enabled -and $_.health -eq '?' }).Count)
        $items = @(SdItems)
        if ($SD.Sel -ge $items.Count) { $SD.Sel = 0 }
        if ($inter) { SdDrawAll $items; $act = SdMenuLoop $items }
        else { SdBanner; $act = SdMenuLine $items }
        if ($act) { SdRunAction $act }
    }
    SdShutdown
    SdClear; SdGlitchArt 'SOCKDECK' 3; Write-Host ''; SdCredit; Start-Sleep 1
}

# ============================================================
#  Arranque
# ============================================================
function SdMain {
    SdInitNet
    $SD.Browsers = @(SdDetectBrowsers)
    SdSettingsLoad
    $cmd = 'menu'
    if ($env:SD_A1) { $cmd = $env:SD_A1.ToLower() }
    $target = $env:SD_A2
    switch ($cmd) {
        'chrome' {
            SdOpen (SdResolve $target)
            if ($SD.Relays.Count) { SdWarn 'Manten esta ventana abierta: el tunel local vive aqui.'; SdPause 'Enter para cerrar el tunel y salir' }
            else { Start-Sleep 1 }
        }
        'system' {
            SdSetSystem (SdResolve $target)
            if ($SD.Relays.Count) { SdPause 'Manten esta ventana abierta. Enter para restaurar y salir'; SdClearSystem }
        }
        'serve' { SdServe }
        'check' {
            SdCheckAll
            $i = 0
            foreach ($p in @(SdLoad)) { $i++; Write-Host ('  [{0}] {1,-14} {2}  {3} {4}ms' -f $i, $p.name, $p.health, $p.lastCountry, $p.lastLatency) }
        }
        default { SdMenu }
    }
}

try {
    SdMain
    $global:SD_RC = 0
} catch {
    $global:SD_RC = 1
    $m = $_.Exception.Message
    Write-Host ''
    Write-Host ('  [ERROR] ' + $m) -ForegroundColor Red
    try {
        $d = "{0}  {1}`r`n{2}`r`n{3}`r`n----`r`n" -f (Get-Date -Format 's'), $m, $_.ScriptStackTrace, ($_ | Out-String)
        Add-Content -LiteralPath $SD.CrashLog -Value $d -Encoding UTF8
    } catch {}
} finally {
    foreach ($id in @($SD.Relays.Keys)) { try { $SD.Relays[$id].Stop() } catch {} }
}