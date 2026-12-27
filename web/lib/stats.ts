import type { Count, DocType, Overview, Scope } from "./types";

/** Growth in percent, or null when there is too little to compare with. */
export const growth = (now: number, before: number, least = 20) =>
  before < least ? null : (100 * (now - before)) / before;

export const signed = (percent: number | null) => {
  if (percent === null) return "–";
  const whole = Math.round(percent);
  return whole === 0 ? "0%" : `${whole > 0 ? "+" : "−"}${Math.abs(whole)}%`;
};

export const count = (n: number) => n.toLocaleString("en-US");

const day = (iso: string) => new Date(`${iso}T00:00:00Z`);
export const formatDate = (iso: string, options: Intl.DateTimeFormatOptions = { day: "numeric", month: "short", year: "numeric" }) =>
  day(iso).toLocaleDateString("en-US", { ...options, timeZone: "UTC" });

export type Point = { week: string; value: number; average: number | null };

/** Weekly counts with the average of each week and the 12 before it, which smooths out holidays and uneven weeks. */
export function weekly(data: Overview, type: DocType, scope: Scope, span = 13): Point[] {
  const series = data.weeks.filter((w) => w.type === type);
  let sum = 0;
  return series.map((w, i) => {
    sum += w[scope] - (i >= span ? series[i - span][scope] : 0);
    return { week: w.week, value: w[scope], average: i >= span - 1 ? sum / span : null };
  });
}

/** Whole 52-week periods ending with the newest week, oldest first. */
export function years(data: Overview, type: DocType, scope: Scope) {
  const series = data.weeks.filter((w) => w.type === type);
  const result: { from: string; to: string; value: number }[] = [];
  for (let end = series.length; end >= 52; end -= 52) {
    const part = series.slice(end - 52, end);
    result.unshift({ from: part[0].week, to: part[51].week, value: part.reduce((n, w) => n + w[scope], 0) });
  }
  return result;
}

/** Fastest growing first. Topics with too few patents to compare are left out. */
export const byGrowth = <T extends Count>(items: T[], least = 50) =>
  items
    .filter((t) => t.before >= least)
    .map((t) => ({ ...t, percent: growth(t.now, t.before)! }))
    .sort((a, b) => b.percent - a.percent);

/** Applications can take about 30 months from US filing to publication, so later filings are still partly unseen. */
export const FILING_LAG_MONTHS = 30;
export function filingsCompleteUntil(latest: string) {
  const d = day(latest);
  d.setUTCDate(1);
  d.setUTCMonth(d.getUTCMonth() - FILING_LAG_MONTHS);
  return d.toISOString().slice(0, 7);
}
