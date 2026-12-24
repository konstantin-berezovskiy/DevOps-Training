# ЛР 1 (Hyper-V). Работа с Git: репозиторий, коммиты, ветвление и слияние

**Время:** 5 академических часов · **Стенд:** локальные VM Hyper-V: `workstation`, `node1` (удалённый репозиторий) · **Модуль:** 1. Введение в инструменты DevOps

!!! info "Локальный стенд"
    Вариант [ЛР 1](lab1.md) для VM Hyper-V на серверах 214 и 223: `workstation` (192.168.56.10), `node1` (.11), `node2` (.12). Azure не нужен. Подключение, адреса и память — на странице [Локальный стенд Hyper-V](../stand-hyperv.md).

## Цели

После выполнения работы вы сможете:

- настроить Git и создать репозиторий с осмысленной историей коммитов;
- просматривать и отменять изменения на каждом из трёх уровней: рабочий каталог, индекс, история;
- работать с ветками: fast-forward и трёхстороннее слияние, разрешение конфликтов, rebase, cherry-pick;
- подключать удалённый репозиторий, синхронизироваться с коллегой и разбирать отклонённый push;
- ставить метки версий, находить ошибочный коммит с помощью `git bisect` и восстанавливать «потерянные» коммиты через `reflog`;
- автоматически проверять код и сообщения коммитов хуками Git.

## Схема работы

```text
 workstation                                   node1
 ~/advanced/catalog   ── git push / fetch ──►  ~/repos/catalog.git  (bare, по SSH)
 ~/advanced/colleague ◄── git clone ─────────┘
```

Приложение для работы — «Каталог» (`~/course/advanced/labs/app`): небольшой REST API на Python. Это же приложение
вы будете собирать в CI/CD (ЛР 3), мониторить (ЛР 4) и развёртывать в Kubernetes (ЛР 5).

## Задания

| № | Задание | Время |
|---|---|---|
| 0 | Настройка Git | 10 мин |
| 1 | Репозиторий и первые коммиты | 40 мин |
| 2 | Просмотр и отмена изменений | 35 мин |
| 3 | Ветки и слияние, конфликты | 50 мин |
| 4 | Удалённый репозиторий и совместная работа | 45 мин |
| 5 | Метки, rebase, cherry-pick, bisect, reflog | 40 мин |
| 6 | Хуки Git | 25 мин |
| 7 | Самопроверка | 10 мин |

Файлы к работе — в `~/course/advanced/labs/lab1`.

---

## Задание 0. Настройка Git

```bash
git --version
git config --global user.name "Иван Петров"
git config --global user.email "ivan.petrov@example.com"
git config --global init.defaultBranch main
git config --global core.editor nano          # или vim, или "code --wait" в VS Code
git config --global pull.rebase false         # git pull = fetch + merge (поведение по умолчанию явно)
git config --global alias.lg "log --oneline --graph --decorate --all"
git config --global --list
```

Настройки уровня `--global` хранятся в `~/.gitconfig`, уровня репозитория — в `.git/config` и имеют приоритет.

!!! success "Проверка задания 0"
    `git config user.name` выводит ваше имя, `git lg` — алиас (пока вне репозитория он выдаст ошибку `not a git repository`).

---

## Задание 1. Репозиторий и первые коммиты

### 1.1. Инициализация

```bash
mkdir -p ~/advanced && cp -r ~/course/advanced/labs/app ~/advanced/catalog
cd ~/advanced/catalog
ls -la
git init
git status
```

Git создал каталог `.git` — это и есть репозиторий: объекты (содержимое файлов, деревья, коммиты) и ссылки (ветки, метки).
Файлы рядом — **рабочий каталог**.

### 1.2. Что не должно попасть в репозиторий

```bash
cat .gitignore
python3 -m venv .venv && . .venv/bin/activate
pip install -q -r requirements-dev.txt
pytest -q
git status --short            # .venv, .pytest_cache и __pycache__ не видны: их скрыл .gitignore
git check-ignore -v .venv
```

### 1.3. Индекс и коммит

Коммит делается в два шага: изменения добавляются в **индекс** (`git add`), затем индекс фиксируется (`git commit`).

```bash
git add app.py requirements.txt
git status
git commit -m "feat: приложение «Каталог»"
git add .
git status
git commit -m "test: модульные тесты и настройки инструментов"
git log
git lg
```

### 1.4. Устройство коммита

```bash
git cat-file -t HEAD           # commit
git cat-file -p HEAD           # tree, parent, author, committer, сообщение
git cat-file -p 'HEAD^{tree}'  # содержимое корневого дерева: blob и tree
git rev-parse HEAD
```

Каждый объект адресуется хешем своего содержимого. Изменение любого байта в файле даёт новый blob, новое дерево и новый коммит.

!!! success "Проверка задания 1"
    `git log --oneline` показывает 2 коммита, `git status` — `nothing to commit, working tree clean`.

---

## Задание 2. Просмотр и отмена изменений

### 2.1. diff на трёх уровнях

Измените приветствие на главной странице `app.py` (`<h1>Каталог</h1>` → `<h1>Каталог товаров</h1>`) и добавьте товар в `ITEMS`.

```bash
git diff                 # рабочий каталог против индекса
git add app.py
git diff                 # пусто
git diff --staged        # индекс против последнего коммита
git commit -m "feat(ui): заголовок главной страницы и новый товар"
git show --stat HEAD
git log -p -1 app.py
git blame -L 60,75 app.py
```

### 2.2. Отмена: restore, amend, revert, reset

```bash
echo "мусор" >> app.py
git restore app.py                    # отменить правку в рабочем каталоге
git status

echo "# TODO" >> README.md && git add README.md
git restore --staged README.md        # убрать из индекса, правка остаётся
git restore README.md

git commit --amend -m "feat(ui): заголовок главной страницы и товар «Мышь»"   # переписать последний коммит
git lg
```

!!! warning "Переписывать можно только то, что ещё не отправлено"
    `--amend`, `reset` и `rebase` меняют хеши коммитов. Если коммиты уже есть у коллег (после `git push`), используйте `git revert` — он создаёт новый коммит с обратными изменениями.

```bash
git revert --no-edit HEAD             # отменить последний коммит новым коммитом
git lg
git reset --hard HEAD~1               # убрать коммит revert из истории (он локальный)
git lg
```

| Команда | Рабочий каталог | Индекс | История |
|---|---|---|---|
| `git restore <файл>` | откатывает | — | — |
| `git restore --staged <файл>` | — | откатывает | — |
| `git reset --soft HEAD~1` | — | — | переносит ветку |
| `git reset HEAD~1` (mixed) | — | откатывает | переносит ветку |
| `git reset --hard HEAD~1` | откатывает | откатывает | переносит ветку |
| `git revert <коммит>` | — | — | новый коммит |

!!! success "Проверка задания 2"
    `git lg` показывает 3 коммита, последний — с сообщением про товар «Мышь».

---

## Задание 3. Ветки и слияние, конфликты

### 3.1. Fast-forward

```bash
git switch -c feature/search
```

Добавьте в `app.py` маршрут поиска (после `get_item`):

```python title="app.py"
@app.route("/api/search")
def search():
    q = request.args.get("q", "").lower()
    return jsonify([i for i in ITEMS if q in i["name"].lower()])
```

И тест в `tests/test_app.py`:

```python title="tests/test_app.py"
def test_search(client):
    r = client.get("/api/search?q=ноут")
    assert r.status_code == 200 and r.get_json()[0]["id"] == 1
```

```bash
pytest -q
git commit -am "feat(api): поиск товаров"
git switch main
git merge feature/search            # Fast-forward: main просто передвинулась
git lg
git branch -d feature/search
```

### 3.2. Трёхстороннее слияние

```bash
git switch -c feature/version-header
sed -i 's|return resp$|resp.headers["X-App-Version"] = VERSION\n    return resp|' app.py
git diff
git commit -am "feat: заголовок X-App-Version"

git switch main
sed -i 's/line-length = 120/line-length = 110/' pyproject.toml
git commit -am "chore: длина строки 110"

git merge feature/version-header -m "Merge branch 'feature/version-header'"
git lg                              # коммит слияния с двумя родителями
git cat-file -p HEAD | head -4
```

### 3.3. Конфликт

Две ветки меняют одну и ту же строку:

```bash
git switch -c feature/blue
sed -i 's/COLOR = os.getenv("APP_COLOR", "blue")/COLOR = os.getenv("APP_COLOR", "navy")/' app.py
git commit -am "style: тёмно-синий фон"

git switch main
sed -i 's/COLOR = os.getenv("APP_COLOR", "blue")/COLOR = os.getenv("APP_COLOR", "teal")/' app.py
git commit -am "style: бирюзовый фон"

git merge feature/blue
git status
grep -n -A4 "<<<<<<<" app.py
```

Git оставил в файле обе версии между маркерами `<<<<<<<`, `=======`, `>>>>>>>`. Отредактируйте строку (оставьте, например, `"teal"`), удалите маркеры и завершите слияние:

```bash
nano app.py
git diff                # комбинированный diff: что выбрано из каждой ветки
git add app.py
git commit --no-edit
git lg
```

!!! tip "Инструменты"
    `git merge --abort` — отказаться от слияния. VS Code подсвечивает конфликт и предлагает «Accept Current / Incoming / Both»; `git mergetool` открывает настроенный инструмент слияния.

!!! success "Проверка задания 3"
    `git log --merges --oneline` показывает 2 коммита слияния; `grep -c "<<<<<<<" app.py` выводит `0`; `pytest -q` проходит.

---

## Задание 4. Удалённый репозиторий и совместная работа

### 4.1. «Сервер» Git на node1

Любой каталог, доступный по SSH, может быть удалённым репозиторием. На сервере хранят **bare**-репозиторий — без рабочего каталога.

```bash
ssh node1 "git init --bare -b main ~/repos/catalog.git"
git remote add origin node1:repos/catalog.git
git remote -v
git push -u origin main               # -u: связать main с origin/main
git branch -vv
```

### 4.2. Коллега

Склонируйте репозиторий во второй каталог — это будет «коллега»:

```bash
cd ~/advanced
git clone node1:repos/catalog.git colleague
cd colleague
git config user.name "Коллега"; git config user.email "colleague@example.com"
sed -i 's/"Клавиатура", "price": 4990/"Клавиатура", "price": 3990/' app.py
git commit -am "fix: цена клавиатуры"
git push
```

### 4.3. Отклонённый push

Вернитесь в свой репозиторий и сделайте свой коммит, не забирая изменения коллеги:

```bash
cd ~/advanced/catalog
echo "Запуск в Docker: docker build -t catalog:1.0 . && docker run -p 8000:8000 catalog:1.0" >> README.md
git commit -am "docs: запуск в Docker"
git push                       # ! [rejected] main -> main (fetch first)
```

Удалённая ветка ушла вперёд. Заберите изменения и посмотрите на расхождение:

```bash
git fetch
git status                     # Your branch and 'origin/main' have diverged
git lg
git log main..origin/main --oneline     # что есть у коллеги и нет у вас
git pull --rebase              # переложить свои коммиты поверх origin/main — история без лишнего слияния
git lg
git push
```

### 4.4. Ветка на сервере

```bash
git switch -c feature/health-details
sed -i 's|return {"status": "ok", "version": VERSION, "env": ENV, "host": HOST}|return {"status": "ok", "version": VERSION, "env": ENV, "host": HOST, "items": len(ITEMS)}|' app.py
git commit -am "feat: число товаров в /health"
git push -u origin feature/health-details
cd ../colleague && git fetch && git branch -a && git switch feature/health-details && git log --oneline -1
cd ../catalog && git switch main
```

В GitLab и GitHub следующий шаг — **запрос на слияние** (merge request / pull request): ревью, обсуждение, автоматические проверки. Его вы сделаете в ЛР 3.

!!! success "Проверка задания 4"
    `git status` в `catalog`: `up to date with 'origin/main'`, в `colleague`: `up to date with 'origin/feature/health-details'`; `ssh node1 "git -C ~/repos/catalog.git branch"` показывает `main` и `feature/health-details`.

---

## Задание 5. Метки, rebase, cherry-pick, bisect, reflog

### 5.1. Метки версий

```bash
git tag -a v1.0 -m "Первый выпуск «Каталога»"
git tag
git show v1.0 --stat | head -8
git push origin v1.0              # метки не отправляются обычным push
git describe --tags
```

### 5.2. Rebase и cherry-pick

```bash
echo "Порт приложения: 8000" >> README.md
git commit -am "docs: порт приложения"    # main ушла вперёд, пока ветка ждала
git switch feature/health-details
git lg                             # ветка отходит от предыдущего коммита main
git rebase main                    # перенести ветку на текущий main: хеш её коммита изменится
git lg
git switch main
git cherry-pick feature/health-details    # взять один коммит из ветки
git lg
```

Интерактивный rebase переписывает серию локальных коммитов: объединяет (`squash`), переименовывает (`reword`), удаляет (`drop`), меняет порядок:

```bash
git switch -c tmp/cleanup
for i in 1 2 3; do echo "# правка $i" >> README.md; git commit -qam "wip $i"; done
git rebase -i HEAD~3               # в редакторе: pick → squash (s) для 2-й и 3-й строк
git log --oneline -3
```

### 5.3. Поиск ошибочного коммита: git bisect

Скрипт создаёт репозиторий из 30 коммитов, где в одном коммите сломан расчёт скидки:

```bash
~/course/advanced/labs/lab1/bisect/make-history.sh ~/advanced/bisect-demo
cd ~/advanced/bisect-demo
./test.sh; echo "код: $?"           # на HEAD тест падает
git bisect start HEAD v1.0          # плохой — HEAD, хороший — v1.0
./test.sh && git bisect good || git bisect bad    # повторяйте, пока Git не назовёт коммит
git bisect reset
git bisect start HEAD v1.0
git bisect run ./test.sh            # то же автоматически: 0 — good, иначе bad
git bisect reset
```

Двоичный поиск находит коммит среди 30 за 5 шагов, среди 1000 — за 10.

### 5.4. reflog: ничего не теряется

```bash
cd ~/advanced/catalog
git switch main
git reset --hard HEAD~2              # «случайно» удалили два коммита
git lg
git reflog | head -5                 # журнал перемещений HEAD
git reset --hard HEAD@{1}            # вернуться в состояние до reset
git lg
```

!!! success "Проверка задания 5"
    `git bisect run` назвал коммит `chore: изменение N` и показал правку `(100 + percent)` в `price.py`; в `~/advanced/catalog` после восстановления на месте все коммиты (`git log --oneline | wc -l` — столько же, сколько до `reset`).

---

## Задание 6. Хуки Git

Хуки — скрипты в `.git/hooks`, которые Git запускает при событиях: `pre-commit` (перед коммитом), `commit-msg` (проверка сообщения), `pre-push` и др. Ненулевой код возврата отменяет действие.

```bash
cd ~/advanced/catalog
. .venv/bin/activate                     # в новом терминале: ruff установлен в .venv
cp ~/course/advanced/labs/lab1/hooks/pre-commit ~/course/advanced/labs/lab1/hooks/commit-msg .git/hooks/
chmod +x .git/hooks/pre-commit .git/hooks/commit-msg
cat .git/hooks/commit-msg

echo "Хуки: .git/hooks" >> README.md
git commit -am "поправил"                # отклонено commit-msg: сообщение не по формату
git commit -am "docs: описание хуков"    # принято

sed -i 's/^import json$/import csv\nimport json/' app.py
git commit -am "fix: импорт"             # отклонено pre-commit: ruff нашёл неиспользуемый импорт (F401)
git restore --staged --worktree app.py
```

Порядок важен: сначала Git запускает `pre-commit`, и только если он прошёл — `commit-msg`.

Хуки не попадают в репозиторий: каждый разработчик ставит их сам. Чтобы проверки были обязательными для всех, их повторяют на сервере — в конвейере CI (ЛР 3). Для общих хуков используют `git config core.hooksPath .githooks` или фреймворк [pre-commit](https://pre-commit.com).

!!! success "Проверка задания 6"
    Коммиты `поправил` и `fix: импорт` отклонены с понятным сообщением, коммит `docs: описание хуков` прошёл; `git status` — `working tree clean`.

---

## Задание 7. Самопроверка

```bash
cd ~/advanced/catalog
git push                                         # отправить коммиты заданий 5 и 6
git log --oneline | wc -l                       # не меньше 10
git log --merges --oneline | wc -l              # не меньше 2
git tag                                          # v1.0
git status -sb                                   # ## main...origin/main
ssh node1 "git -C ~/repos/catalog.git log --oneline -3"
```

Не удаляйте `~/advanced/catalog`: в ЛР 3 этот репозиторий будет отправлен в GitLab.

## Дополнительные задания

1. Опубликуйте репозиторий на GitHub (если есть учётная запись): создайте SSH-ключ `ssh-keygen -t ed25519`, добавьте его в профиль GitHub, `git remote add github git@github.com:<логин>/catalog.git && git push github main --tags`.
2. Настройте подпись коммитов SSH-ключом: `git config gpg.format ssh`, `git config user.signingkey ~/.ssh/id_ed25519.pub`, `git commit -S`. Чтобы проверить подпись, укажите доверенные ключи: `echo "$(git config user.email) $(cat ~/.ssh/id_ed25519.pub)" > ~/.ssh/allowed_signers`, `git config gpg.ssh.allowedSignersFile ~/.ssh/allowed_signers`, затем `git log --show-signature -1`.
3. Сравните стратегии слияния: `git merge --squash`, `git merge --no-ff`. Как выглядит история в каждом случае?
4. Найдите в истории все коммиты, менявшие функцию `search`: `git log -L :search:app.py`.

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| `Author identity unknown` | Не заданы `user.name`/`user.email` (задание 0) |
| `! [rejected] ... (fetch first)` | На сервере есть коммиты, которых нет у вас: `git pull --rebase`, затем `git push` |
| `fatal: refusing to merge unrelated histories` | Два независимых репозитория. Обычно ошибка в адресе remote; осознанно — `--allow-unrelated-histories` |
| После `git reset --hard` «пропали» коммиты | `git reflog` и `git reset --hard HEAD@{N}` |
| Хук не срабатывает | Нет права на выполнение: `chmod +x .git/hooks/<хук>` |
| `You are in 'detached HEAD' state` | Вы перешли на коммит, а не на ветку (`git checkout <хеш>`, bisect). Вернуться: `git switch main` |
