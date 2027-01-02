#!/bin/bash
# Three builds of MeshSync watch one kind cluster side by side; a ServiceMonitor CRD plus one object is installed at a chosen moment.
set -u
KC="$HOME/.kube/config"   # each build gets its own home: they all write ~/.meshery
E='"Events":["ADDED","MODIFIED","DELETED"]'
res() { printf '{"Resource":"%s",%s}' "$1" "$E"; }
SHORT="$(res namespaces.v1.),$(res pods.v1.),$(res customresourcedefinitions.v1.apiextensions.k8s.io)"
# "iso": the cluster's own meshsyncs CRD is listed too; otherwise its ADDED event alone restarts discovery once, in every build
ISO="$SHORT,$(res meshsyncs.v1alpha1.meshery.io)"
SLOW="$ISO,$(res widgets.v1.not-served.example.com)"   # one kind the cluster does not serve: a long first pass
SLOW_NO_ISO="$SHORT,$(res widgets.v1.not-served.example.com)"   # first pass cut short by the meshsyncs CRD
BUILDS="${BUILDS:-base before after}"; bad=0
install() { kubectl apply -f crds/sm.yaml > /dev/null; for i in $(seq 1 100); do kubectl apply -f crds/sm-obj.yaml > /dev/null 2>&1 && return; sleep 0.1; done; }
remove() { kubectl delete crd servicemonitors.monitoring.coreos.com --ignore-not-found > /dev/null; }
at() { sleep "$(awk -v a="$1" -v s="$T0" -v n="$(date +%s.%N)" 'BEGIN{d=s+a-n; print (d>0)?d:0}')"; }
run() { # label whitelist install-at remove-at length   ("-" = not; install-at "pre" = before the start)
  remove; [ "$3" = pre ] && install
  kubectl -n meshery delete meshsyncs.meshery.io meshery-meshsync --ignore-not-found > /dev/null
  jq -n --arg w "$2" '{apiVersion:"meshery.io/v1alpha2",kind:"MeshSync",metadata:{name:"meshery-meshsync",namespace:"meshery"},
    spec:{"watch-list":{data:({whitelist:$w,"tier-config":"{\"mode\":\"tiered\"}"}|with_entries(select(.value!="")))}}}' | kubectl apply -f - > /dev/null
  T0=$(date +%s.%N)
  for b in $BUILDS; do
    mkdir -p "out/$1-$b"
    (cd "out/$1-$b"; mkdir -p home; HOME="$PWD/home" KUBECONFIG="$KC" DEBUG=true ../../meshsync-$b -output file -outputFile out.yaml -stopAfter "$5" 2>&1 | perl -MTime::HiRes=time -ne 'BEGIN{$|=1;$s=shift} printf "%.1f %s", time-$s, $_' "$T0" > log) &
  done
  case $3 in pre|-) ;; *) at "$3"; install; echo "$1: installed at $3 s, done at $(awk -v n="$(date +%s.%N)" -v s="$T0" 'BEGIN{printf "%.1f",n-s}') s";; esac
  [ "$4" != - ] && { at "$4"; remove; }
  wait
  for b in $BUILDS; do
    l="out/$1-$b/log"
    passes=$(grep -c "Pipeline started" "$l"); seen=$(grep -E "Received ADD event for: probe-sm/" "$l" | head -1 | cut -d' ' -f1)
    printf '| %-14s | %-6s | passes %s | object first seen at %s s | restarts at %s |\n' "$1" $b "$passes" "${seen:-never}" "$(grep "Starting new discovery process" "$l" | cut -d' ' -f1 | tr '\n' ' ')"
    [ "$passes" -ge 1 ] || { bad=1; echo "NO DISCOVERY in $1-$b"; }
  done
}
case $CASE in
  start)   for i in 1 2 3; do run start-$i "[$SHORT]" pre - 25s; done;;
  later)   run later "[$ISO]" 15 40 60s; run no-crd-list "" 15 40 60s;;
  race-a)  for d in 0.0 0.3 0.6 0.9; do run race-$d "[$SHORT]" $d - 30s; done;;
  race-b)  for d in 1.2 1.5 2.0 3.0; do run race-$d "[$SHORT]" $d - 30s; done;;
  slow)    run slow "[$SLOW]" 10 - 200s;;
  default) run default "" pre - 240s;;
  iso-start) for i in 1 2 3; do run iso-start-$i "[$ISO]" pre - 25s; done; run iso-later "[$ISO]" 15 40 60s;;
  iso-race)  for d in 0.0 0.1 0.2 0.3 0.4 0.6 1.0; do run iso-race-$d "[$ISO]" $d - 20s; done;;
  drop)      for n in 1 2 3; do run default-$n "" pre - 25s; done
             for n in 1 2 3; do run iso-start-$n "[$ISO]" pre - 15s; done
             for d in 0.0 0.1 0.3 1.0; do run iso-race-$d "[$ISO]" $d - 15s; done;;
  cut)       for d in 2.0 4.9; do run cut-short-$d "[$SLOW_NO_ISO]" $d - 145s; done;;
  long)      NOCRD="[$(res namespaces.v1.),$(res pods.v1.)]"
             run nocrd-start "$NOCRD" pre - 25s; run nocrd-later "$NOCRD" 15 - 40s; run default-long "" pre - 200s;;
  iso-slow)  run iso-slow-pre "[$SLOW]" pre - 170s; run iso-slow-10 "[$SLOW]" 10 - 200s;;
esac
exit $bad
