#!/usr/bin/env bash
# Прогон ЛР 4 на workstation. Запуск: bash lab4-check.sh <папка курса labs>
# Создаёт и удаляет ресурсы в $LAB_RESOURCE_GROUP.
set -u   # без pipefail: curl | grep -q даёт SIGPIPE (код 23) у curl
L=${1:-$HOME/course/labs}; R=0; W=$HOME/labs/lab4-check
ok(){ echo "OK   $*"; }; bad(){ echo "FAIL $*"; R=1; }
t0=$(date +%s); step(){ echo "--- $* ($(( $(date +%s)-t0 )) c)"; }
source /etc/profile.d/devops-lab-env.sh
export TF_VAR_resource_group_name=$LAB_RESOURCE_GROUP TF_IN_AUTOMATION=1
step "0. подготовка"
terraform version | head -1; echo "ARM_USE_MSI=$ARM_USE_MSI RG=$LAB_RESOURCE_GROUP"
az login --identity -o none && ok "az login --identity" || bad "az login"
MYIP=$(curl -s https://api.ipify.org); echo "IP workstation: $MYIP"
rm -rf $W && mkdir -p $W && cd $W
cp "$L/lab4/versions.tf" "$L/lab4/variables.tf" "$L/lab4/stage1/"*.tf .
printf 'prefix       = "lab4"\nallowed_cidr = "%s/32"\n' "$MYIP" > terraform.tfvars
step "1. init/plan/apply (сеть в корне)"
s=$(date +%s); terraform init -input=false > init.log 2>&1 && ok "init $(( $(date +%s)-s )) c" || { bad init; tail -20 init.log; exit 1; }
terraform validate && terraform fmt -check && ok "validate/fmt" || bad validate
terraform plan -out=s1.tfplan -input=false > plan1.log 2>&1 && grep "Plan:" plan1.log && ok plan || { bad plan; tail -30 plan1.log; }
s=$(date +%s); terraform apply -input=false s1.tfplan > apply1.log 2>&1 && ok "apply $(( $(date +%s)-s )) c" || { bad apply; tail -30 apply1.log; }
terraform output; terraform state list
step "2. валидация переменных"
terraform plan -var prefix=BAD_PREFIX -input=false > val.log 2>&1; grep -q "Префикс" val.log && ok "validation срабатывает" || bad "validation"
step "3+4. VM, ACR, модуль и moved"
cp -r "$L/lab4/main.tf" "$L/lab4/outputs.tf" "$L/lab4/moved.tf" "$L/lab4/modules" "$L/lab4/templates" .
terraform init -input=false > init2.log 2>&1 && ok "init с модулем" || { bad "init2"; tail -10 init2.log; }
terraform plan -out=s2.tfplan -input=false -no-color > plan2.log 2>&1; grep -E "Plan:|has moved" plan2.log
grep -q "0 to destroy" plan2.log && [ "$(grep -c 'has moved to' plan2.log)" -ge 4 ] && ok "moved: 4 перемещения, 0 удалений" || bad "moved"
s=$(date +%s); terraform apply -input=false s2.tfplan > apply2.log 2>&1 && ok "apply VM+ACR $(( $(date +%s)-s )) c" || { bad apply2; tail -30 apply2.log; }
terraform output
IP=$(terraform output -raw vm_public_ip)
for i in $(seq 40); do curl -sf -m 5 http://$IP/ | grep -q "Terraform" && break; sleep 10; done
curl -sf -m 5 http://$IP/ | grep -q "Terraform" && ok "nginx на VM ($((i*10)) c после apply)" || bad "nginx на VM"
ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 azureuser@$IP hostname && ok "ssh на VM" || bad "ssh VM"
ACR=$(terraform output -raw acr_login_server); az acr login -n ${ACR%%.*} >/dev/null 2>&1 && docker tag hello:1.0 $ACR/hello:1.0 && docker push -q $ACR/hello:1.0 >/dev/null && ok "push в ACR из Terraform" || bad "ACR push"
step "5. удалённое состояние"
SA=tfstate$(echo $RANDOM$RANDOM | cut -c1-8)
az storage account create -g $LAB_RESOURCE_GROUP -n $SA --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false -o none && ok "storage $SA" || bad storage
KEY=$(az storage account keys list -g $LAB_RESOURCE_GROUP -n $SA --query [0].value -o tsv)
az storage container create -n tfstate --account-name $SA --account-key "$KEY" -o none && ok container || bad container
sed -e "s/<LAB_RESOURCE_GROUP>/$LAB_RESOURCE_GROUP/" -e "s/<имя учётной записи>/$SA/" "$L/lab4/backend.tf.example" > backend.tf
terraform init -migrate-state -force-copy -input=false > init3.log 2>&1 && ok "migrate-state" || { bad migrate; tail -20 init3.log; }
az storage blob list -c tfstate --account-name $SA --account-key "$KEY" --query "[].name" -o tsv | grep -q lab4.terraform.tfstate && ok "state в blob" || bad "state blob"
rm -f terraform.tfstate terraform.tfstate.backup
terraform plan -detailed-exitcode -input=false > plan3.log 2>&1; e=$?; [ $e = 0 ] && ok "plan после миграции: без изменений" || { bad "plan после миграции rc=$e"; tail -20 plan3.log; }
step "6. дрейф"
VNET=$(terraform state show -no-color module.network.azurerm_virtual_network.this | awk -F'"' '/ name  *=/{print $2; exit}')
az network vnet update -g $LAB_RESOURCE_GROUP -n $VNET --set tags.owner=manual -o none && ok "ручное изменение тега"
terraform plan -detailed-exitcode -input=false -no-color > plan4.log 2>&1; e=$?; [ $e = 2 ] && grep -q owner plan4.log && ok "дрейф обнаружен" || bad "дрейф rc=$e"
terraform apply -auto-approve -input=false > apply4.log 2>&1 && terraform plan -detailed-exitcode -input=false >/dev/null 2>&1 && ok "дрейф устранён" || bad "устранение дрейфа"
step "очистка"
s=$(date +%s); terraform destroy -auto-approve -input=false > destroy.log 2>&1 && ok "destroy $(( $(date +%s)-s )) c" || { bad destroy; tail -20 destroy.log; }
az storage account delete -g $LAB_RESOURCE_GROUP -n $SA --yes && ok "storage удалён"
az resource list -g $LAB_RESOURCE_GROUP -o table
echo "=== ЛР 4: $([ $R = 0 ] && echo ВСЁ OK || echo ЕСТЬ ОШИБКИ), $(( $(date +%s)-t0 )) c"
exit $R
