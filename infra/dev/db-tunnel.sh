#!/usr/bin/env bash
# Forward a local port to the private RDS instance through the running ECS task.
# Usage: ./db-tunnel.sh [local_port]   (default 13306, to avoid a local MySQL on 3306)
# Requires the AWS CLI and the Session Manager plugin.
set -euo pipefail

export AWS_PROFILE=way-tf
export AWS_REGION=ap-northeast-2

cluster=way-dev
service=way-server
local_port="${1:-13306}"

task_arn="$(aws ecs list-tasks --cluster "$cluster" --service-name "$service" \
  --desired-status RUNNING --query 'taskArns[0]' --output text)"
if [[ "$task_arn" != arn:* ]]; then
  echo "No running task in $cluster/$service." >&2
  exit 1
fi

runtime_id="$(aws ecs describe-tasks --cluster "$cluster" --tasks "$task_arn" \
  --query "tasks[0].containers[?name=='way-server'].runtimeId | [0]" --output text)"
endpoint="$(terraform -chdir="$(dirname "$0")" output -raw rds_endpoint)"

echo "Connect with: mysql -h 127.0.0.1 -P $local_port -u way_admin -p way"

aws ssm start-session \
  --target "ecs:${cluster}_${task_arn##*/}_${runtime_id}" \
  --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters "{\"host\":[\"${endpoint%:*}\"],\"portNumber\":[\"3306\"],\"localPortNumber\":[\"$local_port\"]}"
