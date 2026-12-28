export type DocType = "application" | "grant";
/** "core" leaves out patents on the edge of the field, such as fuel cells. */
export type Scope = "core" | "all";
export type Slice = `${DocType}:${Scope}`;

/** Patents published in the last 52 weeks and in the 52 weeks before. */
export type Count = { name: string; now: number; before: number };
export type Topic = Count & {
  kind: "topic" | "use";
  /** Patents in each whole 52-week year, oldest first. */
  years: number[];
  /** Companies with the most patents in the last 52 weeks. */
  leaders: { name: string; now: number }[];
};
export type Entrant = { name: string; first: string; patents: number };
export type Recent = {
  id: string; type: DocType; title: string; published: string; core: boolean;
  companies: string[]; topics: string[];
};

/** data/<field>-overview.json, written by loader/overview.py. */
export type Overview = {
  field: { slug: string; name: string; outside: string | null };
  /** Week of the newest file for each type. */
  latest: Record<DocType, string>;
  first: string;
  /** Patents published each week, in every slice. */
  weeks: { week: string; type: DocType; core: number; all: number }[];
  /** Separate applications by US filing month. */
  filings: { month: string; core: number; all: number }[];
  /** Every US patent published in the same two 52-week windows. */
  us: Record<DocType, { now: number; before: number }>;
  topics: Record<Slice, Topic[]>;
  companies: Record<Slice, Count[]>;
  entrants: Record<Scope, Entrant[]>;
  recent: Recent[];
};
