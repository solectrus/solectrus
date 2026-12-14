import type {
  Chart,
  ChartDataset,
  ChartType,
  InteractionItem,
  InteractionModeFunction,
  Plugin,
  TooltipItem,
  TooltipModel,
  TooltipPositionerFunction,
} from 'chart.js';
import { Interaction, Tooltip } from 'chart.js';
import { getRelativePosition } from 'chart.js/helpers';
import { resolveColor } from '@/utils/color';

declare module 'chart.js' {
  interface InteractionModeMap {
    priceStep: InteractionModeFunction;
  }
  interface TooltipPositionerMap {
    priceStep: TooltipPositionerFunction<ChartType>;
  }
}

// From the cheapest over the middle to the most expensive price
const STOPS = [
  '--color-signal-positive-mark',
  '--color-signal-warning-mark',
  '--color-signal-negative-mark',
];

// A step of this width or more (pixels of the device) keeps a gap of
// GAP_SHARE of its width, at least one pixel, to the next bar, and rounds its
// top (px). A narrower bar, over many days, fills its step: a gap would eat it.
const MIN_SPACED_WIDTH = 3;
const GAP_SHARE = 0.25;
const RADIUS = 2;
// The bars on the dark theme, where the full colors glare
const DARK_BAR_ALPHA = 0.65;
// A step without a price is a low stub of a bar, faint, like a place that
// is still empty. A shade of the full height would stand out.
const GAP_HEIGHT = 3;
const GAP_ALPHA = 0.5;

interface PriceStepsConfig {
  enabled: boolean;
  // The id of the dataset that holds the price of each label
  dataset: string;
  // The id of the dataset that marks each step without a price, which the
  // chart marks with a stub in the color of that dataset
  gapDataset?: string;
  // The time (ms) that a price holds, from the start of its step
  step: number;
  // [cheapest, most expensive] price that the colors span, like those of
  // the whole day of a few hours. Without it, the prices of the chart.
  range?: [number, number];
}

// A dataset with its id, and the color that the chart resolved for it
type StepsDataset = ChartDataset & { id?: string; tooltipColor?: string };

// The start of the step of a time
const stepStart = (time: number, step: number) =>
  Math.floor(time / step) * step;

// The time (ms) of a step of a chart: of its bars, or of the steps of its
// line alone (`stepTooltip`), like the price of the live view
const stepOf = (chart: Chart): number | undefined => {
  const plugins = chart.options.plugins as Record<string, unknown>;
  const steps = plugins.priceSteps as PriceStepsConfig | undefined;
  const tooltip = plugins.stepTooltip as { step?: number } | undefined;
  return steps?.step ?? tooltip?.step;
};

// The tooltip of the step below the pointer: its newest point, as the bar.
// The live view names a point by the end of its 30 s, so the first point
// of a step can still hold the price of the step before. The mode "index"
// would take the nearest point, so the tooltip would name the next step
// from the middle of a step on.
Interaction.modes.priceStep = (chart, event) => {
  const step = stepOf(chart);
  const labels = chart.data.labels as number[] | undefined;
  const { x } = chart.scales;
  if (!step || !labels?.length || !x) return [];

  const time = x.getValueForPixel(getRelativePosition(event, chart).x);
  if (time === undefined) return [];

  const start = stepStart(time, step);
  let index = -1;
  labels.forEach((label, at) => {
    if (stepStart(label, step) === start) index = at;
  });
  if (index < 0) return [];

  const items: InteractionItem[] = [];
  chart.data.datasets.forEach((_dataset, datasetIndex) => {
    if (!chart.isDatasetVisible(datasetIndex)) return;

    const element = chart.getDatasetMeta(datasetIndex).data[index];
    if (element) items.push({ element, datasetIndex, index });
  });
  return items;
};

// The pixel of the middle of the step of a point, of the part on the axis
const middleOfStep = (chart: Chart, index: number): number | undefined => {
  const step = stepOf(chart);
  const label = (chart.data.labels as number[] | undefined)?.[index];
  const { x } = chart.scales;
  if (!step || label === undefined || !x) return;

  const start = stepStart(label, step);
  const from = Math.max(start, x.min);
  const to = Math.min(start + step, x.max);
  return x.getPixelForValue((from + to) / 2);
};

// The tooltip stands in the middle of its step, not at the point at its
// start
Tooltip.positioners.priceStep = function (items, eventPosition) {
  const position = Tooltip.positioners.average.call(this, items, eventPosition);
  const x = middleOfStep(this.chart, items[0]?.index ?? -1);
  if (!position || x === undefined) return position;

  return { ...position, x };
};

type TitleCallback = (
  this: TooltipModel<ChartType>,
  items: TooltipItem<ChartType>[],
) => string | string[] | undefined;
type TooltipWithTitle = { callbacks?: { title?: TitleCallback } };

// The title names the start of the step, not the time of its newest point.
// A title of the dataset itself comes first.
const stepTitle = (step: number, own?: TitleCallback): TitleCallback =>
  function (items) {
    const title = own?.call(this, items);
    const item = items[0];
    const time = item?.parsed.x;
    if (title !== undefined || typeof time !== 'number') return title;

    return item.chart.scales.x?.getLabelForValue(stepStart(time, step));
  };

// The radius (px) of the mark of the hovered step of a line, as the hover
// point of other lines
const HOVER_RADIUS = 5;

// A line in steps marks the hovered step with a circle in its middle, below
// the tooltip, in the color of its price. The point itself would stand at
// the start of the step. A point active without the tooltip, like the flash
// of the newest point of the live view, keeps its place.
const stepHoverPlugin: Plugin = {
  id: 'stepHover',
  afterDatasetsDraw(chart) {
    const { ctx } = chart;
    const tooltipItems = chart.tooltip?.getActiveElements() ?? [];
    for (const { element, datasetIndex, index } of chart.getActiveElements()) {
      const hovered = tooltipItems.some(
        (item) => item.datasetIndex === datasetIndex && item.index === index,
      );
      const x = hovered ? middleOfStep(chart, index) : element.x;
      const dataset = chart.data.datasets[datasetIndex] as ChartDataset<'line'>;
      if (x === undefined || !dataset.stepped) continue;

      const colors = dataset.pointHoverBackgroundColor;
      const color = Array.isArray(colors) ? colors[index] : colors;
      ctx.save();
      ctx.beginPath();
      ctx.arc(x, element.y, HOVER_RADIUS, 0, Math.PI * 2);
      ctx.fillStyle =
        typeof color === 'string'
          ? color
          : String(element.options.borderColor ?? dataset.borderColor);
      ctx.fill();
      ctx.restore();
    }
  },
};

/**
 * Draws the price of each step as a bar from the bottom of the chart
 * (Sensor::Chart::ElectricityRateForecast): the cheapest price of the chart
 * green, the most expensive one red, and a step without a price as a grey
 * stub where the dataset of the gaps marks it, else not at all.
 * Each step of the time axis gets one bar, with the newest price of the
 * step: the live view adds a point on each refresh, which joins the bar of
 * its quarter hour. A bar beyond the ends of the axis is cut there.
 * The colors are relative, so the cheap hours show on a day that is
 * expensive as a whole. The y-axis tells the price itself. The colors and the
 * theme are read once: a change of the theme builds the chart anew.
 */
export function buildPriceStepsPlugin(
  options: Record<string, unknown>,
  getCssVar: (name: string) => string,
): Plugin[] {
  const plugins = options.plugins as Record<string, unknown> | undefined;
  const config = plugins?.priceSteps as PriceStepsConfig | undefined;
  // The tooltip of a step, of the bars or of the line alone
  const tooltipStep =
    config?.step ?? (plugins?.stepTooltip as { step?: number })?.step;
  if (plugins && tooltipStep) {
    options.interaction = {
      ...(options.interaction as object | undefined),
      mode: 'priceStep',
      intersect: false,
    };
    const tooltip = {
      ...(plugins.tooltip as TooltipWithTitle | undefined),
      position: 'priceStep',
    };
    tooltip.callbacks = {
      ...tooltip.callbacks,
      title: stepTitle(tooltipStep, tooltip.callbacks?.title),
    };
    plugins.tooltip = tooltip;
  }
  if (!config?.enabled) return tooltipStep ? [stepHoverPlugin] : [];

  const [cheap, middle, dear] = STOPS.map(getCssVar);
  const barAlpha = document.documentElement.classList.contains('dark')
    ? DARK_BAR_ALPHA
    : 1;

  // Mixes the color of a share between 0 (cheapest) and 1 (most expensive).
  // Mixed in OKLCH, the middle keeps its chroma and does not turn olive. A
  // canvas of the minimum browsers draws no color-mix() (see tokens.css), so
  // the page mixes each color once, and the chart takes the result.
  const mixed = new Map<string, string>();
  const colorAt = (share: number): string => {
    const [from, to, part] =
      share < 0.5 ? [cheap, middle, share * 2] : [middle, dear, share * 2 - 1];
    const mix = `color-mix(in oklch, ${from}, ${to} ${Math.round(part * 100)}%)`;
    let color = mixed.get(mix);
    if (!color) {
      color = computedColor(mix);
      mixed.set(mix, color);
    }
    return color;
  };

  // The color of each step, null for a step without a price. The tooltip
  // draws the chart at each move of the pointer, so they are calculated once
  // for the values, and again when the live view adds or changes the last.
  const colors = new WeakMap<
    object,
    { key: string; result: (string | null)[] }
  >();
  const colorsOf = (values: (number | null)[]): (string | null)[] => {
    const key = `${values.length}:${values.at(-1)}`;
    const cached = colors.get(values);
    if (cached?.key === key) return cached.result;

    const prices = values.filter(
      (value): value is number => typeof value === 'number',
    );
    const [min, max] = config.range ?? [
      Math.min(...prices),
      Math.max(...prices),
    ];
    const span = max - min;
    const result = values.map((value) => {
      if (typeof value !== 'number') return null;

      return colorAt(span ? Math.min(Math.max((value - min) / span, 0), 1) : 0);
    });
    colors.set(values, { key, result });
    return result;
  };

  return [
    {
      id: 'priceSteps',
      beforeDatasetsDraw(chart: Chart) {
        const { ctx, scales, chartArea, data } = chart;
        const datasetOf = (id?: string) =>
          (data.datasets as StepsDataset[]).find((set) => set.id === id);
        const dataset = datasetOf(config.dataset);
        const { x, y } = scales;
        if (!x || !y || !chartArea || !dataset) return;

        const labels = data.labels as number[];
        const values = dataset.data as (number | null)[];
        // Whole pixels of the device, so each gap and each edge is sharp
        const ratio = chart.currentDevicePixelRatio;
        const snap = (pixel: number) => Math.round(pixel * ratio) / ratio;
        // The start of the step of a point
        const startOf = (index: number) =>
          stepStart(labels[index], config.step);
        // The newest point of its step, which draws its bar
        const lastOfStep = (index: number) =>
          index === labels.length - 1 || startOf(index + 1) !== startOf(index);
        const leftOf = (index: number) =>
          snap(x.getPixelForValue(startOf(index)));
        const widthOf = (index: number) =>
          snap(x.getPixelForValue(startOf(index) + config.step)) -
          leftOf(index);
        // The left edge, the width and the corner of the bar of a step,
        // centered in its step
        const barOf = (index: number) => {
          const step = widthOf(index);
          const spaced = step * ratio >= MIN_SPACED_WIDTH;
          // The gap in pixels of the device
          const gap = spaced
            ? Math.max(1, Math.round(step * ratio * GAP_SHARE))
            : 0;
          const width = step - gap / ratio;
          // The odd pixel of an odd gap goes to the right, so both edges
          // stay on whole pixels of the device
          return {
            left: leftOf(index) + Math.floor(gap / 2) / ratio,
            width,
            radius: spaced ? Math.min(RADIUS, width / 2) : 0,
          };
        };
        // The top of a bar follows the hidden point of its price, which
        // Chart.js animates up from the bottom when the chart builds. So the
        // bars grow with the other charts, and keep still with reduced motion.
        const points = chart.getDatasetMeta(
          data.datasets.indexOf(dataset),
        ).data;
        const topOf = (index: number, value: number) => {
          const point = points[index]?.y;
          return snap(
            Number.isFinite(point) ? point : y.getPixelForValue(value),
          );
        };

        // A bar from its top down to the foot of the chart area
        const drawBar = (
          { left, width, radius }: ReturnType<typeof barOf>,
          top: number,
        ) => {
          const height = chartArea.bottom - top;
          const corner = Math.min(radius, height);
          ctx.beginPath();
          ctx.roundRect(left, top, width, height, [corner, corner, 0, 0]);
          ctx.fill();
        };

        ctx.save();
        ctx.beginPath();
        ctx.rect(
          chartArea.left,
          chartArea.top,
          chartArea.width,
          chartArea.height,
        );
        ctx.clip();
        ctx.globalAlpha = barAlpha;

        // Each step as a bar in its own color, centered in its step. The
        // cheapest bar keeps a height, as the axis has room below it.
        colorsOf(values).forEach((color, index) => {
          const value = values[index];
          if (!color || typeof value !== 'number' || !lastOfStep(index)) return;

          const top = Math.min(
            topOf(index, value),
            chartArea.bottom - 1 / ratio,
          );
          ctx.fillStyle = color;
          drawBar(barOf(index), top);
        });

        const gaps = datasetOf(config.gapDataset);
        if (gaps?.tooltipColor) {
          ctx.globalAlpha = GAP_ALPHA;
          ctx.fillStyle = gaps.tooltipColor;
          gaps.data.forEach((value, index) => {
            if (typeof value === 'number')
              drawBar(barOf(index), chartArea.bottom - GAP_HEIGHT);
          });
        }
        ctx.restore();
      },
    },
  ];
}

// The color that the page computes for a color of CSS, in a form that each
// canvas draws
function computedColor(color: string): string {
  const probe = document.createElement('div');
  probe.style.display = 'none';
  probe.style.color = color;
  document.body.append(probe);
  const computed = getComputedStyle(probe).color;
  probe.remove();

  return resolveColor(computed) ?? computed;
}
