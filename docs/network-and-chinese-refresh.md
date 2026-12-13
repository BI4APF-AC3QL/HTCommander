# Network and Chinese localization refresh

This refresh starts from a clean clone of upstream `main` at `c5a2b0169deb56d28e5b89a665a925f6c4c09a19` (2026-12-11). Changes are reviewed and tested against that baseline.

## Scope and progress

- [x] Compare all ARB message keys and placeholders across supported locales. The clean baseline has 1,176 keys in each of nine locales, including Simplified Chinese.
- [x] Fix the HTTPS gateway route for IPv6-only deployments: use TCP 443 and ACME TLS-ALPN, disable the automatic TCP 80 listener and HTTP-01 challenge, and check the local backend before starting.
- [x] Bound WebSocket handshake time and reconnect with capped exponential backoff; fence stale callbacks after disconnect and stop retrying when the session is ended.
- [x] Apply the same capped reconnect policy to the phone control page and expose the next retry delay in Chinese.
- [x] Align the new-install web-server port default with the gateway at 18080. Existing saved port choices remain intact.
- [x] Add a 15-second APRS-IS login acknowledgement deadline and discard oversized server lines without blocking later valid packets.
- [x] Add a finite TCP/TLS connect timeout to the Winlink CMS client.
- [x] Bound HTTP request/idle time and manifest/database download sizes for RepeaterBook, callsign lookup, and Winlink gateway database downloads.
- [x] Keep map-source selection/custom XYZ routing and offline cache; stream tile responses with a 10-second idle timeout and 4 MiB per-tile limit in both live maps and offline downloads.
- [x] Review socket-based services: BLE GATT connection/notification setup has finite platform timeouts, EchoLink and AllStar have bounded connect/handshake/API waits, MQTT connect and notification requests have deadlines, and the web server sends WebSocket pings every 20 seconds.
- [ ] Finish edge-case review for EchoLink/AllStar packet-loss recovery, Winlink SMTP/IMAP (not used by the current CMS TCP client), AGWPE queue pressure, MQTT reconnects, and BLE receive/send backpressure.
- [ ] Review Chinese copy for network settings, failure messages, help pages, and service logs; keep protocol names and identifiers consistent.
- [x] Review Simplified Chinese ARB coverage: all 1,176 message keys and placeholders align across nine locales; custom map-source and phone remote settings are Chinese-localized, and new APRS-IS diagnostics are Chinese.
- [x] Run static analysis and focused APRS-IS, Winlink, map/data-download, WebSocket, mobile page, and remote-login tests; build and validate the Windows HTTPS gateway.
- [x] Run the full Flutter test suite on the final diff: 428 tests passed. The phone-page JavaScript test passed separately; gateway self-test/configuration validation also passed.
- [ ] Inspect CI/package artifacts and complete physical phone, public-network, and N7500 validation when those environments are available.
- [ ] Validate public DNS, firewall reachability, long-running mobile browser sessions, and N7500 integration on the user's actual network/device when available. No real RF/PTT/beacon tests are part of software validation.

## Network route under test

```text
Phone browser --HTTPS/WSS, TCP 443--> Caddy gateway --HTTP/WS loopback--> HTCommander web server :18080
```

The gateway configuration does not expose the local web-server port to the public Internet. IPv6-only DNS requires a working AAAA record and inbound TCP 443. This repository test suite can validate local routing and configuration, but cannot prove ISP/router reachability or a specific DNS zone.
