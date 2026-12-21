// Dependency-free test runner: node order-total.test.js
const { orderTotal } = require("./order-total");

let failed = 0;
function assertEqual(desc, actual, expected) {
  if (actual === expected) {
    console.log(`ok: ${desc}`);
  } else {
    console.error(`FAIL: ${desc} — expected ${expected}, got ${actual}`);
    failed = 1;
  }
}

assertEqual("sums line items", orderTotal({ items: [{ price: 10, qty: 2 }, { price: 5, qty: 1 }] }), 25);
assertEqual("single item", orderTotal({ items: [{ price: 3, qty: 3 }] }), 9);
// Red/green exercise target — this one fails against the shipped bug:
assertEqual("empty order totals 0", orderTotal({ items: [] }), 0);

process.exit(failed);
