import type { Chart, ChartDataset, Plugin, Scale } from 'chart.js';
import { Chart as ChartJS } from 'chart.js';

// The label of a value, in the color of the text of the page
const TEXT_COLOR_VAR = '--color-fg';
const FONT_SIZE = 12;

// The dot on the curve, and the gap between it and its label
const DOT_RADIUS = 3;
const LABEL_GAP = 6;
// The room (px) of a label beside its value on a line, from the middle of
// its dot
const LABEL_ROOM = DOT_RADIUS + LABEL_GAP + FONT_SIZE;

// The pill behind the label of a bar, in the color of the card, which keeps
// the label legible in front of the bars beside it
const PILL_COLOR_VAR = '--color-surface';
const PILL_BORDER_VAR = '--color-line';
const PILL_ALPHA = 0.9;
const PILL_PADDING_X = 6;
const PILL_PADDING_Y = 3;
const PILL_RADIUS = 4;
// The gap between the pill below a value and the foot of the chart area
const PILL_GAP = 3;
const PILL_HEIGHT = FONT_SIZE + PILL_PADDING_Y * 2;
// The room (px) that a pill takes beyond the top of its bar: above the
// highest bar, and below the top of the lowest one down to the foot
const ROOM_ABOVE = LABEL_GAP + PILL_HEIGHT;
const ROOM_BELOW = LABEL_GAP + PILL_HEIGHT + PILL_GAP;
// The least height (px) between the tops of the lowest and the highest bar.
// A lower chart, like on a phone in landscape, shows no pills: they would
// cover the bars.
const MIN_BARS_HEIGHT = 12;
// Without pills, the cheapest bar keeps this height (px), well above the
// stub of a quarter hour without a price
const LOW_ROOM_BELOW = 8;

interface ExtremesConfig {
  // The id of the dataset whose lowest and highest value get a label
  dataset: string;
  // The time (ms) of a bar, from its point on, like the quarter hour of a
  // price. With it, each label stands on a pill in the middle of its bar,
  // without a dot: the highest above its bar, the lowest below its value,
  // inside the bar. The chart keeps room for it there.
  step?: number;
  // A unit for the labels in place of that of the chart, shorter like "ct"
  // for "ct/kWh". The tooltip keeps the unit of the chart.
  unit?: string;
  // With a step: the plugin widens the axis "y" by the room of the pills
  // in pixels, so they fit on a chart of any height. The axis must have
  // its min and max.
  room?: boolean;
}

type ExtremesDataset = ChartDataset & { id?: string };

/**
 * Marks the lowest and the highest value of a line with a dot and its value,
 * the highest above the line, the lowest below it, like the coldest and the
 * warmest time of the outlook (Sensor::Chart::OutdoorTempForecast). The axis
 * keeps room above the highest value, so its label never covers the line.
 * The lowest label without room below moves above. With a `step`, the marks
 * are pills of bars instead, like the cheapest and the dearest quarter hour
 * (Sensor::Chart::ElectricityRateForecast).
 * The first of equal values counts, of the points on the axis alone. The
 * marks follow the points of the dataset, so they rise with its animation.
 * A flat line has no marks.
 */
export function buildExtremesPlugin(
  options: Record<string, unknown>,
  getCssVar: (name: string) => string,
  format: (value: number, unit?: string) => string,
): Plugin[] {
  const plugins = options.plugins as Record<string, unknown> | undefined;
  const config = plugins?.extremes as ExtremesConfig | undefined;
  if (!config?.dataset) return [];

  // The axis keeps room for the label above the highest value of the line,
  // in pixels of its height, so the label never covers the line
  const keepRoomAbove = (chart: Chart, scale: Scale) => {
    const dataset = (chart.data.datasets as ExtremesDataset[]).find(
      (set) => set.id === config.dataset,
    );
    const values = dataset?.data.map(valueOf) ?? [];
    const extremes = extremesOf(values);
    if (!extremes) return;

    const highest = values[extremes.max] as number;
    const height = scale.height - LABEL_ROOM;
    if (!(height > 0) || !(highest > scale.min)) return;

    const perPixel = (highest - scale.min) / height;
    scale.max = Math.max(scale.max, highest + LABEL_ROOM * perPixel);
  };

  const color = getCssVar(TEXT_COLOR_VAR);
  const pillColor = getCssVar(PILL_COLOR_VAR);
  const pillBorder = getCssVar(PILL_BORDER_VAR);

  // The label of a bar on its pill, in the middle of the bar, inside the
  // canvas and between the ends of the chart area: above the top of the
  // highest bar, below the top of the lowest one
  const drawPill = (
    chart: Chart,
    text: string,
    x: number,
    barTop: number,
    below: boolean,
  ) => {
    const { ctx, chartArea } = chart;
    const width = ctx.measureText(text).width + PILL_PADDING_X * 2;
    const height = PILL_HEIGHT;
    const left = Math.min(
      Math.max(x - width / 2, chartArea.left),
      chartArea.right - width,
    );
    const y = below
      ? Math.min(barTop + LABEL_GAP, chartArea.bottom - PILL_GAP - height)
      : Math.max(barTop - LABEL_GAP - height, 0);

    ctx.beginPath();
    ctx.roundRect(left, y, width, height, PILL_RADIUS);
    ctx.globalAlpha = PILL_ALPHA;
    ctx.fillStyle = pillColor;
    ctx.fill();
    ctx.globalAlpha = 1;
    ctx.strokeStyle = pillBorder;
    ctx.lineWidth = 1;
    ctx.stroke();

    ctx.fillStyle = color;
    ctx.textBaseline = 'middle';
    ctx.fillText(text, left + width / 2, y + height / 2);
  };

  // The axis of each chart that keeps the room: the prices that it spans
  // before the room, and whether it shows the pills
  const rooms = new WeakMap<
    Chart,
    { min: number; max: number; pills: boolean }
  >();

  return [
    {
      id: 'extremes',
      // Widens the axis of the prices by the room of the pills, in pixels
      // of its height. The pill above may reach into the padding above the
      // chart area.
      // On a line, it widens the axis by the room of the label above the
      // highest value instead.
      afterDataLimits(chart: Chart, { scale }: { scale: Scale }) {
        if (scale.id !== 'y') return;
        if (!config.step) {
          keepRoomAbove(chart, scale);
          return;
        }
        if (!config.room) return;

        rooms.delete(chart);
        const { min, max } = scale;
        if (!(max > min) || !(scale.height > LOW_ROOM_BELOW)) return;

        // The chart sets its padding as a number or an object, not as a
        // function
        const padding = chart.options.layout?.padding as
          number | { top?: number } | undefined;
        const top = typeof padding === 'number' ? padding : (padding?.top ?? 0);
        let above = Math.max(ROOM_ABOVE - top, 0);
        let below = ROOM_BELOW;
        const pills = scale.height - above - below >= MIN_BARS_HEIGHT;
        if (!pills) {
          above = 0;
          below = LOW_ROOM_BELOW;
        }
        rooms.set(chart, { min, max, pills });

        const perPixel = (max - min) / (scale.height - above - below);
        scale.min = min - below * perPixel;
        scale.max = max + above * perPixel;
      },
      // The ticks stay between the cheapest and the dearest price: below
      // the cheapest one, a tick like 0 would stand inside the bars
      afterBuildTicks(chart: Chart, { scale }: { scale: Scale }) {
        const room = rooms.get(chart);
        if (!room || scale.id !== 'y') return;

        const ticks = scale.ticks.filter(
          ({ value }) => value >= room.min && value <= room.max,
        );
        if (ticks.length) scale.ticks = ticks;
      },
      afterDatasetsDraw(chart: Chart) {
        if (rooms.get(chart)?.pills === false) return;

        const { ctx, chartArea, data } = chart;
        const datasets = data.datasets as ExtremesDataset[];
        const index = datasets.findIndex((set) => set.id === config.dataset);
        if (index < 0 || !chartArea) return;

        const points = chart.getDatasetMeta(index).data;
        const { step } = config;
        const xScale = chart.scales.x;
        const labels = data.labels as number[];

        // A point beyond the ends of the axis, like after a zoom, takes no
        // label: it would stand at the edge, beside another point
        const inView = (at: number) => {
          if (step && xScale) {
            const start = Math.floor(labels[at] / step) * step;
            return start + step > xScale.min && start < xScale.max;
          }
          const x = points[at]?.x;
          return x !== undefined && x >= chartArea.left && x <= chartArea.right;
        };
        const values = datasets[index].data.map((point, at) =>
          inView(at) ? valueOf(point) : null,
        );
        const extremes = extremesOf(values);
        if (!extremes) return;

        // The middle of the bar of a point: the middle of its step
        const middleOf = (at: number) =>
          step && xScale
            ? xScale.getPixelForValue(
                Math.floor(labels[at] / step) * step + step / 2,
              )
            : points[at].x;

        ctx.save();
        ctx.font = `600 ${FONT_SIZE}px ${ChartJS.defaults.font.family}`;
        ctx.fillStyle = color;
        ctx.textAlign = 'center';

        (['min', 'max'] as const).forEach((kind) => {
          const at = extremes[kind];
          const point = points[at];
          const value = values[at];
          if (!point || value === null) return;

          const { x, y } = point;
          if (!Number.isFinite(x) || !Number.isFinite(y)) return;

          const text = format(value, config.unit);
          if (step) {
            drawPill(chart, text, middleOf(at), y, kind === 'min');
            return;
          }
          const half = ctx.measureText(text).width / 2;
          const above = kind === 'max' || y + LABEL_ROOM > chartArea.bottom;

          ctx.beginPath();
          ctx.arc(x, y, DOT_RADIUS, 0, Math.PI * 2);
          ctx.fill();

          ctx.textBaseline = above ? 'bottom' : 'top';
          ctx.fillText(
            text,
            Math.min(
              Math.max(x, chartArea.left + half),
              chartArea.right - half,
            ),
            above ? y - DOT_RADIUS - LABEL_GAP : y + DOT_RADIUS + LABEL_GAP,
          );
        });
        ctx.restore();
      },
    },
  ];
}

// The number of a point, null without one
function valueOf(point: unknown): number | null {
  if (typeof point === 'number') return point;
  if (point && typeof point === 'object' && 'y' in point) {
    const { y } = point as { y: unknown };
    if (typeof y === 'number') return y;
  }
  return null;
}

// The index of the first lowest and the first highest value, undefined
// without two different values
function extremesOf(
  values: (number | null)[],
): { min: number; max: number } | undefined {
  let min: number | undefined;
  let max: number | undefined;
  values.forEach((value, index) => {
    if (value === null) return;
    if (min === undefined || value < (values[min] as number)) min = index;
    if (max === undefined || value > (values[max] as number)) max = index;
  });
  if (min === undefined || max === undefined || values[min] === values[max])
    return;

  return { min, max };
}
