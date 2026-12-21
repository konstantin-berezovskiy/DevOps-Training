#!/usr/bin/env bash
# Общие функции демонстраций курса «DevOps для инженеров. Углублённый уровень».
# Подключается из скриптов mN-*.sh. Запуск любого скрипта:
#   ./m1-docker.sh          все шаги по порядку, пауза перед каждой командой
#   ./m1-docker.sh -l       список шагов
#   ./m1-docker.sh 3        начать с шага 3
#   ./m1-docker.sh 3-4      только шаги 3 и 4
#   ./m1-docker.sh -a 2     без пауз (прогон перед занятием)
# Перед командой: Enter — выполнить, s — пропустить, q — выйти.

# Переменные стенда (LAB_RESOURCE_GROUP, ARM_*) и автодополнение — и при запуске через ssh без логина
for f in /etc/profile.d/devops-lab-env.sh; do [ -r "$f" ] && . "$f"; done

DEMO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COURSE_LABS="$(cd "$DEMO_DIR/.." && pwd)"          # ~/course/advanced/labs: решения лабораторных
DEMO_HOME="${DEMO_HOME:-$HOME/demo-adv}"               # рабочие папки демонстраций
DEMO_AUTO="${DEMO_AUTO:-0}"

if [ -t 1 ]; then
  C_T=$'\e[1;36m'; C_S=$'\e[1;35m'; C_C=$'\e[1;32m'; C_N=$'\e[33m'; C_E=$'\e[1;31m'; C_0=$'\e[0m'
else
  C_T=; C_S=; C_C=; C_N=; C_E=; C_0=
fi

# Заголовок шага
section() { printf '\n%s══ %s ══%s\n' "$C_S" "$*" "$C_0"; }
# Пояснение для слушателей
say() { printf '%s# %s%s\n' "$C_N" "$*" "$C_0"; }

pause() {
  [ "$DEMO_AUTO" = 1 ] && return 0
  local k; read -rsn1 -p "${C_T}  ↵ продолжить${C_0}" k </dev/tty; printf '\r\e[K'
  [ "$k" = q ] && exit 0; return 0
}

# Показать команду, дождаться Enter и выполнить её в текущей оболочке.
# Код возврата не прерывает демонстрацию: ошибки — тоже часть показа.
run() {
  local cmd="$*" k=
  printf '%s$ %s%s' "$C_C" "$cmd" "$C_0"
  if [ "$DEMO_AUTO" = 1 ]; then echo
  else
    read -rsn1 k </dev/tty; echo
    case "$k" in q) exit 0 ;; s) say "(пропущено)"; return 0 ;; esac
  fi
  eval "$cmd"
  local rc=$?
  [ $rc -ne 0 ] && printf '%s[код возврата %s]%s\n' "$C_E" "$rc" "$C_0"
  return 0
}

# Команда, которую нужно прервать Ctrl+C (watch, logs -f, -w): Ctrl+C не завершает скрипт
run_watch() {
  say "Ctrl+C — остановить и продолжить демонстрацию"
  trap ':' INT; run "$@"; trap - INT
}

# Внешний адрес стенда, чтобы открыть приложение в браузере на компьютере преподавателя
public_ip() {
  DEMO_IP="${DEMO_IP:-${STAND_PUBLIC_IP:-}}"
  [ -n "$DEMO_IP" ] && { echo "$DEMO_IP"; return; }
  DEMO_IP=$(curl -s -m 3 -H Metadata:true \
    "http://169.254.169.254/metadata/instance/network/interface/0/ipv4/ipAddress/0/publicIpAddress?api-version=2021-02-01&format=text")
  [ -z "$DEMO_IP" ] && DEMO_IP=$(curl -s -m 5 https://api.ipify.org)
  echo "$DEMO_IP"
}
browser() { say "В браузере: http://$(public_ip):$1${2:-}  (порт открыт только для адреса преподавателя)"; }

require_image() {   # require_image <образ> <подсказка>
  docker image inspect "$1" >/dev/null 2>&1 && return 0
  printf '%sНет образа %s. %s%s\n' "$C_E" "$1" "$2" "$C_0"; return 1
}

workdir() { mkdir -p "$DEMO_HOME/$1" && cd "$DEMO_HOME/$1" || exit 1; say "Рабочая папка: $PWD"; }

# Скрипт модуля задаёт TITLE, массив STEPS («название») и функции step1, step2, ...
demo_main() {
  local from=1 to=${#STEPS[@]} a _s
  for a in "$@"; do
    case "$a" in
      -a) DEMO_AUTO=1 ;;
      -l) echo "$TITLE"; for i in "${!STEPS[@]}"; do printf '  %d. %s\n' $((i+1)) "${STEPS[$i]}"; done; exit 0 ;;
      -h|--help) sed -n '2,10p' "$DEMO_DIR/demo-lib.sh"; exit 0 ;;
      *-*) from=${a%-*}; to=${a#*-} ;;
      *) from=$a ;;
    esac
  done
  printf '%s%s%s\n' "$C_T" "$TITLE" "$C_0"
  for ((_s=from; _s<=to; _s++)); do
    section "Шаг $_s. ${STEPS[$((_s-1))]}"
    "step$_s"
  done
  printf '\n%sГотово: %s, шаги %s–%s%s\n' "$C_T" "$TITLE" "$from" "$to" "$C_0"
}
