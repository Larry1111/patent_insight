# Claim labelling trial

Tests whether Claude can label battery patent claims well enough to build on, and which tier is the cheapest that does. The bar is 85 of 100 labels right on a hand check (Milestone 3 in [PLAN.md](../../PLAN.md)).

- `sample.json`: 100 US patents (64 applications, 36 grants) drawn at random from 12 weekly USPTO files, March 2022 to December 2026
- `run_trial.py`: labels them with three Claude tiers

- `labels_agents.json`: labels from the first run, by tier
- `blind_key.json`: which tier is A, B or C on the hand-check page. Don't open it before finishing the check.

**Status:** labelled on 2026-12-27 with helper agents. The hand check is optional and postponed. `run_trial.py` itself has only been tested with a stand-in client.

## First run, with helper agents

A Claude API key can't be stored safely in the cloud session, so 12 helper agents (four per tier, 25 patents each) did the labelling with the same instructions. They also carried their own general instructions and saw 25 patents at once, so quality is approximate, and API cost was not measured.

| | Opus | Sonnet | Haiku |
|---|---|---|---|
| Labels in the right format | 100 | 100 | 100 |
| Supporting quote found in the claims | 100 | 99 | 99 |
| Problem given as "not stated" | 47 | 45 | 56 |

All three tiers agree on the subtopic for 88 patents, the claim type for 96 and the application area for 85.

An AI first pass, with model names hidden, read 25 random patents (75 labels). It found no invented features and two clear errors, both the same claim type mistake on one patent. This is not the hand check and doesn't count towards the 85% bar.

Changes to make before labelling at scale:

1. **Send part of the description.** About half the labels have no problem, because abstracts and claims often don't give one. The description's background section usually does. This raises input cost.
2. **Take "manufacturing" out of the subtopics.** It overlaps with claim type and caused five of the 12 subtopic disagreements. Production equipment needs its own value.
3. **Define application area more tightly,** mainly for vehicles and "electronic apparatus" claims.

## Run it through the API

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
