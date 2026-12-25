"""Итоговая работа: задание, условия, порядок выполнения — слайды. Запуск:
python final.py <шаблон AZ-401 .pptx> <выходной .pptx>
"""
import os

from pptx.enum.text import MSO_ANCHOR, PP_ALIGN
from pptx.util import Inches

from _common import new_deck, save
from deck import ACCENTS, DARK, MUTED, TINTS, WHITE

d = new_deck("Итоговая работа")
IMG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "img")


def node(s, x, y, w, h, head, body, k):
    """Блок схемы: заголовок и подпись."""
    d.box(s, Inches(x), Inches(y), Inches(w), Inches(h), TINTS[k], radius=0.08)
    d.text(s, Inches(x + 0.1), Inches(y), Inches(w - 0.2), Inches(h),
           [(head, {"bold": True, "size": 15, "color": ACCENTS[k]})] + ([(body, {"size": 12})] if body else []),
           align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE, spacing=2)


def arrow(s, x, y, w=0.4):
    d.arrow(s, Inches(x), Inches(y), Inches(w), Inches(0.26))


d.title("Итоговая работа. Магазин: от кода до production", "Задание, условия и порядок выполнения")

d.cards("Задание", "Вы получаете исходный код «Магазина» и серверы без кластера", [
    ("Развернуть", "Собрать образы, описать инфраструктуру кодом, создать кластер Kubernetes и установить «Магазин»"),
    ("Выпускать", "Настроить конвейер GitLab: проверка, сборка, staging и production по кнопке"),
    ("Наблюдать", "Подключить Prometheus и Grafana, получить оповещение о сбое, найти причину и откатить версию"),
    ("Доказать", "Решить четыре задания без подсказок, установить «Итоговый тест» и пройти его"),
], numbered=True)

# ---------- приложение ----------
s = d._content("Приложение «Магазин»", "Пять компонентов: три контейнера приложения и два хранилища")
node(s, 0.64, 3.1, 1.7, 1.1, "Браузер", "покупатель", 4)
node(s, 2.94, 3.1, 2.2, 1.1, "web", "nginx: страница, пересылка /api", 0)
node(s, 5.74, 3.1, 2.2, 1.1, "api", "Flask: товары, заказы, метрики", 1)
node(s, 8.74, 2.0, 3.95, 1.0, "PostgreSQL", "товары и заказы, данные на томе", 2)
node(s, 8.74, 3.3, 3.95, 1.0, "Redis", "очередь заказов", 3)
node(s, 8.74, 4.6, 3.95, 1.0, "worker", "берёт заказ из очереди и выполняет его", 1)
arrow(s, 2.44, 3.52); arrow(s, 5.24, 3.52)
for y, rot in ((2.75, -35), (3.75, 10)):
    a = d.arrow(s, Inches(8.03), Inches(y), Inches(0.6), Inches(0.26)); a.rotation = rot
a = d.arrow(s, Inches(10.55), Inches(4.34), Inches(0.26), Inches(0.24)); a.rotation = 90
d._desc_band(s)

# ---------- целевая схема ----------
s = d._content("Что получится в итоге", "Путь изменения от git push до production и мониторинг")
x = 0.64
for i, (h, b, k) in enumerate([("git push", "ваш коммит", 4), ("check", "линтер, чарт, тесты", 0), ("build", "образы в реестр", 0),
                               ("staging", "установка Helm", 0), ("verify", "проверка staging", 0), ("production", "по кнопке", 2)]):
    node(s, x, 2.0, 1.65, 0.95, h, b, k)
    if i < 5:
        arrow(s, x + 1.69, 2.35, 0.35)
    x += 2.08
d.box(s, Inches(3.15), Inches(3.3), Inches(6.35), Inches(2.3), WHITE, line=ACCENTS[1], radius=0.04)
d.text(s, Inches(3.35), Inches(3.38), Inches(6), Inches(0.35), "Кластер Kubernetes: node1 и node2, Ansible + kubeadm", size=14, bold=True, color=ACCENTS[1])
for i, (h, b) in enumerate([("shop-production", "порт 8000"), ("shop-staging", "порт 8001"), ("quiz", "порт 8002")]):
    node(s, 3.35 + 2.02 * i, 3.95, 1.9, 1.4, h, b, 1)
node(s, 0.64, 3.95, 1.95, 1.4, "Шлюз", "nginx, создан Terraform или OpenTofu", 0)
arrow(s, 2.68, 4.52)
node(s, 10.1, 3.3, 2.59, 1.05, "Prometheus", "метрики узлов и подов", 3)
node(s, 10.1, 4.55, 2.59, 1.05, "Grafana", "дашборд; оповещения — Alertmanager", 3)
a = arrow(s, 9.6, 3.7)
s.shapes[-1].rotation = 180
d._desc_band(s)

d.table("Два варианта стенда", "Задания и баллы одинаковые, отличается инфраструктура", ["", "Azure", "Hyper-V (серверы 214 и 223)"], [
    ["Описание", "labs/final.md", "labs/final-hyperv.md"],
    ["Серверы", "workstation, node1, node2 в Azure", "workstation 192.168.56.10, node1 .11, node2 .12"],
    ["Инструмент этапа 2", "Terraform", "OpenTofu"],
    ["Что создаёт код", "Сеть и NSG в песочнице, шлюз, инвентарь", "Шлюз и инвентарь"],
    ["Состояние", "Azure Storage", "PostgreSQL в контейнере"],
    ["Подготовка узлов", "Не требуется", "Проверить 2 vCPU у node1 и node2"],
], col_w=[2.5, 4.55, 5.0])

d.section("Условия", "Время, баллы, зачёт")

d.cards("Условия выполнения", "Что важно знать до начала", [
    ("Время", "8 академических часов, 360 минут. Этапы идут по порядку: каждый опирается на предыдущий"),
    ("Баллы", "100 баллов: 80 за пошаговые этапы 1-8 и 20 за самостоятельные задания"),
    ("Зачёт", "От 70 баллов по скрипту final‑check.sh. Итоговый тест: отдельно, от 70 % верных ответов"),
    ("Проверка", "Запускайте скрипт после каждого этапа, попытки не ограничены. При ошибке он называет причину"),
    ("Подсказки", "На этапах 1-8 есть команды и ожидаемый результат, на этапе 9 только условие"),
    ("Пароли", "Не попадают в Git: токены вводятся в терминале, пароль базы создаёт чарт"),
])

s = d.table("Этапы, время и баллы", "Зачёт от 70 баллов", ["№", "Этап", "Темы курса", "Время", "Баллы"], [
    ["0", "Подготовка", "—", "20 мин", "—"],
    ["1", "Образы и Compose", "Docker", "35 мин", "8"],
    ["2", "Инфраструктура как код", "Terraform или OpenTofu", "35 мин", "10"],
    ["3", "Кластер Kubernetes", "Ansible, kubeadm", "35 мин", "12"],
    ["4", "Первый выпуск в production", "Helm, Kubernetes", "35 мин", "8"],
    ["5", "Конвейер", "GitLab CI/CD", "50 мин", "14"],
    ["6", "Мониторинг", "Prometheus, Grafana", "30 мин", "10"],
    ["7", "Сбой, поиск причины и откат", "Prometheus, Helm, Git", "25 мин", "8"],
    ["8", "Приложение «Итоговый тест»", "Kubernetes, Kustomize", "30 мин", "10"],
    ["9", "Самостоятельные задания", "IaC, Helm, Kubernetes, Prometheus", "65 мин", "20"],
    ["", "Всего", "", "360 мин", "100"],
], col_w=[0.7, 4.4, 4.35, 1.4, 1.2])
tbl = next(sh for sh in s.shapes if sh.has_table).table
for r in tbl.rows:
    r.height = Inches(0.4)
for c in range(5):
    tbl.cell(11, c).fill.fore_color.rgb = TINTS[4]
    tbl.cell(11, c).text_frame.paragraphs[0].runs[0].font.bold = True

d.section("Порядок выполнения", "Этапы 0-9")

d.bullets("Этап 0. Подготовка", "20 минут", [
    "Остановить контейнеры и Minikube предыдущих работ: их данные сохранятся",
    "Скопировать файлы работы в ~/final и загрузить переменные",
    "Hyper-V: проверить, что у node1 и node2 по 2 vCPU",
    "Удалить кластер из ЛР 5, если он есть. Всё, что в нём работает, будет потеряно",
], visual=("code", """cp -r ~/course/advanced/labs/final \\
      ~/final
cd ~/final

# в каждом новом терминале
source ~/final/env.sh"""))

d.bullets("Этап 1. Docker: образы и Compose", "35 минут, 8 баллов", [
    "Изучить Dockerfile и compose.yaml",
    "Собрать образы и запустить «Магазин» в Compose",
    "Сделать заказ, остановить worker и увидеть очередь",
    "Запустить тесты: 7 passed",
    "Остановить Compose: дальше приложение живёт в кластере",
], visual=("code", """cd $WORK/shop
docker compose up -d --build
curl -s localhost:8088/ready

# после тестов
docker compose down -v
cd $WORK && ./final-check.sh 1"""))

d.bullets("Этап 2. Инфраструктура как код", "35 минут, 10 баллов", [
    "Создать удалённое хранилище состояния",
    "Azure: сеть и правила доступа, шлюз, инвентарь — 8 ресурсов",
    "Hyper-V: шлюз и инвентарь — 4 ресурса",
    "Убедиться, что повторный план не показывает изменений",
], visual=("code", """# Hyper-V: tofu, Azure: terraform
cd $WORK/infra/hyperv
tofu -chdir=state init
tofu -chdir=state apply

tofu init -backend-config=state.hcl
tofu plan -out=final.tfplan
tofu apply final.tfplan"""))

d.process("Этап 3. Ansible: кластер Kubernetes", "35 минут, 12 баллов", [
    ("node", "Ядро, своп, containerd, доверие реестру, пакеты kubeadm"),
    ("node_exporter", "Метрики ОС для Prometheus"),
    ("control", "kubeadm init, Flannel, хранилище, kubeconfig"),
    ("worker", "kubeadm join: второй узел в кластере"),
    ("Повтор", "Второй запуск плейбука: changed=0"),
], caption="cd $WORK/ansible && ansible-playbook site.yml")

d.bullets("Этап 4. Helm: первый выпуск", "35 минут, 8 баллов", [
    "Запустить GitLab, создать закрытый проект shop",
    "Создать токен развёртывания, имя строго gitlab‑deploy‑token",
    "Загрузить образы в реестр GitLab",
    "Проверить чарт и установить «Магазин» в production",
    "Удалить под базы и убедиться, что заказы сохранились",
], visual=("code", """docker push $REG/backend:1.0
docker push $REG/web:1.0

helm lint . -f values-production.yaml
helm upgrade --install shop . \\
  -n shop-production \\
  --create-namespace \\
  -f values-production.yaml ... \\
  --wait --timeout 5m"""))

d.process("Этап 5. GitLab CI/CD", "50 минут, 14 баллов", [
    ("check", "ruff, helm lint, pytest с PostgreSQL и Redis"),
    ("build", "Образы с тегом — хешем коммита"),
    ("staging", "helm upgrade в shop-staging"),
    ("verify", "Версия верна, заказ принимается"),
    ("production", "Тот же образ, запуск вручную"),
], caption="До запуска: раннер зарегистрирован, переменная KUBECONFIG — тип File, Protected")

# ---------- мониторинг ----------
s = d._content("Этап 6. Prometheus и Grafana", "30 минут, 10 баллов")
s.shapes.add_picture(os.path.join(IMG, "final-grafana.png"), Inches(7.17), Inches(1.95), width=Inches(5.52))
s.shapes[-1]._element.nvPicPr.cNvPr.set("descr", "Дашборд Grafana «Итоговая работа»: цели Prometheus, запросы, доля ошибок, время ответа, заказы, версии")
d.text(s, Inches(0.64), Inches(2.0), Inches(6.2), Inches(3.7), [
    "Мониторинг работает на workstation, вне кластера: он заметит и сбой самого кластера",
    "setup.sh берёт из кластера сертификат и токен для Prometheus",
    "Все цели в состоянии UP: два узла и поды api и worker обоих окружений",
    "Дать нагрузку load.sh и найти её на дашборде",
    "Выполнить два запроса PromQL и объяснить результат",
], size=17, bullets=True, spacing=7)
d._desc_band(s)

d.process("Этап 7. Сбой, причина и откат", "25 минут, 8 баллов", [
    ("Выпуск", "failRate 0.3: 30 % запросов товаров с ошибкой"),
    ("Оповещение", "Через 2-3 минуты ShopHighErrorRate"),
    ("Причина", "PromQL, журнал пода, helm history"),
    ("Откат", "helm rollback возвращает прежнюю версию"),
    ("Исправление", "git revert и новый выпуск через конвейер"),
], caption="Сначала восстановить работу, потом исправлять код")

d.bullets("Этап 8. Приложение «Итоговый тест»", "30 минут, 10 баллов", [
    "Собрать образ и загрузить его в реестр",
    "Создать пространство имён и секреты: пароли не хранятся в файлах",
    "Установить тест и PostgreSQL командой kubectl apply -k",
    "Открыть тест через шлюз, порт 8002",
    "Пройти тест и скачать PDF с результатом",
], visual=("stat", "30 вопросов", "45 минут, один верный ответ из четырёх, зачёт от 70 %"))

d.two_col("Этап 9. Самостоятельные задания", "65 минут, 20 баллов: по 5 за каждое, готовых команд нет",
    ("Инфраструктура и мониторинг", [
        "А. Открыть Grafana через шлюз на порту 8003, изменив только код в infra/. Повторный план — без изменений",
        "Г. Написать оповещение: в очереди больше 20 заказов дольше минуты. Доказать, что оно срабатывает",
    ]),
    ("Kubernetes и Helm", [
        "Б. PodDisruptionBudget для api: при обслуживании узла остаётся хотя бы один под. При одной реплике не создаётся",
        "В. CronJob: раз в сутки копия базы на отдельный том. Запустить вручную, проверить, что файл не пустой",
    ]))

d.section("Проверка и сдача", None)

d.code("Самопроверка: final-check.sh", "Проверяет стенд, повторяет плейбук и делает заказ в staging", """$ ./final-check.sh 4        # один этап
4. Helm и Kubernetes (8)
  +3  релиз shop в shop-production развёрнут
  +2  не меньше двух готовых подов API
  +3  «Магазин» отвечает через шлюз

$ ./final-check.sh          # вся работа
...
Итого: 100 из 100""", side=[
    "Без номера — все этапы",
    "«+» — балл засчитан",
    "Если нет, рядом причина",
    "После исправления запустите снова",
])

d.table("Типичные ошибки", "Полный список — в конце описания работы", ["Симптом", "Причина и решение"], [
    ["kubectl: connection refused, localhost:8080", "Новый терминал: source ~/final/env.sh"],
    ["port is already allocated", "Порт занят контейнером другой работы: docker ps, docker stop"],
    ["ImagePullBackOff: 401 или 403", "Неверный токен развёртывания: повторить команду Helm"],
    ["Kubernetes cluster unreachable в конвейере", "Нет KUBECONFIG, тип не File или ветка не защищена"],
    ["kubeadm init: ERROR NumCPU", "Один процессор: Hyper-V — добавить vCPU, Azure — к преподавателю"],
    ["Под в Pending: Insufficient memory", "Не хватает памяти: остановить лишнее, см. этап 0"],
], col_w=[5.0, 7.05])

d.cards("Сдача работы", "Покажите преподавателю четыре результата", [
    ("Баллы", "Файл final-result.txt: вывод final-check.sh по всем этапам, от 70 баллов"),
    ("Конвейер", "Страница конвейера в GitLab: все стадии зелёные, production развёрнут"),
    ("Дашборд", "Grafana с графиками «Магазина» и версией из вашего коммита"),
    ("Тест", "PDF с результатом итогового теста, от 70 %"),
], numbered=True)

d.objectives("С чего начать", "Первые пять шагов", [
    "Откройте в VS Code описание: labs/final.md (Azure) или labs/final-hyperv.md (Hyper-V)",
    "Выполните этап 0 и загрузите переменные: source ~/final/env.sh",
    "Читайте файлы до запуска команд: вопросы в описании помогут на этапе 9",
    "Сверяйте результат с блоком «Проверка» после каждого шага",
    "Заканчивайте каждый этап командой ./final-check.sh с его номером",
])

save(d)
