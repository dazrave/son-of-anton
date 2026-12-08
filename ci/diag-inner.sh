#!/bin/bash
# TEMPORARY diagnosis (deleted before the end): why do dnf/zypper read EOF
# from the installer's terminal fd 3 under sudo?
exec 3</dev/tty
echo "fd3 is a tty: $([ -t 3 ] && echo yes || echo no); sudo: $(sudo --version | head -1)"
ps -o pid,pgid,tpgid,stat,comm -p $$
printf 'A> '; read -r -u 3 a; echo "A got [$a]"
sudo bash -c 'printf "B> "; read -r b; echo "B got [$b]"; ps -o pid,pgid,tpgid,stat,comm -p $$' <&3
if command -v dnf >/dev/null 2>&1; then
  echo "C dnf with fd3"; sudo dnf install hello <&3; echo "C rc=$?"
  echo "D dnf with stdin direct"; sudo dnf install hello; echo "D rc=$?"
  echo "E dnf, fd3 opened read-write"; exec 4<>/dev/tty; sudo dnf install hello <&4; echo "E rc=$?"
else
  sudo zypper addrepo https://cli.github.com/packages/rpm/gh-cli.repo >/dev/null 2>&1
  echo "C zypper ref with fd3"; sudo zypper ref <&3; echo "C rc=$?"
  sudo zypper removerepo gh-cli >/dev/null 2>&1; sudo zypper addrepo https://cli.github.com/packages/rpm/gh-cli.repo >/dev/null 2>&1
  echo "D zypper ref stdin direct"; sudo zypper ref; echo "D rc=$?"
  sudo zypper removerepo gh-cli >/dev/null 2>&1; sudo zypper addrepo https://cli.github.com/packages/rpm/gh-cli.repo >/dev/null 2>&1
  echo "E zypper rw tty"; exec 4<>/dev/tty; sudo zypper ref <&4; echo "E rc=$?"
fi
