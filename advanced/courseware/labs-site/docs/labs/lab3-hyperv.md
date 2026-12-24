# ЛР 3 (Hyper-V). CI/CD в GitLab: сборка, тестирование и развёртывание

**Время:** 5 академических часов · **Стенд:** локальные VM Hyper-V: `workstation` (GitLab, GitLab Runner), `node1` (staging), `node2` (production) · **Модуль:** 3. CI/CD на примере GitLab CI

!!! info "Локальный стенд"
    Вариант [ЛР 3](lab3.md) для VM Hyper-V на серверах 214 и 223: `workstation` (192.168.56.10), `node1` (.11), `node2` (.12). Azure не нужен. Подключение, адреса и память — на странице [Локальный стенд Hyper-V](../stand-hyperv.md).

## Цели

После выполнения работы вы сможете:

- развернуть GitLab и зарегистрировать раннер с исполнителем Docker;
- описать конвейер в `.gitlab-ci.yml`: стадии, задания, правила, кеш, артефакты, отчёты тестов;
- собирать образ и публиковать его во встроенный реестр контейнеров GitLab;
- развёртывать приложение в окружения staging и production с ручным подтверждением;
- работать через merge request: конвейер для MR, защищённые ветки, правило «конвейер должен пройти»;
- повторно использовать конфигурацию: `extends`, `include`, `parallel:matrix`.

## Схема работы

```text
 Браузер на сервере ──► http://192.168.56.10:8929  GitLab CE (контейнер на workstation)
                                                 │ задания
                                                 ▼
 workstation: gitlab-runner (Docker executor) ── job-контейнеры: python, docker:cli, alpine
     lint → test → build ──► реестр 192.168.56.10:5050/root/catalog:<sha>
                     deploy_staging (SSH) ──► node1: docker run catalog :8000
                     deploy_production (SSH, вручную) ──► node2: docker run catalog :8000
```

## Задания

| № | Задание | Время |
|---|---|---|
| 0 | Запуск GitLab | 15 мин |
| 1 | Проект и репозиторий | 20 мин |
| 2 | Раннер | 20 мин |
| 3 | Первый конвейер | 30 мин |
| 4 | Lint и тесты: кеш, артефакты, отчёты | 35 мин |
| 5 | Сборка образа и реестр | 30 мин |
| 6 | Развёртывание: staging и production | 45 мин |
| 7 | Merge request и защищённая ветка | 25 мин |
| 8 | Повторное использование конфигурации, очистка | 20 мин |

Эталонный конвейер — `~/course/advanced/labs/lab3/solution/.gitlab-ci.yml`.

---

## Задание 0. Запуск GitLab

GitLab CE работает в контейнере на рабочей VM, рядом — контейнер GitLab Runner.

```bash
mkdir -p ~/advanced && cp -r ~/course/advanced/labs/lab3 ~/advanced/
cd ~/advanced/lab3/gitlab
cat compose.yaml
./gitlab-up.sh                # первый запуск 4-6 минут
```

Скрипт выведет адрес, логин `root` и пароль (хранится в `~/.gitlab-root-password`). Откройте GitLab в браузере на сервере 214 / 223: `http://192.168.56.10:8929` и войдите.

Пока GitLab запускается, посмотрите, что происходит внутри:

```bash
docker compose ps
docker compose logs -f gitlab | grep -iE "reconfigure|ready"     # Ctrl+C — выйти
docker stats --no-stream gitlab
```

!!! info "Память"
    GitLab занимает 4-5 ГБ ОЗУ из 12 ГБ рабочей VM. В ЛР 4 и 5 его можно остановить без потери данных: `docker compose stop` в папке `~/advanced/lab3/gitlab`, запуск снова — `docker compose start`.

!!! success "Проверка задания 0"
    Страница входа GitLab открывается в браузере; `docker compose ps` показывает `gitlab ... (healthy)`.

---

## Задание 1. Проект и репозиторий

1. В GitLab: **New project → Create blank project**, имя `catalog`, Visibility: Private, снимите флажок **Initialize repository with a README**.
2. Создайте токен доступа: аватар → **Edit profile → Access tokens → Add new token**, имя `workstation`, области `api`, `write_repository`. Скопируйте токен — он показывается один раз.

Отправьте в GitLab репозиторий из ЛР 1 (или свежую копию приложения):

```bash
cd ~/advanced/catalog 2>/dev/null || { cp -r ~/course/advanced/labs/app ~/advanced/catalog && cd ~/advanced/catalog && git init -b main && git add . && git commit -m "feat: приложение «Каталог»"; }
GL=http://$(hostname -I | awk '{print $1}'):8929
git remote add gitlab $GL/root/catalog.git
git config --global credential.helper store      # сохранить токен в ~/.git-credentials
git push -u gitlab main --tags                   # имя пользователя: root, пароль: токен
```

Обновите страницу проекта — код и история коммитов на месте.

!!! success "Проверка задания 1"
    В GitLab: **Code → Commits** показывает ваши коммиты, **Code → Tags** — `v1.0` (если делали ЛР 1).

---

## Задание 2. Раннер

Раннер (GitLab Runner) забирает задания у GitLab и выполняет их. Исполнитель **docker** запускает каждое задание в отдельном контейнере из указанного образа.

1. В GitLab: **Admin (значок слева внизу) → CI/CD → Runners → New instance runner**.
2. Отметьте **Run untagged jobs**, описание `workstation-docker`, **Create runner**.
3. Скопируйте токен `glrt-...` и зарегистрируйте раннер:

```bash
cd ~/advanced/lab3/gitlab
./gitlab-up.sh register glrt-XXXXXXXXXXXXXXXX
docker exec gitlab-runner cat /etc/gitlab-runner/config.toml
```

В `config.toml` обратите внимание на `executor = "docker"`, `image = "alpine:3.22"` (образ по умолчанию), `volumes` с `docker.sock` (задания сборки управляют Docker рабочей VM) и `pull_policy = ["if-not-present"]`.

!!! success "Проверка задания 2"
    В **Admin → CI/CD → Runners** раннер в статусе **Online** (зелёная точка).

---

## Задание 3. Первый конвейер

Создайте в корне репозитория файл `.gitlab-ci.yml`:

```yaml title="~/advanced/catalog/.gitlab-ci.yml"
stages: [lint, test]

hello:
  stage: lint
  script:
    - echo "Конвейер $CI_PIPELINE_ID, ветка $CI_COMMIT_BRANCH, коммит $CI_COMMIT_SHORT_SHA"
    - cat /etc/os-release | head -2
    - env | grep ^CI_ | sort | head -20

unit:
  stage: test
  image: python:3.12-slim
  script:
    - pip install -q -r requirements-dev.txt
    - pytest -q
```

```bash
git add .gitlab-ci.yml && git commit -m "ci: первый конвейер" && git push
```

В GitLab откройте **Build → Pipelines**, затем задание `hello` и его журнал. Задания одной стадии выполняются параллельно, стадии — последовательно; падение задания останавливает следующие стадии.

Проверьте конфигурацию до отправки: **Build → Pipeline editor → Validate** или через API:

```bash
TOKEN=<ваш токен>
jq -n --rawfile c .gitlab-ci.yml '{content:$c}' | curl -s -H "PRIVATE-TOKEN: $TOKEN" -H "Content-Type: application/json" \
  -X POST $GL/api/v4/projects/root%2Fcatalog/ci/lint -d @- | jq '{valid, errors}'
```

Сломайте тест (например, `assert r.status_code == 201` в `test_health`), отправьте и убедитесь, что конвейер красный, а затем верните.

!!! success "Проверка задания 3"
    Конвейер из двух стадий завершился успешно; в журнале `hello` видны переменные `CI_*`.

---

## Задание 4. Lint и тесты: кеш, артефакты, отчёты

Замените содержимое `.gitlab-ci.yml`:

```yaml title="~/advanced/catalog/.gitlab-ci.yml"
stages: [lint, test]

variables:
  PIP_CACHE_DIR: $CI_PROJECT_DIR/.cache/pip

default:
  image: python:3.12-slim
  interruptible: true            # новый коммит отменяет устаревший конвейер

.pip-cache:                      # скрытое задание (с точки) — шаблон для extends
  cache:
    key:
      files: [requirements-dev.txt]   # кеш обновляется при изменении зависимостей
    paths: [.cache/pip]

lint:
  stage: lint
  extends: .pip-cache
  script:
    - pip install -q ruff==0.15.*
    - ruff check .

test:
  stage: test
  extends: .pip-cache
  script:
    - pip install -q -r requirements-dev.txt
    - pytest -q --junitxml=report.xml
  artifacts:
    when: always                 # отчёт нужен и при падении тестов
    reports:
      junit: report.xml
    expire_in: 1 week
```

```bash
git commit -am "ci: lint, тесты, кеш и отчёт JUnit" && git push
```

Посмотрите:

- вкладку **Tests** конвейера — результаты каждого теста из `report.xml`;
- в журнале задания `test` строки `Restoring cache` / `Saving cache` — второй запуск ставит зависимости быстрее (сравните время заданий двух конвейеров: **Build → Jobs**);
- **Build → Artifacts**.

!!! success "Проверка задания 4"
    Вкладка **Tests** показывает 5 тестов, все успешны.

---

## Задание 5. Сборка образа и реестр

Добавьте стадию `build` и задание:

```yaml
stages: [lint, test, build]

variables:
  PIP_CACHE_DIR: $CI_PROJECT_DIR/.cache/pip
  IMAGE: $CI_REGISTRY_IMAGE:$CI_COMMIT_SHORT_SHA

build:
  stage: build
  image: docker:29-cli
  before_script:
    - echo "$CI_REGISTRY_PASSWORD" | docker login -u "$CI_REGISTRY_USER" --password-stdin "$CI_REGISTRY"
  script:
    - docker build --build-arg APP_VERSION="$CI_COMMIT_SHORT_SHA" -t "$IMAGE" .
    - docker push "$IMAGE"
    - |
      if [ "$CI_COMMIT_BRANCH" = "$CI_DEFAULT_BRANCH" ]; then
        docker tag "$IMAGE" "$CI_REGISTRY_IMAGE:latest" && docker push "$CI_REGISTRY_IMAGE:latest"
      fi
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
```

```bash
git commit -am "ci: сборка образа и публикация в реестр" && git push
```

- `CI_REGISTRY`, `CI_REGISTRY_IMAGE`, `CI_REGISTRY_USER`, `CI_REGISTRY_PASSWORD` GitLab задаёт сам; пароль — временный токен задания.
- Задание управляет Docker рабочей VM через смонтированный `docker.sock`, поэтому образ появляется и в `docker images` на workstation. Это просто и быстро, но даёт заданиям полный доступ к Docker хоста — в общих раннерах вместо этого используют Docker-in-Docker, Kaniko или Buildah.

Откройте **Deploy → Container registry** — там образ с тегами `<sha>` и `latest`.

```bash
docker images | grep 5050
```

!!! success "Проверка задания 5"
    В реестре проекта есть образ `catalog` с тегом, равным короткому хешу последнего коммита.

---

## Задание 6. Развёртывание: staging и production

### 6.1. Ключ SSH как переменная CI/CD

Задания развёртывания заходят на узлы по SSH ключом рабочей VM (узлы ему доверяют). Секреты не хранят в репозитории — только в переменных CI/CD.

```bash
cat ~/.ssh/id_ed25519
```

**Settings → CI/CD → Variables → Add variable**: Type **File**, Key `SSH_PRIVATE_KEY`, Value — содержимое ключа целиком, **включая последнюю пустую строку** после `-----END OPENSSH PRIVATE KEY-----`. Visibility: Visible (маскировать многострочные значения GitLab не умеет), флажок **Protect variable** — оставьте (переменная доступна только защищённым веткам, например `main`).

### 6.2. Скрипт развёртывания и задания

Скопируйте скрипт, который выполняется на узле:

```bash
cp ~/course/advanced/labs/lab3/solution/deploy.sh ~/advanced/catalog/
cat ~/advanced/catalog/deploy.sh
```

Добавьте в `.gitlab-ci.yml` стадии и задания (полный файл — в эталонном решении):

```yaml
stages: [lint, test, build, deploy, verify, production]

variables:
  PIP_CACHE_DIR: $CI_PROJECT_DIR/.cache/pip
  IMAGE: $CI_REGISTRY_IMAGE:$CI_COMMIT_SHORT_SHA
  STAGING_HOST: 192.168.56.11
  PRODUCTION_HOST: 192.168.56.12

.deploy:
  stage: deploy
  image: alpine:3.22
  interruptible: false
  before_script:
    - apk add -q --no-cache openssh-client
    - chmod 600 "$SSH_PRIVATE_KEY"          # переменная типа File — это путь к временному файлу
  script:
    - >
      ssh -i "$SSH_PRIVATE_KEY" -o StrictHostKeyChecking=accept-new student@"$DEPLOY_HOST"
      "IMAGE=$IMAGE APP_ENV=$CI_ENVIRONMENT_NAME REGISTRY=$CI_REGISTRY REG_USER=$CI_REGISTRY_USER REG_PASSWORD=$CI_REGISTRY_PASSWORD sh -s"
      < deploy.sh
  resource_group: $CI_ENVIRONMENT_NAME      # одно развёртывание в окружение за раз

deploy_staging:
  extends: .deploy
  variables: { DEPLOY_HOST: $STAGING_HOST }
  environment: { name: staging, url: "http://$STAGING_HOST:8000" }
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH

smoke_staging:
  stage: verify
  image: alpine:3.22
  needs: [deploy_staging]
  script:
    - for i in $(seq 1 10); do wget -qO- "http://$STAGING_HOST:8000/health" && exit 0; sleep 3; done; exit 1
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH

deploy_production:
  extends: .deploy
  stage: production
  needs: [smoke_staging]
  variables: { DEPLOY_HOST: $PRODUCTION_HOST }
  environment: { name: production, url: "http://$PRODUCTION_HOST:8000" }
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
      when: manual                          # в production — только по кнопке
```

```bash
git add deploy.sh && git commit -am "ci: развёртывание в staging и production" && git push
```

Конвейер дойдёт до `deploy_production` и остановится в статусе **manual**. Проверьте staging:

```bash
curl -s 192.168.56.11:8000/health; echo
ssh node1 docker ps
```

Нажмите **▶ (Run)** у `deploy_production`, затем:

```bash
curl -s 192.168.56.12:8000/health; echo
```

### 6.3. Окружения и откат

Откройте **Operate → Environments**: у каждого окружения видно, какой коммит развёрнут, и есть ссылка на приложение. Сделайте видимое изменение (например, `APP_COLOR` по умолчанию `"teal"` в `app.py`), отправьте его и разверните в production. Затем откатите production: **Environments → production → Rollback environment** у предыдущего развёртывания — GitLab повторит старое задание с прежним образом.

!!! success "Проверка задания 6"
    `curl 192.168.56.11:8000/health` возвращает `"env":"staging"`, `curl 192.168.56.12:8000/health` — `"env":"production"` и версию (короткий хеш) нужного коммита.

---

## Задание 7. Merge request и защищённая ветка

1. **Settings → Repository → Protected branches**: для `main` — Allowed to push: **No one**, Allowed to merge: **Maintainers**. Теперь в `main` попадают только слияния MR.
2. **Settings → Merge requests**: отметьте **Pipelines must succeed** и сохраните.
3. Добавьте в начало `.gitlab-ci.yml` правила `workflow`, чтобы для ветки с открытым MR не запускались два конвейера:

```yaml
workflow:
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
    - if: $CI_COMMIT_BRANCH && $CI_OPEN_MERGE_REQUESTS
      when: never
    - if: $CI_COMMIT_BRANCH
```

Изменение до защиты ветки отправьте прямо в `main` (или через MR — так правильнее). Затем:

```bash
git switch -c feature/price-filter
```

Добавьте в `app.py` фильтр по максимальной цене в `list_items` (`max_price = request.args.get("max_price", type=int)`) и тест к нему, затем:

```bash
git commit -am "feat(api): фильтр по цене" && git push -u gitlab feature/price-filter \
  -o merge_request.create -o merge_request.target=main -o merge_request.title="Фильтр по цене"
```

Параметры `-o` создают MR сразу при push. В MR посмотрите конвейер (без заданий развёртывания — их правила срабатывают только в `main`), вкладку **Changes**, оставьте комментарий к строке. Попробуйте сделать push прямо в `main` — он будет отклонён. Слейте MR кнопкой **Merge** и проследите конвейер `main` до staging.

!!! success "Проверка задания 7"
    MR слит после успешного конвейера; `git push gitlab main` из локального `main` отклоняется: `You are not allowed to push code to protected branches`.

---

## Задание 8. Повторное использование конфигурации, очистка

### 8.1. include и шаблоны

Вынесите шаблон `.deploy` в отдельный файл `ci/deploy.yml` и подключите:

```yaml
include:
  - local: ci/deploy.yml
```

GitLab также подключает файлы из других проектов (`include: project:`), по URL (`remote:`) и готовые шаблоны (`template: Jobs/SAST.gitlab-ci.yml` — анализ безопасности кода).

### 8.2. Матрица

Проверьте приложение на нескольких версиях Python одним описанием:

```yaml
test:
  stage: test
  image: python:$PY-slim
  parallel:
    matrix:
      - PY: ["3.12", "3.13", "3.14"]
  script:
    - pip install -q -r requirements-dev.txt
    - pytest -q
```

### 8.3. Очистка

```bash
ssh node1 docker rm -f catalog; ssh node2 docker rm -f catalog     # по желанию: в ЛР 4 приложение на узлах пригодится
cd ~/advanced/lab3/gitlab && docker compose stop                  # данные GitLab сохраняются
```

## Дополнительные задания

1. Запуск по расписанию: **Build → Pipeline schedules** — ночной конвейер, задание с `rules: - if: $CI_PIPELINE_SOURCE == "schedule"`.
2. Выпуск по метке: при `git push --tags` с меткой `v*` собирать образ с тегом метки (`$CI_COMMIT_TAG`) и создавать релиз ключевым словом `release:` (образ `registry.gitlab.com/gitlab-org/release-cli`).
3. Развёртывание в Kubernetes из конвейера: задание с образом `alpine/k8s` и переменной `KUBECONFIG` типа File (после ЛР 5).
4. Сравните с GitHub Actions: перепишите конвейер в `.github/workflows/ci.yml`. Какие понятия совпадают (job, step, runner, environment), какие нет?

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| Конвейер `failed` без заданий, `yaml invalid` | Ошибка в `.gitlab-ci.yml`: **Pipeline editor → Validate**; частая — `needs` ссылается на задание более поздней стадии |
| Задания висят в `pending` | Раннер не зарегистрирован или offline: `docker exec gitlab-runner gitlab-runner list`, `docker logs gitlab-runner` |
| `ModuleNotFoundError: No module named 'app'` в pytest | Нет `pyproject.toml` с `pythonpath = ["."]` (он есть в приложении курса) |
| `Load key ...: error in libcrypto` | В переменной `SSH_PRIVATE_KEY` нет перевода строки в конце или ключ вставлен не целиком |
| `SSH_PRIVATE_KEY: unbound` / пустая переменная в ветке | Переменная защищённая, а ветка — нет. Развёртывание запускается только из `main` |
| `http: server gave HTTP response to HTTPS client` | Docker не доверяет реестру по HTTP: на стенде это настроено для `192.168.56.10:5050` (`/etc/docker/daemon.json`) |
| GitLab отвечает 502 | Ещё запускается (до 5 минут) или не хватает памяти: `free -h`, остановите ELK/Minikube |
