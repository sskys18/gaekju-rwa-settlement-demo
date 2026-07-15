import { useEffect, useState } from "preact/hooks";
import {
  closeBatch,
  createIssuance,
  createNavUpdate,
  createTrade,
  getBatchStatus,
  type SubmissionStatus,
} from "../lib/api";

const FIXTURE = {
  assetId: "1",
  assetName: "Demo SPC Unit",
  treasury: "0x000000000000000000000000000000000000000a",
  investorA: "0x0000000000000000000000000000000000000001",
  investorB: "0x0000000000000000000000000000000000000002",
  attestor: "0x0000000000000000000000000000000000000003",
  issuanceUnits: 1000,
  issuancePriceE18: "1000000000000000000000",
  tradeUnits: 100,
  tradePriceE18: "1020000000000000000000",
  navE18: "1050000000000000000000",
  asOfTimestamp: 1735689600,
} as const;

const actions = ["Issue", "Trade", "NAV", "Close batch"] as const;
type Action = (typeof actions)[number];

function StatusPill({ status }: { status: SubmissionStatus }) {
  return <span class={`rwa-status rwa-status--${status}`}>{status}</span>;
}

export default function RwaDemo() {
  const [completedActions, setCompletedActions] = useState<Action[]>([]);
  const [latestStatus, setLatestStatus] = useState<SubmissionStatus | null>(null);
  const [batchNonce, setBatchNonce] = useState<number | null>(null);
  const [txHash, setTxHash] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);

  useEffect(() => {
    if (batchNonce === null) return;

    let cancelled = false;
    let timer: number | undefined;
    const poll = async () => {
      try {
        const batch = await getBatchStatus(batchNonce);
        if (cancelled) return;

        setLatestStatus(batch.status);
        setTxHash(batch.txHash ?? null);
        if (batch.status !== "confirmed" && batch.status !== "failed") {
          timer = window.setTimeout(poll, 1500);
        }
      } catch (cause) {
        if (!cancelled) {
          setError(cause instanceof Error ? cause.message : "Unable to fetch batch status.");
        }
      }
    };

    void poll();
    return () => {
      cancelled = true;
      if (timer !== undefined) window.clearTimeout(timer);
    };
  }, [batchNonce]);

  async function submit(action: Action) {
    setError(null);
    setIsSubmitting(true);

    try {
      if (action === "Issue") {
        const response = await createIssuance({
          assetId: FIXTURE.assetId,
          investor: FIXTURE.investorA,
          units: FIXTURE.issuanceUnits,
          priceE18: FIXTURE.issuancePriceE18,
        });
        setLatestStatus(response.status);
      } else if (action === "Trade") {
        const response = await createTrade({
          assetId: FIXTURE.assetId,
          buyer: FIXTURE.investorB,
          seller: FIXTURE.investorA,
          units: FIXTURE.tradeUnits,
          priceE18: FIXTURE.tradePriceE18,
        });
        setLatestStatus(response.status);
      } else if (action === "NAV") {
        const response = await createNavUpdate({
          assetId: FIXTURE.assetId,
          navE18: FIXTURE.navE18,
          asOfTimestamp: FIXTURE.asOfTimestamp,
          attestor: FIXTURE.attestor,
        });
        setLatestStatus(response.status);
      } else {
        const response = await closeBatch();
        setBatchNonce(response.batchNonce);
        setLatestStatus(response.status);
      }

      setCompletedActions((completed) => [...completed, action]);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Unable to submit this step.");
    } finally {
      setIsSubmitting(false);
    }
  }

  return (
    <section class="rwa-demo" aria-label="RWA settlement flow">
      <div class="rwa-fixture">
        <p class="rwa-eyebrow">DETERMINISTIC FIXTURE</p>
        <h2>{FIXTURE.assetName} <span>assetId {FIXTURE.assetId}</span></h2>
        <dl>
          <div><dt>Treasury</dt><dd>{FIXTURE.treasury}</dd></div>
          <div><dt>Investor A</dt><dd>{FIXTURE.investorA}</dd></div>
          <div><dt>Investor B</dt><dd>{FIXTURE.investorB}</dd></div>
          <div><dt>Attestor</dt><dd>{FIXTURE.attestor}</dd></div>
        </dl>
      </div>

      <ol class="rwa-stepper">
        {actions.map((action, index) => {
          const complete = completedActions.includes(action);
          const ready = index === completedActions.length;
          return (
            <li class={complete ? "is-complete" : ""} key={action}>
              <span class="rwa-step-index">0{index + 1}</span>
              <div>
                <strong>{action}</strong>
                <p>{[
                  "1,000 units at 1000e18 to Investor A",
                  "100 units at 1020e18 from A to B",
                  "NAV 1050e18, attested",
                  "Submit the deterministic batch",
                ][index]}</p>
              </div>
              <button type="button" disabled={!ready || isSubmitting} onClick={() => void submit(action)}>
                {complete ? "Queued" : action}
              </button>
            </li>
          );
        })}
      </ol>

      <div class="rwa-result" aria-live="polite">
        <p class="rwa-eyebrow">SUBMISSION</p>
        {latestStatus ? <StatusPill status={latestStatus} /> : <p>Run the flow to submit the batch.</p>}
        {batchNonce !== null && <p>Batch nonce: {batchNonce}</p>}
        {txHash && <p class="rwa-hash">txHash: {txHash}</p>}
        {error && <p class="rwa-error" role="alert">{error}</p>}
      </div>

      <aside class="rwa-summary">
        <p class="rwa-eyebrow">EXPECTED SETTLEMENT</p>
        <dl>
          <div><dt>Investor A</dt><dd>900 units</dd></div>
          <div><dt>Investor B</dt><dd>100 units</dd></div>
          <div><dt>Total supply</dt><dd>1000 units</dd></div>
          <div><dt>NAV</dt><dd>1050e18</dd></div>
        </dl>
      </aside>
    </section>
  );
}
