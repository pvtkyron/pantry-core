#!/usr/bin/env bash
set -euo pipefail

has_launcher=false
has_lib=false
has_content=false
has_shared_version_header=false
has_other_release_input=false

while IFS= read -r path; do
  path="${path%$'\r'}"
  [[ -n "$path" ]] || continue
  case "$path" in
    *.md)
      continue
      ;;
    etc/config/revengine/control/request.json|etc/devtools/tests/Test-PantryIndependentLanes.ps1)
      continue
      ;;
    etc/Distribution/native-libs/*|etc/Distribution/release-state/*)
      continue
      ;;
    VeraInternal/jni/Core/Runtime/SrcVersionBlob.hpp|VeraInternal/jni/Core/Runtime/SrcVersionRouteState.hpp)
      has_shared_version_header=true
      ;;
    Launcher/*)
      has_launcher=true
      ;;
    VeraInternal/*)
      has_lib=true
      ;;
    RevEngineLink/*)
      has_other_release_input=true
      ;;
    etc/Distribution/game-scripts/*|etc/Distribution/images/*|etc/Distribution/assets/*|etc/Distribution/fonts/*|etc/Distribution/catalog/*|etc/Distribution/auth-service/subscription.json|etc/Distribution/client-apps/commands.json)
      has_content=true
      ;;
    etc/*|Directory.Build.props|Bootstrap/*|REV-ENGINE.bat|.gitattributes)
      has_other_release_input=true
      ;;
    *)
      ;;
  esac
done

if [[ "$has_other_release_input" == true ]]; then
  printf '%s\n' workspace-release
elif [[ "$has_shared_version_header" == true ]]; then
  if [[ "$has_launcher" == true || "$has_lib" == true ]]; then
    printf '%s\n' workspace-release
  else
    printf '%s\n' 'component-launcher component-lib'
  fi
elif [[ "$has_content" == true && ( "$has_launcher" == true || "$has_lib" == true ) ]]; then
  # A component-only publisher must never strand simultaneous Lua/assets changes.
  printf '%s\n' workspace-release
elif [[ "$has_launcher" == true && "$has_lib" == false ]]; then
  printf '%s\n' component-launcher
elif [[ "$has_lib" == true && "$has_launcher" == false ]]; then
  printf '%s\n' component-lib
elif [[ "$has_launcher" == true && "$has_lib" == true ]]; then
  # Mixed component changes keep the atomic full-release/source validation path.
  printf '%s\n' workspace-release
elif [[ "$has_content" == true ]]; then
  printf '%s\n' pantry-delta
else
  printf '%s\n' none
fi
