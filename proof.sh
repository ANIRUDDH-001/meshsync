#!/bin/bash
# master and the fix watch one cluster side by side. A row: list, tier config, build, ServiceMonitors and CRDs in the output, logged errors.
set -u
E='"Events":["ADDED","MODIFIED","DELETED"]'
SHORT="[{\"Resource\":\"namespaces.v1.\",$E},{\"Resource\":\"pods.v1.\",$E}]"
bad=0
one() { # label whitelist tier-config expected-master expected-fix flags
  kubectl delete crd servicemonitors.monitoring.coreos.com --ignore-not-found > /dev/null
  kubectl apply -f crds/sm.yaml > /dev/null
  kubectl wait --for=condition=Established crd/servicemonitors.monitoring.coreos.com > /dev/null
  for i in $(seq 1 40); do kubectl apply -f crds/sm-obj.yaml > /dev/null 2>&1 && break; sleep 0.5; done
  kubectl -n meshery delete meshsyncs.meshery.io meshery-meshsync --ignore-not-found > /dev/null
  [ -n "$2$3" ] && jq -n --arg w "$2" --arg t "$3" '{apiVersion:"meshery.io/v1alpha2",kind:"MeshSync",metadata:{name:"meshery-meshsync",namespace:"meshery"},
    spec:{"watch-list":{data:({whitelist:$w,"tier-config":$t}|with_entries(select(.value!="")))}}}' | kubectl apply -f - > /dev/null # neither: no CR, MeshSync uses its defaults
  for b in master fix; do
    mkdir -p out/$1-$b; (cd out/$1-$b; DEBUG=true ../../meshsync-$b -output file -outputFile out.yaml $6 > log 2>&1; echo "exit=$?" >> log) &
  done; wait
  for b in master fix; do
    sm=$(grep -cE '^ *kind: ServiceMonitor$' out/$1-$b/out.yaml); crd=$(grep -cE '^ *kind: CustomResourceDefinition$' out/$1-$b/out.yaml)
    want=$4; [ $b = fix ] && want=$5
    [ "$((sm > 0))" = "$want" ] || { bad=1; echo "UNEXPECTED:"; }
    printf '| %-22s | %-6s | ServiceMonitor %s | CRDs %s | %s |\n' "$1" $b "$sm" "$crd" "$(tail -1 out/$1-$b/log)"
  done
}
case $CASE in
short)
  one short-none "$SHORT" "" 1 1 "-stopAfter 30s"
  one short-tiered "$SHORT" '{"mode":"tiered"}' 0 1 "-stopAfter 30s"
  one short-tiered-disabled "$SHORT" '{"mode":"tiered","disabledInfra":["prometheus-operator"]}' 0 0 "-stopAfter 30s"
  one short-tiered-one-shot "$SHORT" '{"mode":"tiered","enabledInfra":["prometheus-operator"]}' 0 1 "-exitAfterSync"
  one with-crds-tiered "${SHORT%]},{\"Resource\":\"customresourcedefinitions.v1.apiextensions.k8s.io\",$E}]" '{"mode":"tiered"}' 1 1 "-stopAfter 30s";;
default-none) one default-none "" '{"mode":"whitelist-blacklist"}' 1 1 "-stopAfter 300s";;
default-no-cr) one default-no-cr "" "" 1 1 "-stopAfter 300s";;
default-tiered) one default-tiered "" '{"mode":"tiered"}' 0 1 "-stopAfter 180s";;
esac
exit $bad
