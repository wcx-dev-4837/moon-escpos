// A Web Lock can be released before another tab sees every localStorage
// update. Bracket multi-key writes so that a lagging reader can tell.
export const pendingKey = 'moon-escpos.pending.v1';

// localStorage has no multi-key transaction. Shrink first to reduce quota pressure,
// and restore the exact previous strings if a subsequent write fails.
export function commit(storage, changes) {
  for (const change of changes) {
    if (storage.getItem(change.key) !== change.before) throw new Error('本地数据已变化，请重新选择文件预览');
  }
  const updates = changes.filter(c => c.changed).sort((a, b) => a.delta - b.delta);
  const written = [];
  let marked = false;
  try {
    // A retry may have just one remaining update in a multi-key restore.
    if (changes.length > 1) {
      storage.setItem(pendingKey, '1');
      marked = true;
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
      marked = false; // Keep the warning in storage if rollback itself failed.
      throw new Error('写入和回滚均失败。请核对库存、历史订单和成交流水。');
    }
    throw new Error('写入失败，原有数据已保留。请检查存储权限和剩余空间。');
  } finally {
    if (marked) storage.removeItem(pendingKey);
  }
}

// Serialize browser writers across tabs where Web Locks are available.
export async function exclusive(action) {
  if (globalThis.navigator?.locks) return navigator.locks.request('moon-escpos.store', action);
  return action();
}
