using System;
using System.IO;
using System.IO.Compression;
using System.Diagnostics;
using System.Reflection;
using System.Net;
using System.Net.NetworkInformation;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Net.Sockets;
using System.Collections.Generic;
using System.Windows.Forms;
using System.Drawing;

class Gateway : Form {
    readonly TextBox domain = new TextBox { Width=350 };
    string Domain { get { return domain.Text.Trim().ToLowerInvariant(); } }
    static bool ValidDomain(string value) {
        if(value.Length<3 || value.Length>253 || value.IndexOf('.')<0 || Uri.CheckHostName(value)!=UriHostNameType.Dns) return false;
        foreach(string label in value.Split('.')) {
            if(label.Length<1 || label.Length>63 || label.StartsWith("-") || label.EndsWith("-")) return false;
            foreach(char ch in label) if(!((ch>='a' && ch<='z') || (ch>='0' && ch<='9') || ch=='-')) return false;
        }
        return true;
    }
    const string PayloadHash = "PAYLOAD_HASH";
    readonly string root = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "HTCommander-Gateway-Data");
    TextBox log = new TextBox(); Label status = new Label(); Button start = new Button(); Button stop = new Button();
    Process child; bool closing; int healthCheckInFlight; string healthReport="尚未执行检查。";
    DateTime dnsCheckedAt=DateTime.MinValue; string dnsReport="尚未查询域名 DNS。";
    readonly System.Windows.Forms.Timer healthTimer = new System.Windows.Forms.Timer { Interval=5000 };
    NumericUpDown port = new NumericUpDown { Minimum=1024,Maximum=65535,Value=18080,Width=85 };
    static string Hash(string path) { using(var s=File.OpenRead(path)) using(var h=SHA256.Create()) return BitConverter.ToString(h.ComputeHash(s)).Replace("-", "").ToLowerInvariant(); }
    static void VerifyBackend(int backendPort) {
        using(TcpClient client=new TcpClient()) {
            IAsyncResult pending=client.BeginConnect("127.0.0.1",backendPort,null,null);
            try {
                if(!pending.AsyncWaitHandle.WaitOne(TimeSpan.FromSeconds(2)))
                    throw new Exception("无法连接本机 HTCommander 网页服务 127.0.0.1:"+backendPort+"。请先启动 HTCommander、开启网页服务，并确认端口一致。 / Local HTCommander web service is not reachable.");
                client.EndConnect(pending);
            } finally { pending.AsyncWaitHandle.Close(); }
        }
    }
    static bool ProbeTcp(int probePort) {
        using(TcpClient client=new TcpClient()) {
            IAsyncResult pending=client.BeginConnect("127.0.0.1",probePort,null,null);
            try {
                if(!pending.AsyncWaitHandle.WaitOne(TimeSpan.FromSeconds(1))) return false;
                client.EndConnect(pending); return true;
            } catch { return false; }
            finally { pending.AsyncWaitHandle.Close(); }
        }
    }
    static bool IsPublicIpv6(IPAddress address) {
        if(address.AddressFamily!=AddressFamily.InterNetworkV6 || IPAddress.IPv6Loopback.Equals(address) || address.IsIPv6LinkLocal || address.IsIPv6Multicast) return false;
        byte[] bytes=address.GetAddressBytes();
        return (bytes[0]&0xe0)==0x20;
    }
    static List<IPAddress> LocalPublicIpv6Addresses() {
        List<IPAddress> result=new List<IPAddress>();
        foreach(NetworkInterface adapter in NetworkInterface.GetAllNetworkInterfaces()) {
            if(adapter.OperationalStatus!=OperationalStatus.Up || adapter.NetworkInterfaceType==NetworkInterfaceType.Loopback || adapter.NetworkInterfaceType==NetworkInterfaceType.Tunnel) continue;
            try {
                foreach(UnicastIPAddressInformation unicast in adapter.GetIPProperties().UnicastAddresses) {
                    if(IsPublicIpv6(unicast.Address) && !result.Contains(unicast.Address)) result.Add(unicast.Address);
                }
            } catch { }
        }
        return result;
    }
    static string EvaluateIpv6Dns(IPAddress[] addresses, List<IPAddress> localAddresses) {
        bool ipv4=false, publicIpv6=false, matched=false;
        foreach(IPAddress address in addresses) {
            if(address.AddressFamily==AddressFamily.InterNetwork) ipv4=true;
            if(IsPublicIpv6(address)) {
                publicIpv6=true;
                if(localAddresses.Contains(address)) matched=true;
            }
        }
        if(matched) return "域名 AAAA 已解析，且匹配本机活动网卡上的公网 IPv6。";
        if(publicIpv6) return "域名有公网 IPv6（AAAA）记录，但与本机活动网卡地址不匹配；记录可能过期或指向其他主机。请核对本机公网 IPv6。";
        if(ipv4) return "DNS 只有 IPv4 地址，没有 IPv6（AAAA）记录。IPv6-only 网络的手机无法通过此域名找到电脑；请添加指向当前公网 IPv6 的 AAAA 记录。";
        return "DNS 未解析到可用的 IPv6（AAAA）记录。IPv6-only 网络的手机无法通过此域名找到电脑；请添加指向当前公网 IPv6 的 AAAA 记录。";
    }
    static string CheckIpv6Dns(string hostname) {
        try {
            IPAddress[] addresses=Dns.GetHostAddresses(hostname);
            return EvaluateIpv6Dns(addresses,LocalPublicIpv6Addresses());
        } catch(SocketException ex) {
            if(ex.SocketErrorCode==SocketError.HostNotFound || ex.SocketErrorCode==SocketError.NoData)
                return "域名未解析到任何 IPv4/IPv6 地址。IPv6-only 网络的手机无法连接；请添加指向当前公网 IPv6 的 AAAA 记录。";
            return "本机 DNS 查询失败："+ex.Message;
        } catch(Exception ex) {
            return "本机 DNS 查询失败："+ex.Message;
        }
    }
    void CheckHealth() {
        Process snapshot=child;
        if(snapshot==null || snapshot.HasExited) {
            healthReport="Gateway 未运行。";
            status.Text=healthReport;
            return;
        }
        if(Interlocked.CompareExchange(ref healthCheckInFlight,1,0)!=0) return;
        int backendPort=(int)port.Value;
        string hostname=Domain;
        ThreadPool.QueueUserWorkItem(_=> {
            bool backend=ProbeTcp(backendPort);
            bool https=ProbeTcp(443);
            string dns;
            if(DateTime.UtcNow-dnsCheckedAt>TimeSpan.FromSeconds(30)) {
                dns=CheckIpv6Dns(hostname);
                dnsReport=dns;
                dnsCheckedAt=DateTime.UtcNow;
            } else dns=dnsReport;
            string report="后端："+(backend?"可达":"不可达（请启动 HTCommander 网页服务，端口 "+backendPort+"）")+
                " HTTPS："+(https?"本机 443 已监听":"本机 443 未监听（检查 Gateway 日志、端口占用和证书）")+
                " DNS："+dns+" 公网入站和手机链路仍需外网实测。";
            try { BeginInvoke((Action)(()=> {
                if(!closing && Object.ReferenceEquals(child,snapshot)) { healthReport=report; status.Text=report; }
                Interlocked.Exchange(ref healthCheckInFlight,0);
            })); } catch { Interlocked.Exchange(ref healthCheckInFlight,0); }
        });
    }
    string Prepare() {
        if(!ValidDomain(Domain)) throw new Exception("请填写有效域名，例如 radio.example.com；不含 https://、端口或路径。 / Enter a DNS hostname only.");
        Directory.CreateDirectory(root);
        string exe = Path.Combine(root,"caddy.exe");
        if(!File.Exists(exe) || Hash(exe)!=PayloadHash) {
            string temp=exe+".tmp";
            using(var src=Assembly.GetExecutingAssembly().GetManifestResourceStream("caddy.gz"))
            using(var zip=new GZipStream(src,CompressionMode.Decompress))
            using(var dest=File.Create(temp)) zip.CopyTo(dest);
            if(Hash(temp)!=PayloadHash) throw new Exception("内置 Caddy 校验失败。");
            if(File.Exists(exe)) File.Delete(exe);
            File.Move(temp,exe);
        }
        string storage=Path.Combine(root,"certificates").Replace("\\","/");
        File.WriteAllText(Path.Combine(root,"backend-port.txt"),port.Value.ToString());
        File.WriteAllText(Path.Combine(root,"gateway-domain.txt"),Domain);
        // Windows may reserve port 80 for HTTP.sys even when no application
        // appears to own it. This gateway uses HTTPS on 443 with ACME TLS-ALPN,
        // so it must not create Caddy's HTTP redirect listener on port 80.
        File.WriteAllText(Path.Combine(root,"Caddyfile"), "{\n    auto_https disable_redirects\n    storage file_system {\n        root \""+storage+"\"\n    }\n}\n"+Domain+" {\n    tls {\n        issuer acme {\n            disable_http_challenge\n        }\n    }\n    reverse_proxy 127.0.0.1:"+port.Value+" {\n        header_up Host "+Domain+"\n        header_down Referrer-Policy same-origin\n    }\n}\n",new UTF8Encoding(false));
        return exe;
    }
    void Append(string s) {
        if(String.IsNullOrEmpty(s)) return;
        try { File.AppendAllText(Path.Combine(root,"gateway.log"),DateTime.Now.ToString("s")+" "+s+Environment.NewLine,Encoding.UTF8); } catch {}
        if(closing || IsDisposed) return;
        if(InvokeRequired) { try { BeginInvoke((Action)(()=>Display(s))); } catch {} } else Display(s);
    }
    void Display(string s) { if(log.TextLength>80000) log.Clear(); log.AppendText(s+Environment.NewLine); }
    void StartGateway() {
        if(child!=null && !child.HasExited) return;
        try {
            VerifyBackend((int)port.Value);
            string exe=Prepare();
            child=new Process(); child.StartInfo=new ProcessStartInfo(exe,"run --config Caddyfile --adapter caddyfile") {
                WorkingDirectory=root, UseShellExecute=false,CreateNoWindow=true,RedirectStandardError=true,RedirectStandardOutput=true
            };
            child.EnableRaisingEvents=true;
            child.OutputDataReceived+=(s,e)=>Append(e.Data); child.ErrorDataReceived+=(s,e)=>Append(e.Data);
            child.Exited+=(s,e)=> { if(!closing && IsHandleCreated) try { BeginInvoke((Action)(()=> { status.Text="HTTPS 进程已停止，请检查日志。"; start.Enabled=true; stop.Enabled=false; port.Enabled=true;domain.Enabled=true; })); } catch {} };
            child.Start(); child.BeginOutputReadLine(); child.BeginErrorReadLine();
            status.Text="Gateway 已启动，正在检查后端与本机 HTTPS 监听。";
            start.Enabled=false; stop.Enabled=true; port.Enabled=false;domain.Enabled=false;
            Append("启动入口 https://"+Domain+" → 127.0.0.1:"+port.Value);
        } catch(Exception ex) { Append(ex.Message); status.Text="启动失败："+ex.Message; start.Enabled=true; stop.Enabled=false; port.Enabled=true;domain.Enabled=true; }
    }
    void StopGateway() {
        try { if(child!=null && !child.HasExited) { child.Kill(); child.WaitForExit(3000); } } catch(Exception ex) { Append(ex.Message); }
        if(child!=null) { child.Dispose(); child=null; }
        if(!closing) { status.Text="已停止 HTTPS 入口。"; start.Enabled=true; stop.Enabled=false;port.Enabled=true;domain.Enabled=true; }
    }
    static void Open(string target) { Process.Start(new ProcessStartInfo(target) { UseShellExecute=true }); }
    public Gateway() {
        Text="HTCommander HTTPS Gateway"; ClientSize=new Size(850,650); MinimumSize=new Size(800,620);
        try { int saved; if(Int32.TryParse(File.ReadAllText(Path.Combine(root,"backend-port.txt")),out saved) && saved>=1024 && saved<=65535) port.Value=saved; }catch {}
        try { domain.Text=File.ReadAllText(Path.Combine(root,"gateway-domain.txt")).Trim(); }catch {}
        Font=new Font("Microsoft YaHei UI",10); StartPosition=FormStartPosition.CenterScreen;
        var layout=new TableLayoutPanel { Dock=DockStyle.Fill, Padding=new Padding(16),ColumnCount=1,RowCount=5 };
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,80)); layout.RowStyles.Add(new RowStyle(SizeType.Absolute,118));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,80)); layout.RowStyles.Add(new RowStyle(SizeType.Absolute,42));layout.RowStyles.Add(new RowStyle(SizeType.Percent,100));
        var settings=new FlowLayoutPanel { Dock=DockStyle.Fill };
        settings.Controls.Add(new Label { Text="公网域名 / Domain",AutoSize=true,Padding=new Padding(0,6,0,0) });settings.Controls.Add(domain);
        settings.Controls.Add(new Label { Text="填写自己的域名，例如 radio.example.com",AutoSize=true });layout.Controls.Add(settings,0,0);
        layout.Controls.Add(new Label { Dock=DockStyle.Fill, Text="1. 域名 AAAA 记录指向电台电脑可达的公网 IPv6；删除失效的 A 记录。\n2. 放行入站 TCP 443（IPv4 路由器映射或 IPv6 防火墙）。本程序不监听 TCP 80。\n3. 先启动 HTCommander 网页服务，端口与下方一致，设置登录密码；\n   外网 HTTPS 地址填写 https://你的域名。启动前会检查本机网页端口。\n关闭窗口将停止入口；程序不修改防火墙或发射权限。 / See configuration guide." },0,1);
        var buttons=new FlowLayoutPanel { Dock=DockStyle.Fill };
        buttons.Controls.Add(new Label { Text="后端端口",AutoSize=true,Padding=new Padding(0,6,0,0) });buttons.Controls.Add(port);
        start.Text="启动入口"; stop.Text="停止入口"; stop.Enabled=false;
        start.AutoSize=stop.AutoSize=true; start.Click+=(s,e)=>StartGateway(); stop.Click+=(s,e)=>StopGateway(); buttons.Controls.Add(start);buttons.Controls.Add(stop);
        var visit=new Button { Text="打开访问地址",AutoSize=true };visit.Click+=(s,e)=>Open("https://"+Domain);buttons.Controls.Add(visit);
        var copy=new Button { Text="复制 HTTPS 地址",AutoSize=true };copy.Click+=(s,e)=>Clipboard.SetText("https://"+Domain);buttons.Controls.Add(copy);
        var logs=new Button { Text="打开数据目录",AutoSize=true };logs.Click+=(s,e)=> { Directory.CreateDirectory(root); Open(root); };buttons.Controls.Add(logs);
        var copyDiag=new Button { Text="复制诊断",AutoSize=true };copyDiag.Click+=(s,e)=>Clipboard.SetText("域名: "+Domain+Environment.NewLine+"后端端口: "+port.Value+Environment.NewLine+"状态: "+healthReport+Environment.NewLine+"日志目录: "+root);buttons.Controls.Add(copyDiag);
        layout.Controls.Add(buttons,0,2);status.Dock=DockStyle.Fill;status.Text="填写域名和后端端口，点击启动入口。";layout.Controls.Add(status,0,3);
        log.Multiline=true; log.ReadOnly=true;log.ScrollBars=ScrollBars.Both;log.WordWrap=false;log.Dock=DockStyle.Fill;log.Font=new Font("Consolas",9);layout.Controls.Add(log,0,4);Controls.Add(layout);
        healthTimer.Tick+=(s,e)=>CheckHealth();healthTimer.Start();
        FormClosing+=(s,e)=> { closing=true;healthTimer.Stop();StopGateway(); };
    }
    [STAThread] static int Main(string[] args) {
        using(var mutex=new Mutex(false,"Local\\HTCommander-HTTPS-Gateway"+(args.Length>0 && args[0]=="--self-test" ? "-SelfTest-"+Process.GetCurrentProcess().Id : ""))) {
            bool acquired=false;try { acquired=mutex.WaitOne(0); }catch(AbandonedMutexException) { acquired=true; }
            if(!acquired) { MessageBox.Show("入口程序已经运行，请使用已有窗口。");return 1; }
            try {
                Application.EnableVisualStyles(); Application.SetCompatibleTextRenderingDefault(false);
                using(var form=new Gateway()) {
                    if(args.Length>0 && args[0]=="--self-test") {
                        if(ValidDomain("https://radio.example.com") || ValidDomain("evil.example\n}") || ValidDomain("127.0.0.1") || !ValidDomain("radio.example.com")) return 2;
                        IPAddress sample=IPAddress.Parse("2409:8a1e:3b43:4610:62f3:ea36:fcf9:d7c2");
                        if(!EvaluateIpv6Dns(new IPAddress[]{sample},new List<IPAddress>{sample}).Contains("匹配本机活动网卡")) return 7;
                        if(!EvaluateIpv6Dns(new IPAddress[]{sample},new List<IPAddress>{IPAddress.Parse("2409:8a1e::1")}).Contains("不匹配")) return 8;
                        TcpListener backend=new TcpListener(IPAddress.Loopback,0);
                        backend.Start();
                        int backendPort=((IPEndPoint)backend.LocalEndpoint).Port;
                        VerifyBackend(backendPort);
                        if(!ProbeTcp(backendPort)) return 5;
                        backend.Stop();
                        bool rejected=false;
                        try { VerifyBackend(backendPort); } catch { rejected=true; }
                        if(ProbeTcp(backendPort)) return 6;
                        if(!rejected) return 4;
                        form.domain.Text="radio.example.com";
                        form.port.Value=18080;
                        string exe=form.Prepare();
                        string config=File.ReadAllText(Path.Combine(form.root,"Caddyfile"));
                        if(!config.Contains("auto_https disable_redirects") || !config.Contains("disable_http_challenge") || !config.Contains("127.0.0.1:18080")) return 3;
                        var p=Process.Start(new ProcessStartInfo(exe,"adapt --config Caddyfile --adapter caddyfile") { WorkingDirectory=form.root,UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true });
                        string output=p.StandardOutput.ReadToEnd();string error=p.StandardError.ReadToEnd();p.WaitForExit();
                        File.WriteAllText(Path.Combine(form.root,"self-test.txt"),"Embedded SHA256: "+Hash(exe)+"\n"+config+"\n"+output+"\n"+error);
                        int code=p.ExitCode;p.Dispose();return code;
                    }
                    Application.Run(form);
                }
                return 0;
            } finally { mutex.ReleaseMutex(); }
        }
    }
}
