#!/usr/bin/env bash
# Mirror every GitHub repo of one owner to GitLab.com: branches and tags only.
#
# Env:
#   GITLAB_TOKEN  GitLab personal access token with the api scope
#   GH_TOKEN      GitHub token that can read the owner's repos (private ones too)
#   GH_OWNER      GitHub owner, default Gitguy268
#   ONLY          optional space separated repo names, to mirror just those
#
# A GitLab project is only ever pushed to when this script created it
# (its description starts with "Mirror of https://github.com/").
# Same-named projects made by hand are skipped, never overwritten.
set -uo pipefail

: "${GITLAB_TOKEN:?set GITLAB_TOKEN}"
: "${GH_TOKEN:?set GH_TOKEN}"
GH_OWNER="${GH_OWNER:-Gitguy268}"
ONLY="${ONLY:-}"
GL_API="https://gitlab.com/api/v4"
MARK="Mirror of https://github.com/"
export GIT_TERMINAL_PROMPT=0

gl() { curl -fsS --retry 3 -H "PRIVATE-TOKEN: $GITLAB_TOKEN" "$@"; }

repos=$(gh api --paginate "user/repos?affiliation=owner&per_page=100" \
  --jq ".[] | select(.owner.login == \"$GH_OWNER\") | [.name, .visibility, .default_branch] | @tsv") \
  || { echo "cannot list GitHub repos"; exit 1; }
echo "GitHub $GH_OWNER: $(wc -l <<<"$repos") repos"

GL_USER=$(gl "$GL_API/user" | jq -r .username) || {
  # show GitLab's reason (e.g. insufficient_scope, expired, unverified account); the token is never printed
  echo "GitLab token rejected: $(curl -sS -H "PRIVATE-TOKEN: $GITLAB_TOKEN" "$GL_API/user")"
  echo "token info: $(curl -sS -H "PRIVATE-TOKEN: $GITLAB_TOKEN" "$GL_API/personal_access_tokens/self" | jq -c '{name,scopes,active,revoked,expires_at}' 2>/dev/null)"
  exit 1; }
echo "GitLab user: $GL_USER"

refs() { git ls-remote --heads --tags "$1" 2>/dev/null | grep -v '\^{}$' | sort; }

unprotect() { # a mirror must accept force pushes and branch deletions
  local id=$1 b
  for b in $(gl "$GL_API/projects/$id/protected_branches" | jq -r '.[].name | @uri'); do
    gl -X DELETE "$GL_API/projects/$id/protected_branches/$b" >/dev/null
  done
}

synced=0 skipped=0 failed=()
while IFS=$'\t' read -r name vis branch; do
  [ -n "$ONLY" ] && [[ " $ONLY " != *" $name "* ]] && continue
  [ "$vis" = public ] || vis=private
  path="$GL_USER/$name"
  enc=$(jq -rn --arg p "$path" '$p | @uri')

  if proj=$(gl "$GL_API/projects/$enc" 2>/dev/null); then
    if [[ "$(jq -r '.description // ""' <<<"$proj")" != "$MARK"* ]]; then
      echo "SKIP $name: gitlab.com/$path exists and was not made by this mirror"
      failed+=("$name(not ours)"); continue
    fi
  else
    echo "CREATE $path ($vis)"
    proj=$(gl -X POST "$GL_API/projects" \
      --data-urlencode "name=$name" --data-urlencode "path=$name" \
      --data-urlencode "description=$MARK$GH_OWNER/$name" \
      -d "visibility=$vis" -d auto_devops_enabled=false -d builds_access_level=disabled \
      -d issues_access_level=disabled -d merge_requests_access_level=disabled \
      -d wiki_access_level=disabled -d snippets_access_level=disabled) \
      || { failed+=("$name(create)"); continue; }
  fi
  id=$(jq -r .id <<<"$proj")
  if [ "$(jq -r .visibility <<<"$proj")" != "$vis" ]; then
    gl -X PUT "$GL_API/projects/$id" -d "visibility=$vis" >/dev/null || failed+=("$name(visibility)")
  fi

  gh_url="https://x-access-token:$GH_TOKEN@github.com/$GH_OWNER/$name.git"
  gl_url="https://oauth2:$GITLAB_TOKEN@gitlab.com/$path.git"
  src=$(refs "$gh_url")
  if [ -z "$src" ] || [ "$src" = "$(refs "$gl_url")" ]; then
    skipped=$((skipped + 1)); continue
  fi

  echo "SYNC $name"
  tmp=$(mktemp -d)
  if git init -q --bare "$tmp" &&
     git -C "$tmp" fetch -q "$gh_url" '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*' &&
     unprotect "$id" &&
     git -C "$tmp" push -q "$gl_url" '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*' &&
     gl -X PUT "$GL_API/projects/$id" --data-urlencode "default_branch=$branch" >/dev/null &&
     unprotect "$id" &&
     git -C "$tmp" push -q --prune "$gl_url" '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*'
  then
    synced=$((synced + 1))
  else
    echo "FAIL $name"; failed+=("$name")
  fi
  rm -rf "$tmp"
done <<<"$repos"

echo "synced $synced, unchanged $skipped, failed ${#failed[@]}"
if [ ${#failed[@]} -gt 0 ]; then printf '  %s\n' "${failed[@]}"; exit 1; fi
