// Only request a device from an explicit user gesture. A transport never retries
// a failed write: the printer may have already received some or all of the job.
export async function connectUSB(usb) {
  const device = await usb.requestDevice({ filters: [{ classCode: 7 }] });
  await device.open();
  try {
    for (const config of device.configurations) {
      for (const iface of config.interfaces) {
        for (const alt of iface.alternates) {
          if (alt.interfaceClass !== 7) continue;
          const endpoint = alt.endpoints.find(ep => ep.direction === 'out' && ep.type === 'bulk');
          if (!endpoint) continue;
          if (device.configuration?.configurationValue !== config.configurationValue) {
            await device.selectConfiguration(config.configurationValue);
          }
          const number = iface.interfaceNumber;
          await device.claimInterface(number);
          if (iface.alternate.alternateSetting !== alt.alternateSetting) {
            await device.selectAlternateInterface(number, alt.alternateSetting);
          }
          return {
            device,
            name: device.productName || 'USB 打印机',
            async write(chunk) {
              const result = await device.transferOut(endpoint.endpointNumber, chunk);
              if (result.status !== 'ok' || result.bytesWritten !== chunk.length) {
                throw new Error('USB 数据未完整写入');
              }
            },
            async close() {
              try {
                await device.releaseInterface(number);
              } finally {
                await device.close();
              }
            },
          };
        }
      }
    }
    throw new Error('未找到打印机的 USB 批量输出端点');
  } catch (error) {
    await device.close().catch(() => {});
    throw error;
  }
}

export async function connectSerial(serial, baudRate) {
  const device = await serial.requestPort();
  await device.open({ baudRate });
  let activeWriter;
  return {
    device,
    name: '串口 · ' + baudRate + ' bps',
    async write(chunk) {
      if (!device.writable) throw new Error('串口输出流不可用');
      const writer = device.writable.getWriter();
      activeWriter = writer;
      try {
        await writer.write(chunk);
      } finally {
        activeWriter = null;
        writer.releaseLock();
      }
    },
    async close() {
      // A stalled serial write holds the stream lock until it is aborted.
      if (activeWriter) await activeWriter.abort().catch(() => {});
      await device.close();
    },
  };
}

export async function sendJob(printer, bytes, signal, timeout = 15000) {
  for (let i = 0; i < bytes.length; i += 1024) {
    signal.throwIfAborted();
    let timer;
    let cancel;
    const stalled = new Promise((_, reject) => {
      cancel = () => reject(signal.reason);
      signal.addEventListener('abort', cancel, { once: true });
      timer = setTimeout(() => reject(new Error('打印机响应超时')), timeout);
    });
    try {
      await Promise.race([printer.write(bytes.subarray(i, i + 1024)), stalled]);
      signal.throwIfAborted();
    } finally {
      clearTimeout(timer);
      signal.removeEventListener('abort', cancel);
    }
  }
}
