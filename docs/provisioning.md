<!-- OWNER: Ruolo 2 - VM & Networking -->
> **Proprietario: Ruolo 2 — VM & Networking** · artefatto versionato del lavoro fatto sulle macchine

# Provisioning delle VM

Documentazione del setup di base delle due macchine. Questo e' il deliverable
del Ruolo 2: il suo lavoro vive sulle VM, qui resta tracciato e riproducibile.

## Specifiche

| Host | IP | vCPU | RAM | Disco | Ruolo |
|------|------|------|-----|-------|-------|
| infra-01 | 192.168.56.10 | 2 | 2-4 GB | 20 GB | rete + ingresso |
| apps-01  | 192.168.56.11 | 2 | 2-4 GB | 20 GB | applicazioni |

## Checklist per ciascuna VM

- [ ] Ubuntu Server LTS installato (OpenSSH attivo, LVM, utente amministratore dedicato)
- [ ] (Opzionale) cifratura disco LUKS abilitata
- [ ] Hostname impostato: `hostnamectl set-hostname <nome>`
- [ ] IP statico configurato via Netplan (vedi sotto)
- [ ] Docker Engine + compose plugin installati (repository ufficiale)
- [ ] Utente nel gruppo `docker` (uso senza sudo)
- [ ] Test: `docker run --rm hello-world`
- [ ] Comunicazione tra VM verificata (ping reciproco)

## Netplan (esempio infra-01)

File `/etc/netplan/01-lab.yaml`:

```yaml
network:
  version: 2
  ethernets:
    enp0s8:
      addresses: [192.168.56.10/24]
      nameservers:
        addresses: [1.1.1.1]
```

`sudo netplan apply`

## Esito atteso

Le due VM si vedono in rete e hanno Docker pronto. Da qui partono in parallelo
i Ruoli 3 (DNS), 4 (proxy) e 5 (app). I dettagli completi dei comandi sono nelle
sezioni 4 e 5 del README.
