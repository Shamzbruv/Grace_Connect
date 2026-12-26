import {
  appleProducts,
  appleTiers,
  sameChain,
  sandboxState,
} from "./apple_sandbox.ts";
import { strict as assert } from "node:assert";
Deno.test("Apple product matrix excludes enterprise and annual above 300", () => {
  assert.equal(new Set(appleTiers.flatMap(appleProducts)).size, 25);
  assert.equal(appleProducts("tier_301_400").length, 2);
  assert.equal(appleProducts("tier_201_300").length, 3);
  assert.equal(appleProducts("enterprise_1001_plus").length, 0);
});
Deno.test("Apple cancellation retains access until expiry, refunds and revocations take priority", () => {
  assert.equal(sandboxState(1, 2, undefined, undefined, 1), "active");
  assert.equal(sandboxState(1, 2, undefined, undefined, 2), "expired");
  assert.equal(sandboxState(1, 2, 1, undefined, 1), "revoked");
  assert.equal(sandboxState(5, 2, undefined, undefined, 1), "revoked");
  assert.equal(sandboxState(2, 1, undefined, undefined, 2), "expired");
});
Deno.test("Apple retry and grace are distinct and unknown states fail closed", () => {
  assert.equal(sandboxState(3, 1, undefined, undefined, 2), "billing_retry");
  assert.equal(sandboxState(4, 1, undefined, 3, 2), "grace_period");
  assert.equal(sandboxState(4, 1, undefined, 2, 2), "expired");
  assert.throws(() => sandboxState(6, 3, undefined, undefined, 2));
});
Deno.test("Apple purchase binding requires exact account, product and original order", () => {
  const a = {
    appAccountToken: "A",
    originalTransactionId: "1",
    productId: "abc",
  };
  assert.ok(sameChain(a, a));
  for (const key of Object.keys(a)) {
    assert.equal(sameChain(a, { ...a, [key]: "wrong" }), false);
  }
  assert.equal(sameChain({}, {}), false);
});
