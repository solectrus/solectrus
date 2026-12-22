import type { Chart, Plugin } from 'chart.js';
import { Chart as ChartJS } from 'chart.js';

// The faint shade of the time after now
const COLOR_VAR = '--chart-now-shade';

// The label sits this far above the chart area, in this color
const LABEL_GAP = 6;
const LABEL_COLOR_VAR = '--color-muted';

interface NowShadeConfig {
  enabled: boolean;
  // The value of now on the x-axis, like a fractional year. Without it, now
  // is the time of the browser.
  at?: number;
  // The step (ms) of the time series. The shade starts at the start of the
  // current step, where the measured values end.
  step?: number;
  // A word above the start of the shade, in the padding above the chart area
  label?: string;
  // The top of the shade on the canvas (px), for a chart that draws above its
  // chart area, too. Without it, the shade starts at the chart area.
  top?: number;
}

/**
 * Marks the current time by a faint shade behind the time after it,
 * optionally with a label above its start. Without `at`, the time comes from
 * the browser at each draw, so the shade moves on with every redraw. Before
 * the start of the x-axis, it covers the whole chart area, after its end it
 * does not show. The color is read once: a change of the theme builds the
 * chart anew.
 */
export function buildNowShadePlugin(
  options: Record<string, unknown>,
  getCssVar: (name: string) => string,
): Plugin[] {
  const plugins = options.plugins as Record<string, unknown> | undefined;
  const config = plugins?.nowShade as NowShadeConfig | undefined;
  if (!config?.enabled) return [];

  const color = getCssVar(COLOR_VAR);
  const labelColor = config.label ? getCssVar(LABEL_COLOR_VAR) : undefined;

  // The pixel of now, which can lie outside the chart area
  const nowX = (chart: Chart): number | undefined => {
    if (config.at !== undefined)
      return chart.scales.x?.getPixelForValue(config.at);

    const now = Date.now();
    const time = config.step ? now - (now % config.step) : now;
    return chart.scales.x?.getPixelForValue(time);
  };

  return [
    {
      id: 'nowShade',
      beforeDatasetsDraw(chart: Chart) {
        const x = nowX(chart);
        const { ctx, chartArea } = chart;
        if (x === undefined || !chartArea || x > chartArea.right) return;

        const left = Math.max(x, chartArea.left);
        const top = config.top ?? chartArea.top;
        ctx.save();
        ctx.fillStyle = color;
        ctx.fillRect(left, top, chartArea.right - left, chartArea.bottom - top);
        ctx.restore();
      },
      afterDatasetsDraw(chart: Chart) {
        if (!config.label || !labelColor) return;

        const x = nowX(chart);
        const { ctx, chartArea } = chart;
        if (x === undefined || !chartArea) return;
        if (x < chartArea.left || x > chartArea.right) return;

        ctx.save();
        ctx.fillStyle = labelColor;
        ctx.font = `12px ${ChartJS.defaults.font.family}`;
        ctx.textAlign = 'center';
        ctx.textBaseline = 'bottom';
        ctx.fillText(config.label, x, chartArea.top - LABEL_GAP);
        ctx.restore();
      },
    },
  ];
}
