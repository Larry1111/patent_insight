"use client";
import { useEffect, useRef, useState, type KeyboardEvent, type PointerEvent, type ReactNode } from "react";
import { count, formatDate } from "../lib/stats";

/** The width of an element, so SVG text stays the same size on every screen. */
function useWidth() {
  const ref = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(960);
  useEffect(() => {
    const element = ref.current!;
    const observer = new ResizeObserver(() => setWidth(element.clientWidth));
    observer.observe(element);
    return () => observer.disconnect();
  }, []);
  return [ref, width] as const;
}

const HEIGHT = 330;
const PAD = { top: 26, right: 16, bottom: 30, left: 46 };

function niceTop(max: number) {
  const step = [10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000].find((s) => max / s <= 5) ?? 10000;
  return { step, top: Math.ceil(max / step) * step };
}

export type Series = {
  name: string;
  color: string;
  strong: boolean;
  values: (number | null)[];
  /** Raw values drawn faintly behind the line. */
  behind?: number[];
};

/** Lines over time with a crosshair. Arrow keys move the crosshair. */
export function TimeChart({ label, dates, series, describe, shadeFrom, shadeText }: {
  label: string;
  dates: string[];
  series: Series[];
  describe: (index: number) => { heading: string; rows: { name: string; color?: string; value: string }[] };
  shadeFrom?: number;
  shadeText?: string;
}) {
  const [ref, width] = useWidth();
  const [at, setAt] = useState<number | null>(null);
  const right = PAD.right;
  const plot = { w: Math.max(width - PAD.left - right, 10), h: HEIGHT - PAD.top - PAD.bottom };
  const { step, top } = niceTop(Math.max(...series.flatMap((s) => [...s.values, ...(s.behind ?? [])].map((v) => v ?? 0))));
  const x = (i: number) => PAD.left + (plot.w * i) / Math.max(dates.length - 1, 1);
  const y = (v: number) => PAD.top + plot.h * (1 - v / top);
  const line = (values: (number | null)[]) => {
    let pen = "M";
    return values.map((v, i) => {
      if (v === null) { pen = "M"; return ""; }
      const part = `${pen}${x(i).toFixed(1)} ${y(v).toFixed(1)}`;
      pen = "L";
      return part;
    }).join("");
  };
  const yearStarts = dates.map((d, i) => ({ d, i })).filter(({ d, i }) => i === 0 ? d.slice(5, 7) === "01" : d.slice(0, 4) !== dates[i - 1].slice(0, 4));
  const move = (e: PointerEvent) => {
    const box = e.currentTarget.getBoundingClientRect();
    const i = Math.round(((e.clientX - box.left - PAD.left) / plot.w) * (dates.length - 1));
    setAt(Math.min(Math.max(i, 0), dates.length - 1));
  };
  const key = (e: KeyboardEvent) => {
    const by = { ArrowLeft: -1, ArrowRight: 1, PageUp: -13, PageDown: 13 }[e.key];
    if (!by) return;
    e.preventDefault();
    setAt((now) => Math.min(Math.max((now ?? dates.length - 1) + by, 0), dates.length - 1));
  };
  const shown = at !== null && at < dates.length ? describe(at) : null;

  return (
    <div className="chart" ref={ref}>
      <svg width="100%" height={HEIGHT} role="img" aria-label={label} tabIndex={0}
        onPointerMove={move} onPointerDown={move} onPointerLeave={() => setAt(null)} onKeyDown={key} onBlur={() => setAt(null)}>
        {Array.from({ length: top / step + 1 }, (_, i) => i * step).map((v) => (
          <g key={v}>
            <line x1={PAD.left} x2={width - right} y1={y(v)} y2={y(v)} className={v ? "grid" : "base"} />
            <text x={PAD.left - 8} y={y(v) + 4} textAnchor="end">{count(v)}</text>
          </g>
        ))}
        {yearStarts.map(({ d, i }) => (
          <text key={d} x={x(i)} y={HEIGHT - 8} textAnchor={x(i) > width - 40 ? "end" : "start"}>{d.slice(0, 4)}</text>
        ))}
        {shadeFrom !== undefined && shadeFrom < dates.length && (
          <g>
            <rect x={x(shadeFrom)} y={PAD.top} width={x(dates.length - 1) - x(shadeFrom)} height={plot.h} className="shade" />
            <text x={x(shadeFrom) + 8} y={PAD.top + 16} className="note">{shadeText}</text>
          </g>
        )}
        {series.map((s) => s.behind && <path key={s.name} d={line(s.behind)} stroke={s.color} strokeWidth={1} opacity={s.strong ? 0.38 : 0.22} fill="none" />)}
        {series.map((s) => (
          <path key={s.name} d={line(s.values)} stroke={s.color} strokeWidth={s.strong ? 3 : 2} fill="none"
            strokeLinejoin="round" strokeLinecap="round" />
        ))}
        {series.length > 1 && series.map((s) => {
          const last = s.values.findLastIndex((v) => v !== null);
          return <text key={s.name} x={x(last)} y={y(s.values[last]!) - (s.strong ? 30 : 22)} textAnchor="end" className="name">{s.name}</text>;
        })}
        {at !== null && at < dates.length && (
          <g>
            <line x1={x(at)} x2={x(at)} y1={PAD.top} y2={PAD.top + plot.h} className="cross" />
            {series.map((s) => s.values[at] !== null && s.values[at] !== undefined && (
              <circle key={s.name} cx={x(at)} cy={y(s.values[at]!)} r={5} fill={s.color} className="dot" />
            ))}
          </g>
        )}
      </svg>
      {shown && (
        <div className="tip" style={x(at!) > width / 2 ? { right: width - x(at!) + 12 } : { left: x(at!) + 12 }}>
          <span>{shown.heading}</span>
          {shown.rows.map((r) => (
            <span key={r.name} className="tiprow"><i style={{ background: r.color }} /><b>{r.value}</b> {r.name}</span>
          ))}
        </div>
      )}
    </div>
  );
}

export type Year = { from: string; to: string; values: { name: string; color: string; value: number }[] };

/** Pairs of columns, one pair for each 52-week year. */
export function YearChart({ label, years }: { label: string; years: Year[] }) {
  const [ref, width] = useWidth();
  const plot = { w: Math.max(width - PAD.left - PAD.right, 10), h: HEIGHT - PAD.top - PAD.bottom };
  const { step, top } = niceTop(Math.max(...years.flatMap((v) => v.values.map((s) => s.value))));
  const y = (v: number) => PAD.top + plot.h * (1 - v / top);
  const slot = plot.w / years.length;
  const bar = Math.min(24, slot / 3);
  const short = (v: number) => (width < 560 ? `${(v / 1000).toFixed(1)}K` : count(v));
  return (
    <div className="chart" ref={ref}>
      <svg width="100%" height={HEIGHT} role="img" aria-label={label}>
        {Array.from({ length: top / step + 1 }, (_, i) => i * step).map((v) => (
          <g key={v}>
            <line x1={PAD.left} x2={width - PAD.right} y1={y(v)} y2={y(v)} className={v ? "grid" : "base"} />
            <text x={PAD.left - 8} y={y(v) + 4} textAnchor="end">{v >= 1000 ? `${v / 1000}K` : v}</text>
          </g>
        ))}
        {years.map((year, i) => {
          const middle = PAD.left + slot * (i + 0.5);
          return (
            <g key={year.to}>
              {year.values.map((s, j) => {
                const left = middle + (j ? 1 : -1 - bar);
                const r = 4;
                return (
                  <g key={s.name}>
                    <path fill={s.color} d={`M${left} ${y(0)}V${y(s.value) + r}q0 ${-r} ${r} ${-r}h${bar - 2 * r}q${r} 0 ${r} ${r}V${y(0)}Z`}>
                      <title>{`${s.name}, ${formatDate(year.from)} to ${formatDate(year.to)}: ${count(s.value)}`}</title>
                    </path>
                    <text x={left + (j ? 0 : bar)} y={y(s.value) - 7} textAnchor={j ? "start" : "end"} className="value">{short(s.value)}</text>
                  </g>
                );
              })}
              <text x={middle} y={HEIGHT - 8} textAnchor="middle">{year.to.slice(0, 4)}</text>
            </g>
          );
        })}
      </svg>
    </div>
  );
}

export function Choice<T extends string>({ label, value, options, onChange }: {
  label: string; value: T; options: [T, string][]; onChange: (value: T) => void;
}): ReactNode {
  return (
    <div className="choice" role="group" aria-label={label}>
      {options.map(([key, text]) => (
        <button key={key} type="button" aria-pressed={key === value} onClick={() => onChange(key)}>{text}</button>
      ))}
    </div>
  );
}
