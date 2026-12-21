"""Модуль 3. Непрерывная интеграция и доставка в GitLab CI — слайды. Запуск:
python module3.py <шаблон AZ-401 .pptx> <выходной .pptx>
"""
from _common import new_deck, save

d = new_deck("Модуль 3. GitLab CI/CD")

d.title("Модуль 3. Непрерывная интеграция и доставка",
        "Конвейеры GitLab CI/CD",
        notes="GitLab CE развёрнут в Docker на каждой рабочей VM: свой экземпляр, свой Runner, свой реестр образов. "
              "Перед модулем убедитесь, что GitLab у всех поднят (запуск занимает 3-5 минут).")

d.objectives("Цели модуля", "После изучения модуля вы сможете:", [
    "Объяснить устройство GitLab CI/CD: конвейер, этапы, задания, Runner",
    "Писать .gitlab-ci.yml с правилами, кешем, артефактами и needs",
    "Собирать образ Docker и публиковать его в реестре GitLab",
    "Развёртывать приложение в staging и production с ручным подтверждением",
    "Хранить секреты в переменных CI/CD и разбирать сбои конвейера",
])

d.table("План модуля", "8 академических часов: 3 теории + 5 практики", ["Блок", "Содержание", "Время"], [
    ["1. Концепции CI/CD", "Конвейер как код, принципы, GitLab и альтернативы", "25 мин"],
    ["2. Устройство GitLab CI", "Runner и исполнители, этапы, задания, переменные", "40 мин"],
    ["3. Сборка и тесты", "Кеш, артефакты, отчёты JUnit, Docker в конвейере, реестр", "45 мин"],
    ["4. Развёртывание", "Окружения, ручные задания, resource_group, откат, безопасность", "25 мин"],
    ["ЛР 3", "Конвейер «Каталога»: lint → test → build → staging → production", "5 ак. ч."],
], col_w=[3.3, 6.75, 2.0])

d.section("Концепции CI/CD", None)

d.cards("Принципы конвейера", None, [
    ("Конвейер как код", ".gitlab-ci.yml в репозитории: ревью, история, ветки"),
    ("Быстрая обратная связь", "Дешёвые проверки — первыми, медленные — потом"),
    ("Один артефакт", "Собрали образ один раз — продвигаем его по окружениям"),
    ("Воспроизводимость", "Задания в чистых контейнерах, версии зафиксированы"),
    ("Безопасность", "Секреты в переменных, защищённые ветки, минимум прав"),
    ("Прозрачность", "Кто, что и когда выкатил — видно в окружениях"),
], numbered=True)

d.table("Системы CI/CD", None, ["Система", "Особенности"], [
    ["GitLab CI/CD", "Встроен в GitLab, YAML, свои Runner, реестр и окружения из коробки"],
    ["GitHub Actions", "Маркетплейс действий, YAML, облачные и свои runners"],
    ["Jenkins", "Самый гибкий, Groovy (Jenkinsfile), тысячи плагинов, нужен уход"],
    ["Azure Pipelines", "YAML, интеграция с Azure, шаблоны и окружения"],
    ["Argo CD, Flux", "GitOps: кластер Kubernetes сам подтягивает состояние из Git"],
], col_w=[3.2, 8.85])

d.section("Устройство GitLab CI", None)

d.stack("Архитектура", "GitLab раздаёт задания, Runner их выполняет",
    ("GitLab", ["Веб-интерфейс и API", "Репозитории, MR", "Планировщик конвейеров", "Реестр контейнеров :5050"], [0, 0, 1, 2]),
    ("GitLab Runner", ["Опрашивает GitLab по токену", "Исполнитель: docker, shell, kubernetes", ["Задание", "Задание"], "Docker Engine рабочей VM"], [1, 2, 3, 4]),
    notes="Runner сам ходит в GitLab (pull), поэтому ему не нужен входящий доступ. Регистрация — токеном glrt- из интерфейса или API.")

d.code(".gitlab-ci.yml: основа", None, """stages: [lint, test, build, deploy, verify, production]

variables:
  IMAGE: $CI_REGISTRY_IMAGE:$CI_COMMIT_SHORT_SHA

lint:
  stage: lint
  image: python:3.12-slim
  script:
    - pip install ruff
    - ruff check .

test:
  stage: test
  image: python:3.12-slim
  script:
    - pip install -r requirements-dev.txt
    - pytest --junitxml=report.xml
  artifacts:
    reports: { junit: report.xml }""", side=[
    "stages — порядок этапов",
    "Задания одного этапа идут параллельно",
    "image — контейнер для задания",
    "Предопределённые переменные CI_*",
    "Отчёт JUnit виден во вкладке Tests и в MR",
])

d.table("Когда запускается задание", "rules и workflow", ["Конструкция", "Пример"], [
    ["rules: if", "if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH"],
    ["rules: changes", "changes: [app/**/*, Dockerfile]"],
    ["when", "on_success (по умолчанию), manual, always, never, delayed"],
    ["workflow: rules", "Нужен ли конвейер вообще: MR, ветка, тег"],
    ["needs", "Граф зависимостей (DAG) вместо ожидания всего этапа"],
    ["allow_failure", "Задание может упасть, конвейер продолжится"],
], col_w=[3.2, 8.85], notes="Классическая ловушка — дубли конвейеров для ветки и MR. В решении ЛР 3 workflow:rules исключает дубли.")

d.two_col("Кеш и артефакты", "Похожи, но для разного",
    ("cache", ["Ускорение: зависимости pip, npm, maven", "Между конвейерами", "Может отсутствовать — задание должно работать без него", "key: $CI_COMMIT_REF_SLUG или файл lock"]),
    ("artifacts", ["Результат задания: отчёты, пакеты, бинарники", "Передаются следующим заданиям", "Скачиваются в интерфейсе", "expire_in — срок хранения"]),
)

d.table("Переменные CI/CD", "Settings → CI/CD → Variables", ["Свойство", "Значение"], [
    ["Masked", "Значение скрыто в журнале задания"],
    ["Protected", "Доступна только в защищённых ветках и тегах"],
    ["Type: File", "Содержимое — во временном файле, переменная — путь к нему (ключи SSH, kubeconfig)"],
    ["Environment scope", "Разные значения для staging и production"],
    ["Предопределённые", "CI_REGISTRY, CI_REGISTRY_USER, CI_JOB_TOKEN, CI_COMMIT_SHA..."],
], col_w=[3.2, 8.85], notes="Секреты никогда не пишем в .gitlab-ci.yml. CI_JOB_TOKEN живёт только во время задания — им логинимся в реестр.")

d.section("Сборка и публикация образа", None)

d.code("Сборка образа в конвейере", None, """build:
  stage: build
  image: docker:29-cli
  script:
    - echo "$CI_REGISTRY_PASSWORD" |
        docker login -u "$CI_REGISTRY_USER" --password-stdin $CI_REGISTRY
    - docker build --build-arg APP_VERSION=$CI_COMMIT_SHORT_SHA -t $IMAGE .
    - docker push $IMAGE
    - |
      if [ "$CI_COMMIT_BRANCH" = "$CI_DEFAULT_BRANCH" ]; then
        docker tag $IMAGE $CI_REGISTRY_IMAGE:latest
        docker push $CI_REGISTRY_IMAGE:latest
      fi""", side=[
    "Runner пробрасывает docker.sock — сборка на Docker хоста",
    "Альтернативы: Docker-in-Docker (privileged), Kaniko, Buildah",
    "Тег = SHA коммита: однозначная связь образа и кода",
    "Реестр GitLab — Deploy → Container registry",
])

d.section("Развёртывание", "Окружения и подтверждения")

d.code("Развёртывание в окружения", None, """.deploy:
  image: alpine:3.22
  before_script:
    - apk add --no-cache openssh-client
    - chmod 600 "$SSH_PRIVATE_KEY"
  script:
    - ssh -i "$SSH_PRIVATE_KEY" -o StrictHostKeyChecking=accept-new
        student@$HOST "IMAGE=$IMAGE ... bash -s" < deploy.sh
  resource_group: $CI_ENVIRONMENT_NAME

deploy_staging:
  extends: .deploy
  stage: deploy
  variables: { HOST: $STAGING_HOST }
  environment: { name: staging, url: http://$STAGING_HOST:8000 }

deploy_production:
  extends: .deploy
  stage: production
  needs: [smoke_staging]
  variables: { HOST: $PRODUCTION_HOST }
  environment: { name: production }
  when: manual""", side=[
    "extends — общий шаблон с точкой",
    "environment — история выкаток в Operate → Environments",
    "resource_group — одна выкатка за раз",
    "when: manual — Continuous Delivery",
], size=11)

d.process("Конвейер ЛР 3", "Каждый push в main", [
    ("lint", "ruff"),
    ("test", "pytest + отчёт"),
    ("build", "Образ в реестр"),
    ("staging", "node1:8000 + smoke"),
    ("production", "node2:8000 по кнопке"),
], caption="Откат — Re-deploy предыдущей выкатки в Environments или повтор задания старого конвейера")

d.table("Разбор сбоев", "Журнал задания — первое место", ["Симптом", "Причина"], [
    ["Конвейер не запустился", "Ошибка YAML (CI Lint), workflow:rules, нет Runner с нужными тегами"],
    ["Задание висит в pending", "Runner не зарегистрирован, offline или занят"],
    ["docker: permission denied", "Нет docker.sock в конфигурации Runner"],
    ["error in libcrypto (ssh)", "Ключ в переменной без завершающего перевода строки"],
    ["unauthorized в реестре", "Нет docker login с CI_REGISTRY_USER / CI_JOB_TOKEN"],
], col_w=[3.8, 8.25])

d.process("ЛР 3: что предстоит сделать", "5 академических часов", [
    ("GitLab", "Вход, проект, Runner"),
    ("CI", "lint и test, отчёты"),
    ("Образ", "Сборка и реестр"),
    ("CD", "staging, smoke, production"),
    ("Сбои", "Ошибка в тесте, откат"),
], caption="Пароль root — в файле ~/.gitlab-root-password на рабочей VM",
   notes="GitLab потребляет 4-5 ГБ: перед ЛР 4 остановите его (docker compose stop).")

d.quiz("Проверка знаний (1/3)", "Чем cache отличается от artifacts?", [
    "Ничем, это синонимы",
    "cache ускоряет конвейеры и может отсутствовать, artifacts передают результаты заданий",
    "artifacts хранятся только на Runner",
    "cache доступен только в ручных заданиях",
], notes="Правильный ответ: Б.")

d.quiz("Проверка знаний (2/3)", "Как сделать, чтобы выкатка в production шла только по кнопке?", [
    "allow_failure: true",
    "stage: production",
    "when: manual",
    "resource_group: production",
], notes="Правильный ответ: В.")

d.quiz("Проверка знаний (3/3)", "Где хранить закрытый ключ SSH для развёртывания?", [
    "В .gitlab-ci.yml",
    "В репозитории рядом с deploy.sh",
    "В переменной CI/CD типа File, protected и masked",
    "В имени ветки",
], notes="Правильный ответ: В.")

d.cards("Итоги модуля", None, [
    ("Устройство", "GitLab, Runner, исполнители, этапы, задания"),
    ("Сборка", "Кеш, артефакты, отчёты, образ в реестре"),
    ("Доставка", "Окружения, ручное подтверждение, resource_group"),
    ("Эксплуатация", "Переменные и секреты, разбор сбоев, откат"),
], numbered=True, notes="Следующий модуль: мониторинг — увидим, как ведёт себя выкаченное приложение.")

save(d)
