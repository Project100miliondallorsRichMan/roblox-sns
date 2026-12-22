run_on_server() {
  local parameters command_id status
  parameters=$(jq -n --arg script "$2" '{commands: ["set -euo pipefail", $script]}')
  command_id=$(aws ssm send-command --instance-ids "$1" --document-name AWS-RunShellScript \
    --parameters "$parameters" --query Command.CommandId --output text)
  for _ in $(seq 180); do
    sleep 5
    status=$(aws ssm get-command-invocation --instance-id "$1" --command-id "$command_id" \
      --query Status --output text 2>/dev/null || echo Pending)
    case "$status" in
      Pending | InProgress | Delayed) continue ;;
    esac
    aws ssm get-command-invocation --instance-id "$1" --command-id "$command_id" \
      --query '[StandardOutputContent,StandardErrorContent]' --output text
    [ "$status" = Success ] && return 0
    break
  done
  echo "서버 명령 실패: $status ($command_id)" >&2
  return 1
}
