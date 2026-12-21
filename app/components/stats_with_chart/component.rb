class StatsWithChart::Component < ViewComponent::Base
  # `min_interval` makes the live view refresh less often than the data
  # arrives, for a page whose values change slowly. `rigid_stats` is for
  # stats that cannot shrink: they keep their height, and the chart below
  # takes the rest, so it does not cover them.
  #
  # A page with a layout of its own, like the car page, renders the component
  # with a block. The block gets the component and places its frames with
  # #stats_frame and #chart_frame, in an element with #refresh_options.
  def initialize(sensor_name:, timeframe:, chart: true, min_interval: nil, rigid_stats: false)
    super()
    @sensor_name = sensor_name
    @timeframe = timeframe
    @chart = chart
    @min_interval = min_interval
    @rigid_stats = rigid_stats
  end

  attr_reader :sensor_name, :timeframe, :min_interval

  # The data attributes of an element that shows a current value. The Stimulus
  # controller takes the next point of the live chart from them. `time` is the
  # newest reading of all sensors, `reading-time` the one of this value: when
  # its source is offline, the chart holds the value only for a while.
  def self.live_value_data(data, sensor_name, value: data.public_send(sensor_name))
    {
      'stats-with-chart--component-target': 'current',
      'sensor-name': sensor_name,
      value:,
      time: data.time&.to_i,
      'reading-time': data.reading_time(sensor_name)&.to_i,
    }
  end

  # Without a chart, the stats take the whole height
  def chart? = @chart

  # Stats with nothing to draw, like the live view without a current reading,
  # mark themselves with `data-hides-chart`. The chart then gives its place to
  # them, and comes back with the next stats that have values.
  HIDDEN_WITHOUT_CHART = 'group-has-[[data-hides-chart]]/stats-with-chart:hidden'.freeze
  FULL_WITHOUT_CHART = 'group-has-[[data-hides-chart]]/stats-with-chart:flex-1'.freeze
  private_constant :HIDDEN_WITHOUT_CHART, :FULL_WITHOUT_CHART

  # Above the chart, the stats take three fifths of the height. Side by side
  # on a large screen, they take the full height. Rigid stats grow to their
  # content instead of a fixed minimum, which a smaller screen than a large
  # one then does not have.
  def stats_class
    return 'flex-1 min-h-0 flex' unless chart?

    class_names('lg:flex-1 h-3/5 lg:h-auto flex', FULL_WITHOUT_CHART, @rigid_stats ? 'min-h-fit lg:min-h-72' : 'min-h-72')
  end

  # The frame of the stats, with the classes of its place in the layout. A
  # block is the placeholder until the stats come, in place of the spinner.
  def stats_frame(css_class, &)
    render(Ui::LazyFrame::Component.new(id: helpers.scoped_frame_id('stats'), src: stats_path, class: css_class, target: '_top', data: { stats_with_chart__component_target: 'stats', turbo_permanent: true }), &)
  end

  # The frame of the chart, with the classes of its place in the layout
  def chart_frame(css_class)
    render Ui::LazyFrame::Component.new(id: helpers.frame_id('chart'), src: charts_path, class: css_class, target: '_top', data: { stats_with_chart__component_target: 'chart' })
  end

  # The year comparison puts twelve months next to each other, once per year.
  # That needs the whole width, so the stats step aside for it.
  delegate :year_comparison?, to: :helpers

  def refresh_options
    {
      controller: 'stats-with-chart--component',
      action: [
        'ui--turbo-modal--component:changed@document->stats-with-chart--component#refresh',
        'turbo:before-fetch-response->stats-with-chart--component#adoptInterval',
      ].join(' '),
      'stats-with-chart--component-sensor-name-value': sensor_name,
      'stats-with-chart--component-interval-value':
        (
          if timeframe.past?
            0
          elsif timeframe.now?
            [Influx::PollInterval.current, min_interval].compact.max
          else
            5.minutes
          end
        ),
      # A stats answer of the live view carries the current interval (see
      # LivePollInterval), and the page keeps to this minimum
      'stats-with-chart--component-min-interval-value': min_interval.to_i,
      'stats-with-chart--component-reload-chart-value': !timeframe.now?,
    }
  end

  # Only the chart knows the comparison, so `compare` stays out of the path of
  # the stats. Left in, it would land as a query parameter on a route that has
  # no segment for it.
  def stats_path
    frame_path('stats', except: [:compare])
  end

  def charts_path
    frame_path('charts')
  end

  private

  def frame_path(kind, except: [])
    params = helpers.permitted_params.to_hash.symbolize_keys.except(*except).merge(sensor_name:)

    helpers.url_for(
      params.merge(
        controller: "#{helpers.controller_namespace}/#{kind}",
        **helpers.selection_params,
      ),
    )
  end
end
