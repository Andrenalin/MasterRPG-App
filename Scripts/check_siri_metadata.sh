#!/bin/zsh
# Runs the Siri Integration Advisor (sirimetadataanalyzer) on a built MasterRPG app and prints the
# tool count and the findings. Build first; the analyzer reads the build output, not the source.
#
#   Scripts/check_siri_metadata.sh /path/to/MasterRPG.app
#
# Exit status 0: no error-level findings. 2: error-level findings. 1: the analysis could not run.
# Accepted findings (see Docu/Siri_Integration.md): SMA203 on the item entities, SMA604 on
# IntentDiceType, SMA701 on four intents, SMA102 (an info about the tool count).
set -euo pipefail
app="${1:?usage: check_siri_metadata.sh /path/to/MasterRPG.app}"
xcrun sirimetadataanalyzer "$app" --format text
