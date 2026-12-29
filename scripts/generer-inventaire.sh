#!/usr/bin/env bash
set -euo pipefail

ENV="${1:?Usage : $0 <dev|prod>}"
TF_DIR="terraform/envs/${ENV}"
HOTE="vam-tp2-g100-${ENV}"

IP=$(terraform -chdir="$TF_DIR" output -raw public_ip)

mkdir -p "ansible/inventories/${ENV}"
cat > "ansible/inventories/${ENV}/hosts.yml" <<FIN
all:
  vars:
    ansible_ssh_common_args: "-o StrictHostKeyChecking=accept-new"
  hosts:
    ${HOTE}:
      ansible_host: ${IP}
      ansible_user: azureuser
  children:
    db:
      hosts:
        ${HOTE}:
    app:
      hosts:
        ${HOTE}:
FIN

echo "Inventaire écrit : ${HOTE} -> ${IP}"