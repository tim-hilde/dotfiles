---
description: Trägt die aktuelle IP in die Firewalls des Merlin Cluster ein (./merlin meine-ip in merlin-cluster)
agent: build
---

Trage meine aktuelle IP in die Hetzner-Firewalls ein.

1. Steht `~/code/merlin/merlin-cluster` auf `main` ohne lokale Änderungen, führe dort zuerst `git pull --ff-only -q` aus.
2. Führe in `~/code/merlin/merlin-cluster` `./merlin meine-ip $ARGUMENTS` aus.
3. Melde in einem Satz die eingetragene IP und ob sie neu oder unverändert ist. Scheitert der Befehl, weil Infisical nicht angemeldet ist, sag mir, dass ich `infisical login` ausführen soll. Tu nichts weiter.
