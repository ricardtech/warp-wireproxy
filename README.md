# warp-wireproxy

Proxy SOCKS5 ultra-leve sobre **Cloudflare WARP (WireGuard em userspace)** usando [`wireproxy`](https://github.com/pufferffish/wireproxy) em Alpine Linux.

Substitui o stack `caomingjun/warp` (`warp-svc` + `dbus`) + `ginuerzh/gost` reduzindo o consumo de RAM de **~135 MB** para **~12–15 MB** por túnel, sem exigir `privileged: true` ou `NET_ADMIN`.

## Destaques
- **Zero vazamento de IP (*fail-closed*)**: o SOCKS5 encaminha exclusivamente pelo túnel WireGuard da Cloudflare.
- **Autenticação SOCKS5 nativa**: dispensa containers `gost` intermediários (`warp-auth-*`).
- **Suporte a WARP+**: vincula automaticamente `WARP_LICENSE_KEY` via API oficial da Cloudflare e persiste em `/data`.
- **Compatível com Dokploy**: reutiliza as mesmas variáveis `WARP_LICENSE_KEY_*`, `WARP_AUTH_USER_*` e `WARP_AUTH_PASS_*`.

## Uso no Dokploy / Docker Compose
1. Configure as variáveis de ambiente no painel do Dokploy conforme `.env.example`.
2. Faça o deploy utilizando o `docker-compose.yml` deste repositório.
