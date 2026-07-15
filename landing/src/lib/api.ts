export type SubmissionStatus = "pending" | "submitted" | "confirmed" | "failed";

export interface IssuanceRequest {
  assetId: string;
  investor: string;
  units: number;
  priceE18: string;
}

export interface TradeRequest {
  assetId: string;
  buyer: string;
  seller: string;
  units: number;
  priceE18: string;
}

export interface NavUpdateRequest {
  assetId: string;
  navE18: string;
  asOfTimestamp: number;
  attestor: string;
}

export interface QueuedSubmission {
  batchNonceHint: number;
  status: SubmissionStatus;
}

export interface BatchCloseSubmission {
  batchNonce: number;
  status: SubmissionStatus;
}

export interface BatchStatusResponse {
  batchNonce: number;
  status: SubmissionStatus;
  txHash?: string;
}

const API_BASE = (import.meta.env.PUBLIC_API_BASE ?? "http://localhost:8080").replace(/\/$/, "");
const submissionStatuses: readonly SubmissionStatus[] = ["pending", "submitted", "confirmed", "failed"];

function isSubmissionStatus(value: unknown): value is SubmissionStatus {
  return typeof value === "string" && submissionStatuses.includes(value as SubmissionStatus);
}

function assertSubmissionStatus(value: unknown): SubmissionStatus {
  if (!isSubmissionStatus(value)) {
    throw new Error("The API returned an invalid submission status.");
  }

  return value;
}

async function request<T extends { status: SubmissionStatus }>(
  path: string,
  init?: RequestInit,
): Promise<T> {
  const response = await fetch(`${API_BASE}${path}`, {
    ...init,
    headers: { "Content-Type": "application/json", ...init?.headers },
  });

  if (!response.ok) {
    throw new Error(`Request failed (${response.status}).`);
  }

  const data: unknown = await response.json();
  if (!data || typeof data !== "object" || !("status" in data)) {
    throw new Error("The API returned an invalid response.");
  }

  return { ...data, status: assertSubmissionStatus(data.status) } as T;
}

export function createIssuance(payload: IssuanceRequest): Promise<QueuedSubmission> {
  return request("/rwa/issuances", { method: "POST", body: JSON.stringify(payload) });
}

export function createTrade(payload: TradeRequest): Promise<QueuedSubmission> {
  return request("/rwa/trades", { method: "POST", body: JSON.stringify(payload) });
}

export function createNavUpdate(payload: NavUpdateRequest): Promise<QueuedSubmission> {
  return request("/rwa/nav-updates", { method: "POST", body: JSON.stringify(payload) });
}

export function closeBatch(): Promise<BatchCloseSubmission> {
  return request("/rwa/batches/close", { method: "POST", body: JSON.stringify({}) });
}

export function getBatchStatus(batchNonce: number): Promise<BatchStatusResponse> {
  return request(`/rwa/batches/${batchNonce}/status`);
}
