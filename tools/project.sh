#!/bin/bash
# Clone the project and open it in Xcode. PROJECT (secret): "owner/repo branch folder scheme". DEPLOY_KEY (secret).
# XCODE: path of the Xcode. Everything that names the project goes to /tmp/prep.log, not into the job log.
set -uo pipefail
: "${PROJECT:?}" "${DEPLOY_KEY:?}" "${XCODE:?}"
read -r REPO BRANCH DIR SCHEME <<< "$PROJECT"
LOG=/tmp/prep.log
DEST="$HOME/$(basename "$REPO")"
K="$HOME/.ssh/project_key"
mkdir -p ~/.ssh && chmod 700 ~/.ssh
trap 'rm -f "$K"' EXIT
(umask 077; printf '%s\n' "$DEPLOY_KEY" > "$K")
unset DEPLOY_KEY
export GIT_SSH_COMMAND="ssh -i $K -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new"
MODE="${CLONE:-lean}"
{
  case "$MODE" in
    plain) git clone --depth 1 --single-branch --branch "$BRANCH" "git@github.com:$REPO.git" "$DEST" ;;
    *)
      git clone --depth 1 --single-branch --branch "$BRANCH" --filter=blob:none --sparse "git@github.com:$REPO.git" "$DEST" &&
        git -C "$DEST" sparse-checkout set --no-cone "/$DIR/" &&
        git -C "$DEST" checkout "$BRANCH"
      ;;
  esac
} > "$LOG" 2>&1
rc=$?
rm -f "$K"
unset GIT_SSH_COMMAND
if [ $rc -eq 0 ] && [ "$MODE" = stripped ]; then
  # Xcode's own git reader may refuse a repository with extensions. Keep the sparse checkout, drop the extensions.
  cd "$DEST"
  for k in extensions.partialClone remote.origin.promisor remote.origin.partialclonefilter extensions.worktreeConfig; do git config --local --unset-all "$k"; done
  rm -f .git/config.worktree
  git config --local core.repositoryformatversion 0
  git config --local core.sparseCheckout true
  git config --local core.sparseCheckoutCone false
  cd - > /dev/null
fi
{ git -C "$DEST" config --local --list; git -C "$DEST" status -sb; } >> "$LOG" 2>&1
[ $rc -eq 0 ] || { echo "clone failed"; exit 1; }
echo "clone ok, key removed: $([ -e "$K" ] && echo NO || echo yes)"

sudo xcode-select -s "$XCODE" >> "$LOG" 2>&1
xcodebuild -version | tr '\n' ' '; echo
cd "$DEST" || exit 1
bash "$DIR/ci_scripts/ci_post_clone.sh" >> "$LOG" 2>&1
echo "project generation rc=$?"
git status --short >> "$LOG" 2>&1
P="$(ls -d "$DIR"/*.xcodeproj 2> /dev/null | head -1)"
[ -n "$P" ] || { echo "no project"; exit 1; }

# Skip the first-start sheet: write the keys that Xcode sets after it.
for sdk in iphoneos macosx appletvos watchos xros; do
  b=$(xcodebuild -version -sdk "$sdk" ProductBuildVersion 2> /dev/null) &&
    defaults write com.apple.dt.Xcode "IDEPlatformsFirstLaunchPresentedSDKVersions-$sdk" -array "$b"
done
v=$(xcodebuild -version | awk 'NR==1 {print $2}')
defaults write com.apple.dt.Xcode IDEMostRecentPostFLEToolsVersion -string "$v"
defaults write com.apple.dt.Xcode IDELastShownWhatsNewContentRevision -int 99
defaults write com.apple.dt.Xcode IDELanguageModelSelectedDuringFirstLaunch -bool false
# New in Xcode 27: the page about agents.
defaults write com.apple.dt.Xcode IDEDidCompleteThemesFLEToolsVersion -string "$v"
defaults write com.apple.dt.Xcode IDEAllowUnauthenticatedAgents -bool false
defaults write com.apple.dt.Xcode IDEMostRecentPostFLEDate -date "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
defaults write com.apple.dt.Xcode DVTTextEnablePredictiveCompletion -bool false
sudo xcodebuild -license accept >> "$LOG" 2>&1
sudo xcodebuild -runFirstLaunch >> "$LOG" 2>&1
defaults read com.apple.dt.Xcode > /tmp/xcode-defaults.txt 2>&1
open -a "$XCODE" "$P"
echo "opened in Xcode"
