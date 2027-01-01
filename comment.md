Hi @pranav718, your start logic changed since I last tried this PR, so I ran it on a kind cluster again: `504f7a8` (the commit it branches from), `7d05d0a` (before today's commit) and `c4e17de` (now), side by side on the same cluster, in tiered mode with prometheus-operator's ServiceMonitor CRD.

**It does what you describe.** Here the watch list names every other CRD in the cluster:

| | `504f7a8` | `7d05d0a` | `c4e17de` |
|---|---|---|---|
| CRD already there at start (3 runs): discovery passes | 1 | 2 | **1** |
| CRD installed after 15 s: its object shows up | never | at 20.2 s | at 20.2 s |
| CRD installed 0.1 to 1.0 s after the start (6 runs): its object shows up | never | always | **always** |
| A kind on the list is not served (first pass takes 2 min), CRD there at start: its object shows up | at 120 s | at 125 s | **at 120 s** |

**One case goes the other way**, with the default watch list:

| | `504f7a8` | `7d05d0a` | `c4e17de` |
|---|---|---|---|
| Restarts in the first 15 s | 1 (5.1 s) | 1 (5.1 s) | **2 (5.1 s and 10.1 s)** |

The first restart is not from this PR: the operator's own `meshsyncs.meshery.io` CRD is not on the default list, so its ADDED event registers it and asks for a resync. That restart stops the first pass, which then ends through `defer h.finishInitialTier3Adds(nil)`. The pending add is still there, so a second resync is requested, although the pass that is just starting lists the CRDs again anyway.

@@FIX@@

Not tested: the broker output, a deployment through the operator, and delegated infra.

<details><summary>Scripts and runs</summary>

[Script](https://github.com/ANIRUDDH-001/meshsync/blob/exp-836-start-logic/proof.sh), [workflow](https://github.com/ANIRUDDH-001/meshsync/blob/exp-836-start-logic/.github/workflows/start.yml), runs: [default list](https://github.com/ANIRUDDH-001/meshsync/actions/runs/53133996288), [every CRD listed](https://github.com/ANIRUDDH-001/meshsync/actions/runs/53134665617), [with the change above](https://github.com/ANIRUDDH-001/meshsync/actions/runs/53135498595).
</details>
