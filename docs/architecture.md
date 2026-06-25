<!-- OWNER: Ruolo 8 - Docs & Observability -->
> **Proprietario: Ruolo 8 — Docs & Observability**

# Documentazione architetturale

## Nodi

| Host | IP | Ruolo | Servizi |
|------|------|-------|---------|
| infra-01 | 192.168.56.10 | rete + ingresso | Pi-hole, Traefik |
| apps-01  | 192.168.56.11 | applicazioni    | Vaultwarden, cAdvisor, Prometheus, Grafana |

Dominio interno: `lab.test` (TLD non instradabile, adatto ai lab).

## Flusso di una richiesta

1. Il client interroga Pi-hole (`192.168.56.10:53`) per `vault.lab.test` o `grafana.lab.test`.
2. Pi-hole risolve `*.lab.test` verso Traefik (`192.168.56.10`) tramite il wildcard in `dnsmasq.d/02-lab.conf`.
3. Il client apre HTTPS verso Traefik (`:443`).
4. Traefik instrada:
   - servizi sullo stesso host → provider Docker (label sui container);
   - servizi su apps-01 → provider file (`traefik/dynamic/services.yml`) verso le rispettive porte dell'host `192.168.56.11`.

## Mapping nomi → servizi

| Hostname | Destinazione |
|----------|--------------|
| vault.lab.test  | Vaultwarden (apps-01:8080), via provider file |
| grafana.lab.test | Grafana Dashboard (apps-01:3000), via provider file |
| pihole.lab.test | Pi-hole admin (infra-01), via provider Docker |
| proxy.lab.test  | Dashboard Traefik (api@internal) |

## Infrastruttura di Osservabilità

Il monitoraggio dello stato di salute dei container e delle risorse hardware delle VM è gestito tramite tre componenti logici posizionati su `apps-01`:
* **Google cAdvisor**: Raccoglie i dati hardware (CPU, RAM, Rete) direttamente dal socket di Docker di tutti i container in esecuzione.
* **Prometheus**: Interroga cAdvisor ogni 5 secondi, indicizza le metriche e le memorizza nel suo database temporaneo.
* **Grafana**: Fornisce l'interfaccia grafica per visualizzare i grafici prestazionali e i consumi in tempo reale.

## Aggiungere un nuovo servizio

- Su apps-01: nuovo blocco in `apps-01/docker-compose.yml` (o in un compose dedicato come `monitoring/docker-compose.monitoring.yml`) con una porta dedicata.
- Su infra-01: nuovo router+service in `traefik/dynamic/services.yml`.
- DNS: nessuna azione, il wildcard `*.lab.test` copre già tutto.

## Decisioni di sicurezza

- Unico ingresso pubblico: Traefik (80/443). 80 redirige a 443.
- `exposedByDefault: false`: espone solo i container etichettati.
- Socket Docker montato in sola lettura per i container che lo richiedono (es. cAdvisor).
- Segreti solo in `.env` (ignorato da Git, verificato da gitleaks in CI).
- Certificati validi tramite CA locale mkcert.
