#!/bin/sh
set -eu

fail() {
    printf 'SDD Kit · %s\n' "$1" >&2
    exit 1
}

install_kit() {
    [ "$#" -le 1 ] || fail 'Вкажіть лише один шлях до проєкту.'
    for tool in curl tar mktemp; do
        command -v "$tool" >/dev/null || fail "Потрібна команда $tool."
    done

    # Під час curl | sh стандартний ввід зайнятий текстом скрипта.
    if [ "$#" -eq 0 ] && ! ( : </dev/tty ) 2>/dev/null; then
        fail 'Відкрийте термінал або передайте шлях до папки через sh -s -- ./my-project.'
    fi

    tmp=$(mktemp -d "${TMPDIR:-/tmp}/sdd-kit.XXXXXXXX") || fail 'Не вдалося створити тимчасову папку.'
    trap 'rm -rf -- "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM

    printf 'SDD Kit · Завантаження з гілки main\n'
    curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 120 \
        'https://codeload.github.com/gwindev/sdd-kit/tar.gz/refs/heads/main' \
        -o "$tmp/main.tar.gz" || fail 'Не вдалося завантажити SDD Kit з GitHub.'
    tar -xzf "$tmp/main.tar.gz" -C "$tmp" sdd-kit-main/init.sh sdd-kit-main/kit ||
        fail 'Не вдалося розпакувати комплект. Перевірте архів і повторіть спробу.'

    # Зберігаємо робочу папку користувача для відносних шляхів.
    if [ "$#" -eq 0 ]; then
        SDD_INIT_PARENT=. sh "$tmp/sdd-kit-main/init.sh" </dev/tty
    else
        sh "$tmp/sdd-kit-main/init.sh" "$1"
    fi
}

install_kit "$@"
