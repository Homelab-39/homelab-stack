<!-- OWNER: Ruolo 8 - Docs & Observability -->
> **Proprietario: Ruolo 8 — Docs & Observability**

# Documentazione architetturale

## Nodi

| Host | IP | Ruolo | Servizi |
|------|------|-------|---------|
| infra-01 | 192.168.56.10 | rete + ingresso | Pi-hole, Traefik |
| apps-01  | 192.168.56.11 | applicazioni    | Vaultwarden |

Dominio interno: `lab.test` (TLD non instradabile, adatto ai lab).

## Flusso di una richiesta

1. Il client interroga Pi-hole (`192.168.56.10:53`) per `vault.lab.test`.
2. Pi-hole risolve `*.lab.test` verso Traefik (`192.168.56.10`) tramite il wildcard in `dnsmasq.d/02-lab.conf`.
3. Il client apre HTTPS verso Traefik (`:443`).
4. Traefik instrada:
   - servizi sullo stesso host → provider Docker (label sui container);
   - servizi su apps-01 → provider file (`traefik/dynamic/services.yml`) verso `http://192.168.56.11:8080`.

## Mapping nomi → servizi

| Hostname | Destinazione |
|----------|--------------|
| vault.lab.test  | Vaultwarden (apps-01:8080), via provider file |
| pihole.lab.test | Pi-hole admin (infra-01), via provider Docker |
| proxy.lab.test  | Dashboard Traefik (api@internal) |

## Aggiungere un nuovo servizio

- Su apps-01: nuovo blocco in `apps-01/docker-compose.yml` con una porta dedicata.
- Su infra-01: nuovo router+service in `traefik/dynamic/services.yml`.
- DNS: nessuna azione, il wildcard `*.lab.test` copre già tutto.

## Decisioni di sicurezza

- Unico ingresso pubblico: Traefik (80/443). 80 redirige a 443.
- `exposedByDefault: false`: espone solo i container etichettati.
- Socket Docker montato in sola lettura.
- Segreti solo in `.env` (ignorato da Git, verificato da gitleaks in CI).
- Certificati validi tramite CA locale mkcert.
