#!/usr/bin/env bash
# Fetch, fast-forward the local base branch, and remove clean worktrees whose
# work is already in the base branch (merge, rebase, or squash). Dry run unless --apply.
#
# Usage: worktrees.sh [--apply] [repo...]   (default: every git repo directly under ~/work)
#   BASE=origin/staging worktrees.sh        override base (default: first of
#                                           staging, develop, main, master; origin/ preferred)
set -uo pipefail
apply=0
repos=()
for arg; do
  case $arg in
    --apply) apply=1 ;;
    -h|--help) sed -n '2,/^set /{/^#/s/^# \{0,1\}//p}' "$0"; exit ;;
    -*) echo "unknown option: $arg (see --help)" >&2; exit 2 ;;
    *) repos+=("$arg") ;;
  esac
done
((${#repos[@]})) || mapfile -t repos < <(find "$HOME/work" -mindepth 2 -maxdepth 2 -type d -name .git -printf '%h\n' | sort)

# True when every change in <rev> is already in <base>. The squash check builds a
# throwaway commit of rev's tree on the merge base and asks git cherry whether
# an equivalent patch exists in base.
merged() {
  local base=$1 rev=$2 mb probe
  git merge-base --is-ancestor "$rev" "$base" && return 0
  mb=$(git merge-base "$base" "$rev") || return 1
  probe=$(GIT_AUTHOR_NAME=probe GIT_AUTHOR_EMAIL=probe GIT_COMMITTER_NAME=probe GIT_COMMITTER_EMAIL=probe \
    git commit-tree "$rev^{tree}" -p "$mb" -m probe) || return 1
  [[ $(git cherry "$base" "$probe") == -* ]]
}

# True when the reflog shows a commit made on this branch (or detached HEAD).
# A fresh branch is an ancestor of base too, but it is new work, not merged work.
has_own_commits() {
  local wt=$1 br=$2 ref=HEAD
  [[ -n $br ]] && ref=refs/heads/$br
  [[ -n $(git -C "$wt" reflog show --format=%gs "$ref" -- 2>/dev/null | grep -E '^(commit|cherry-pick|am|revert)\b') ]]
}

# Prints "path<TAB>locked<TAB>branch" for each worktree, main worktree first.
# Branch is last because read collapses the empty field of a detached worktree.
list_worktrees() {
  git worktree list --porcelain | awk '
    /^worktree /{p=substr($0,10); b=""; l=0}
    /^branch /{b=substr($0,19)}
    /^locked/{l=1}
    /^$/{print p "\t" l "\t" b; p=""}
    END{if (p != "") print p "\t" l "\t" b}'
}

for repo in "${repos[@]}"; do (
  cd "$repo" || exit
  echo "== $repo"
  if git remote | grep -qx origin; then
    git fetch --prune --quiet origin || echo "  fetch failed; using cached refs"
  fi
  if ((apply)); then git worktree prune; else git worktree prune -n -v 2>&1 | sed 's/^/  would prune: /'; fi

  base=${BASE:-}
  if [[ -z $base ]]; then
    for b in origin/staging origin/develop origin/main origin/master staging develop main master; do
      git rev-parse -q --verify "$b^{commit}" >/dev/null && { base=$b; break; }
    done
  fi
  [[ -n $base ]] || { echo "  no base branch found; skipped"; exit; }
  echo "  base: $base"
  local_base=${base#origin/}
  mapfile -t wts < <(list_worktrees)

  # Fast-forward the local copy of the base branch so new worktrees start current.
  if [[ $base == origin/* ]] && git rev-parse -q --verify "refs/heads/$local_base" >/dev/null \
     && [[ $(git rev-parse "$local_base") != $(git rev-parse "$base") ]]; then
    if ! git merge-base --is-ancestor "$local_base" "$base"; then
      echo "  $local_base diverged from $base; not updated"
    else
      holder=$(printf '%s\n' "${wts[@]}" | awk -F'\t' -v b="$local_base" '$3==b{print $1}')
      if ((!apply)); then
        echo "  would fast-forward $local_base to $base"
      elif [[ -z $holder ]]; then
        git update-ref "refs/heads/$local_base" "$base" && echo "  fast-forwarded $local_base"
      elif [[ -z $(git -C "$holder" status --porcelain --untracked-files=no) ]]; then
        git -C "$holder" merge --ff-only -q "$base" && echo "  fast-forwarded $local_base in $holder"
      else
        echo "  $local_base has uncommitted changes in $holder; not updated"
      fi
    fi
  fi

  for line in "${wts[@]:1}"; do
    IFS=$'\t' read -r wt locked br <<<"$line"
    [[ -d $wt ]] || continue
    if [[ $wt != "$HOME"/* ]]; then echo "  keep (outside home): $wt"; continue; fi
    if [[ $locked == 1 ]]; then echo "  keep (locked): $wt"; continue; fi
    if [[ $br == "$local_base" ]]; then echo "  keep (base branch): $wt"; continue; fi
    if [[ -n $(git -C "$wt" status --porcelain) ]]; then echo "  keep (uncommitted changes): $wt [$br]"; continue; fi
    rev=${br:-$(git -C "$wt" rev-parse HEAD)}
    if ! merged "$base" "$rev"; then
      read -r behind ahead < <(git rev-list --left-right --count "$base...$rev")
      echo "  keep (unmerged: $ahead ahead, $behind behind): $wt [$br]"
      continue
    fi
    if git merge-base --is-ancestor "$rev" "$base" && ! has_own_commits "$wt" "$br"; then
      echo "  keep (no commits of its own): $wt [$br]"; continue
    fi
    ignored=$(git -C "$wt" status --porcelain --ignored | sed -n 's/^!! //p' | paste -sd ' ')
    [[ -z $ignored ]] || echo "  ignored files deleted with $wt: $ignored"
    size=$(du -sh "$wt" 2>/dev/null | cut -f1)
    if ((apply)); then
      git worktree remove "$wt" && echo "  removed ($size): $wt" || continue
      [[ -n $br ]] && git branch -D "$br" | sed 's/^/  /'
    else
      echo "  would remove (merged, $size): $wt [$br]"
    fi
  done
); done
