// localStorage has no multi-key transaction. Shrink first to reduce quota pressure,
// and restore the exact previous strings if a subsequent write fails.
export function commit(storage, changes) {
  for (const change of changes) {
    if (storage.getItem(change.key) !== change.before) throw new Error('本地数据已变化，请重新选择文件预览');
  }
  const written = [];
  try {
    for (const change of changes.filter(c => c.changed).sort((a, b) => a.delta - b.delta)) {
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
    throw new Error('写入失败，原有数据已保留。请检查存储权限和剩余空间。');
  }
}

// Serialize browser writers across tabs where Web Locks are available.
export async function exclusive(action) {
  if (globalThis.navigator?.locks) return navigator.locks.request('moon-escpos.store', action);
  return action();
}
