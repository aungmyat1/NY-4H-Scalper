# NY4H-ENGINEERING-REWORK-01 — M0 approval package

Status: **PENDING OWNER POLICY RESOLUTION AND INDEPENDENT CHECKER — NO IMPLEMENTATION OR TRADING AUTHORIZED**.
Date: 2026-12-21 (Owner local date).
Audited baseline: `f83440d9f508ac4653f5cf7864193580e04921e3`; tree `9a36e0e405e1803e253eadd4b4d7ef1022372485`.
Canonical TM100: `ea/TradeMgmt_Core.mqh`; baseline blob `6ca279dfdb7befa2829ee2ea8df10c035c8fb9c5`; Maker-reported SHA256 `205e2263dc88891364132881e1952ab19fb09b75ef54eb9c1cafee12fd7ee979`.

This document consolidates the uploaded Maker Revision 2 specification and the Owner's latest UI selections for review. It is not a Checker verdict or approval. Remote tracked tree and governance were inspected; local untracked/ignored files cannot be inspected through GitHub. Maker previously reported searching local artifacts. No matching rework approval package was identified in the remote tree. Existing review and historical evidence are preserved. Local Maker must repeat the artifact search before adoption.

## 1. Owner decision register

All values below are candidates, not effective presets. Stricter existing approved limits remain binding; unresolved conflicts block admission. Demo only; no live scope.

| ID | Policy | Owner selection / proposed detail | Status |
|---|---|---|---|
| D01 | Manual BTCUSD initial risk | 0.50% balance, pre-entry sizing | Selected, formal approval pending |
| D02 | AutoEntry maximum | 0.50% equity per trade (supersedes earlier 0.25% candidate only) | Selected, formal approval pending |
| D03 | Aggregate initial risk | 0.50% equity | Selected, scope pending |
| D04 | Producer health | Mandatory heartbeat plus independent quote, indicator, detector and publication health | Selected; thresholds pending |
| D05 | ATR failure | ATR_ONLY; preserve existing protection and pause trailing; reconsider same closed bar on recovery | Selected |
| D06 | Manual BTCUSD trailing | M5 ATR14 x2.00 | Selected; unvalidated |
| D07 | External edits | Preserve tighter SL; pause/alert on conflicting TP or risk-increasing edits | Selected |
| D08 | BE | Activate at +1R; estimated cost-adjusted BE, not guaranteed net BE | Selected; missing-cost behavior pending |
| D09 | Partial TP | Disabled; full-volume runner subject to valid hard TP | Selected; hard TP policy pending |
| D10 | Adoption | Existing position adoption off by default | Selected |
| D11 | Initial test scope | Offline/fixture-only first | Selected; execution approval pending |
| D12 | Emergency protection | Proposed: block new entries, retain reservation, reconcile and alert; preserve valid protection; no automatic widening, closing, reducing or emergency modification without separate explicit policy | OPEN |
| D13 | Aggregate scope | Proposed: all positions (including manual/foreign magic), pending orders and unresolved reservations in the same account/server; no hedge netting credit; no double-counting reconciled exposure | OPEN |
| D14 | Risk valuation | Proposed: conservative frozen initial risk, no release merely from trailing SL; include estimated costs, remaining pending volume and unresolved exposure; unknown SL/conversion/equity blocks new entries | OPEN |
| D15 | Existing limits | Confirm authoritative cash, percentage, daily loss, account and symbol limits; apply strictest | OPEN |
| D16 | Missing cost data | Proposed: do not claim cost-adjusted BE; preserve protection and alert until reliable inputs or separately approved buffered BE policy | OPEN |
| D17 | Hard TP | Proposed: preserve valid setup-specific target strictly above virtual 1R; default 2R only if explicitly approved; reject incompatible plan | OPEN |
| D18 | Freshness and retry bounds | Define quote, heartbeat, detector, publication, clock skew, retry and expiry limits in Checker-reviewed contract | OPEN |

Account-wide lock coordinates participating instances only. External manual/foreign activity can race it; refresh immediately before submission and reconcile afterward. Aggregate cap is an admission invariant, not a guarantee against slippage or external exposure. Risk reservations survive restart and unknown submissions. Do not silently clamp invalid registry risk. Balance/equity and account currency conversion must be reliable; minimum lot exceeding cap rejects.

## 2. Finding register (all OPEN)

Source anchors refer to audited baseline, not future line numbers. A = ea/Scalp_AutoEntry_100USD/Scalp_AutoEntry_100USD_EA.mq5; T = ea/TradeMgmt_Core.mqh; S = indicators/Scalp_MultiSymbol_Scanner.mq5. Static findings are not reproduced broker incidents.

| ID | Priority | Finding / source anchor |
|---|---|---|
| AUD-01 | P0 | Retry reuses volume after quote/SL change; A 591–629 |
| AUD-02 | P0 | Boolean treated as execution; A 611–659 |
| AUD-03 | P0 | TP incompatible with virtual 1R; A 503–512, T 208–217 |
| AUD-04 | P1 | Manual USD10 differs from percentage pre-entry workflow; manual wrapper 7–12 |
| AUD-05 | P1 | Missing ATR activates fixed fallback; T 264–269 |
| AUD-06 | P1 | External protection conflict/race; T 156–177,237–243 |
| AUD-07 | P1 | Buffered BE not net BE; T 255–260 |
| AUD-08 | P1 | Preset drift; manual x1.25/5 points vs AutoEntry BTC reference x1.75/100 |
| AUD-09 | P2 | Enabled filenames contain disarmed values |
| AUD-10 | P1 | Claim before admission consumes transient signals; A 1269–1284,1404–1419 |
| AUD-11 | P1 | Producer identity not bound; A 1309–1336 |
| AUD-12 | P1 | Heartbeat advisory; A 1382–1405 |
| AUD-13 | P1 | Registry accepts up to 100%; A 1328–1331 |
| AUD-14 | P1 | Heartbeat before detector completion; S 1096–1112 |
| AUD-15 | P2 | Wall-clock scan scheduling; S 1103–1115 |
| AUD-16 | P2 | CSV contention/expiry risk, not reproduced; S 433–458,475–477,521–526 |
| AUD-17 | P0 | Initial sizing before final stop normalization; A 591–605 |
| AUD-18 | P0 | Retry conditioned on Boolean and retcode; A 611–629 |
| AUD-19 | P0 | Emergency post-fill policy gap; A 640–659 |
| AUD-20 | P1 | Retry versus at-most-one-submission specification conflict |
| AUD-21 | P1 | Same-bar ATR recovery coverage gap; T 264–275 |
| AUD-22 | P1 | Aggregate reservation policy gap; A 409–469 |

## 3. Revised engineering contract

Reuse canonical sources; archived V2.03 is not active V3.00. Verify deployment aliases and resolved includes, EX5 provenance and effective presets; preserve diagnostic and legacy evidence. No new engine or adaptive MTF Bias V2 in M1–M6.

Admission: validate identity/health/expiry and fresh quote; normalize SL/TP to tick grid and broker constraints; calculate risk from final prices; round volume down; recompute risk and all caps/margin; check TM100 compatibility; acquire account/server lock and refresh exposure; persist and flush unique intent and reservation before any write. Every permitted retry reruns full admission. Classify retcodes independently of Boolean; reconcile order/deal/position/volume and actual protection. Unknown or partial/pending outcomes retain reservations and block further exposure-creating attempts. Only authoritative rejection plus proof of no remaining order/deal permits a new uniquely identified attempt. Never infer not-sent from missing local result.

Lifecycle: RECEIVED → CLAIMED → ADMITTED / RETRYABLE / FINAL_REJECTED → INTENT_DURABLE → SUBMITTED_OR_UNKNOWN → AUTHORITATIVE_REJECTED / PARTIAL / FILLED → PROTECTION_VERIFIED or FILLED_PROTECTION_UNVERIFIED. Expiry prevents new submissions but never cancels reconciliation obligations. Storage/lock failure blocks new entry. Define atomic records, flush, commit markers, corruption detection and restart recovery; no exactly-once claim without evidence.

TM100: frozen R and policy fingerprint survive restart; ATR-only missing/stale data pauses trailing without consuming same-bar opportunity; preserve tighter SL; pause on conflicting external edits; reread immediately before mutation, acknowledging non-atomic broker races. Manual sizing is separate from post-entry management. No guaranteed net BE.

Bus/scanner: bind schema, producer build/configuration, account/server, signal and attempt IDs, timestamps, expiry, reservation and broker IDs. Separate process/quote/indicator/detector/publication health. Monotonic elapsed scheduling, broker timestamps for market validity. Bounded CSV retry before expiry; no duplicate or expired entry.

## 4. Independent Checker handoff

Separate reviewer must independently inspect pinned source and adjudicate all 22 findings, severity and evidence; challenge final risk arithmetic, reservations, partial fills, retcodes, unknown history, post-fill policy, external edits, crash boundaries and lock scope. Verify canonical and alias source/include/binary/preset identities and distinguish diagnostic ATR x0.25 from production x1.25 and candidate x2.00. Review all Owner decisions and governance conflicts. No self-certification by Maker.

Required output: reviewer identity, reviewed commit/tree and exact specification blob/commit, decision register version, finding-by-finding verdict, assumptions challenged, evidence references, unresolved blockers, PASS or REWORK. PASS is specification approval only, not implementation or runtime certification.

## 5. Work packages and acceptance

M0 policy and Checker; M1 admission/reconciliation designed jointly with M3; M2 TM100; M3 durable bus; M4 scanner health; M5 preset/build identity; M6 independent validation; M7 separately authorized Demo shadow; M8 separately authorized controlled Demo execution.

| AC | Required future evidence |
|---|---|
| 11 | BUY/SELL normalized final risk and volume, minimum lot, costs, margin and caps |
| 12 | Boolean/retcode matrix; no false EXECUTED |
| 13 | Unknown/pending blocks; only reconciled rejection allows retry |
| 14 | Full/partial/delayed fill and protection reconciliation |
| 15 | ATR-only missing/stale data preserves protection |
| 16 | Same-bar ATR recovery, no duplicate/loosening |
| 17 | Concurrent symbols, pending orders, unknown reservations and aggregate scope |
| 18 | Producer/schema/config mismatch blocks |
| 19 | Preview/disarmed zero broker writes, including restart |
| 20 | Effective preset fingerprint |
| 21 | Canonical/alias resolved include and build parity |
| 22 | Independent-chart CSV contention, expiry, duplicate prevention |
| 23 | Storage/flush/lock failure blocks new entry, preserves protection |
| 24 | Historical artifacts unchanged |

Additional cases: invalid stops, stale quote, rejection, margin failure, external edits, crash at every intent/send/reconcile boundary, restart, multiple symbols, production and approved candidate ATR profiles. Record source/include hashes, compiler, binary, preset/effective inputs, environment, raw outputs. All tests unrun here. Proposed release thresholds: zero unresolved P0, zero unauthorized writes, zero duplicate exposure, zero false EXECUTED, all applicable mandatory tests pass, zero compile errors/warnings, independent Checker PASS. Mechanical success does not establish edge.

## 6. Authorization gates — separate records required

| Gate | Required evidence | Status |
|---|---|---|
| G0 Owner policy resolution | Explicit decisions D01–D18, emergency and aggregate scope, stricter limits | PENDING |
| G1 Independent Checker | PASS tied to exact approved specification identity | PENDING |
| G2 Implementation | Owner explicitly approves commit/spec, work packages, permitted files, test scope and stop conditions | NOT AUTHORIZED |
| G3 Build | Separate approved compiler/build identity and resolved dependencies | NOT AUTHORIZED |
| G4 Deployment | Separate approved terminal/account/server, environment, binary and effective presets | NOT AUTHORIZED |
| G5 Shadow | Separate read-only Demo observation approval and acceptance evidence | NOT AUTHORIZED |
| G6 Demo execution | Separate explicit mission, passed safety gates and execution limits | NOT AUTHORIZED |
| G7 Live execution | Separate live qualification and explicit approval; outside this mission | NOT AUTHORIZED |

Owner approval record template (do not fill on Owner's behalf): identity/date; exact spec commit/blob; resolved D01–D18 values; Checker report identity/verdict; approved work packages; permitted testing scope; prohibited actions; expiry/stop conditions; explicit approval statement.

No source changes, compile-for-deployment, terminal installation, chart attachment, settings changes, orders, cancellations, modifications or closures authorized by this document. Draft PR creation or merge is not implementation, deployment or trading approval. Preserve preview/disarmed defaults.
