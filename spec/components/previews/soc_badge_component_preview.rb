# @label SocBadge
# @logical_path features/balance
# @display max_width 6.5rem
class SocBadgeComponentPreview < ViewComponent::Preview
  # Color thresholds are the same for both batteries:
  # 0-5% negative, 6-20% warning, 21-100% positive

  # @!group Overview
  def critical
    soc_badge(battery_soc: 3, car_soc: 5)
  end

  def low
    soc_badge(battery_soc: 6, car_soc: 20)
  end

  def mixed
    soc_badge(battery_soc: 75, car_soc: 12)
  end

  def car_disconnected
    soc_badge(connected: false)
  end

  def car_connection_unknown
    soc_badge(connected: nil)
  end
  # @!endgroup

  private

  def soc_badge(battery_soc: 75, car_soc: 80, connected: true)
    render Balance::SocBadge::Component.new(
             data: Sensor::Data::Single.new({ battery_soc:, car_battery_soc_1: car_soc }, timeframe: Timeframe.now, times: { battery_soc: Time.current }),
             car: Car.new(id: 1, short_name: '1'),
             car_connected: connected,
             timeframe: Timeframe.now,
           )
  end
end
