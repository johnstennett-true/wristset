#!/bin/sh
# Xcode Cloud runs this after cloning. Wristset.xcodeproj is generated from
# project.yml and not committed, so it has to be created here.
set -e

cd "$CI_PRIMARY_REPOSITORY_PATH"

# The build number must keep rising; the offset clears the numbers used for
# local builds. A vX.Y.Z tag also sets the version.
if [ -n "$CI_BUILD_NUMBER" ]; then
  sed -i '' "s/^\( *CURRENT_PROJECT_VERSION:\).*/\1 \"$((CI_BUILD_NUMBER + 100))\"/" project.yml
fi
if [ -n "$CI_TAG" ]; then
  sed -i '' "s/^\( *MARKETING_VERSION:\).*/\1 \"${CI_TAG#v}\"/" project.yml
fi

HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen
xcodegen generate
