<!-- OWNER: Ruolo 1 - Tech Lead. Guida condivisa: ogni ruolo aggiorna la propria sezione via PR. -->
> **Proprietario: Ruolo 1 — Tech Lead / Release Manager** · documento condiviso da tutto il gruppo

# Homelab Stack — Progetto DevOps end-to-end

> Infrastruttura self-hosted su **due macchine virtuali che comunicano**, gestita come *Infrastructure as Code* su GitHub: DNS interno con **Pi-hole**, **reverse proxy** Traefik con HTTPS, **password manager** Vaultwarden, pipeline **CI/CD** con GitHub Actions e hardening **DevSecOps**.

Questo progetto unisce in un unico flusso reale i quattro pilastri visti nel materiale: versionamento con Git/GitHub, containerizzazione con Docker, cultura DevOps (collaborazione → automazione → rilascio → osservazione → miglioramento) e le pratiche di sicurezza del cloud self-hosted (cifratura, minimo privilegio, certificati validi, backup).

L'idea guida è quella della slide DevOps: *una modifica software non è completa quando il codice compila, ma quando può essere integrata, rilasciata e osservata in modo affidabile.*

---

## 1. Architettura e topologia

Due VM Ubuntu Server sulla stessa rete privata (host-only / internal network), ognuna con Docker. Una fa da **nodo di rete e ingresso**, l'altra da **nodo applicativo**.

| Host | IP | Ruolo | Servizi |
|------|------|-------|---------|
| `infra-01` | `192.168.56.10` | rete + ingresso | Pi-hole (DNS), Traefik (reverse proxy + HTTPS) |
| `apps-01` | `192.168.56.11` | applicazioni | Vaultwarden (password manager) |

Dominio interno: `lab.test` (un TLD non instradabile su Internet, perfetto per i lab).

```
Client ──(1) "chi è vault.lab.test?"──▶ Pi-hole (infra-01:53)
Client ──(2) HTTPS───────────────────▶ Traefik (infra-01:443)
                                          │
                                          └─(3) instrada cross-host──▶ Vaultwarden (apps-01:8080)
```

Flusso completo di una richiesta:

1. Il client interroga il DNS Pi-hole, che risolve `*.lab.test` verso l'IP di Traefik (`192.168.56.10`).
2. Il client apre una connessione HTTPS verso Traefik.
3. Traefik, in base all'hostname, instrada la richiesta al container giusto: se è sullo stesso host usa il *provider Docker* (label); se è su `apps-01` usa il *provider file* puntando a `http://192.168.56.11:8080`.

---

## 2. Prerequisiti

- Un host con virtualizzazione (KVM/QEMU, VirtualBox o Proxmox) e ~12 GB RAM totali liberi.
- Conoscenza base di terminale Linux, Git e Docker.
- Account GitHub.
- `mkcert` sul tuo PC (per la CA locale dei certificati HTTPS).

Risorse consigliate per VM: 2 vCPU, 2–4 GB RAM, 20 GB disco. Per `infra-01` bastano risorse minime; `apps-01` può crescere con i servizi.

---

## 3. Repository Git/GitHub (fai questo per primo)

Tutta l'infrastruttura vive in un repository. Prima si imposta il repo, poi si scrive il codice: così ogni passo è già versionato.

### 3.1 Struttura del progetto

```
homelab-stack/
├── README.md
├── .gitignore
├── .github/
│   ├── CODEOWNERS
│   └── workflows/
│       └── ci.yml
├── infra-01/
│   ├── docker-compose.yml
│   ├── .env.example
│   └── traefik/
│       ├── traefik.yml          # configurazione statica
│       ├── dynamic/
│       │   └── services.yml     # router cross-host + TLS
│       └── certs/               # certificati mkcert (NON versionati)
├── apps-01/
│   ├── docker-compose.yml
│   └── .env.example
└── docs/
    └── architecture.md
```

Questa struttura riprende la "struttura minima riconoscibile" della dispensa GitHub: `README.md`, codice/configurazioni per nodo, `docs/`, `.github/` per governance e automazione.

### 3.2 Inizializzazione locale

```bash
mkdir homelab-stack && cd homelab-stack
git init
git branch -M main

# struttura cartelle
mkdir -p .github/workflows infra-01/traefik/dynamic infra-01/traefik/certs apps-01 docs

echo "# Homelab Stack" > README.md
git add README.md
git commit -m "feat: project bootstrap"
```

### 3.3 `.gitignore` (regola di sicurezza n.1: i segreti non si committano mai)

```gitignore
# Segreti e ambiente
.env
*.env
!*.env.example

# Certificati e chiavi private
*.pem
*.key
infra-01/traefik/certs/

# Volumi e dati runtime
data/
**/etc-pihole/
**/etc-dnsmasq.d/
acme.json
```

### 3.4 Collegamento a GitHub

Crea su GitHub un repository **privato** `homelab-stack` (privato perché descrive la tua infrastruttura), poi:

```bash
git remote add origin https://github.com/<TUO-USERNAME>/homelab-stack.git
git push -u origin main

# verifica allineamento locale ↔ remoto
git branch -vv
git remote -v
git status
```

### 3.5 Branch model

- `main` → ramo stabile, protetto, ciò che "va in produzione".
- `develop` → ramo di integrazione del lavoro in corso.
- `feature/*`, `fix/*`, `docs/*` → rami di lavoro temporanei.

```bash
git switch -c develop
git push -u origin develop
```

### 3.6 CODEOWNERS

`.github/CODEOWNERS` — associa responsabilità tecniche alle aree del repo:

```
# Chi deve approvare le modifiche a ciascuna area
/infra-01/   @<TUO-USERNAME>
/apps-01/    @<TUO-USERNAME>
/.github/    @<TUO-USERNAME>
```

In un team reale qui andrebbero team distinti (`@network-team`, `@apps-team`).

### 3.7 Branch protection su `main`

Su GitHub → *Settings → Branches → Add rule* per `main`:

- Require a pull request before merging (almeno 1 approvazione).
- Require status checks to pass (la pipeline CI definita più sotto).
- Require review from Code Owners.
- Block force push e delete del branch.

Da qui in avanti `main` si tocca **solo via Pull Request approvata e con CI verde**.

---

## 4. Provisioning delle due VM

Stessi passi su entrambe le macchine, cambiando hostname e IP.

### 4.1 Installazione Ubuntu Server

Installa **Ubuntu Server LTS** con: OpenSSH attivo, utente amministratore dedicato, LVM sul volume principale. (Per un livello extra di sicurezza, come nel progetto cloud, puoi abilitare cifratura LUKS del disco.)

Configura IP statico — esempio Netplan `/etc/netplan/01-lab.yaml` su `infra-01`:

```yaml
network:
  version: 2
  ethernets:
    enp0s8:
      addresses: [192.168.56.10/24]
      nameservers:
        addresses: [1.1.1.1]   # provvisorio, poi userà sé stesso
```

```bash
sudo netplan apply
sudo hostnamectl set-hostname infra-01   # apps-01 sull'altra VM
```

### 4.2 Installazione Docker (entrambe le VM)

Pulizia di eventuali versioni vecchie e installazione del repository ufficiale (come da dispensa Docker):

```bash
# rimozione pacchetti conflittuali
for pkg in docker.io docker-doc docker-compose podman-docker containerd runc; do
  sudo apt-get remove -y $pkg 2>/dev/null
done

# prerequisiti e chiave GPG ufficiale
sudo apt-get update
sudo apt-get install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

# repository
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo $VERSION_CODENAME) stable" | \
sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# usare docker senza sudo
sudo usermod -aG docker $USER && newgrp docker

# test
docker run --rm hello-world
docker compose version
```

> Nota DevSecOps (dilemma dei privilegi root): il demone Docker gira come root, quindi un *container escape* darebbe accesso root all'host. Per ambienti sensibili valuta la **rootless mode** (`dockerd-rootless-setuptool.sh install`). Per questo lab teniamo Docker standard ma con minimo privilegio nelle configurazioni.

---

## 5. Verifica della comunicazione tra le due macchine

Prima di mettere su i servizi, conferma che le VM si vedano.

```bash
# da infra-01
ping -c 3 192.168.56.11

# da apps-01
ping -c 3 192.168.56.10
```

Più avanti verificherai anche il livello DNS e il livello applicativo (proxy).

---

## 6. infra-01 — Pi-hole (DNS interno)

Pi-hole risolve i nomi `*.lab.test` verso Traefik e, come bonus, fa ad-blocking di rete.

### 6.1 Liberare la porta 53

Ubuntu Server occupa la 53 con `systemd-resolved`. Va liberata per Pi-hole:

```bash
sudo sed -i 's/#DNSStubListener=yes/DNSStubListener=no/' /etc/systemd/resolved.conf
sudo ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
sudo systemctl restart systemd-resolved
```

### 6.2 Record DNS locale per il dominio

`infra-01/traefik/../` — crea `infra-01/dnsmasq.d/02-lab.conf` con un wildcard che manda tutto `lab.test` verso Traefik:

```
address=/lab.test/192.168.56.10
```

### 6.3 Compose: Pi-hole + Traefik insieme su infra-01

`infra-01/docker-compose.yml`:

```yaml
services:
  pihole:
    image: pihole/pihole:latest
    container_name: pihole
    hostname: pihole
    networks: [edge]
    ports:
      - "53:53/tcp"
      - "53:53/udp"
    environment:
      TZ: "Europe/Rome"
      FTLCONF_webserver_api_password: "${PIHOLE_PASSWORD}"
      FTLCONF_dns_listeningMode: "all"
    volumes:
      - ./data/pihole/etc-pihole:/etc/pihole
      - ./dnsmasq.d:/etc/dnsmasq.d:ro
    restart: unless-stopped
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.pihole.rule=Host(`pihole.lab.test`)"
      - "traefik.http.routers.pihole.entrypoints=websecure"
      - "traefik.http.routers.pihole.tls=true"
      - "traefik.http.services.pihole.loadbalancer.server.port=80"

  traefik:
    image: traefik:v3.1
    container_name: traefik
    networks: [edge]
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock:ro
      - ./traefik/traefik.yml:/etc/traefik/traefik.yml:ro
      - ./traefik/dynamic:/etc/traefik/dynamic:ro
      - ./traefik/certs:/certs:ro
    restart: unless-stopped
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.dashboard.rule=Host(`proxy.lab.test`)"
      - "traefik.http.routers.dashboard.entrypoints=websecure"
      - "traefik.http.routers.dashboard.tls=true"
      - "traefik.http.routers.dashboard.service=api@internal"

networks:
  edge:
    driver: bridge
```

`infra-01/.env.example`:

```env
PIHOLE_PASSWORD=cambia-questa-password
```

> Ricorda: copi `.env.example` in `.env` sulla VM e ci metti i segreti reali. `.env` è in `.gitignore`.

---

## 7. infra-01 — Traefik (reverse proxy + HTTPS)

### 7.1 Certificati HTTPS validi con mkcert

Sul tuo PC genera una CA locale e un certificato wildcard, poi copialo nella VM:

```bash
mkcert -install
mkcert "*.lab.test" lab.test
# produce _wildcard.lab.test.pem e _wildcard.lab.test-key.pem
scp _wildcard.lab.test*.pem utente@192.168.56.10:~/homelab-stack/infra-01/traefik/certs/
```

Installa il root CA di mkcert anche sui client che useranno i servizi, così il browser non mostra avvisi (lo stesso risultato dei "certificati validi" del progetto cloud, ma con CA locale).

### 7.2 Configurazione statica

`infra-01/traefik/traefik.yml`:

```yaml
api:
  dashboard: true

entryPoints:
  web:
    address: ":80"
    http:
      redirections:
        entryPoint:
          to: websecure
          scheme: https
  websecure:
    address: ":443"

providers:
  docker:
    exposedByDefault: false   # solo i container con label traefik.enable=true
  file:
    directory: /etc/traefik/dynamic
    watch: true

log:
  level: INFO
```

### 7.3 Configurazione dinamica: TLS + router cross-host

`infra-01/traefik/dynamic/services.yml` — qui avviene il routing verso l'**altra macchina**:

```yaml
tls:
  certificates:
    - certFile: /certs/_wildcard.lab.test.pem
      keyFile: /certs/_wildcard.lab.test-key.pem

http:
  routers:
    vaultwarden:
      rule: "Host(`vault.lab.test`)"
      entryPoints: [websecure]
      service: vaultwarden
      tls: {}

  services:
    vaultwarden:
      loadBalancer:
        servers:
          - url: "http://192.168.56.11:8080"   # Vaultwarden su apps-01
```

Questo è il cuore della comunicazione tra le due VM: Traefik su `infra-01` riceve `vault.lab.test` e inoltra a un servizio che gira fisicamente su `apps-01`.

### 7.4 Avvio infra-01

```bash
cd infra-01
cp .env.example .env   # e imposta la password
docker compose up -d
docker compose ps
```

---

## 8. apps-01 — Vaultwarden (password manager)

Vaultwarden è un'implementazione leggera e compatibile con i client Bitwarden — un vault personale self-hosted.

`apps-01/docker-compose.yml`:

```yaml
services:
  vaultwarden:
    image: vaultwarden/server:latest
    container_name: vaultwarden
    ports:
      - "8080:80"          # esposto su apps-01:8080, raggiunto da Traefik
    environment:
      DOMAIN: "https://vault.lab.test"
      SIGNUPS_ALLOWED: "true"          # mettilo a false dopo il primo account
      ADMIN_TOKEN: "${VW_ADMIN_TOKEN}" # pannello /admin
    volumes:
      - ./data/vaultwarden:/data
    restart: unless-stopped
```

`apps-01/.env.example`:

```env
# genera con: openssl rand -base64 48
VW_ADMIN_TOKEN=cambia-questo-token
```

Avvio:

```bash
cd apps-01
cp .env.example .env   # e imposta il token
docker compose up -d
docker compose logs -f vaultwarden
```

---

## 9. Integrazione e verifica end-to-end

1. **Configura il client per usare Pi-hole come DNS** (IP `192.168.56.10`).
2. **Test DNS:**

```bash
dig @192.168.56.10 vault.lab.test +short    # → 192.168.56.10 (Traefik)
```

3. **Test applicativo attraverso il proxy:**

```bash
curl -I https://vault.lab.test    # 200 OK, certificato mkcert valido
```

4. Apri nel browser `https://vault.lab.test` → registra il primo account, poi metti `SIGNUPS_ALLOWED=false`.
5. `https://pihole.lab.test/admin` → dashboard Pi-hole. `https://proxy.lab.test` → dashboard Traefik.

Hai ora: due VM che comunicano, DNS interno, proxy con HTTPS valido e un servizio reale dietro al proxy.

---

## 10. CI/CD — GitHub Actions

La pipeline trasforma la qualità da "buona pratica opzionale" a "requisito strutturale". Valida le configurazioni a ogni Pull Request, prima che tocchino `main`.

`.github/workflows/ci.yml`:

```yaml
name: CI

on:
  pull_request:
    branches: [main, develop]
  push:
    branches: [develop]

jobs:
  lint-and-validate:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Lint YAML
        uses: ibiqlik/action-yamllint@v3
        with:
          config_data: |
            extends: default
            rules:
              line-length: disable
              document-start: disable

      - name: Valida le compose
        run: |
          for f in infra-01/docker-compose.yml apps-01/docker-compose.yml; do
            echo "Valido $f"
            docker compose -f "$f" config -q
          done

      - name: Scan dei segreti (DevSecOps)
        uses: gitleaks/gitleaks-action@v2
        env:
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

Cosa controlla, mappato sui principi DevOps:

- **yamllint** → qualità formale dei file.
- **`docker compose config`** → le compose sono valide e i riferimenti coerenti.
- **gitleaks** → nessun segreto finito per errore nel codice (sicurezza anticipata, non aggiunta alla fine).

Una pipeline che fallisce non è un ostacolo burocratico: è il segnale che una regola di qualità non è stata rispettata.

---

## 11. Workflow Git quotidiano

Esempio: aggiungere un nuovo servizio o modificare una configurazione.

```bash
# 1. parti da develop aggiornato
git switch develop && git pull

# 2. crea un branch di lavoro con naming chiaro
git switch -c feature/add-monitoring

# 3. lavora, poi commit atomici e descrittivi
git add infra-01/docker-compose.yml
git commit -m "feat(infra): aggiungi servizio di monitoraggio"

# 4. pubblica e apri una Pull Request verso develop
git push -u origin feature/add-monitoring
```

Su GitHub: apri una **draft PR** se il lavoro è in corso, trasformala in PR normale quando è pronta. Il revisore può `Approve`, commentare o `Request changes`. La CI gira automaticamente. A `develop` integrato, apri una PR `develop → main`: lì scattano le *branch protection rules*.

Pratiche per una buona cronologia (dalla dispensa Git):
- commit atomici e circoscritti;
- messaggi che spiegano il *perché*;
- separa bug fix, refactoring e nuove funzionalità in commit/branch distinti.

---

## 12. Sicurezza (DevSecOps) e hardening

La sicurezza è trasversale, non un passaggio finale.

- **Segreti fuori dal codice:** solo `.env` (in `.gitignore`); gitleaks li intercetta in CI.
- **Minimo privilegio:** `exposedByDefault: false` su Traefik espone solo i servizi etichettati; il socket Docker è montato in sola lettura (`:ro`).
- **HTTPS ovunque:** redirect automatico `web → websecure`; certificati validi via mkcert.
- **Superficie ridotta:** Pi-hole e Vaultwarden non espongono porte inutili; l'unico ingresso pubblico è Traefik (80/443).
- **Disco cifrato (opzionale ma consigliato):** LUKS sulle VM, come nel progetto cloud, per proteggere i dati a riposo.
- **Aggiornamenti:** `docker compose pull && docker compose up -d` periodici; valuta Watchtower o Renovate per automatizzarli.
- **Rootless Docker** per gli ambienti che lo richiedono.

---

## 13. Backup automatici

Script `backup.sh` su ciascuna VM, eseguito di notte via cron (come nel progetto cloud):

```bash
#!/usr/bin/env bash
set -euo pipefail
STAMP=$(date +%F)
DEST="/opt/backups/$STAMP"
mkdir -p "$DEST"

# dati dei servizi + file di configurazione
tar czf "$DEST/data.tar.gz" ./data
cp docker-compose.yml "$DEST/"

# pulizia backup più vecchi di 7 giorni
find /opt/backups -maxdepth 1 -type d -mtime +7 -exec rm -rf {} +
```

```bash
# crontab -e  → ogni notte alle 03:00
0 3 * * * /opt/homelab/backup.sh >> /var/log/homelab-backup.log 2>&1
```

---

## 14. Osservabilità ed estensioni

Per chiudere il ciclo DevOps (osservare → migliorare), prossimi passi naturali:

- **Log e metriche:** stack Grafana + Prometheus + cAdvisor su `apps-01`, esposti via Traefik (`grafana.lab.test`).
- **Uptime:** Uptime-Kuma per stato dei servizi e alert.
- **Altri servizi:** aggiungili come nuovo blocco compose + nuovo router nel file dinamico di Traefik + record DNS in Pi-hole (già coperto dal wildcard).
- **Tailscale:** per l'accesso remoto sicuro alle VM da fuori rete, come nel progetto cloud.

---

## 15. Mappa concettuale finale

| Strato | Tecnologia | Principio dimostrato |
|--------|-----------|----------------------|
| Versionamento | Git + GitHub (branch, PR, CODEOWNERS, protezioni) | collaborazione, tracciabilità, controllo |
| Containerizzazione | Docker + Compose | ambienti coerenti e riproducibili |
| Rete | Pi-hole DNS, due VM comunicanti | servizi che si parlano in modo governato |
| Ingresso | Traefik + mkcert | reverse proxy, HTTPS, routing cross-host |
| Applicazione | Vaultwarden | servizio reale self-hosted |
| Automazione | GitHub Actions | qualità anticipata, rilasci controllati |
| Sicurezza | gitleaks, minimo privilegio, LUKS, backup | DevSecOps trasversale |

Il risultato atteso, esattamente come recita la sintesi DevOps del tuo materiale: *un prodotto software capace di evolvere senza perdere stabilità.*
