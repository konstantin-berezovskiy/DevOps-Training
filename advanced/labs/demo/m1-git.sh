#!/usr/bin/env bash
# Демонстрация модуля 1 «Инструменты DevOps и Git» (по ЛР 1). Только рабочая VM и node1.
source "$(dirname "$0")/demo-lib.sh"
TITLE="Модуль 1. Git"
STEPS=("Репозиторий и объектная модель"
       "Ветки: fast-forward, 3-way, конфликт"
       "Удалённый репозиторий на node1, rejected push"
       "rebase -i, cherry-pick, метки"
       "git bisect run и reflog"
       "Хуки pre-commit и commit-msg"
       "Очистка")

step1() {
  workdir git-demo; rm -rf repo
  git config --global user.name >/dev/null || git config --global user.name "Преподаватель"
  git config --global user.email >/dev/null || git config --global user.email "teacher@example.com"
  run 'git config --global --list | grep -E "user|init"'
  run 'git init -b main repo'
  cd repo || return
  run 'cp $COURSE_LABS/app/app.py $COURSE_LABS/app/requirements.txt . && git status --short'
  run 'git add . && git commit -qm "feat: приложение Каталог" && git log --oneline'
  say "Коммит, дерево, blob — объекты с адресом-хешем"
  run git cat-file -p HEAD
  run 'git cat-file -p HEAD^{tree}'
  run 'cat .git/HEAD .git/refs/heads/main'
  run 'echo "# Каталог" > README.md && git add -p README.md </dev/null; git add README.md && git diff --staged --stat'
  run 'git commit -qm "docs: README" && git log --oneline --graph'
}

step2() {
  cd "$DEMO_HOME/git-demo/repo" || return
  run 'git switch -c feature/search && echo "# TODO: поиск" >> app.py && git commit -qam "feat: заготовка поиска"'
  run 'git switch main && git merge feature/search'
  say "fast-forward: main просто сдвинулась. Теперь — расхождение веток и конфликт"
  run "git switch -c feature/blue && sed -i 's/APP_COLOR\", \"[a-z]*\"/APP_COLOR\", \"navy\"/' app.py && git commit -qam 'feat: синий цвет'"
  run "git switch main && sed -i 's/APP_COLOR\", \"[a-z]*\"/APP_COLOR\", \"teal\"/' app.py && git commit -qam 'feat: бирюзовый цвет'"
  run git merge feature/blue
  run 'git diff | head -20'
  say "Решаем конфликт: оставляем navy"
  run 'git checkout --theirs app.py && git add app.py && git commit -q --no-edit && git log --oneline --graph -6'
}

step3() {
  cd "$DEMO_HOME/git-demo/repo" || return
  run 'ssh node1 "rm -rf ~/git/demo.git && git init -q --bare -b main ~/git/demo.git" && git remote add origin node1:git/demo.git 2>/dev/null; git push -u origin main'
  run 'cd .. && rm -rf colleague && git clone -q node1:git/demo.git colleague && cd colleague && git -c user.name=Коллега commit -q --allow-empty -m "chore: правка коллеги" && git push -q && cd ../repo'
  run 'git commit -q --allow-empty -m "chore: моя правка" && git push'
  say "rejected: в origin есть чужой коммит. fetch + rebase и снова push"
  run 'git pull --rebase && git push && git log --oneline --graph -4'
}

step4() {
  cd "$DEMO_HOME/git-demo/repo" || return
  run 'git switch -c feature/x && for i in 1 2 3; do echo $i >> notes.txt; git add notes.txt; git commit -qm "wip $i"; done; git log --oneline -4'
  say "Склеиваем три wip-коммита в один. На занятии — git rebase -i HEAD~3 в редакторе; здесь список правит sed"
  run "GIT_SEQUENCE_EDITOR=\"sed -i '2,\\\$s/^pick/squash/'\" GIT_EDITOR=true git rebase -i HEAD~3; git log --oneline -3"
  run 'git switch main && git cherry-pick feature/x && git log --oneline -3'
  run 'git tag -a v1.0 -m "Первый выпуск" && git push -q --tags && git describe'
}

step5() {
  run bash "$COURSE_LABS/lab1/bisect/make-history.sh" "$DEMO_HOME/git-demo/bisect"
  cd "$DEMO_HOME/git-demo/bisect" || return
  run 'git log --oneline | wc -l; cat test.sh; ./test.sh; echo "код $?"'
  run 'git bisect start HEAD v1.0 && git bisect run ./test.sh | tail -8'
  run 'git bisect reset'
  say "reflog: «потерянные» коммиты можно вернуть"
  run 'git reset -q --hard HEAD~5 && git reflog -3 && git reset -q --hard HEAD@{1} && git log --oneline -1'
}

step6() {
  cd "$DEMO_HOME/git-demo/repo" || return
  run 'cp $COURSE_LABS/lab1/hooks/* .git/hooks/ && chmod +x .git/hooks/* && cat .git/hooks/commit-msg'
  run 'git commit --allow-empty -m "поправил всё"'
  run 'git commit --allow-empty -m "fix: исправлен расчёт цены"'
  run 'python3 -m venv .venv && .venv/bin/pip install -q ruff && source .venv/bin/activate && echo .venv > .gitignore && ruff --version'
  run 'printf "import os,sys\nx=1\n" > bad.py && git add bad.py && git commit -m "feat: плохой код"'
  run 'git rm -q --cached bad.py; rm bad.py; deactivate'
}

step7() {
  run rm -rf "$DEMO_HOME/git-demo"
  run 'ssh node1 rm -rf git/demo.git'
}

demo_main "$@"
