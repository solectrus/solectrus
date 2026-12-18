import { appLocale } from '@/utils/locale';

import {
  Chart,
  LineController,
  LineElement,
  PointElement,
  LinearScale,
  TimeScale,
  Tooltip,
  type Plugin,
  type Scale,
} from 'chart.js';
import 'chartjs-adapter-luxon';
import { CrosshairPlugin } from 'chartjs-plugin-crosshair';
import { buildExtremesPlugin } from '@/utils/chartPluginExtremes';

import {
  applyChartDefaults,
  chartContext,
} from '../../chart_loader/helpers/chart_defaults';
import { numberFormatter } from '../../chart_loader/helpers/formatting';
import ComparisonChartBase, { crosshair } from '../comparison_chart_base';

Chart.register(
  LineController,
  LineElement,
  PointElement,
  LinearScale,
  TimeScale,
  Tooltip,
  CrosshairPlugin,
);

applyChartDefaults();

interface FuelPriceData {
  // A line for each fuel: x as an ISO date, y in currency per unit. Each
  // price holds until the next one, the last point closes the timeframe.
  lines: { label: string; points: { x: string; y: number }[] }[];
  // Whether the line marks its lowest and its highest price (a single line)
  marks: boolean;
}

// The id of the line that marks its lowest and its highest price
const MARKED = 'prices';

// The prices of the fuel of the combustion car or of the fossil heating as a
// stepped line (see Car::FuelPriceChart::Component)
export default class extends ComparisonChartBase<FuelPriceData, 'line'> {
  // The unit after a price, like a liter, the symbol of the cents for a
  // price in cents, like a kWh of gas, and the decimals of a price (see
  // Car::FuelPriceChart::Component)
  static readonly values = {
    currency: String,
    unit: String,
    subunit: String,
    precision: Number,
  };
  static readonly targets = ['canvas', 'data'];

  declare readonly unitValue: string;
  declare readonly subunitValue: string;
  declare readonly precisionValue: number;

  private dateFormatter?: Intl.DateTimeFormat;

  protected process({ animate = true }: { animate?: boolean } = {}) {
    const data = this.getData();
    const lines = data?.lines.filter((line) => line.points.length) ?? [];
    if (!lines.length) return;

    const { tick: axisColor, grid: gridColor } = this.axisColors();
    // The red of the combustion car or of the fossil heating, from the text
    // color of the element
    const lineColor = window.getComputedStyle(this.element).color;

    const xs = lines.flatMap((line) => line.points.map((p) => Date.parse(p.x)));
    const first = Math.min(...xs);
    const last = Math.max(...xs);

    // The lowest and the highest price on the line, like the temperature of
    // the outlook. The label is the price with its unit, as above a chart
    // with more lines.
    const marks = data?.marks
      ? buildExtremesPlugin(
          { plugins: { extremes: { dataset: MARKED } } },
          (name) => this.cssVar(name),
          (value) => this.formatPrice(value),
        )
      : [];

    const context = chartContext(this.canvasTarget) ?? this.canvasTarget;
    this.chart = new Chart(context, {
      type: 'line',
      plugins: marks as Plugin<'line'>[],
      data: {
        datasets: lines.map((line) => ({
          id: MARKED,
          label: line.label,
          data: line.points.map((p) => ({ x: Date.parse(p.x), y: p.y })),
          // A price holds until the next one, so the line keeps it to the
          // next point before it jumps. Chart.js calls this mode "before",
          // its mode "after" draws each price from the point before it.
          stepped: 'before' as const,
          borderColor: lineColor,
          borderWidth: 2.5,
          pointRadius: 0,
          pointHoverRadius: 4,
          pointBackgroundColor: lineColor,
        })),
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        interaction: { mode: 'nearest', axis: 'x', intersect: false },
        animation: this.animation(animate),
        scales: {
          x: {
            type: 'time',
            min: first,
            max: last,
            adapters: { date: { locale: appLocale() } },
            grid: { display: false },
            border: { color: gridColor },
            ticks: {
              color: axisColor,
              maxRotation: 0,
              autoSkip: true,
              autoSkipPadding: 16,
            },
          },
          // From zero, like the chart of the energy cost, so the height of
          // the line shows the price and not its distance to the lowest one.
          // With the marks, the top ends just above the highest price and its
          // label, not at the next round tick. It is no round price, so it
          // takes no tick.
          y: {
            beginAtZero: true,
            ...(data?.marks && {
              bounds: 'data' as const,
              // Chart.js adds the top as a tick, rounded to the decimals of
              // the step, so it can land below the top and off the step
              afterBuildTicks: (scale: Scale) => {
                const [first, second] = scale.ticks;
                const step = second ? second.value - first.value : 0;
                scale.ticks = scale.ticks.filter(({ value }) => {
                  if (value >= scale.max) return false;
                  if (!step) return true;

                  const steps = (value - first.value) / step;
                  return Math.abs(steps - Math.round(steps)) < 1e-6;
                });
              },
            }),
            grid: { color: gridColor },
            border: { display: false },
            ticks: {
              color: axisColor,
              callback: (value) => this.formatAmount(Number(value), 0),
            },
          },
        },
        plugins: {
          // Hairline via chartjs-plugin-crosshair, like the other charts
          ...crosshair({ sync: { enabled: false }, zoom: { enabled: false } }),
          tooltip: {
            enabled: false,
            displayColors: false,
            external: (context) => this.getTooltip().render(context),
            callbacks: {
              title: (items) => {
                const x = items[0]?.parsed.x;
                return typeof x === 'number' ? this.formatDate(x) : '';
              },
              label: (item) =>
                `${item.dataset.label}: ${this.formatPrice(item.parsed.y ?? 0)}`,
            },
          },
        },
      },
    });
  }

  // A price with its unit, like "11,45 ct/kWh"
  private formatPrice(value: number): string {
    return `${this.formatAmount(value, this.precisionValue)}/${this.unitValue}`;
  }

  // An amount in the currency, or in cents with their symbol, with at least
  // `minDigits` decimals. A tick of the axis in cents, like "12 ct", needs
  // none for a whole cent.
  private formatAmount(value: number, minDigits: number): string {
    if (!this.subunitValue) return this.formatMoney(value, this.precisionValue);

    const formatter = numberFormatter(
      appLocale(),
      minDigits,
      this.precisionValue,
    );
    return `${formatter.format(value)} ${this.subunitValue}`;
  }

  private formatDate(value: number): string {
    this.dateFormatter ??= new Intl.DateTimeFormat(appLocale(), {
      dateStyle: 'medium',
    });
    return this.dateFormatter.format(value);
  }
}
