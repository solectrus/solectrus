import { Chart as ChartJS, type Chart, type Plugin } from 'chart.js';

import { appLocale } from '@/utils/locale';

import { numberFormatter } from '../../chart_loader/helpers/formatting';
import type { Badge, DayEvent } from './types';

type Size = Pick<Chart, 'height' | 'chartArea'>;

const FONT_SIZE = 13;
const DETAIL_SIZE = 12;
const GAP = 8;
const BAR_HEIGHT = 16;
const LINE_HEIGHT = 16;
const TEXT_GAP = 5;
const RADIUS = 4;
// Pieces closer than this (px) form one bar
const TOUCH = 1.5;
const DOT_RADIUS = 4;
const PALE = 0.45;
// The text of a charge moves at most this far off the middle of its bar, to
// make room for its neighbor
const MAX_SHIFT = 22;

// The gap between two lanes, and between the last one and the plot. A low
// chart keeps the room for the plot.
const gapsFor = ({ height }: Size) =>
  height >= 450 ? { lanes: 32, plot: 64 } : { lanes: 16, plot: 34 };

// From the top of a lane, where its amounts stand, to its bars
const BAR_TOP = LINE_HEIGHT + TEXT_GAP;

// With the details below the bars
const heightOf = ({ details }: Lane): number =>
  BAR_TOP + BAR_HEIGHT + (details ? TEXT_GAP + LINE_HEIGHT : 0);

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
  // Whether its bars have details below them, like a town
  details: boolean;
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

// The lane whose bars or texts are at a height on the canvas, without the gap
// below it
export const laneOn = (
  chart: Size,
  lanes: Lane[],
  y: number,
): Lane | undefined =>
  lanes.find((lane, index) => {
    const top = topOf(chart, lanes, index);
    return y >= top && y <= top + heightOf(lane);
  });

interface LanesConfig {
  lanes: Lane[];
  // The time in which the chart shows an event
  span: (event: DayEvent) => [number, number];
  // The dot at the end of the line with its value
  end?: { x: number; y: number; text: string };
  // A color token for the canvas, with `percent` of its opacity
  color: (name: string, percent?: number) => string;
}

// One bar, or neighbors that share a text
interface Group {
  from: number;
  to: number;
  badge: Badge;
}

interface Text {
  text: string;
  left: number;
  right: number;
}

// Whole numbers, because the tooltip has the exact ones
const format = ({ amount, unit }: Badge): string =>
  `${numberFormatter(appLocale(), 0, 0).format(amount)}\u00A0${unit}`;

/**
 * The lanes of the day of a car above the plot of its state of charge, one
 * below the other: thin bars for the drives and for the charges, each with its
 * amount above it, like "17 kWh", and a charge with a detail below it, like
 * a town. The two rows of texts find their places on their own. If two
 * amounts do not fit beside each other, they become their sum, so the amounts
 * always add up to the figures of the day. Two details become one if they are
 * the same. If the others have no room, all towns become the general detail,
 * like "Offsite", and two details that still have no room both go.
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
  const detailFont = `${DETAIL_SIZE}px ${ChartJS.defaults.font.family}`;

  const widthOf = ({ ctx }: Chart, text: string, font: string) => {
    ctx.font = font;
    return ctx.measureText(text).width;
  };

  // The texts at the middle of their bars, but within the plot
  const place = (
    chart: Chart,
    groups: Group[],
    font: string,
    textOf: (badge: Badge) => string,
  ): Text[] =>
    groups.map(({ from, to, badge }) => {
      const { chartArea } = chart;
      const text = textOf(badge);
      const width = widthOf(chart, text, font);
      const [start, stop] = edges(chart, from, to);
      const left = Math.max(
        Math.min((start + stop - width) / 2, chartArea.right - width),
        chartArea.left,
      );
      return { text, left, right: left + width };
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

  const groupsOf = (bars: DayEvent[]): Group[] =>
    bars.flatMap((event) => {
      const [from, to] = span(event);
      return event.badge ? [{ from, to, badge: event.badge }] : [];
    });

  const join = (a: Group, b: Group, badge: Badge): Group => ({
    from: a.from,
    to: b.to,
    badge,
  });

  const amountsOf = (chart: Chart, { bars, details }: Lane): Text[] => {
    const groups = groupsOf(bars);

    for (;;) {
      const placed = place(chart, groups, amountFont, format);
      const texts = details ? spread(chart, placed) : placed;
      const at = collision(texts);
      if (at < 0) return texts;

      const [a, b] = groups.slice(at, at + 2);
      const amount = a.badge.amount + b.badge.amount;
      groups.splice(at, 2, join(a, b, { amount, unit: a.badge.unit }));
    }
  };

  // The details of the groups, where neighbors with the same one share it. If
  // two others have no room, both go with `drop`, else there is no result.
  const fitDetails = (
    chart: Chart,
    all: Group[],
    drop: boolean,
  ): Text[] | undefined => {
    const groups = [...all];

    for (;;) {
      const texts = spread(
        chart,
        place(chart, groups, detailFont, ({ detail }) => detail ?? ''),
      );
      const at = collision(texts);
      if (at < 0) return texts;

      const [a, b] = groups.slice(at, at + 2);
      const same = a.badge.detail === b.badge.detail;
      if (!same && !drop) return;
      groups.splice(at, 2, ...(same ? [join(a, b, a.badge)] : []));
    }
  };

  // All towns, or the general detail for each of them, so a lane never mixes
  // the two
  const detailsOf = (chart: Chart, { bars }: Lane): Text[] => {
    const groups = groupsOf(bars).filter(({ badge }) => badge.detail);
    const general = groups.map((group) => {
      const { badge } = group;
      return {
        ...group,
        badge: { ...badge, detail: badge.general ?? badge.detail },
      };
    });

    return (
      fitDetails(chart, groups, false) ?? fitDetails(chart, general, true) ?? []
    );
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
    const y = top + BAR_TOP;

    drawPieces(chart, [[chartArea.left, chartArea.right, colors.track, 1]], y);
    drawPieces(chart, piecesOf(chart, lane), y);

    ctx.font = detailFont;
    ctx.fillStyle = color('--color-muted');
    ctx.textAlign = 'right';
    ctx.textBaseline = 'middle';
    ctx.fillText(lane.title, chartArea.left - GAP, y + BAR_HEIGHT / 2);

    const write = (texts: Text[], font: string, fill: string, at: number) => {
      ctx.font = font;
      ctx.fillStyle = fill;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'top';
      for (const { text, left, right } of texts)
        ctx.fillText(text, (left + right) / 2, at);
    };
    write(amountsOf(chart, lane), amountFont, colors.text, top);
    if (lane.details)
      write(
        detailsOf(chart, lane),
        detailFont,
        colors.detail,
        y + BAR_HEIGHT + TEXT_GAP,
      );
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
      const top = topOf(chart, lanes, 0) + BAR_TOP;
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
