import { isStrictJson } from './bridge.mjs';

// The shift ledger accepts YYYY-MM-DD. Use the same local calendar as the
// report and keep the original backup rule that timestamps start at the epoch.
export function validTimestamp(ms) {
  return Number.isSafeInteger(ms) && ms >= 0 && new Date(ms).getFullYear() <= 9999;
}

// Check the original text before JS can drop duplicate keys or round a
// fractional value. Only a missing collection represents an empty list.
export function parseCollection(raw) {
  if (raw == null) return [];
  if (!isStrictJson(raw)) throw new Error('本地数据损坏，包含重复字段或无效整数');
  return JSON.parse(raw);
}

// A Web Lock can be released before another tab sees every localStorage
// update. Bracket multi-key writes so that a lagging reader can tell.
export const pendingKey = 'moon-escpos.pending.v1';

export function requireSettled(storage) {
  if (storage.getItem(pendingKey) != null) {
    throw new Error('本地写入尚未完成，请稍后重试。若持续出现，请停止入账，核对库存和流水后用完整备份替换恢复。');
  }
}

// Independent edits use the same gate as checkout. Recovery and rollback
// must still be able to write while the marker is present.
export function writeCollection(storage, key, value) {
  requireSettled(storage);
  storage.setItem(key, value);
}

function finishWrite(storage, rolledBack) {
  try {
    storage.removeItem(pendingKey);
  } catch {
    // A failed cleanup must not turn a completed checkout into a retry.
    throw new Error(rolledBack
      ? '写入失败，数据已回滚，但未能清除写入标记。请保留现场并核对本机记录。'
      : '数据已写入，但未能清除写入标记。请勿重复操作，先核对库存、历史和流水。');
  }
}

// localStorage has no multi-key transaction. Shrink first to reduce quota pressure,
// and restore the exact previous strings if a subsequent write fails.
export function commit(storage, changes, recoveryMarker = null) {
  // A warning left by an interrupted write belongs to that operation. Only
  // an explicit full replacement previewed with that warning can resolve it.
  if (recoveryMarker === null) requireSettled(storage);
  else if (storage.getItem(pendingKey) !== recoveryMarker) {
    throw new Error('本地写入状态已变化，请重新选择文件预览');
  }
  for (const change of changes) {
    if (storage.getItem(change.key) !== change.before) throw new Error('本地数据已变化，请重新选择文件预览');
  }
  const updates = changes.filter(c => c.changed).sort((a, b) => a.delta - b.delta);
  const written = [];
  let markerCreated = false;
  try {
    if (changes.length > 1 && recoveryMarker === null && updates.length) {
      storage.setItem(pendingKey, '1');
      markerCreated = true;
    }
    for (const change of updates) {
      storage.setItem(change.key, change.after);
      written.push(change);
    }
  } catch {
    try {
      for (const change of written.reverse()) {
        if (change.before === null) storage.removeItem(change.key);
        else storage.setItem(change.key, change.before);
      }
    } catch {
      throw new Error('写入和回滚均失败。请核对库存、历史订单和成交流水。');
    }
    if (markerCreated) finishWrite(storage, true);
    throw new Error('写入失败，原有数据已保留。请检查存储权限和剩余空间。');
  }
  if (markerCreated || recoveryMarker !== null) finishWrite(storage, false);
}

// Serialize browser writers across tabs where Web Locks are available.
export async function exclusive(action) {
  if (globalThis.navigator?.locks) return navigator.locks.request('moon-escpos.store', action);
  return action();
}
