import { Chart as ChartJS, type Chart, type Plugin } from 'chart.js';

import { appLocale } from '@/utils/locale';

import { numberFormatter } from '../../chart_loader/helpers/formatting';
import type { Badge, DayEvent } from './types';

type Size = Pick<Chart, 'height' | 'chartArea'>;

const FONT_SIZE = 13;
const GAP = 8;
const BAR_HEIGHT = 16;
const LINE_HEIGHT = 16;
const TEXT_GAP = 5;
const RADIUS = 4;
// Pieces closer than this (px) form one bar
const TOUCH = 1.5;
const DOT_RADIUS = 4;
const PALE = 0.45;
// The badge of a charge moves at most this far off the middle of its bar, to
// make room for its neighbor
const MAX_SHIFT = 22;

// The gap between two lanes, and between the last one and the plot. A low
// chart keeps the room for the plot.
const gapsFor = ({ height }: Size) =>
  height >= 450 ? { lanes: 32, plot: 64 } : { lanes: 16, plot: 34 };

// From the top of a lane, which holds its badges, to the foot of its bars
const heightOf = ({ lines }: Lane): number =>
  lines * LINE_HEIGHT + TEXT_GAP + BAR_HEIGHT;

// The room of a number of lanes with the gaps below them
const roomOf = (lanes: Lane[], gap: number): number =>
  lanes.reduce((sum, lane) => sum + heightOf(lane) + gap, 0);

// The room of the lanes above the plot
export const lanesRoom = (chart: Size, lanes: Lane[]): number => {
  const gaps = gapsFor(chart);
  return roomOf(lanes, gaps.lanes) - gaps.lanes + gaps.plot;
};

// A row of thin bars on the hours of the day
export interface Lane {
  title: string;
  color: string;
  // The lines of its badges: the amount, and below it the detail
  lines: 1 | 2;
  bars: DayEvent[];
  // The times in a quiet color behind the bars, like the time plugged in
  quiet: DayEvent[];
}

const topOf = (chart: Size, lanes: Lane[], index: number): number =>
  chart.chartArea.top -
  lanesRoom(chart, lanes) +
  roomOf(lanes.slice(0, index), gapsFor(chart).lanes);

// The lane at a height on the canvas, with the gap below it. Without one, the
// height is in the plot.
export const laneAt = (
  chart: Size,
  lanes: Lane[],
  y: number,
): Lane | undefined =>
  y < chart.chartArea.top
    ? lanes.filter((_, index) => y >= topOf(chart, lanes, index)).at(-1)
    : undefined;

interface LanesConfig {
  lanes: Lane[];
  // The time in which the chart shows an event
  span: (event: DayEvent) => [number, number];
  // The dot at the end of the line with its value
  end?: { x: number; y: number; text: string };
  // A color token for the canvas, with `percent` of its opacity
  color: (name: string, percent?: number) => string;
}

interface Group {
  from: number;
  to: number;
  badge: Badge;
}

interface Text {
  text: string;
  detail?: string;
  left: number;
  right: number;
}

// Whole numbers, because the tooltip has the exact ones
const format = ({ amount, unit }: Badge): string =>
  `${numberFormatter(appLocale(), 0, 0).format(amount)}\u00A0${unit}`;

/**
 * The lanes of the day of a car above the plot of its state of charge, one
 * below the other: thin bars for the drives and for the charges, each with a
 * badge like "17 kWh" and "6 % PV". If the badges of a lane do not fit beside
 * each other, they lose their details first. Then neighbors become one badge
 * with their sum, so the badges always add up to the figures of the day.
 */
export function buildLanesPlugin({
  lanes,
  span,
  end,
  color,
}: LanesConfig): Plugin {
  const colors = {
    text: color('--color-fg'),
    detail: color('--color-fg-secondary'),
    track: color('--color-fill', 60),
    quiet: color('--color-car-plugged'),
  };

  const edges = ({ scales, chartArea }: Chart, from: number, to: number) => [
    Math.max(scales.x.getPixelForValue(from), chartArea.left),
    Math.min(scales.x.getPixelForValue(to), chartArea.right),
  ];

  const amountFont = `600 ${FONT_SIZE}px ${ChartJS.defaults.font.family}`;
  const detailFont = `${FONT_SIZE}px ${ChartJS.defaults.font.family}`;

  const widthOf = ({ ctx }: Chart, text: string, font: string) => {
    ctx.font = font;
    return ctx.measureText(text).width;
  };

  // The texts above the middle of their bars, but within the plot
  const place = (chart: Chart, groups: Group[], details: boolean): Text[] =>
    groups.map(({ from, to, badge }) => {
      const { chartArea } = chart;
      const text = format(badge);
      const detail = details ? badge.detail : undefined;
      const width = Math.max(
        widthOf(chart, text, amountFont),
        widthOf(chart, detail ?? '', detailFont),
      );
      const [start, stop] = edges(chart, from, to);
      const left = Math.max(
        Math.min((start + stop - width) / 2, chartArea.right - width),
        chartArea.left,
      );
      return { text, detail, left, right: left + width };
    });

  // The index of the first text that has no room before the next one
  const collision = (texts: Text[]) =>
    texts.findIndex(
      ({ right }, at) =>
        at + 1 < texts.length && right + GAP > texts[at + 1].left + 0.5,
    );

  // Two neighbors move apart by the same distance, where it is enough
  const spread = ({ chartArea }: Chart, texts: Text[]): Text[] => {
    const moved = texts.map((text) => ({ ...text }));
    const move = (text: Text, by: number) => {
      text.left += by;
      text.right += by;
    };
    moved.slice(1).forEach((next, at) => {
      const text = moved[at];
      const overlap = text.right + GAP - next.left;
      if (overlap <= 0) return;

      const before = at ? moved[at - 1].right + GAP : chartArea.left;
      const back = Math.min(overlap / 2, Math.max(text.left - before, 0));
      move(text, -back);
      move(next, overlap - back);
    });

    const fits = moved.every(
      ({ left, right }, at) =>
        Math.abs(left - texts[at].left) <= MAX_SHIFT &&
        right <= chartArea.right,
    );
    return fits ? moved : texts;
  };

  const badgesOf = (chart: Chart, bars: DayEvent[]): Text[] => {
    const groups: Group[] = bars.flatMap((event) => {
      const [from, to] = span(event);
      return event.badge ? [{ from, to, badge: event.badge }] : [];
    });

    const detailed = groups.some(({ badge }) => badge.detail);
    const full = spread(chart, place(chart, groups, true));
    if (detailed && collision(full) < 0) return full;

    for (;;) {
      const placed = place(chart, groups, false);
      const texts = detailed ? spread(chart, placed) : placed;
      const at = collision(texts);
      if (at < 0) return texts;

      const [a, b] = groups.slice(at, at + 2);
      const amount = a.badge.amount + b.badge.amount;
      groups.splice(at, 2, {
        from: a.from,
        to: b.to,
        badge: { amount, unit: a.badge.unit },
      });
    }
  };

  // The pieces of a lane, each [left, right, color, alpha]. A later one covers
  // the ones before it.
  type Piece = [number, number, string, number];

  const piecesOf = (chart: Chart, { quiet, bars, color }: Lane): Piece[] => {
    const piece = (
      [from, to]: [number, number],
      fill: string,
      alpha = 1,
    ): Piece => {
      const [left, right] = edges(chart, from, to);
      return [left, Math.max(right, left + 2), fill, alpha];
    };

    return [
      ...quiet.map(({ from, to }) => piece([from, to], colors.quiet)),
      ...bars.flatMap((event) => [
        piece(span(event), color, event.estimated ? PALE : 1),
        ...event.pauses.map((pause) => piece(pause, colors.quiet)),
      ]),
    ];
  };

  // Pieces that touch form one bar, which is round at its two ends alone
  const drawPieces = ({ ctx }: Chart, pieces: Piece[], y: number) => {
    const bars: [number, number][] = [];
    for (const [left, right] of [...pieces].sort(([a], [b]) => a - b)) {
      const before = bars.at(-1);
      if (before && left - before[1] < TOUCH)
        before[1] = Math.max(before[1], right);
      else bars.push([left, right]);
    }

    for (const [left, right] of bars) {
      const width = right - left;
      ctx.save();
      ctx.beginPath();
      ctx.roundRect(left, y, width, BAR_HEIGHT, Math.min(RADIUS, width / 2));
      ctx.clip();
      for (const [from, to, fill, alpha] of pieces) {
        if (from < left || to > right) continue;
        ctx.globalAlpha = alpha;
        ctx.fillStyle = fill;
        ctx.fillRect(from, y, to - from, BAR_HEIGHT);
      }
      ctx.restore();
    }
  };

  const drawLane = (chart: Chart, lane: Lane, index: number) => {
    const { ctx, chartArea } = chart;
    const top = topOf(chart, lanes, index);
    const y = top + heightOf(lane) - BAR_HEIGHT;

    drawPieces(chart, [[chartArea.left, chartArea.right, colors.track, 1]], y);
    drawPieces(chart, piecesOf(chart, lane), y);

    ctx.font = detailFont;
    ctx.fillStyle = color('--color-muted');
    ctx.textAlign = 'right';
    ctx.textBaseline = 'middle';
    ctx.fillText(lane.title, chartArea.left - GAP, y + BAR_HEIGHT / 2);

    const badges = badgesOf(chart, lane.bars);
    // Without details, the amounts take the line next to the bars
    const lines = badges.some(({ detail }) => detail) ? 2 : 1;
    const amountTop = top + (lane.lines - lines) * LINE_HEIGHT;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'top';
    for (const { text, detail, left, right } of badges) {
      const middle = (left + right) / 2;
      ctx.font = amountFont;
      ctx.fillStyle = colors.text;
      ctx.fillText(text, middle, amountTop);
      if (!detail) continue;
      ctx.font = detailFont;
      ctx.fillStyle = colors.detail;
      ctx.fillText(detail, middle, amountTop + LINE_HEIGHT);
    }
  };

  const drawEnd = (chart: Chart) => {
    if (!end) return;

    const { ctx, chartArea, scales } = chart;
    const x = scales.x.getPixelForValue(end.x);
    const y = scales.soc.getPixelForValue(end.y);

    ctx.beginPath();
    ctx.arc(x, y, DOT_RADIUS, 0, Math.PI * 2);
    ctx.fillStyle = color('--color-soc');
    ctx.fill();
    ctx.strokeStyle = color('--color-page');
    ctx.lineWidth = 2;
    ctx.stroke();

    // Beside the dot in the shade of the time to come, or late in the day
    // above it, and below it near the top
    ctx.font = amountFont;
    ctx.fillStyle = colors.text;
    ctx.textBaseline = 'middle';
    const beside = x + DOT_RADIUS + GAP;
    if (beside + ctx.measureText(end.text).width <= chartArea.right) {
      ctx.textAlign = 'left';
      ctx.fillText(end.text, beside, y);
    } else {
      const away = FONT_SIZE + GAP / 2;
      ctx.textAlign = 'right';
      ctx.fillText(
        end.text,
        chartArea.right,
        y - away < chartArea.top ? y + away : y - away,
      );
    }
  };

  return {
    id: 'dayLanes',
    // Chart.js sends the pointer to the tooltip and to a click only within the
    // plot, so the lanes count as a part of it
    beforeEvent(chart, args) {
      const { x, y } = args.event;
      const { left, right, bottom } = chart.chartArea;
      if (x === null || y === null) return;

      args.inChartArea =
        x >= left && x <= right && y >= topOf(chart, lanes, 0) && y <= bottom;
    },
    beforeDatasetsDraw(chart) {
      const active = chart.getActiveElements()[0];
      if (!active) return;

      const { ctx, chartArea } = chart;
      const top = topOf(chart, lanes, 0) + heightOf(lanes[0]) - BAR_HEIGHT;
      ctx.save();
      ctx.strokeStyle = color('--chart-axis-color');
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(active.element.x, top);
      ctx.lineTo(active.element.x, chartArea.bottom);
      ctx.stroke();
      ctx.restore();
    },
    afterDatasetsDraw(chart) {
      const { ctx } = chart;
      ctx.save();
      lanes.forEach((lane, index) => drawLane(chart, lane, index));
      drawEnd(chart);
      ctx.restore();
    },
  };
}
