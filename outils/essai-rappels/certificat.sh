#!/usr/bin/env bash
# Un certificat pour caluire-et-sortir.fr, fait pour l'essai et signé par une autorité du moment, que seul le simulateur
# de l'essai reconnaît (simctl keychain). Rien de tout cela ne quitte la machine. Usage : certificat.sh DOSSIER
set -euo pipefail
cd "$1"
cat > ca.cnf <<'FIN'
[req]
distinguished_name = nom
x509_extensions = droits
prompt = no
[nom]
CN = Essai des rappels (Caluire-et-Sortir)
[droits]
basicConstraints = critical,CA:TRUE
keyUsage = critical,keyCertSign,cRLSign
subjectKeyIdentifier = hash
FIN
cat > serveur.cnf <<'FIN'
[req]
distinguished_name = nom
prompt = no
[nom]
CN = caluire-et-sortir.fr
FIN
cat > droits.cnf <<'FIN'
basicConstraints = CA:FALSE
keyUsage = critical,digitalSignature,keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = DNS:caluire-et-sortir.fr
FIN
openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 30 -config ca.cnf -keyout ca.key -out ca.pem 2>/dev/null
openssl req -new -newkey rsa:2048 -nodes -sha256 -config serveur.cnf -keyout serveur.key -out serveur.csr 2>/dev/null
openssl x509 -req -in serveur.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 30 -sha256 -extfile droits.cnf -out serveur.pem 2>/dev/null
rm -f ca.key serveur.csr
