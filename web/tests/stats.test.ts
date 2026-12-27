import assert from "node:assert/strict";
import { test } from "node:test";
import { byGrowth, filingsCompleteUntil, growth, signed, weekly, years } from "../lib/stats.ts";
import type { Overview } from "../lib/types.ts";

const weeks = Array.from({ length: 110 }, (_, i) => ({
  week: new Date(Date.UTC(2024, 0, 4 + 7 * i)).toISOString().slice(0, 10), type: "application" as const, core: i, all: i + 1,
}));
const data = { weeks } as unknown as Overview;

test("growth needs enough patents to compare with", () => {
  assert.equal(growth(30, 20), 50);
  assert.equal(growth(30, 5), null);
  assert.deepEqual([signed(16.1), signed(-4), signed(0.3), signed(null)], ["+16%", "−4%", "0%", "–"]);
});

test("weekly average covers each week and the 12 before", () => {
  const points = weekly(data, "application", "core");
  assert.equal(points[11].average, null);
  assert.equal(points[12].average, 6);
  assert.equal(points[109].average, 103);
});

test("years are whole 52-week periods ending with the newest week", () => {
  const result = years(data, "application", "core");
  assert.equal(result.length, 2);
  assert.equal(result[1].to, weeks[109].week);
  assert.equal(result[1].from, weeks[58].week);
  assert.equal(result[1].value, ((58 + 109) * 52) / 2);
});

test("small topics are left out of the growth ranking", () => {
  const ranked = byGrowth([{ name: "a", now: 60, before: 60 }, { name: "b", now: 90, before: 60 }, { name: "c", now: 40, before: 2 }]);
  assert.deepEqual(ranked.map((t) => t.name), ["b", "a"]);
});

test("filings are complete until 30 months before the newest week", () => {
  assert.equal(filingsCompleteUntil("2026-12-24"), "2024-06");
  assert.equal(filingsCompleteUntil("2026-08-31"), "2024-02");
});
