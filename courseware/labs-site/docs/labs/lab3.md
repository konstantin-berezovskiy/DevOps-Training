# ЛР 3. Автоматизация настройки серверов с помощью Ansible

**Время:** 5 академических часов · **Стенд:** `workstation` (управляющий узел), `node1`, `node2` (управляемые узлы) · **Модуль:** 3. Ansible

## Цели

После выполнения работы вы сможете:

- описать инвентарь с группами и проверить связь с узлами;
- выполнять ad-hoc команды и объяснять идемпотентность модулей;
- писать плейбуки с переменными, шаблонами Jinja2 и обработчиками (handlers);
- проверять изменения заранее (`--check --diff`);
- оформить повторно используемую роль и развернуть с её помощью Docker и eShopOnWeb;
- связать узлы: nginx на `node1` проксирует запросы к приложению на `node2`.

## Схема работы

```text
 workstation (Ansible)
   │ SSH, ключ ~/.ssh/id_ed25519
   ├──► node1  [web]  nginx :80  — стартовая страница
   │                  nginx :8080 — прокси ─────┐
   └──► node2  [app]  Docker: eshop-web :5106 ◄─┘
```

## Задания

| № | Задание | Время |
|---|---|---|
| 0 | Подготовка | 10 мин |
| 1 | Инвентарь и ad-hoc команды | 40 мин |
| 2 | Первый плейбук: базовая настройка узлов | 45 мин |
| 3 | Переменные, шаблоны и обработчики: nginx | 50 мин |
| 4 | Роли: Docker и eShopOnWeb | 60 мин |
| 5 | Очистка и самопроверка | 20 мин |

Эталонное решение лежит в папке курса `labs/lab3`.

---

## Задание 0. Подготовка

Стенд уже создал для вас инвентарь `~/labs/lab3/inventory.ini` и SSH-ключ, которому доверяют узлы.

```bash
cd ~/labs/lab3
cat inventory.ini
ansible --version | head -3
ansible-galaxy collection list | grep -E "community.docker|community.general|ansible.posix"
```

Создайте файл настроек Ansible в рабочей папке. Ansible ищет `ansible.cfg` в текущем каталоге, поэтому запускайте все команды из `~/labs/lab3`.

```ini title="~/labs/lab3/ansible.cfg"
[defaults]
inventory = inventory.ini
host_key_checking = False
interpreter_python = auto_silent
stdout_callback = default
callback_result_format = yaml
retry_files_enabled = False
forks = 10

[ssh_connection]
pipelining = True
```

```bash
ansible all -m ping
```

!!! success "Проверка задания 0"
    Оба узла отвечают `"ping": "pong"` (зелёный `SUCCESS`).

---

## Задание 1. Инвентарь и ad-hoc команды

### 1.1. Группы

Сейчас оба узла в одной группе `web`. Разделите их по ролям: `node1` — веб-сервер, `node2` — сервер приложения. Добавьте родительскую группу `lab`, объединяющую обе.

```ini title="~/labs/lab3/inventory.ini"
[web]
node1 ansible_host=10.10.1.11

[app]
node2 ansible_host=10.10.1.12

[lab:children]
web
app

[all:vars]
ansible_user=student
ansible_ssh_private_key_file=~/.ssh/id_ed25519
```

```bash
ansible-inventory --graph
ansible-inventory --host node2
ansible app --list-hosts
```

### 1.2. Ad-hoc команды

```bash
ansible all -a "uptime"                       # модуль command (по умолчанию)
ansible all -m shell -a "df -h / | tail -1"   # shell: конвейеры и перенаправления
ansible web -m setup -a "filter=ansible_distribution*"
ansible all -m setup -a "filter=ansible_memtotal_mb"
```

`setup` собирает **факты** — сведения об узле, которые потом доступны в плейбуках как переменные (`ansible_facts`).

### 1.3. Изменения и идемпотентность

Установите пакет `tree` на веб-сервер. Ключ `-b` (become) выполняет задачу через `sudo`:

```bash
ansible web -b -m apt -a "name=tree state=present update_cache=true"
ansible web -b -m apt -a "name=tree state=present"
```

Первый запуск выводит жёлтый `CHANGED`, второй — зелёный `SUCCESS` с `"changed": false`: модуль сравнил желаемое состояние с фактическим и ничего не делал. Это **идемпотентность** — главное свойство модулей Ansible.

Сравните с командой оболочки:

```bash
ansible web -a "touch /tmp/marker"     # CHANGED при каждом запуске
ansible web -m file -a "path=/tmp/marker state=touch modification_time=preserve access_time=preserve"
```

!!! tip "Модуль лучше команды"
    `command` и `shell` всегда сообщают об изменении: Ansible не знает, что делает команда. Если для задачи есть модуль (`apt`, `user`, `file`, `copy`, `service`...), используйте его.

!!! success "Проверка задания 1"
    `ansible-inventory --graph` показывает группы `@web`, `@app` и `@lab`; повторная установка `tree` возвращает `"changed": false`.

---

## Задание 2. Первый плейбук: базовая настройка узлов

### 2.1. Переменные группы

Переменные, общие для всех узлов, вынесите в `group_vars/all.yml`. Ansible подхватывает этот файл автоматически.

```yaml title="~/labs/lab3/group_vars/all.yml"
# Переменные для всех узлов
timezone: Europe/Moscow
base_packages:
  - htop
  - curl
  - tree
  - chrony
admin_user: devops
course_name: "DevOps для инженеров. Базовый уровень"
eshop_port: 5106
```

### 2.2. Плейбук

```yaml title="~/labs/lab3/base.yml"
# Задание 2: базовая настройка всех узлов
- name: Базовая настройка узлов
  hosts: lab
  become: true

  tasks:
    - name: Обновить кэш apt (не чаще раза в час)
      ansible.builtin.apt:
        update_cache: true
        cache_valid_time: 3600

    - name: Установить базовые пакеты
      ansible.builtin.apt:
        name: "{{ base_packages }}"
        state: present

    - name: Часовой пояс
      community.general.timezone:
        name: "{{ timezone }}"

    - name: Пользователь администратора
      ansible.builtin.user:
        name: "{{ admin_user }}"
        shell: /bin/bash
        groups: sudo
        append: true

    - name: Ключ SSH для администратора
      ansible.posix.authorized_key:
        user: "{{ admin_user }}"
        key: "{{ lookup('ansible.builtin.file', '~/.ssh/id_ed25519.pub') }}"

    - name: Приветствие при входе (motd)
      ansible.builtin.template:
        src: templates/motd.j2
        dest: /etc/motd
        mode: "0644"
```

### 2.3. Шаблон Jinja2

```bash
mkdir -p templates
```

```jinja title="~/labs/lab3/templates/motd.j2"
==============================================================
 {{ course_name }}
 Узел:   {{ inventory_hostname }} ({{ ansible_facts['default_ipv4']['address'] }})
 Группы: {{ group_names | join(', ') }}
 ОС:     {{ ansible_facts['distribution'] }} {{ ansible_facts['distribution_version'] }}
 Управляется Ansible: ручные изменения будут перезаписаны
==============================================================
```

### 2.4. Запуск

```bash
ansible-playbook base.yml --syntax-check
ansible-playbook base.yml
```

Прочитайте итог `PLAY RECAP`: сколько задач `ok`, `changed`, `failed`. Запустите плейбук ещё раз: теперь `changed=0` на обоих узлах.

```bash
ansible-playbook base.yml
ssh node1 cat /etc/motd
ssh devops@node2 id          # новый пользователь входит по ключу
```

!!! question "Подумайте"
    Почему повторный запуск ничего не меняет, хотя в плейбуке есть `apt update_cache`? Подсказка: параметр `cache_valid_time`.

!!! success "Проверка задания 2"
    Повторный запуск `base.yml` завершается с `changed=0 failed=0`, при входе на узел выводится приветствие с его именем и группами.

---

## Задание 3. Переменные, шаблоны и обработчики: nginx

### 3.1. Переменные группы web

```yaml title="~/labs/lab3/group_vars/web.yml"
# Переменные группы web
nginx_site_title: "Учебный веб-сервер"
nginx_proxy_port: 8080
# В задании 4 включите прокси на eShop: true
eshop_proxy: false
```

### 3.2. Шаблоны страницы и конфигурации

Страница показывает факты узла и список узлов группы `app` — данные другого узла берутся из `hostvars`.

```jinja title="~/labs/lab3/templates/index.html.j2"
<!doctype html>
<html lang="ru">
<head><meta charset="utf-8"><title>{{ nginx_site_title }}</title></head>
<body style="font-family:sans-serif;padding:2em">
  <h1>{{ nginx_site_title }}</h1>
  <p>Узел: <b>{{ inventory_hostname }}</b>, IP {{ ansible_facts['default_ipv4']['address'] }}</p>
  <p>ОС: {{ ansible_facts['distribution'] }} {{ ansible_facts['distribution_version'] }},
     ядер CPU: {{ ansible_facts['processor_vcpus'] }}, ОЗУ: {{ ansible_facts['memtotal_mb'] }} МБ</p>
  <h2>Узлы приложения</h2>
  <ul>
{% for host in groups['app'] %}
    <li>{{ host }} — {{ hostvars[host]['ansible_host'] }}</li>
{% endfor %}
  </ul>
  <p><small>Страница создана Ansible {{ ansible_date_time.date }}</small></p>
</body>
</html>
```

Конфигурация сайта nginx. Блок прокси появится только при `eshop_proxy: true`:

```jinja title="~/labs/lab3/templates/nginx-site.conf.j2"
# Управляется Ansible (templates/nginx-site.conf.j2)
server {
    listen 80 default_server;
    root /var/www/html;
    index index.html;
    location / {
        try_files $uri $uri/ =404;
    }
}
{% if eshop_proxy %}

# Обратный прокси на eShopOnWeb (задание 4)
upstream eshop {
{% for host in groups['app'] %}
    server {{ hostvars[host]['ansible_host'] }}:{{ eshop_port }};
{% endfor %}
}

server {
    listen {{ nginx_proxy_port }};
    location / {
        proxy_pass http://eshop;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }
}
{% endif %}
```

### 3.3. Плейбук с обработчиком

```yaml title="~/labs/lab3/web.yml"
# Задание 3: веб-сервер nginx на группе web
- name: Веб-сервер nginx
  hosts: web
  become: true

  tasks:
    - name: Установить nginx
      ansible.builtin.apt:
        name: nginx
        state: present
        update_cache: true
        cache_valid_time: 3600

    - name: Стартовая страница из шаблона
      ansible.builtin.template:
        src: templates/index.html.j2
        dest: /var/www/html/index.html
        mode: "0644"

    - name: Конфигурация сайта
      ansible.builtin.template:
        src: templates/nginx-site.conf.j2
        dest: /etc/nginx/sites-available/default
        mode: "0644"
      notify: Перезагрузить nginx

    - name: Проверить синтаксис конфигурации nginx
      ansible.builtin.command: nginx -t
      changed_when: false

    - name: Служба nginx запущена и включена
      ansible.builtin.service:
        name: nginx
        state: started
        enabled: true

  handlers:
    - name: Перезагрузить nginx
      ansible.builtin.service:
        name: nginx
        state: reloaded
```

```bash
ansible-playbook web.yml
curl -s node1 | grep -E "<h1>|Узел:"
```

Обратите внимание на строку `RUNNING HANDLER [Перезагрузить nginx]`: обработчик выполнился один раз в конце плея, потому что задача «Конфигурация сайта» сообщила об изменении.

### 3.4. Проверка без изменений: --check --diff

Измените заголовок страницы прямо в командной строке и посмотрите, что **изменилось бы**:

```bash
ansible-playbook web.yml --check --diff -e "nginx_site_title='Новый заголовок'"
curl -s node1 | grep "<h1>"            # заголовок прежний: --check ничего не меняет
```

Переменная из `-e` (extra vars) имеет наивысший приоритет и переопределяет `group_vars`.

!!! success "Проверка задания 3"
    `curl node1` показывает страницу с именем узла и списком узлов `app`; повторный `ansible-playbook web.yml` не вызывает обработчик.

---

## Задание 4. Роли: Docker и eShopOnWeb

### 4.1. Структура роли

```bash
ansible-galaxy role init roles/docker
tree roles/docker
```

Нам понадобятся `tasks/`, `handlers/` и `defaults/`. Остальные каталоги можно удалить.

### 4.2. Роль docker

```yaml title="roles/docker/defaults/main.yml"
# Пользователи, которым разрешено работать с Docker без sudo
docker_users:
  - "{{ ansible_user }}"
```

```yaml title="roles/docker/tasks/main.yml"
- name: Установить Docker Engine и Python SDK для модулей community.docker
  ansible.builtin.apt:
    name:
      - docker.io
      - python3-docker
    state: present
    update_cache: true
    cache_valid_time: 3600

- name: Служба docker запущена и включена
  ansible.builtin.service:
    name: docker
    state: started
    enabled: true

- name: Пользователи в группе docker
  ansible.builtin.user:
    name: "{{ item }}"
    groups: docker
    append: true
  loop: "{{ docker_users }}"

- name: Настройки демона Docker
  ansible.builtin.copy:
    dest: /etc/docker/daemon.json
    content: "{{ {'log-driver': 'json-file', 'log-opts': {'max-size': '10m', 'max-file': '3'}} | to_nice_json }}"
    mode: "0644"
  notify: Перезапустить docker
```

```yaml title="roles/docker/handlers/main.yml"
- name: Перезапустить docker
  ansible.builtin.service:
    name: docker
    state: restarted
```

!!! info "Пакет docker.io"
    Для краткости роль ставит Docker из репозитория Ubuntu. В ЛР 1 Docker ставился из официального репозитория `download.docker.com`: перенести эти шаги в роль (модули `get_url` и `deb822_repository`) — дополнительное задание 1.

### 4.3. Образ приложения для узла

У `node2` нет доступа к образу `eshopweb:1.0`, собранному в ЛР 1. Вместо реестра передадим его архивом:

```bash
mkdir -p files
docker save eshopweb:1.0 | gzip -1 > files/eshopweb.tar.gz
ls -lh files/
```

### 4.4. Роль eshop

```bash
ansible-galaxy role init roles/eshop
```

```yaml title="roles/eshop/defaults/main.yml"
eshop_image: eshopweb
eshop_tag: "1.0"
eshop_archive: "files/{{ eshop_image }}.tar.gz"   # создаётся на workstation командой docker save
eshop_container_port: 8080
eshop_env:
  UseOnlyInMemoryDatabase: "true"
  ASPNETCORE_ENVIRONMENT: Development
```

```yaml title="roles/eshop/tasks/main.yml"
- name: Каталог для образов
  ansible.builtin.file:
    path: /opt/eshop
    state: directory
    mode: "0755"

- name: Скопировать архив образа на узел
  ansible.builtin.copy:
    src: "{{ eshop_archive }}"
    dest: "/opt/eshop/{{ eshop_image }}.tar.gz"
    mode: "0644"
  notify: Загрузить образ в Docker

- name: Загрузить новый образ до запуска контейнера
  ansible.builtin.meta: flush_handlers

- name: Контейнер витрины eShopOnWeb
  community.docker.docker_container:
    name: eshop-web
    image: "{{ eshop_image }}:{{ eshop_tag }}"
    state: started
    restart_policy: unless-stopped
    published_ports:
      - "{{ eshop_port }}:{{ eshop_container_port }}"
    env: "{{ eshop_env }}"

- name: Дождаться, пока приложение начнёт отвечать
  ansible.builtin.uri:
    url: "http://localhost:{{ eshop_port }}/"
    status_code: 200
  register: eshop_page
  retries: 20
  delay: 3
  until: eshop_page.status == 200
```

```yaml title="roles/eshop/handlers/main.yml"
- name: Загрузить образ в Docker
  community.docker.docker_image_load:
    path: "/opt/eshop/{{ eshop_image }}.tar.gz"
```

!!! info "Зачем flush_handlers"
    Обработчики обычно выполняются в конце плея. Здесь образ нужен **до** запуска контейнера, поэтому `meta: flush_handlers` запускает накопленные обработчики сразу. Образ загружается только при изменении архива — повторный запуск плейбука его не трогает.

### 4.5. Общий плейбук

Включите прокси в `group_vars/web.yml`: `eshop_proxy: true`. Затем создайте плейбук, собирающий всё вместе:

```yaml title="~/labs/lab3/site.yml"
# Задание 4: полная конфигурация — базовая настройка, Docker и eShop на app, nginx-прокси на web
- name: Базовая настройка
  ansible.builtin.import_playbook: base.yml

- name: Docker и eShopOnWeb на узлах приложения
  hosts: app
  become: true
  roles:
    - docker
    - eshop

- name: Веб-сервер и прокси
  ansible.builtin.import_playbook: web.yml
```

```bash
ansible-playbook site.yml           # первый запуск 3–5 минут: установка Docker и копирование образа
curl -s -o /dev/null -w "%{http_code}\n" http://node2:5106/    # приложение напрямую
curl -s -o /dev/null -w "%{http_code}\n" http://node1:8080/    # через прокси на node1
ansible-playbook site.yml           # повторно: changed=0
```

### 4.6. Открыть витрину в браузере

Узлы доступны только из сети стенда. Пробросьте порт 8080 `workstation` на прокси `node1` через SSH-туннель:

```bash
ssh -f -N -L 0.0.0.0:8080:localhost:8080 node1
```

Откройте `http://<IP workstation>:8080` — витрина eShopOnWeb, отданная через nginx на `node1` из контейнера на `node2`. Закройте туннель: `pkill -f "8080:localhost:8080"`.

!!! success "Проверка задания 4"
    Оба `curl` возвращают `200`, повторный `ansible-playbook site.yml` завершается с `changed=0` на обоих узлах, витрина открывается в браузере.

---

## Задание 5. Очистка и самопроверка

Посмотрите, что Ansible знает о состоянии контейнера, и остановите приложение:

```bash
ansible app -b -m community.docker.docker_container_info -a "name=eshop-web" | grep -E '"Status"|"Image"'
ansible app -b -m community.docker.docker_container -a "name=eshop-web state=absent"
rm -f files/eshopweb.tar.gz
```

!!! warning "Не удаляйте папку ~/labs/lab3"
    Инвентарь, роли и плейбуки пригодятся в итоговой работе.

### Контрольный список

- [ ] Описываю инвентарь с группами и вложенными группами
- [ ] Понимаю разницу между модулями и `command`/`shell` и что такое идемпотентность
- [ ] Использую `group_vars`, факты и `hostvars` в шаблонах Jinja2
- [ ] Знаю, когда выполняются обработчики и зачем `flush_handlers`
- [ ] Проверяю изменения заранее через `--check --diff`
- [ ] Оформляю задачи в роли с `defaults`, `tasks` и `handlers`
- [ ] Развернул eShopOnWeb на `node2` с прокси на `node1`

## Дополнительные задания

1. **Docker из официального репозитория.** Перепишите роль `docker`, чтобы она ставила `docker-ce` из `download.docker.com` (ключ — `ansible.builtin.get_url`, репозиторий — `ansible.builtin.deb822_repository`), как в ЛР 1.
2. **Ansible Vault.** Зашифруйте пароль базы данных: `ansible-vault encrypt_string 'P@ss' --name db_password > group_vars/app/vault.yml` (переименуйте `group_vars/app.yml` в каталог `group_vars/app/`). Выведите его задачей `debug` и запустите плейбук с `--ask-vault-pass`.
3. **Теги.** Пометьте задачи nginx тегом `web` и выполните только их: `ansible-playbook site.yml --tags web`.
4. **Проверка качества.** Установите `ansible-lint` (`pipx install ansible-lint`) и исправьте найденные замечания.

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| `UNREACHABLE! ... Permission denied (publickey)` | Неверный пользователь или ключ: проверьте `ansible_user` и `ansible_ssh_private_key_file` в инвентаре |
| `[WARNING]: Ansible is being run in a world writable directory ... ignoring ansible.cfg` | Запускайте из `~/labs/lab3`, а не из общей папки с правами 777 |
| `Missing sudo password` | Задача требует `become`, а у пользователя нет беспарольного sudo |
| `Failed to update apt cache` / `Could not resolve 'azure.archive.ubuntu.com'` | Нет выхода в интернет с узла: сообщите преподавателю (NAT стенда). Проверка: `ansible lab -m uri -a "url=https://azure.archive.ubuntu.com/ubuntu/"` |
| `couldn't resolve module/action 'community.docker.docker_container'` | Не установлена коллекция: `ansible-galaxy collection install community.docker` |
| `Could not find or access 'files/eshopweb.tar.gz'` | Архив не создан (шаг 4.3) или плейбук запущен не из `~/labs/lab3` |
| Обработчик не выполнился | Задача с `notify` вернула `ok`, а не `changed`, или плейбук упал раньше конца плея |
| `502 Bad Gateway` на `node1:8080` | Контейнер на `node2` не запущен или ещё стартует: `ssh node2 docker ps` |
