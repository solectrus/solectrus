import type { Chart, ChartDataset, Plugin } from 'chart.js';
import { resolveColor } from '@/utils/color';

// From the cheapest over the middle to the most expensive price
const STOPS = [
  '--color-signal-positive-mark',
  '--color-signal-warning-mark',
  '--color-signal-negative-mark',
];

// The line of the steps, and the faint area below it
const LINE_WIDTH = 2;
const AREA_ALPHA = 0.15;
// The line on the dark theme, where the full colors glare
const DARK_LINE_ALPHA = 0.85;
// A step without a price fills the height of the chart, fainter than an area
const GAP_ALPHA = 0.25;

interface PriceStepsConfig {
  enabled: boolean;
  // The id of the dataset that holds the price of each label
  dataset: string;
  // The id of the dataset that marks each step without a price, which the
  // chart fills in the color of that dataset
  gapDataset?: string;
  // The time (ms) that a price holds, from the start of its step
  step: number;
}

// A dataset with its id, and the color that the chart resolved for it
type StepsDataset = ChartDataset & { id?: string; tooltipColor?: string };

/**
 * Draws the price of each step as a line in steps over a faint area
 * (Sensor::Chart::ElectricityRateForecast): the cheapest price of the chart
 * green, the most expensive one red, and a step without a price grey where
 * the dataset of the gaps marks it, else not at all.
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
  if (!config?.enabled) return [];

  const [cheap, middle, dear] = STOPS.map(getCssVar);
  const lineAlpha = document.documentElement.classList.contains('dark')
    ? DARK_LINE_ALPHA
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
  // for the values.
  const colors = new WeakMap<object, (string | null)[]>();
  const colorsOf = (values: (number | null)[]): (string | null)[] => {
    const cached = colors.get(values);
    if (cached) return cached;

    const prices = values.filter(
      (value): value is number => typeof value === 'number',
    );
    const min = Math.min(...prices);
    const span = Math.max(...prices) - min;
    const result = values.map((value) => {
      if (typeof value !== 'number') return null;

      return colorAt(span ? (value - min) / span : 0);
    });
    colors.set(values, result);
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
        // Whole pixels, so no seam shows between two steps
        const leftOf = (index: number) =>
          Math.round(x.getPixelForValue(labels[index]));
        const widthOf = (index: number) =>
          Math.round(x.getPixelForValue(labels[index] + config.step)) -
          leftOf(index);
        const topOf = (value: number) => Math.round(y.getPixelForValue(value));

        ctx.save();
        ctx.lineWidth = LINE_WIDTH;
        ctx.lineCap = 'round';

        // Each step as a faint area down to the bottom of the chart, and as a
        // line with the rise from the step before it, in its own color
        colorsOf(values).forEach((color, index) => {
          const value = values[index];
          if (!color || typeof value !== 'number') return;

          const left = leftOf(index);
          const top = topOf(value);
          const before = values[index - 1];

          ctx.globalAlpha = AREA_ALPHA;
          ctx.fillStyle = color;
          ctx.fillRect(left, top, widthOf(index), chartArea.bottom - top);

          ctx.globalAlpha = lineAlpha;
          ctx.strokeStyle = color;
          ctx.beginPath();
          ctx.moveTo(left, typeof before === 'number' ? topOf(before) : top);
          ctx.lineTo(left, top);
          ctx.lineTo(left + widthOf(index), top);
          ctx.stroke();
        });

        const gaps = datasetOf(config.gapDataset);
        if (gaps?.tooltipColor) {
          ctx.globalAlpha = GAP_ALPHA;
          ctx.fillStyle = gaps.tooltipColor;
          gaps.data.forEach((value, index) => {
            if (typeof value === 'number')
              ctx.fillRect(
                leftOf(index),
                chartArea.top,
                widthOf(index),
                chartArea.height,
              );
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
