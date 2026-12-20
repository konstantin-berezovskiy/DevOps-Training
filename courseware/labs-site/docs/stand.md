# Стенд и подключение

## Состав стенда

| Машина | Назначение | Адрес |
|---|---|---|
| `workstation` | Ваше рабочее место: Docker, Minikube, kubectl, Ansible, Terraform, Azure CLI | выдаёт преподаватель |
| `node1`, `node2` | Управляемые узлы для ЛР 3 (Ansible) | `node1`, `node2` (имена работают с `workstation`) |

## Подключение

Ваше рабочее место — сервер учебного центра (RDP, пользователь «Администратор»). На нём уже установлены VS Code, Git и все нужные расширения, а SSH-ключ для входа на стенд настроен.

=== "VS Code (рекомендуется)"

    1. На рабочем столе откройте ярлык **DevOps — практика (devops-sNN)**. VS Code подключится к рабочей VM стенда по SSH и откроет папку `~/labs`.
    2. Терминал: меню **Терминал → Создать терминал** (`Ctrl+``). Он работает на стенде: там Docker, kubectl, Minikube, Ansible, Terraform.
    3. Описания лабораторных открывайте ярлыком **DevOps — материалы курса** (папка «Лабораторные работы (описания)», просмотр Markdown — `Ctrl+Shift+V`) или из PDF в `courseware/labs-site/pdf`.

    При первом подключении VS Code ставит на стенд свой серверный компонент, это занимает 1–2 минуты.

=== "Терминал (SSH)"

    ```powershell
    ssh devops-s01          # имя своего стенда, адрес и ключ уже прописаны в ~/.ssh/config
    ```

=== "PowerShell Remoting"

    ```powershell
    pwsh
    Enter-PSSession -HostName devops-s01      # PowerShell 7 на стенде, вход по тому же ключу
    ```

=== "Резервный стенд (Hyper-V на этом сервере)"

    ```powershell
    ssh local-ws            # workstation 192.168.56.10 на этом же сервере
    ```
## Проверка стенда

```bash
cat /var/lib/devops-course-ready     # READY
docker run --rm hello-world
kubectl version --client && minikube version --short
ansible --version | head -1 && terraform version | head -1
```

!!! success "Проверка"
    Все команды выполнились без ошибок, `hello-world` напечатал *Hello from Docker!*.

!!! failure "permission denied while trying to connect to the Docker daemon socket"
    Вы не в группе `docker` или не перелогинились после установки. Выйдите (`exit`) и подключитесь заново.
