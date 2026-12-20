class Heatpump::StatsController < ApplicationController
  include ParamsHandling
  include TimeframeNavigation
  include SponsoredFrame
  include LivePollInterval

  before_action :refresh_summaries_if_needed

  def index
    if turbo_frame_request?
      # Request comes from a single TurboFrame, but we want to update multiple other frames, too
      render formats: :turbo_stream
    else
      # Fallback
      redirect_to heatpump_home_path(sensor_name: sensor.name, timeframe:)
    end
  end

  private

  helper_method def outdoor_temp_heating = Trend.weighted_value(Sensor::Registry[:outdoor_temp], timeframe)

  def refresh_summaries_if_needed
    return if timeframe.now? || timeframe.hours?

    # In most cases, stale summaries are not possible when we get here, because this was
    # already checked in HomeController#index. But there is one exception: when the
    # user comes back to the page without navigation, then the JS reloads the frames
    # directly, without going through HomeController#index.
    Sensor::Summarizer.call(timeframe)
  end

  # Without heatpump_power_pv/_grid: a power split has no instantaneous value
  # (Sensor::Definitions::Base#instantaneous?), and the "now" view has never shown
  # one -- the donut and the ratio bar both fall back to the plain
  # heatpump_power there. Loading them anyway only pulled two more series out
  # of InfluxDB for nobody.
  def data_now
    data =
      Sensor::Query::Latest.new(
        %i[
          heatpump_status
          heatpump_power
          heatpump_heating_power
          heatpump_tank_temp
          heatpump_cop
          outdoor_temp
          heatpump_power_env
        ],
      ).call
    HeatpumpBalance.new(data)
  end

  def data_range
    data =
      Sensor::Query::Total
        .new(timeframe) do |q|
          q.sum :heatpump_power, :sum
          q.sum :heatpump_power_grid, :sum
          q.sum :heatpump_power_pv, :sum
          q.sum :heatpump_power_env, :sum
          q.sum :heatpump_heating_power, :sum
          q.sum :heatpump_costs, :sum
          q.avg :heatpump_tank_temp, :avg
          q.avg :heatpump_cop, :avg
          q.sum :heatpump_costs_pv, :sum
          q.sum :heatpump_costs_grid, :sum
          q.sum :heatpump_bonus, :sum if Bonus.in_use?
          q.avg :outdoor_temp, :avg
        end
        .call

    HeatpumpBalance.new(data)
  end
end
