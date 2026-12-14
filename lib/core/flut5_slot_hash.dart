/// The slot a key starts at in a fixed table of `1 << slotBits` slots.
///
/// The top bits of a 32-bit multiply: every bit of [hash] reaches them, so
/// keys that differ only in their highest bits land in different slots. Those
/// are the keys of a fading sketch: one colour at many opacities, and the
/// opacity is the top byte of a packed colour. Bits from the middle of the
/// product don't have that, as a bit of the key only moves the bits above it.
@pragma('vm:prefer-inline')
int flut5HomeSlot(int hash, int slotBits) =>
    ((hash * 0x9E3779B1) & 0xFFFFFFFF) >>> (32 - slotBits);
