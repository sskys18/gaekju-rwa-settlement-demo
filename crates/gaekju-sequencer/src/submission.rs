use std::collections::BTreeMap;
use std::fs;
use std::io;
use std::path::PathBuf;
use std::time::Duration;

use alloy::network::EthereumWallet;
use alloy::providers::{Provider, ProviderBuilder};
use alloy::rpc::types::TransactionRequest;
use alloy::signers::local::PrivateKeySigner;
use alloy_primitives::Bytes;
use alloy_sol_types::SolCall;
use futures_util::future::BoxFuture;
use serde::{Deserialize, Serialize};

use crate::config::Config;
use crate::rwa_batch::{canonical_rwa_batch_hash, rwa_batch_blob, RwaBatch};

const RECEIPT_POLL_ATTEMPTS: usize = 3;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum SubmissionStatus { Pending, Submitted, Confirmed, Failed }

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PendingTx {
    pub batch_nonce: u64,
    pub sender_nonce: Option<u64>,
    pub tx_hash: Option<String>,
    pub status: SubmissionStatus,
    pub blob_hash: String,
    #[serde(default)]
    pub apply_batch_calldata: String,
}

#[derive(Debug)]
pub struct SubmissionLog { path: PathBuf, entries: BTreeMap<(u64, String), PendingTx> }

impl SubmissionLog {
    pub fn load(path: impl Into<PathBuf>) -> io::Result<Self> {
        let path = path.into();
        let entries = match fs::read(&path) {
            Ok(bytes) => serde_json::from_slice::<Vec<PendingTx>>(&bytes).map_err(io::Error::other)?.into_iter().map(|entry| ((entry.batch_nonce, entry.blob_hash.clone()), entry)).collect(),
            Err(error) if error.kind() == io::ErrorKind::NotFound => BTreeMap::new(),
            Err(error) => return Err(error),
        };
        Ok(Self { path, entries })
    }
    pub fn get(&self, batch_nonce: u64, blob_hash: &str) -> Option<&PendingTx> { self.entries.get(&(batch_nonce, blob_hash.to_owned())) }
    pub fn by_nonce(&self, batch_nonce: u64) -> Option<&PendingTx> { self.entries.values().find(|entry| entry.batch_nonce == batch_nonce) }
    pub fn record(&mut self, entry: PendingTx) -> io::Result<()> { self.entries.insert((entry.batch_nonce, entry.blob_hash.clone()), entry); self.persist() }
    fn persist(&self) -> io::Result<()> {
        if let Some(parent) = self.path.parent() { fs::create_dir_all(parent)?; }
        let bytes = serde_json::to_vec_pretty(&self.entries.values().collect::<Vec<_>>()).map_err(io::Error::other)?;
        let tmp = self.path.with_extension("tmp");
        fs::write(&tmp, bytes)?;
        fs::File::open(&tmp)?.sync_all()?;
        fs::rename(tmp, &self.path)
    }
}

pub fn submission_log_path(config: &Config) -> PathBuf { config.submission_log.clone() }

fn apply_batch_calldata(batch: &RwaBatch) -> String {
    let call = gaekju_types::Settlement::applyBatchCall { proof: Bytes::new(), blob: rwa_batch_blob(batch) };
    format!("0x{}", hex::encode(call.abi_encode()))
}

pub fn submit_batch(config: &Config, log: &mut SubmissionLog, batch: &RwaBatch) -> io::Result<PendingTx> {
    let blob_hash = hex::encode(canonical_rwa_batch_hash(batch));
    if let Some(existing) = log.get(batch.header.batch_nonce, &blob_hash) {
        if matches!(existing.status, SubmissionStatus::Pending | SubmissionStatus::Submitted | SubmissionStatus::Confirmed) { return Ok(existing.clone()); }
    }
    let calldata = apply_batch_calldata(batch);
    let Some(settlement) = config.settlement_address else {
        let entry = PendingTx { batch_nonce: batch.header.batch_nonce, sender_nonce: None, tx_hash: None, status: SubmissionStatus::Pending, blob_hash, apply_batch_calldata: calldata };
        log.record(entry.clone())?;
        return Ok(entry);
    };
    let Some(key) = &config.sequencer_signer_key else { return Err(io::Error::other("missing sequencer signer key")); };
    let sender_nonce = log.get(batch.header.batch_nonce, &blob_hash).and_then(|entry| entry.sender_nonce)
        .map(Ok)
        .unwrap_or_else(|| tokio::task::block_in_place(|| tokio::runtime::Handle::current().block_on(sender_nonce(&config.giwa_rpc_url, key))))
        .map_err(io::Error::other)?;
    let mut entry = PendingTx { batch_nonce: batch.header.batch_nonce, sender_nonce: Some(sender_nonce), tx_hash: None, status: SubmissionStatus::Pending, blob_hash, apply_batch_calldata: calldata };
    log.record(entry.clone())?;
    match tokio::task::block_in_place(|| tokio::runtime::Handle::current().block_on(send_apply_batch(&config.giwa_rpc_url, key, settlement, batch, sender_nonce, &entry.apply_batch_calldata))) {
        Ok(tx_hash) => { entry.status = SubmissionStatus::Submitted; entry.tx_hash = Some(tx_hash); log.record(entry.clone())?; }
        Err(error) => tracing::error!(%error, batch_nonce = entry.batch_nonce, "applyBatch broadcast failed; WAL entry remains pending for recovery"),
    }
    Ok(entry)
}

pub async fn next_batch_nonce(rpc_url: &str, settlement: alloy_primitives::Address) -> eyre::Result<u64> {
    let provider = ProviderBuilder::new().connect_http(rpc_url.parse()?);
    let output = provider.call(TransactionRequest::default().to(settlement).input(gaekju_types::Settlement::batchNonceCall {}.abi_encode().into())).await?;
    Ok(gaekju_types::Settlement::batchNonceCall::abi_decode_returns(&output)? + 1)
}

async fn sender_nonce(rpc_url: &str, key: &str) -> eyre::Result<u64> {
    let signer: PrivateKeySigner = key.parse()?;
    let provider = ProviderBuilder::new().connect_http(rpc_url.parse()?);
    Ok(provider.get_transaction_count(signer.address()).await?)
}

async fn send_apply_batch(rpc_url: &str, key: &str, settlement: alloy_primitives::Address, batch: &RwaBatch, sender_nonce: u64, calldata: &str) -> eyre::Result<String> {
    let signer: PrivateKeySigner = key.parse()?;
    let provider = ProviderBuilder::new().wallet(EthereumWallet::from(signer)).connect_http(rpc_url.parse()?).erased();
    let output = provider.call(TransactionRequest::default().to(settlement).input(gaekju_types::Settlement::batchNonceCall {}.abi_encode().into())).await?;
    let on_chain_nonce = gaekju_types::Settlement::batchNonceCall::abi_decode_returns(&output)?;
    if batch.header.batch_nonce != on_chain_nonce + 1 { eyre::bail!("batch nonce {} does not follow on-chain nonce {}", batch.header.batch_nonce, on_chain_nonce); }
    let bytes = hex::decode(calldata.strip_prefix("0x").unwrap_or(calldata))?;
    let pending = provider.send_transaction(TransactionRequest::default().to(settlement).input(Bytes::from(bytes).into()).nonce(sender_nonce)).await?;
    Ok(pending.tx_hash().to_string())
}

pub trait SubmissionChain {
    fn batch_nonce(&self) -> BoxFuture<'_, io::Result<u64>>;
    fn receipt_status<'a>(&'a self, tx_hash: &'a str) -> BoxFuture<'a, io::Result<Option<bool>>>;
    fn broadcast<'a>(&'a self, calldata: &'a str, sender_nonce: u64) -> BoxFuture<'a, io::Result<String>>;
}

struct RpcSubmissionChain<'a> { config: &'a Config, settlement: alloy_primitives::Address, key: &'a str }

impl SubmissionChain for RpcSubmissionChain<'_> {
    fn batch_nonce(&self) -> BoxFuture<'_, io::Result<u64>> { Box::pin(async move {
        next_batch_nonce(&self.config.giwa_rpc_url, self.settlement).await.map(|nonce| nonce - 1).map_err(io::Error::other)
    }) }
    fn receipt_status<'a>(&'a self, tx_hash: &'a str) -> BoxFuture<'a, io::Result<Option<bool>>> { Box::pin(async move {
        let provider = ProviderBuilder::new().connect_http(self.config.giwa_rpc_url.parse().map_err(io::Error::other)?).erased();
        let hash = tx_hash.parse().map_err(io::Error::other)?;
        provider.get_transaction_receipt(hash).await.map(|receipt| receipt.map(|value| value.status())).map_err(io::Error::other)
    }) }
    fn broadcast<'a>(&'a self, calldata: &'a str, sender_nonce: u64) -> BoxFuture<'a, io::Result<String>> { Box::pin(async move {
        let signer: PrivateKeySigner = self.key.parse().map_err(io::Error::other)?;
        let provider = ProviderBuilder::new().wallet(EthereumWallet::from(signer)).connect_http(self.config.giwa_rpc_url.parse().map_err(io::Error::other)?).erased();
        let bytes = hex::decode(calldata.strip_prefix("0x").unwrap_or(calldata)).map_err(io::Error::other)?;
        let pending = provider.send_transaction(TransactionRequest::default().to(self.settlement).input(Bytes::from(bytes).into()).nonce(sender_nonce)).await.map_err(io::Error::other)?;
        Ok(pending.tx_hash().to_string())
    }) }
}

pub async fn reconcile(config: &Config, log: &mut SubmissionLog) -> io::Result<()> {
    let Some(settlement) = config.settlement_address else { return Ok(()); };
    let key = config.sequencer_signer_key.as_deref().ok_or_else(|| io::Error::other("missing sequencer signer key"))?;
    reconcile_with_chain(log, &RpcSubmissionChain { config, settlement, key }).await
}

pub async fn reconcile_with_chain<C: SubmissionChain>(log: &mut SubmissionLog, chain: &C) -> io::Result<()> {
    let entries: Vec<_> = log.entries.values().cloned().collect();
    for mut entry in entries {
        if !matches!(entry.status, SubmissionStatus::Pending | SubmissionStatus::Submitted) { continue; }
        let mut receipt = None;
        if let Some(tx_hash) = &entry.tx_hash {
            for attempt in 0..RECEIPT_POLL_ATTEMPTS {
                receipt = chain.receipt_status(tx_hash).await?;
                if receipt.is_some() { break; }
                if attempt + 1 < RECEIPT_POLL_ATTEMPTS { tokio::time::sleep(Duration::from_millis(10)).await; }
            }
        }
        match receipt {
            Some(true) => { entry.status = SubmissionStatus::Confirmed; log.record(entry)?; continue; }
            Some(false) => { entry.status = SubmissionStatus::Failed; log.record(entry)?; continue; }
            None => {}
        }
        if chain.batch_nonce().await? >= entry.batch_nonce {
            entry.status = SubmissionStatus::Confirmed;
            log.record(entry)?;
            continue;
        }
        if entry.status == SubmissionStatus::Pending {
            let sender_nonce = entry.sender_nonce.ok_or_else(|| io::Error::other(format!("pending batch {} has no sender nonce", entry.batch_nonce)))?;
            if entry.apply_batch_calldata.is_empty() { return Err(io::Error::other(format!("pending batch {} has no persisted calldata", entry.batch_nonce))); }
            entry.tx_hash = Some(chain.broadcast(&entry.apply_batch_calldata, sender_nonce).await?);
            entry.status = SubmissionStatus::Submitted;
            log.record(entry)?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;
    use tempfile::tempdir;

    #[derive(Default)]
    struct FakeChain { batch_nonce: Mutex<u64>, receipts: Mutex<BTreeMap<String, Option<bool>>>, broadcasts: Mutex<Vec<(String, u64)>> }
    impl SubmissionChain for FakeChain {
        fn batch_nonce(&self) -> BoxFuture<'_, io::Result<u64>> { Box::pin(async move { Ok(*self.batch_nonce.lock().unwrap()) }) }
        fn receipt_status<'a>(&'a self, tx_hash: &'a str) -> BoxFuture<'a, io::Result<Option<bool>>> {
            let result = self.receipts.lock().unwrap().get(tx_hash).copied().flatten(); Box::pin(async move { Ok(result) })
        }
        fn broadcast<'a>(&'a self, calldata: &'a str, sender_nonce: u64) -> BoxFuture<'a, io::Result<String>> {
            self.broadcasts.lock().unwrap().push((calldata.to_owned(), sender_nonce)); Box::pin(async move { Ok("0xrecovered".into()) })
        }
    }
    fn entry(status: SubmissionStatus, hash: Option<&str>) -> PendingTx {
        PendingTx { batch_nonce: 7, sender_nonce: Some(3), tx_hash: hash.map(str::to_owned), status, blob_hash: "hash".into(), apply_batch_calldata: "0xdeadbeef".into() }
    }

    #[test] fn status_serializes_to_frozen_values() { assert_eq!(serde_json::to_string(&SubmissionStatus::Pending).unwrap(), "\"pending\""); }

    #[tokio::test]
    async fn recovery_rebroadcasts_pending_wal_payload_once() {
        let dir = tempdir().unwrap(); let path = dir.path().join("submissions.json"); let mut log = SubmissionLog::load(&path).unwrap();
        log.record(entry(SubmissionStatus::Pending, None)).unwrap();
        let mut log = SubmissionLog::load(&path).unwrap(); let chain = FakeChain::default();
        reconcile_with_chain(&mut log, &chain).await.unwrap();
        assert_eq!(*chain.broadcasts.lock().unwrap(), vec![("0xdeadbeef".into(), 3)]);
        assert_eq!(log.get(7, "hash").unwrap().status, SubmissionStatus::Submitted);
        reconcile_with_chain(&mut log, &chain).await.unwrap();
        assert_eq!(chain.broadcasts.lock().unwrap().len(), 1);
    }

    #[tokio::test]
    async fn recovery_confirms_submitted_wal_without_resending() {
        let dir = tempdir().unwrap(); let path = dir.path().join("submissions.json"); let mut log = SubmissionLog::load(&path).unwrap();
        log.record(entry(SubmissionStatus::Submitted, Some("0xsent"))).unwrap();
        let chain = FakeChain::default(); chain.receipts.lock().unwrap().insert("0xsent".into(), Some(true));
        reconcile_with_chain(&mut log, &chain).await.unwrap();
        assert_eq!(log.get(7, "hash").unwrap().status, SubmissionStatus::Confirmed);
        assert!(chain.broadcasts.lock().unwrap().is_empty());
    }

    #[tokio::test]
    async fn recovery_never_resends_confirmed_wal_entry() {
        let dir = tempdir().unwrap(); let path = dir.path().join("submissions.json"); let mut log = SubmissionLog::load(&path).unwrap();
        log.record(entry(SubmissionStatus::Confirmed, Some("0xsent"))).unwrap();
        let chain = FakeChain::default();
        reconcile_with_chain(&mut log, &chain).await.unwrap();
        assert!(chain.broadcasts.lock().unwrap().is_empty());
    }
}
