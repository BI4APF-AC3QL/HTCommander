# HTCommander HTTPS Gateway

Portable Windows 10/11 x64 WinForms launcher with embedded official Caddy 2.11.4. Configure your DNS hostname and the local HTCommander HTTP port (default 18080), then click Start. No domain or user credential is bundled. Configuration and certificate storage live next to the EXE in `HTCommander-Gateway-Data`.

The gateway preserves Host, supports WebSockets, and uses `Referrer-Policy: same-origin` to keep browser form origins valid. Before launch it checks that the selected local HTCommander port is reachable. While running, it checks the backend and local TCP 443 every five seconds and checks every 30 seconds that the domain's IPv6 AAAA answer matches a public IPv6 address on an active local adapter. The status and “复制诊断” include these results, helping distinguish a stopped HTCommander service, HTTPS listener, missing AAAA record, or stale/mismatched AAAA; they cannot validate router or carrier reachability. It serves HTTPS on TCP 443 with ACME TLS-ALPN validation and disables both HTTP-01 validation and the automatic HTTP redirect listener, so it does not need or attempt to bind TCP 80. For IPv6-only use, publish an AAAA record pointing to the PC's current public IPv6, remove stale A records, and allow inbound TCP 443 through Windows and router firewalls. For IPv4, forward TCP 443 to the PC. The app's local HTTP port does not need to be public.

The gateway does not rewrite request Origin, bypass login, enable radio transmit, or modify firewall/router rules. Closing the window stops its Caddy process; it does not configure startup or a Windows service. Keep both HTCommander and the gateway running.

Build on Windows with built-in .NET Framework and PowerShell:

```powershell
./tools/https-gateway/build.ps1
```

The script downloads the pinned official Caddy ZIP, verifies its SHA512, embeds the compressed EXE, compiles an x64 launcher, and checks domain validation and Caddy configuration adaptation without binding public ports. It also verifies that the adapted config has no TCP 80 listener. Output: `tools/https-gateway/build/HTCommander-HTTPS-Gateway.exe`.

Source uses the repository Apache 2.0 license. Caddy's Apache 2.0 license is shipped as `CADDY-LICENSE.txt`. The executable is unsigned. See [简单配置方法](../../简单配置方法.md).
