import type { Chart, ChartDataset, Plugin } from 'chart.js';
import { resolveColor } from '@/utils/color';

// From the cheapest over the middle to the most expensive price
const STOPS = [
  '--color-signal-positive-mark',
  '--color-signal-warning-mark',
  '--color-signal-negative-mark',
];

interface PriceStripConfig {
  enabled: boolean;
  // The id of the dataset that holds the price of each label
  dataset: string;
  // The id of the dataset that marks each step without a price, which the
  // strip fills in the color of that dataset
  gapDataset?: string;
  // The time (ms) that a price holds, from the start of its step
  step: number;
  // The opacity of the prices on the dark theme, where the full colors
  // glare. One opacity for all, so the steps keep their contrast.
  darkOpacity?: number;
}

// A dataset with its id, and the color that the chart resolved for it
type StripDataset = ChartDataset & { id?: string; tooltipColor?: string };

/**
 * Fills the chart area with the price of each step as a strip of color
 * (Sensor::Chart::ElectricityRateForecast): the cheapest price of the chart
 * green, the most expensive one red, and a step without a price grey where
 * the dataset of the gaps marks it, else not at all.
 * The colors are relative, so the cheap hours show on a day that is
 * expensive as a whole. The colors and the theme are read once: a change
 * of the theme builds the chart anew.
 */
export function buildPriceStripPlugin(
  options: Record<string, unknown>,
  getCssVar: (name: string) => string,
): Plugin[] {
  const plugins = options.plugins as Record<string, unknown> | undefined;
  const config = plugins?.priceStrip as PriceStripConfig | undefined;
  if (!config?.enabled) return [];

  const [cheap, middle, dear] = STOPS.map(getCssVar);
  const opacity = document.documentElement.classList.contains('dark')
    ? (config.darkOpacity ?? 1)
    : 1;

  // Mixes the color of a share between 0 (cheapest) and 1 (most expensive).
  // Mixed in OKLCH, the middle keeps its chroma and does not turn olive. A
  // canvas of the minimum browsers draws no color-mix() (see tokens.css), so
  // the page mixes each color once, and the strip takes the result.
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
  const fills = new WeakMap<object, (string | null)[]>();
  const fillsOf = (values: (number | null)[]): (string | null)[] => {
    const cached = fills.get(values);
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
    fills.set(values, result);
    return result;
  };

  return [
    {
      id: 'priceStrip',
      beforeDatasetsDraw(chart: Chart) {
        const { ctx, scales, chartArea, data } = chart;
        const datasetOf = (id?: string) =>
          (data.datasets as StripDataset[]).find((set) => set.id === id);
        const dataset = datasetOf(config.dataset);
        if (!scales.x || !chartArea || !dataset) return;

        const labels = data.labels as number[];
        const x = scales.x;

        // Whole pixels, so no seam shows between two steps
        const fillStep = (index: number, color: string, alpha: number) => {
          const left = Math.round(x.getPixelForValue(labels[index]));
          const right = Math.round(
            x.getPixelForValue(labels[index] + config.step),
          );
          ctx.globalAlpha = alpha;
          ctx.fillStyle = color;
          ctx.fillRect(left, chartArea.top, right - left, chartArea.height);
        };

        ctx.save();
        fillsOf(dataset.data as (number | null)[]).forEach((fill, index) => {
          if (fill) fillStep(index, fill, opacity);
        });

        const gaps = datasetOf(config.gapDataset);
        const gapColor = gaps?.tooltipColor;
        if (gaps && gapColor)
          gaps.data.forEach((value, index) => {
            if (typeof value === 'number') fillStep(index, gapColor, 1);
          });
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
