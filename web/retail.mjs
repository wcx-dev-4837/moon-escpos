// The compiled MoonBit API uses JSON for immutable input snapshots. Large
// quantities and amounts are decimal strings until converted to JS BigInts.
import { retail } from './bridge.mjs';

export function runRetail(operation, input) {
  const result = JSON.parse(retail(operation, JSON.stringify(input)));
  if (result?.error) throw new Error(result.error);
  return result;
}

export function amounts({ gross, discount, returned, exchanged, net }) {
  return { gross: BigInt(gross), discount: BigInt(discount), returned: BigInt(returned),
    exchanged: BigInt(exchanged), net: BigInt(net) };
}
