import type { Plugin, Scale, Tick } from 'chart.js';
import { Chart } from 'chart.js';

// A chart at least this wide takes the md variant of a label: the long name
// of a day and the larger font. The width of the chart counts, not that of
// the window, so two charts side by side on a phone in landscape keep the
// short labels.
const WIDE_CHART = 640;
const CHART_BOTTOM_MARGIN = 10;
const DEFAULT_LINE_OFFSET_Y = 14;
const DEFAULT_COLOR = '#6b7280';

const cssVar = (name: string): string =>
  getComputedStyle(document.documentElement).getPropertyValue(name).trim();

// A label without a color of its own takes the color of the axis, which
// follows the light or dark mode
const axisColor = (): string => cssVar('--chart-axis-color') || DEFAULT_COLOR;

interface LineConfig {
  text?: string;
  // Drawn right after the text, which alone is centered (e.g. a degree sign)
  suffix?: string;
  font?: string;
  color?: string;
  // A CSS variable for the color, read at each draw, so it follows the mode
  colorVar?: string;
  offsetY?: number;
  md?: {
    text: string;
    suffix?: string;
    font?: string;
    color?: string;
    colorVar?: string;
    offsetY?: number;
  } | null;
}

interface LabelData {
  x: number;
  lines: LineConfig[];
}

interface CustomLabelsConfig {
  enabled: boolean;
  labels: LabelData[];
  // The gap between the chart area and the labels (px)
  margin?: number;
  // Other labels in the whole window (Ui::ZoomFrame), with the room below
  // the chart they need, like the names of the days, which else stand below
  // another chart
  zoomed?: { labels: LabelData[]; paddingBottom: number };
}

interface ScaleWithTicks extends Scale {
  ticks: Tick[];
}

const isZoomed = (chart: Chart): boolean =>
  !!chart.canvas.closest('[data-zoomed]');

// The room below the chart follows the zoom: the layout reads the padding
// again at the resize of a zoom
const applyZoomedPadding = (
  options: Record<string, unknown>,
  paddingBottom: number,
) => {
  const layout = (options.layout ??= {}) as Record<string, unknown>;
  const padding = layout.padding;
  if (padding !== undefined && typeof padding !== 'object') return;

  const base = (padding ?? {}) as Record<string, number>;
  layout.padding = ({ chart }: { chart: Chart }) =>
    isZoomed(chart) ? { ...base, bottom: paddingBottom } : base;
};

/**
 * Creates a custom plugin for Chart.js that renders custom X-axis labels
 * with support for responsive text variants (small vs medium+ screens).
 *
 * Features:
 * - Custom tick positions on x-axis
 * - Responsive label variants (md from a chart width of 640px)
 * - Per-label styling (font, color, offset)
 * - Option to hide labels on larger screens (md: null)
 *
 * @param options - Chart options object containing customXAxisLabels config
 * @returns Array with custom plugin or empty array if disabled
 */
export function buildCustomXAxisPlugin(
  options: Record<string, unknown>,
): Plugin[] {
  const scales = options.scales as Record<string, unknown> | undefined;
  const xScale = scales?.x as Record<string, unknown> | undefined;
  const pluginsConfig = options.plugins as Record<string, unknown> | undefined;
  const customLabels = pluginsConfig?.customXAxisLabels as
    CustomLabelsConfig | undefined;

  if (!customLabels?.enabled || !customLabels.labels?.length) return [];

  // Setup custom tick positions on x-axis
  if (xScale?.customTickPositions) {
    const positions = xScale.customTickPositions as number[];
    xScale.afterBuildTicks = (scale: ScaleWithTicks) => {
      scale.ticks = positions.map((value) => ({ value }));
    };
    delete xScale.customTickPositions;

    const ticks = xScale.ticks as Record<string, unknown> | undefined;
    if (ticks) ticks.callback = () => ''; // Hide default tick labels
  }

  const { zoomed } = customLabels;
  if (zoomed) applyZoomedPadding(options, zoomed.paddingBottom);

  return [
    {
      id: 'customXAxisLabels',
      beforeDraw: (chart: Chart) => {
        const { ctx, scales, chartArea } = chart;
        if (!scales.x || !chartArea) return;

        ctx.save();
        ctx.textAlign = 'center';
        const defaultColor = axisColor();

        // Checked on each draw, so a resize switches the variant
        const isMediumOrLarger = chart.width >= WIDE_CHART;

        const labels =
          zoomed && isZoomed(chart) ? zoomed.labels : customLabels.labels;
        for (const { x, lines } of labels) {
          const xPos = scales.x.getPixelForValue(x);
          const yStart =
            chartArea.bottom + (customLabels.margin ?? CHART_BOTTOM_MARGIN);

          for (const line of lines) {
            // On medium+ screens: use md variant if provided, skip if null
            if (isMediumOrLarger && line.md === null) continue;

            const config = isMediumOrLarger ? (line.md ?? line) : line;
            if (!config?.text) continue;

            const fontSize = document.fullscreenElement ? 18 : 14;
            const defaultFont = `${fontSize}px ${Chart.defaults.font.family}`;
            ctx.font = config.font || defaultFont;
            ctx.fillStyle =
              config.color ||
              (config.colorVar && cssVar(config.colorVar)) ||
              defaultColor;
            const yPos = yStart + (config.offsetY ?? DEFAULT_LINE_OFFSET_Y);
            ctx.fillText(config.text, xPos, yPos);

            if (config.suffix) {
              ctx.textAlign = 'left';
              ctx.fillText(
                config.suffix,
                xPos + ctx.measureText(config.text).width / 2,
                yPos,
              );
              ctx.textAlign = 'center';
            }
          }
        }

        ctx.restore();
      },
    },
  ];
}
