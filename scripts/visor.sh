#!/bin/zsh
# La app de Mac visible de verdad (cristal, sombras, menús), con datos de ejemplo, en la máquina de GitHub. En este Mac no abre nada.
# Uso: zsh scripts/visor.sh [escena,escena…]   → sube este commit a visor/<rama>, espera y deja las fotos en build/visor-fotos
set -e
cd "${0:A:h}/.."
[[ -z $(git status --porcelain -uno) ]] || { print -u2 'Guarda antes tus cambios en un commit: se fotografía el commit.'; exit 1; }
rama=visor/$(git branch --show-current | tr / -); commit=$(git commit-tree "HEAD^{tree}" -p HEAD -m "visor: ${1:-todas}")
git push -qf origin $commit:refs/heads/$rama
print "subido a $rama"
for intento in {1..20}; do id=$(gh run list --workflow visor.yml --commit $commit --json databaseId -q '.[0].databaseId'); [[ -n $id ]] && break; sleep 3; done
gh run watch $id --exit-status --interval 15 >/dev/null || gh run view $id --log-failed | tail -40
rm -rf build/visor-fotos; gh run download $id -n fotos -D build/visor-fotos
git push -q origin --delete $rama
ls build/visor-fotos
