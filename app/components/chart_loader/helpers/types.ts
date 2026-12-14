// Shared helper types and dataset extensions for chart helpers.
import type { ChartData, ChartDataset, ChartOptions } from 'chart.js';

export type TooltipField = {
  source: 'x' | 'y' | 'data';
  name: string;
  unit: string;
  dataKey?: string;
  transform?: 'divideBy1000';
};

export type DatasetWithId = ChartDataset & {
  id?: string;
  // The quantity the sensor measures, as its definition names it
  // ('watt', 'celsius', 'percent', 'money', ...), not a printable label.
  unit?: string;
  tooltip?: boolean;
  tooltipFields?: TooltipField[];
  showTime?: boolean;
  noGradient?: boolean;
  opacity?: number;
  // The opacity on the dark theme, instead of `opacity`
  darkOpacity?: number;
  // A line darker (light theme) or lighter (dark theme) than its color, so it
  // stands out from an area of the same color
  contrastLine?: boolean;
  // A stretch of the line between two zero values stays invisible, like a
  // forecast at night
  hideZeroSegments?: boolean;
  // The x value (ms) from which the line takes its `borderDash`. Before it,
  // the line is solid, like a measured part in front of a forecast.
  dashFrom?: number;
  // A faint fill below the line: this opacity at the top, fading out toward
  // the foot of the chart. The line keeps `opacity`.
  fillOpacity?: number;
  // The opacity of that fill at the foot of the chart (default 0)
  fillOpacityBottom?: number;
  // The fill opacity on the dark theme, instead of `fillOpacity`. The opacity
  // at the foot changes by the same factor.
  darkFillOpacity?: number;
  colorClass?: string;
  // A hex color that tints the color of colorClass, like the color of a car
  tintColor?: string;
  // A part of a stack that adds up to a total, so the tooltip shows the sum
  summed?: boolean;
  colorScale?: ColorScaleStop[];
  opacities?: number[];
  // Hatches the whole dataset, or with one entry for each data point only
  // the points that are true
  hatchFill?: boolean | boolean[];
  tooltipColor?: string;
  // The swatch of a data point from its value, before tooltipColor: the
  // color of the value on a color scale
  tooltipColorOf?: (value: unknown) => string;
  // The opacity of the swatch in the tooltip, so a faint band shows faint
  tooltipOpacity?: number;
  tooltipAbs?: boolean;
  // False when the tooltip title names the dataset already, so its rows leave
  // the label out. True when its rows name it also as the only dataset.
  tooltipPrefix?: boolean;
  // The key of the dataset's list in `averages`.
  sensorName?: string;
  // Lines of plain text below the value, one entry for each data point
  tooltipNotes?: (string[] | null)[];
  // The row that a point shows in place of its value, such as the reason
  // why a price is missing
  tooltipTexts?: (string | null)[];
  // The rows that follow the value of a point, each as "label: value"
  tooltipRows?: (string[] | null)[];
  // Shows those rows faint, as a side note to the value
  tooltipRowsMuted?: boolean;
};

// A chart may state whether its fills cover each other instead of leaving that
// to isOverlapping, whose dataset-count heuristic misreads stacked fills.
export type ChartDataWithOverlap = ChartData & {
  overlapping?: boolean;
};

// A chart of grouped bars may carry the average of each group, one value per
// label and null where it has none. One list per sensor, because a pair of
// opposite bars has an average above the zero line and one below it.
export type ChartDataWithAverages = ChartData & {
  averages?: Record<string, (number | null)[]>;
  averageLabel?: string;
};

// What a data point may carry beyond its coordinates. One type, so the shape
// the server writes is described in one place rather than guessed at each
// reader.
//
// `tooltipTitle`: the point names itself, for a chart whose axis label is
// abbreviated for want of room ("Sep" on the axis, "September 2024" in the
// tooltip).
export type ChartPointExtras = {
  tooltipTitle?: string;
};

// The lowest and highest value of what is shown together: the axis for a
// tick, the lines of one tooltip for a tooltip.
export type Range = {
  min: number;
  max: number;
};

export type ColorScaleStop = {
  value: number;
  colorClass: string;
};

export type ResolvedColorScaleStop = {
  value: number;
  color: string;
};

// Allow segment colors on line datasets
export type LineDatasetWithSegment = ChartDataset<'line'> & {
  segment?: {
    borderColor: (ctx: { p0DataIndex: number }) => string;
  };
  opacity?: number;
  // On the dark theme, the line of a color scale mixes this share of white
  // into its colors. Their tokens are dark there, made for areas.
  darkLineLighten?: number;
};

// Extended scale options to include adapter configuration for time scales
export type TimeScaleOptions = {
  adapters?: {
    date?: {
      locale?: string;
    };
  };
};

// Resolved Chart.js tooltip configuration type
export type TooltipConfig = NonNullable<
  NonNullable<ChartOptions['plugins']>['tooltip']
>;

// What a chart may state about its tooltip beyond the options Chart.js knows.
//
// `anchorToValues`: the tooltip sits at the height of the value it shows,
// instead of in the middle of the plot where it sits by default.
export type TooltipConfigExtras = TooltipConfig & {
  anchorToValues?: boolean;
};

// Extended tick options with custom callback marker, the index of the one
// label a chart wants drawn in bold, and the unit of the top tick for the
// marker formatUnitAtTop, if shorter than the unit of the chart.
export type ExtendedTickOptions = {
  callback?:
    | ((value: number | string) => string)
    | 'formatTemperature'
    | 'formatAbs'
    | 'formatUnitAtTop';
  emphasize?: number;
  topUnit?: string;
};
