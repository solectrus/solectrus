# @label RadialBadge
# @logical_path features/balance
# @display max_width 6.5rem
#
# The figure in the color of its threshold. The ring around it shows only in a
# window from xl up and at least 860 px high (see badge.css), so the pane of
# Lookbook shows the figure alone.
class RadialBadgeComponentPreview < ViewComponent::Preview
  # Autarky: 0-33% negative, 34-66% warning, 67-100% positive
  # Battery SOC: 0-5% negative, 6-20% warning, 21-100% positive

  # @!group Overview
  def autarky_negative
    radial_badge(:autarky, 33)
  end

  def autarky_warning
    radial_badge(:autarky, 34)
  end

  def autarky_positive
    radial_badge(:autarky, 67)
  end

  def battery_soc_negative
    radial_badge(:battery_soc, 5)
  end

  def battery_soc_warning
    radial_badge(:battery_soc, 20)
  end

  def battery_soc_positive
    radial_badge(:battery_soc, 21)
  end

  def case_temp
    render_with_template(locals: { data: data_for(:case_temp, 35) })
  end
  # @!endgroup

  private

  def radial_badge(sensor_name, value)
    render Balance::RadialBadge::Component.new(
             sensor_name,
             data: data_for(sensor_name, value),
           )
  end

  def data_for(sensor_name, value)
    Sensor::Data::Single.new(
      { sensor_name => value&.to_f },
      timeframe: Timeframe.now,
    )
  end
end
