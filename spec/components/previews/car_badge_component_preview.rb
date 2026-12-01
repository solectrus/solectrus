# @label CarBadge
# @logical_path features/car
# @display max_width 640px
#
# The holder of a charging session in the list: a car in its color, a guest,
# or a question mark for a session that is not assigned
class CarBadgeComponentPreview < ViewComponent::Preview
  # The holders of a session: a car, a guest and nobody yet
  # @label Holders
  def holders
    render_with_template(
      locals: {
        sessions: [
          ChargingSession.new(car: car(1)),
          ChargingSession.new(car: car(2)),
          ChargingSession.new(guest: true),
          ChargingSession.new,
        ],
      },
    )
  end

  # The full name and the short name. A long name is cut off in a narrow
  # column.
  # @label Full and short name
  def names
    render_with_template(locals: { cars: [car(1), car(2), car(3)] })
  end

  private

  # The name, the short name and the color of each car. The names come from
  # the database otherwise and a visitor sees the default name, so the
  # preview gives them to the car itself.
  CARS = {
    1 => ['City car', 'City', '#0ea5e9'],
    2 => ['Family car', 'Family', '#f97316'],
    3 => ['Car with a very long name for the narrow column', 'Long name', '#10b981'],
  }.freeze
  private_constant :CARS

  def car(id)
    name, short_name, color = CARS[id]

    Car.new(id:, color:).tap do |car|
      car.define_singleton_method(:display_name) { name }
      car.define_singleton_method(:short_name) { short_name }
    end
  end
end
