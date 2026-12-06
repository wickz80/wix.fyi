#!/usr/bin/env bash
set -euo pipefail

site_dir=${1:-public}
site_bucket=www.wix.fyi
distribution_id=E3PRC6LVV454J

[[ -s "$site_dir/index.html" ]] || { echo "Build the website before deploying." >&2; exit 1; }

aws s3 sync "$site_dir/" "s3://$site_bucket/" \
    --no-progress --only-show-errors \
    --exclude 'loop' --exclude 'loop/*' \
    --exclude 'lab' --exclude 'lab/*' \
    --exclude 'visual-assistant' --exclude 'visual-assistant/*' \
    --exclude 'index.html'

# Publish the homepage after its supporting files are available.
aws s3 cp "$site_dir/index.html" "s3://$site_bucket/index.html" \
    --content-type text/html --no-progress --only-show-errors

# Invalidate only namespaces present in this site's build.
invalidation_paths=('/')
for entry in "$site_dir"/*; do
    [[ -e "$entry" ]] || continue
    name=${entry##*/}
    case "$name" in lab|loop|visual-assistant) continue ;; esac
    encoded=$(node -p 'encodeURIComponent(process.argv[1])' -- "$name")
    invalidation_paths+=("/$encoded")
    if [[ -d "$entry" ]]; then
        invalidation_paths+=("/$encoded/*")
    fi
done
invalidation_id=$(aws cloudfront create-invalidation --distribution-id "$distribution_id" \
    --paths "${invalidation_paths[@]}" --query Invalidation.Id --output text)
aws cloudfront wait invalidation-completed --distribution-id "$distribution_id" --id "$invalidation_id"

curl --fail --silent --show-error --retry 4 --retry-all-errors https://wix.fyi/ | cmp "$site_dir/index.html" -
