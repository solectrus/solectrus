# @label NoCurrentReading
# @logical_path frame
# @display max_width 640px
#
# Wraps the stats of the live view. Without a current power reading it shows
# the time of the last one in place of the stats.
class NoCurrentReadingComponentPreview < ViewComponent::Preview
  # The last power reading is older than a few minutes
  # @label Default
  def default
    wrapper(power_time: 2.hours.ago)
  end

  # No power reading in the last 24 hours, or never one
  # @label No reading in a day
  def no_reading
    wrapper(power_time: nil)
  end

  private

  def wrapper(power_time:)
    times = power_time ? { inverter_power: power_time } : {}
    data = Sensor::Data::Single.new({ inverter_power: 2_400.0 }, timeframe: Timeframe.now, times:)

    render_with_template(
      template: 'no_current_reading_component_preview/wrapper',
      locals: { component: NoCurrentReading::Component.new(data:) },
    )
  end
end
