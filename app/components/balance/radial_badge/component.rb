class Balance::RadialBadge::Component < ViewComponent::Base
  def initialize(sensor_name, data:)
    super()

    @sensor = Sensor::Registry[sensor_name]
    @data = data
    @value = data.public_send(sensor_name)
    @value = @value&.round if percent?
  end
  attr_reader :data, :sensor, :value

  def title
    sensor.display_name(:short)
  end

  def percent?
    sensor.unit == :percent
  end

  def neutral?
    # Neutral if not a percent sensor, no value, or no color defined
    !percent? || value.nil? || sensor_color_border.nil?
  end

  # Without an arc at 0%, the round caps would still draw a dot at the top
  def variant_class
    'percent' if percent? && value&.positive?
  end

  def border_color
    return 'border-tile' if neutral?

    sensor_color_border
  end

  def background_color
    return 'xl:tall:bg-tile' if neutral?

    sensor.color_background(value:) || 'xl:tall:bg-tile'
  end

  def text_color
    return 'text-muted' if neutral?

    sensor.color_text(value:) || 'text-muted'
  end

  def sensor_color_border
    return unless percent?

    @sensor_color_border ||= sensor.color_border(value:)
  end
end
