#!/usr/bin/env bash
# Runs standby against a stub AWS that keeps DNS records, the health check and the
# tasks in files; needs no network, Docker, or account.

set -Eeuo pipefail

readonly REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly STANDBY="$REPO_ROOT/bin/standby"
command -v jq >/dev/null 2>&1 || { echo "SKIP: standby tests need jq"; exit 0; }
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/standby-test.XXXXXX")"
trap 'rm -rf -- "$TEST_ROOT"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

export HOME="$TEST_ROOT/home" AWS_STATE="$TEST_ROOT/aws" STANDBY_RETRY_SECONDS=0 STANDBY_DRAIN_SECONDS=0
mkdir -p "$HOME" "$AWS_STATE" "$TEST_ROOT/bin"
export PATH="$TEST_ROOT/bin:$PATH"
cat >"$TEST_ROOT/bin/aws" <<'STUB'
#!/usr/bin/env bash
cd "$AWS_STATE"
echo "$*" >>calls
option() { local name="$1"; shift; while [[ $# -gt 0 ]]; do [[ "$1" != "$name" ]] || { echo "$2"; return; }; shift; done; }
case "$1 $2" in
    "route53 list-hosted-zones") echo '{"HostedZones": [{"Id": "/hostedzone/ZPARENT", "Name": "example.com.", "Config": {"PrivateZone": false}},
        {"Id": "/hostedzone/ZPRIVATE", "Name": "app.example.com.", "Config": {"PrivateZone": true}},
        {"Id": "/hostedzone/ZOTHER", "Name": "ample.com.", "Config": {"PrivateZone": false}}]}' ;;
    "route53 get-hosted-zone") echo '{"HostedZone": {"Name": "example.com."}, "DelegationSet": {"NameServers": ["ns-2.aws", "ns-1.aws"]}}' ;;
    "route53 list-resource-record-sets") cat records ;;
    "route53 change-resource-record-sets")
        # Like Route 53: delete only exact matches, no mix of routing policies, all or nothing.
        jq --argjson batch "$(option --change-batch "$@")" '
            def same($r): .Name == $r.Name and .Type == $r.Type and .SetIdentifier == $r.SetIdentifier;
            reduce $batch.Changes[] as $c (.; $c.ResourceRecordSet as $r
                | if $c.Action == "DELETE" then (if index([$r]) then map(select(. != $r)) else error("no such record") end)
                  elif any(.[]; .Name == $r.Name and .Type == $r.Type and (.SetIdentifier | not) != ($r.SetIdentifier | not))
                    then error("simple and failover records cannot share a name")
                  else map(select(same($r) | not)) + [$r] end)' records >records.new && mv records.new records ;;
    "route53 get-health-check-status") jq -n --arg s "$(<health)" '{HealthCheckObservations: [range(10) | {StatusReport: {Status: $s}}]}' ;;
    "route53 get-health-check") cat inverted ;;
    "route53 update-health-check") [[ "$*" == *--inverted* ]] && echo True >inverted || echo False >inverted ;;
    "route53 test-dns-answer") [[ "$(<inverted)" == True ]] && echo '{"RecordData": ["198.51.100.9"]}' || echo '{"RecordData": ["203.0.113.10"]}' ;;
    "cloudformation describe-stacks")
        name="$(option --stack-name "$@")"
        [[ -e "$name.params" ]] || exit 1
        [[ "$*" != *StackStatus* ]] || { echo CREATE_COMPLETE; exit; }
        service=""
        ! grep -q ' Mode=fargate ' "$name.params" || service=service
        jq -n --arg service "$service" '{Stacks: [{Outputs: ({HealthCheckId: "check", StandbyName: "standby.aws", StandbyZone: "ZAWS",
            Cluster: $service, Service: $service} | to_entries | map({OutputKey: .key, OutputValue: .value}))}]}' ;;
    "cloudformation deploy")
        name="$(option --stack-name "$@")"
        echo "$* " >"$name.params"
        cp "$(option --template-file "$@")" "$name.yaml"
        [[ -e desired || "$*" != *" Mode=fargate "* ]] || echo 1 >desired ;;
    "cloudformation delete-stack") rm -f "$(option --stack-name "$@").params" ;;
    "ecr describe-repositories") echo registry.aws/standby-app ;;
    "ecr describe-images") echo sha256:digest ;;
    "ecr get-login-password") echo password ;;
    "dynamodb describe-table") [[ "$*" == *sessions* ]] && echo arn:aws:dynamodb:eu-west-1:1:table/sessions ;;
    "ec2 describe-vpcs") echo vpc-1 ;;
    "ec2 describe-subnets") echo '{"Subnets": [{"SubnetId": "subnet-1"}, {"SubnetId": "subnet-2"}]}' ;;
    "ecs describe-services") cat desired ;;
    "ecs update-service") option --desired-count "$@" >desired ;;
esac
STUB
cat >"$TEST_ROOT/bin/docker" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$AWS_STATE/docker"
[[ "${*: -1}" != - && "$1" != login ]] || cat >>"$AWS_STATE/docker"
STUB
# The standby is asked under its own name, the primary under its address.
cat >"$TEST_ROOT/bin/curl" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$AWS_STATE/requests"
[[ "$*" == *203.0.113.10* ]] && cat "$AWS_STATE/primary" || cat "$AWS_STATE/standby"
STUB
printf '#!/bin/sh\ncat "$AWS_STATE/nameservers"\n' >"$TEST_ROOT/bin/dig"
chmod +x "$TEST_ROOT/bin/"*

cd "$AWS_STATE"
printf 200 | tee primary >standby
echo False >inverted
echo "Success: HTTP Status Code 200, OK" >health
printf 'ns-1.aws.\nns-2.aws.\n' >nameservers
original='[{"Name":"app.example.com.","Type":"A","TTL":300,"ResourceRecords":[{"Value":"203.0.113.10"}]},{"Name":"app.example.com.","Type":"AAAA","TTL":300,"ResourceRecords":[{"Value":"2001:db8::1"}]}]'
echo "$original" >records
unchanged() { [[ "$(jq -cS . records)" == "$(jq -cS . <<<"$original")" ]]; }
refuses() { if "$STANDBY" "$@" >/dev/null 2>&1; then return 1; fi; }

"$STANDBY" init app >/dev/null
config="$HOME/.config/standby/app.conf"
[[ "$(stat -c %a "$config")" == 600 ]] || fail "the config file is not private"
bash -n "$config" || fail "the template is not valid"
refuses init app || fail "init replaced a config file"
refuses deploy ../app || fail "a path was accepted as a job name"
write_config() {
    cat >"$config" <<CONFIG
DOMAIN=app.example.com
PRIMARY_IP=203.0.113.10
REGION=eu-west-1
IMAGE=my-app
TABLES=(sessions)
APP_ENV=(NODE_ENV=production 'KEY=a=b & "c" \\ {{resolve:secretsmanager:s:SecretString:k}}')
$1
CONFIG
}

# deploy changes no DNS, and hands the settings over unharmed.
write_config ""
refuses status app || fail "a missing deployment was not reported"
"$STANDBY" deploy app >/dev/null || fail "deploy failed"
unchanged || fail "deploy changed DNS"
[[ "$(<standby-app.params)" == *" HostedZoneId=ZPARENT "*" Image=registry.aws/standby-app@sha256:digest "* ]] || fail "the zone or image is wrong"
[[ "$(<standby-app.params)" == *"TableArns=arn:aws:dynamodb:eu-west-1:1:table/sessions,arn:aws:dynamodb:eu-west-1:1:table/sessions/index/*"* ]] || \
    fail "the table rights are wrong"
[[ "$(sed -n 's/^ *Variables: //p' standby-app.yaml | jq -r '.KEY, .NODE_ENV, .PORT')" == \
    $'a=b & "c" \\ {{resolve:secretsmanager:s:SecretString:k}}\nproduction\n8080' ]] || fail "the app settings are damaged"
[[ "$(sed -n 's/^ *Environment: \[/[/p' standby-app.yaml | jq 'length')" == 5 ]] || fail "the task settings are missing"
grep -q -- '--provenance=false' docker && grep -q '^FROM my-app$' docker || fail "the image was not wrapped for Lambda"
grep -q -- '--connect-to app.example.com:443:standby.aws:443 https://app.example.com/' requests || fail "the standby was not tested"
[[ ! -e standby-app-watch.params ]] || fail "an alarm was created without an email or a service"
write_config "TABLES=(typo)"
refuses deploy app || fail "a missing table was accepted"
write_config "APP_ENV=(wrong)"
refuses deploy app || fail "a setting without a value was accepted"
write_config ""

# activate previews, and refuses whatever would break the site.
"$STANDBY" activate app | grep -q "Preview only" || fail "preview is not the default"
unchanged || fail "preview changed DNS"
echo "Failure: timeout" >health
refuses activate --apply app || fail "failover was turned on with an unreachable server"
echo "Success: OK" >health
echo other.dns. >nameservers
refuses activate --apply app || fail "a zone that is not in use was accepted"
printf 'ns-1.aws.\nns-2.aws.\n' >nameservers
jq -c '.[0] += {SetIdentifier: "blue", Weight: 1}' <<<"$original" >records
refuses activate --apply app || fail "another routing policy was replaced"
echo "$original" >records

"$STANDBY" activate --apply app >/dev/null
"$STANDBY" activate --apply app >/dev/null
[[ "$(jq -c 'map([.Type, .Failover, .HealthCheckId, .AliasTarget.DNSName, .AliasTarget.EvaluateTargetHealth]) | sort' records)" == \
    '[["A","PRIMARY","check",null,null],["A","SECONDARY",null,"standby.aws",true]]' ]] || fail "the failover records are wrong"
refuses remove --apply app || fail "a standby in use was removed"

# A forced failover needs a working standby; a failback needs a working server.
printf 503 >standby
refuses failover app || fail "traffic moved to a broken standby"
[[ "$(<inverted)" == False ]] || fail "a refused failover changed the health check"
printf 200 >standby
"$STANDBY" failover app >/dev/null
grep -q 'update-health-check .*--disabled --inverted' calls || fail "a stopped server would get its traffic back"
"$STANDBY" status app | grep -q "goes to the standby (198.51.100.9)" || fail "status does not show the standby"
printf 503 >primary
refuses failback app || fail "traffic returned to a broken server"
[[ "$(<inverted)" == True ]] || fail "a refused failback changed the health check"
printf 200 >primary
"$STANDBY" failback app >/dev/null
[[ "$(<inverted)" == False ]] || fail "failback did not return the traffic"

"$STANDBY" deactivate app >/dev/null
if unchanged; then fail "the preview of deactivate changed DNS"; fi
"$STANDBY" deactivate --apply app >/dev/null
unchanged || fail "deactivate did not restore the original records"

# Fargate: tasks run only for tests and outages.
write_config "MODE=fargate"$'\n'"COUNT=2"
"$STANDBY" deploy app >/dev/null
[[ "$(<desired)" == 0 ]] || fail "the tasks keep running after deploy"
grep -q 'desired-count 2' calls || fail "the test did not start the tasks"
grep -q ' Service=service Count=2 ' standby-app-watch.params || fail "the alarm does not start the service"
printf 503 >standby
refuses check app || fail "a broken standby passed the check"
[[ "$(<desired)" == 0 ]] || fail "a failed check left tasks running"
printf 200 >standby
echo "Failure: timeout" >health
"$STANDBY" check app >/dev/null
[[ "$(<desired)" == 2 ]] || fail "a check during an outage stopped the tasks"
echo "Success: OK" >health
echo 0 >desired
"$STANDBY" activate --apply app >/dev/null
"$STANDBY" failover app >/dev/null
"$STANDBY" check app >/dev/null
[[ "$(<desired)" == 2 ]] || fail "the tasks stopped during a forced failover"
"$STANDBY" failback app >/dev/null
[[ "$(<desired)" == 0 ]] || fail "the tasks keep running after failback"
"$STANDBY" deactivate --apply app >/dev/null
"$STANDBY" remove app >/dev/null
[[ -e standby-app.params ]] || fail "the preview of remove deleted the standby"
"$STANDBY" remove --apply app >/dev/null
[[ ! -e standby-app.params && ! -e standby-app-watch.params ]] || fail "the standby was not removed"

# The function of the alarm, with a stub of its library.
mkdir "$TEST_ROOT/python"
sed -n '/ZipFile: |/,/^  [A-Z]/p' "$REPO_ROOT/lib/standby-watch.yaml" | sed '1d;$d' | sed 's/^ \{10\}//' >"$TEST_ROOT/python/index.py"
cat >"$TEST_ROOT/python/boto3.py" <<'PYTHON'
import sys
class client:
    def __init__(self, name, region_name=None): pass
    def get_health_check(self, HealthCheckId): return {"HealthCheck": {"HealthCheckConfig": {"Inverted": sys.argv[2] == "forced"}}}
    def update_service(self, cluster, service, desiredCount): print(desiredCount)
PYTHON
scaler() {
    (cd "$TEST_ROOT/python" && HEALTH_CHECK=c SERVICE_REGION=r CLUSTER=c SERVICE=s COUNT=2 python3 -c '
import sys, index
index.handler({"alarmData": {"state": {"value": sys.argv[1]}}}, None)' "$@")
}
[[ "$(scaler ALARM normal)/$(scaler OK normal)/$(scaler OK forced)" == 2/0/ ]] || fail "the alarm function scales wrongly"

echo "PASS: standby tests"
