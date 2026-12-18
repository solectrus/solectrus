// Helpers for chart options and tooltip configuration.
import type {
  Chart,
  ChartData,
  ChartOptions,
  ChartType,
  TooltipItem,
} from 'chart.js';

import type { PowerBalanceFlags } from './power_balance';
import { bandLowerValue } from './tooltip_utils';
import type { DatasetWithId, TimeScaleOptions, TooltipConfig } from './types';

const isRecord = (value: unknown): value is Record<string, unknown> =>
  value !== null && typeof value === 'object';

// Applies locale to the time scale date adapter when present.
export const applyLocaleToTimeScale = (
  xScale: TimeScaleOptions,
  locale: string,
): void => {
  if (xScale.adapters?.date) {
    xScale.adapters.date.locale = locale;
  }
};

// The width that the Y-axis of each chart of a group needs for its labels
const yAxisWidthGroups = new Map<string, Map<Chart, number>>();

// Gives the Y-axes of a group of charts, like those of the outlook, the width
// of the widest one, so their time axes line up. A fixed width would have to
// hold the widest label that can occur, and leave a gap left of the narrow
// ones. A chart whose axis grows or shrinks the width lays out the others
// again. A chart in the whole window stands alone and keeps its own width.
export const applyGroupedYAxisWidth = (options: ChartOptions): void => {
  const group = (options.scales?.y as Record<string, unknown> | undefined)
    ?.widthGroup;
  if (typeof group !== 'string') return;

  options.scales!.y!.afterFit = (axis) => {
    const { chart } = axis;
    if (chart.canvas.closest('[data-zoomed]')) return;

    const widths = yAxisWidthGroups.get(group) ?? new Map<Chart, number>();
    yAxisWidthGroups.set(group, widths);

    // A reloaded frame replaces its chart, and Chart.js takes the canvas
    // from a destroyed one
    const isGone = (other: Chart) =>
      !(other.canvas as HTMLCanvasElement | null)?.isConnected;
    for (const other of widths.keys()) if (isGone(other)) widths.delete(other);

    widths.set(chart, axis.width);
    const width = Math.max(...widths.values());
    axis.width = width;

    for (const other of widths.keys()) {
      if (other === chart || other.scales.y?.width === width) continue;

      requestAnimationFrame(() => {
        if (!isGone(other)) other.update('none');
      });
    }
  };
};

// Applies tooltip colors from CSS variables.
export const applyTooltipTheme = (
  options: ChartOptions,
  getCssVar: (name: string) => string,
): void => {
  const tooltip = options.plugins?.tooltip;
  if (!isRecord(tooltip)) return;

  const tooltipText = getCssVar('--chart-tooltip-text');
  tooltip.backgroundColor = getCssVar('--chart-tooltip-bg');
  tooltip.titleColor = tooltipText;
  tooltip.bodyColor = tooltipText;
  tooltip.footerColor = tooltipText;
  tooltip.borderColor = getCssVar('--chart-tooltip-border');
  tooltip.borderWidth = 1;
};

// Configures tooltip filtering, ordering, and external handlers.
export const configureChartTooltip = (
  options: ChartOptions,
  data: ChartData,
  handlers: {
    getTooltipFlags: (data: ChartData) => PowerBalanceFlags;
    configurePowerBalanceTooltip: (
      tooltip: TooltipConfig,
      flags: PowerBalanceFlags,
    ) => void;
    configureGenericTooltip: (tooltip: TooltipConfig) => void;
    configureTooltipCallbacks: (
      tooltip: TooltipConfig,
      data: ChartData,
      flags: PowerBalanceFlags,
    ) => void;
  },
): void => {
  const tooltip = options.plugins?.tooltip;
  if (!tooltip) return;

  const getTimestamp = (tooltipItem: TooltipItem<ChartType>): number | null => {
    const parsedX = tooltipItem.parsed?.x;
    if (typeof parsedX === 'number') return parsedX;

    const chart = (tooltipItem as { chart?: { data?: { labels?: unknown[] } } })
      .chart;
    const label = chart?.data?.labels?.[tooltipItem.dataIndex];
    return typeof label === 'number' ? label : null;
  };

  const hasValues = (tooltipItem: TooltipItem<ChartType>): boolean => {
    if (Array.isArray(tooltipItem.raw))
      return tooltipItem.raw.filter((value) => value !== null).length > 0;
    return tooltipItem.raw !== null;
  };

  const isFutureActual = (
    datasetId: string | undefined,
    timestamp: number,
  ): boolean => {
    if (datasetId === 'inverter_power') return timestamp > Date.now();
    return false;
  };

  tooltip.filter = (tooltipItem: TooltipItem<ChartType>): boolean => {
    const dataset = tooltipItem.dataset as DatasetWithId;
    if (dataset.tooltip === false) return false;

    // A band without width has nothing to add to the line it surrounds. The
    // server makes both limits equal where the band has no width.
    if (bandLowerValue(tooltipItem) === tooltipItem.raw) return false;

    if (dataset.id === 'inverter_power') {
      const timestamp = getTimestamp(tooltipItem);
      if (timestamp !== null && isFutureActual(dataset.id, timestamp))
        return false;
    }

    return hasValues(tooltipItem);
  };

  const flags = handlers.getTooltipFlags(data);

  tooltip.footerFont = { size: 20 };

  // Show color swatches when multiple datasets are visible in tooltips
  const tooltipDatasets = data.datasets.filter(
    (ds) => (ds as DatasetWithId).tooltip !== false,
  );
  if (tooltipDatasets.length > 1) {
    tooltip.displayColors = true;
  }

  if (!flags.isPowerBalance) {
    tooltip.itemSort = (a, b) => b.datasetIndex - a.datasetIndex;
  }

  handlers.configurePowerBalanceTooltip(tooltip, flags);

  if (!flags.isPowerBalance) {
    handlers.configureGenericTooltip(tooltip);
  }

  handlers.configureTooltipCallbacks(tooltip, data, flags);
};
