import type { Chart, Plugin } from 'chart.js';
import { Chart as ChartJS } from 'chart.js';

// The dashed border of 1 px that marks now on the timeline of the car page
// (Car::DayTimeline::Component), in its color
const LINE_DASH = [3, 3];
const LINE_COLOR_VAR = '--color-muted';

// The time after now lies in a faint shade of the line color
const SHADE_ALPHA = 0.07;

// The label sits this far above the chart area
const LABEL_GAP = 6;

interface NowLineConfig {
  enabled: boolean;
  // The step (ms) of the time series. The line goes back to the start of the
  // current step, where the measured values end.
  step?: number;
  // Shades the time after now
  shade?: boolean;
  // A word above the line, in the padding above the chart area
  label?: string;
}

/**
 * Marks the current time with a dashed vertical line across the chart area,
 * in front of the datasets, optionally with a label above it and a shade
 * behind the time after it. The time comes from the browser at each draw,
 * so the line moves on with every redraw. Outside the x-axis it does not
 * show. The color is read once: a change of the theme builds the chart anew.
 */
export function buildNowLinePlugin(
  options: Record<string, unknown>,
  getCssVar: (name: string) => string,
): Plugin[] {
  const plugins = options.plugins as Record<string, unknown> | undefined;
  const config = plugins?.nowLine as NowLineConfig | undefined;
  if (!config?.enabled) return [];

  const color = getCssVar(LINE_COLOR_VAR);

  const nowX = (chart: Chart): number | undefined => {
    const { scales, chartArea } = chart;
    if (!scales.x || !chartArea) return;

    const now = Date.now();
    const time = config.step ? now - (now % config.step) : now;
    const x = scales.x.getPixelForValue(time);
    if (x < chartArea.left || x > chartArea.right) return;

    return x;
  };

  return [
    {
      id: 'nowLine',
      beforeDatasetsDraw(chart: Chart) {
        if (!config.shade) return;

        const x = nowX(chart);
        if (x === undefined) return;

        const { ctx, chartArea } = chart;
        ctx.save();
        ctx.globalAlpha = SHADE_ALPHA;
        ctx.fillStyle = color;
        ctx.fillRect(
          x,
          chartArea.top,
          chartArea.right - x,
          chartArea.bottom - chartArea.top,
        );
        ctx.restore();
      },
      afterDatasetsDraw(chart: Chart) {
        const x = nowX(chart);
        if (x === undefined) return;

        const { ctx, chartArea } = chart;
        ctx.save();
        ctx.strokeStyle = color;
        ctx.lineWidth = 1;
        ctx.setLineDash(LINE_DASH);
        ctx.beginPath();
        ctx.moveTo(x, chartArea.top);
        ctx.lineTo(x, chartArea.bottom);
        ctx.stroke();

        if (config.label) {
          ctx.fillStyle = color;
          ctx.font = `12px ${ChartJS.defaults.font.family}`;
          ctx.textAlign = 'center';
          ctx.textBaseline = 'bottom';
          ctx.fillText(config.label, x, chartArea.top - LABEL_GAP);
        }
        ctx.restore();
      },
    },
  ];
}
