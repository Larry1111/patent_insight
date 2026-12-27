# Claim labelling trial

Tests whether Claude can label battery patent claims well enough to build on, and which tier is the cheapest that does. The bar is 85 of 100 labels right on a hand check (Milestone 3 in [PLAN.md](../../PLAN.md)).

- `sample.json`: 100 US patents (64 applications, 36 grants) drawn at random from 12 weekly USPTO files, March 2022 to December 2026
- `run_trial.py`: labels them with three Claude tiers

**Status:** not run yet. The script's logic was tested with a stand-in client, but no request has been sent to Claude.

## Run it

Needs Python 3.10 or newer and a Claude Console account, which is billed separately from a Claude subscription. Expected cost is about $2.

```bash
pip install anthropic
```

```bash
ant auth login   # or set ANTHROPIC_API_KEY, ant CLI: https://platform.claude.com/docs/en/cli-sdks-libraries/cli/quickstart
```

```bash
python trials/labelling/run_trial.py smoke
```

`smoke` labels one patent with each model. If all three print a label, run the full trial:

```bash
python trials/labelling/run_trial.py submit
```

```bash
python trials/labelling/run_trial.py collect
```

Batches usually finish within an hour, with a 24-hour maximum. `collect` waits, writes `labels.json` and prints the automatic checks: failures, whether each quote really appears in the claims, how often the models agree, and actual cost.

The automatic checks don't show that a label is right. That still needs the hand check.
