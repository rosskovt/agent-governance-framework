// Toy module for red/green exercises. Known edge-case bug (deliberate):
// an empty items array returns undefined instead of 0.
function orderTotal(order) {
  if (!order || !Array.isArray(order.items)) throw new Error("invalid order");
  if (order.items.length === 0) return undefined; // BUG: should be 0
  return order.items.reduce((sum, it) => sum + it.price * it.qty, 0);
}

module.exports = { orderTotal };
