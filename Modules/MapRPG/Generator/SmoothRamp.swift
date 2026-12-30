// @copyright André Trettin

/// 0 up to `low`, 1 from `high` on, and between them a ramp that starts and ends flat (smoothstep).
func smoothRamp<Value: BinaryFloatingPoint>(_ low: Value, _ high: Value, _ value: Value) -> Value {
    let share = min(max((value - low) / (high - low), 0), 1)
    return share * share * (3 - 2 * share)
}
