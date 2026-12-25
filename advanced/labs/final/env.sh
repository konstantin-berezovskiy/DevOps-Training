# Переменные итоговой работы. В каждом новом терминале:  source ~/final/env.sh
export WORK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export IP=$(hostname -I | awk '{print $1}')          # адрес рабочей VM
export REG=$IP:5050/root/shop                        # реестр проекта shop в GitLab
export KUBECONFIG=$HOME/.kube/final                  # доступ к кластеру (файл создаст Ansible на этапе 3)
[ -z "${LAB_RESOURCE_GROUP:-}" ] || export TF_VAR_resource_group_name=$LAB_RESOURCE_GROUP
export TF_VAR_host_ip=$IP                            # код варианта Hyper-V сверяет с ним адреса стенда
echo "WORK=$WORK  IP=$IP  REG=$REG"
case $IP in
  192.168.56.*) echo "Стенд: Hyper-V. Описание final-hyperv.md, каталог infra/hyperv, команда tofu" ;;
  *)            echo "Стенд: Azure. Описание final.md, каталог infra/azure, команда terraform" ;;
esac
