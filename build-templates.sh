#!/bin/sh
# Builds templates.json from the template.json file of each stack.
# Run this after you change, add or remove a template.json file.
#
# Portainer replaces each id with the position in the list, so the ids are only
# numbers in directory order. Do not put an id in a template.json file.

set -e

cd "$(dirname "$0")"

# The sort order of the directories must be the same on each computer.
export LC_ALL=C

# Write to a temporary file first: an error must not damage templates.json.
temporaryTemplatesFile=templates.json.tmp
trap 'rm -f "$temporaryTemplatesFile"' EXIT

jq --indent 4 -s '{
    version: "3",
    templates: (to_entries | map({id: (.key + 1)} + (.value | del(.id))))
}' */template.json > "$temporaryTemplatesFile"

mv "$temporaryTemplatesFile" templates.json
