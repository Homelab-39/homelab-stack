# Assegnazione compiti — chi gestisce quale file

8 persone, proprieta' chiare, review incrociate via Pull Request.
Sostituire i nomi dei ruoli con gli @username reali nel file `.github/CODEOWNERS`.

## Ruoli

| # | Ruolo | Responsabilita' principale |
|---|-------|----------------------------|
| 1 | Tech Lead / Release Manager | possiede `main`, fa i merge, coordina, mantiene il README |
| 2 | VM & Networking | provisioning VM, rete, Docker, IP statici |
| 3 | DNS (Pi-hole) | risoluzione nomi, wildcard dominio interno |
| 4 | Reverse proxy & TLS (Traefik) | routing cross-host, certificati HTTPS |
| 5 | Applicazioni (Vaultwarden) | servizi su apps-01 |
| 6 | CI/CD | pipeline GitHub Actions |
| 7 | Security / DevSecOps | segreti, hardening, backup, review di sicurezza |
| 8 | Docs & Observability | documentazione, diagrammi, monitoraggio |

## Mappa file -> ruolo

| File | Ruolo proprietario |
|------|--------------------|
| README.md | 1 — Tech Lead (condiviso) |
| ASSEGNAZIONE_COMPITI.md | 1 — Tech Lead |
| .github/CODEOWNERS | 1 — Tech Lead |
| .github/workflows/ci.yml | 6 — CI/CD |
| .gitignore | 7 — Security |
| backup.sh | 7 — Security |
| infra-01/docker-compose.yml | 4 — Proxy (presidio) + 3 — DNS (blocco pihole) |
| infra-01/.env.example | 3 — DNS |
| infra-01/dnsmasq.d/02-lab.conf | 3 — DNS |
| infra-01/traefik/traefik.yml | 4 — Proxy & TLS |
| infra-01/traefik/dynamic/services.yml | 4 — Proxy & TLS (coordina con 5) |
| infra-01/traefik/certs/ | 4 — Proxy + 7 — Security (chiavi) |
| apps-01/docker-compose.yml | 5 — Applicazioni |
| apps-01/.env.example | 5 — Applicazioni |
| docs/architecture.md | 8 — Docs & Observability |
| docs/provisioning.md | 2 — VM & Networking |

## Coppie che collaborano di piu'

- 3 + 4 sul file condiviso `infra-01/docker-compose.yml`
- 4 + 5 quando si aggiunge un servizio (entry nel proxy + nuovo container)
- 7 trasversale: revisiona ogni `.env.example` e la cartella certs

## Sequenza consigliata

1. Ruolo 2 + Ruolo 1 partono subito (VM/rete + repo e branch protection).
2. Quando le VM comunicano: Ruoli 3, 4, 5 in parallelo.
3. Ruoli 6 e 7 si agganciano appena ci sono le prime compose.
4. Ruolo 8 lavora per tutto il progetto e accelera in chiusura.
