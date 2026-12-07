# Player happiness score

The score runs from 0 to 100. Code: `server/src/admin/stats.ts` (`happinessScore`).

Each signal is scaled to the range 0..1 against a target and capped at 1:

| Component | Weight | Normalisation | Target meaning |
|---|---|---|---|
| D1 retention | 25% | d1 / 0.40 | 40% of new players return the next day |
| D7 retention | 20% | d7 / 0.15 | 15% return on day 7 |
| Median session length | 20% | minutes / 15 | a 15-minute median session |
| Stickiness | 15% | (DAU / MAU) / 0.20 | DAU/MAU of 20% |
| Not churning | 10% | 1 − churn7 | |
| Server stability | 10% | 1 − 20 × (5xx / requests) | 5% server errors scores 0 |

```
score = 100 × Σ(weight_i × component_i) / Σ(weight_i over components with data)
```

**Not enough data:**
- A component is skipped (shown as null) when there is too little data behind it:
  - its retention cohort, churn base or MAU is under 10 players, or
  - there have been no requests or ended sessions.
- The remaining weights are then renormalised.
- If no component has data, the score is null and the panel shows "n/a".

The targets are typical benchmarks for mobile mid-core games. Tune them in `stats.ts` if your goals differ.
