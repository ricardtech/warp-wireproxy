# Changelog

Todas as mudanças notáveis deste projeto serão documentadas neste arquivo.

O formato é baseado em [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/),
e este projeto adere ao [Versionamento Semântico](https://semver.org/lang/pt-BR/).

## [1.0.8] - 09/12/2026

### Melhorado
- Adicionados `GOGC=50` e `GOMEMLIMIT=40MiB` nos 4 túneis para forçar coleta de memória antecipada no runtime Go e manter o consumo real estável em ~20–30 MB sob carga.
- Aumentado `mem_limit` de `48m` para `96m` nos 4 serviços para eliminar alertas visuais e evitar risco de OOM em picos de streaming.

### 📊 Métricas de Código
- **Total**: **327 linhas** de código em **4 arquivos-fonte** (`1` `.sh` · `1` `Dockerfile` · `1` `.yml` · `1` `.md`).

## [1.0.7] - 09/12/2026

### Adicionado
- Watchdog 24/7 no `entrypoint.sh`: verifica conectividade real pelo túnel WARP a cada 60s e, após 2 falhas consecutivas, força re-seleção automática de endpoint via restart.
- Priorizada a porta oficial `2408` (`162.159.195.11..14:2408`) antes do fallback na porta `500`.

### 📊 Métricas de Código
- **Total**: **319 linhas** de código em **4 arquivos-fonte** (`1` `.sh` · `1` `Dockerfile` · `1` `.yml` · `1` `.md`).

## [1.0.6] - 09/12/2026

### Adicionado
- Listas disjuntas de IPs dos blocos oficiais Cloudflare WARP (`162.159.195.0/24`, `162.159.192.0/24`, `162.159.193.0/24`) por túnel (`WARP_ENDPOINTS`) para evitar colisão entre containers.
- Auto-reparo de dispositivo no `entrypoint.sh`: re-registra automaticamente um novo dispositivo na Cloudflare caso o `account.json` antigo falhe em todos os endpoints.

### 📊 Métricas de Código
- **Total**: **295 linhas** de código em **4 arquivos-fonte** (`1` `.sh` · `1` `Dockerfile` · `1` `.yml` · `1` `.md`).

## [1.0.5] - 09/12/2026

### Adicionado
- Auto-probe inteligente de endpoints Cloudflare WARP no `entrypoint.sh`: antes de iniciar o `wireproxy`, valida via `cdn-cgi/trace` qual IP/porta (`2408`/`500`) completa handshake real pelo SOCKS5, evitando túneis presos em timeout.

### 📊 Métricas de Código
- **Total**: **253 linhas** de código em **4 arquivos-fonte** (`1` `.sh` · `1` `Dockerfile` · `1` `.yml` · `1` `.md`).

## [1.0.4] - 09/12/2026

### Corrigido
- Alterado o endpoint do `warp-proxy-3` de `162.159.195.3:500` para `162.159.195.4:500` após falha de handshake UDP no IP `.3`.

### 📊 Métricas de Código
- **Total**: **206 linhas** de código em **4 arquivos-fonte** (`1` `.sh` · `1` `Dockerfile` · `1` `.yml` · `1` `.md`).

## [1.0.3] - 09/12/2026

### Corrigido
- Ajustados os endpoints dos túneis 1, 2 e 3 para o bloco `162.159.195.x:500` (`162.159.195.1:500`, `162.159.195.2:500`, `162.159.195.3:500`, `162.159.195.10:500`), que responde com ~1 ms no `SRV01BR`.

### 📊 Métricas de Código
- **Total**: **206 linhas** de código em **4 arquivos-fonte** (`1` `.sh` · `1` `Dockerfile` · `1` `.yml` · `1` `.md`).

## [1.0.2] - 09/12/2026

### Alterado
- Ativados todos os 4 túneis (`warp-proxy-1` a `warp-proxy-4`) com aliases `warp-auth-1` a `warp-auth-4` para load balance completo no `CDN Proxy`.
- Atribuídos endpoints/portas Cloudflare distintos por túnel (`162.159.192.1:2408`, `162.159.192.10:2408`, `162.159.193.10:4500`, `162.159.195.10:500`) para evitar colisão de handshake na mesma VPS.
- Incluído `WARP_ENDPOINT` no hash de configuração do `entrypoint.sh` para regenerar o `wireproxy.conf` automaticamente ao mudar endpoint.

### 📊 Métricas de Código
- **Total**: **206 linhas** de código em **4 arquivos-fonte** (`1` `.sh` · `1` `Dockerfile` · `1` `.yml` · `1` `.md`).

## [1.0.1] - 09/12/2026

### Adicionado
- Aliases de rede `warp-auth-2` e `warp-auth-4` no `docker-compose.yml` para compatibilidade imediata com o `CDN Proxy`.
- Log detalhado do código HTTP/mensagem da API Cloudflare ao vincular `WARP_LICENSE_KEY` no `entrypoint.sh`.

### 📊 Métricas de Código
- **Total**: **176 linhas** de código em **4 arquivos-fonte** (`1` `.sh` · `1` `Dockerfile` · `1` `.yml` · `1` `.md`).

## [1.0.0] - 09/12/2026

### Adicionado
- `Dockerfile` multi-stage em `golang:1.23-alpine` + `alpine:3.21` com `wireproxy v1.0.9` e usuário não-root `warp`.
- `entrypoint.sh` com registro automático na API Cloudflare WARP, aplicação de `WARP_LICENSE_KEY`, persistência em `/data` e autenticação SOCKS5 nativa.
- `docker-compose.yml` compatível com Dokploy e `.env.example` sem segredos embutidos.

### 📊 Métricas de Código
- **Total**: **170 linhas** de código em **4 arquivos-fonte** (`1` `.sh` · `1` `Dockerfile` · `1` `.yml` · `1` `.md`).
